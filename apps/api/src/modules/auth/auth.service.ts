import {
  BadRequestException,
  HttpException,
  HttpStatus,
  Injectable,
  Logger,
  UnauthorizedException,
} from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { JwtService } from '@nestjs/jwt';
import { Prisma } from '@prisma/client';
import type { OrgRole, PlatformRole } from '@prisma/client';
import { createHash, randomBytes, randomInt, timingSafeEqual } from 'crypto';
import { hashPassword, verifyPassword } from '../../common/util';
import { SmsService } from '../notifications/sms.service';
import { PrismaService } from '../prisma/prisma.service';
import { cleanDisplayName } from '../community/names';
import { normalizeMyanmarPhone } from './phone';

const MAX_ATTEMPTS = 5;
const RESEND_COOLDOWN_MS = 60_000;
/** Per phone number, independent of IP (mobile carriers often share one IP across many users). */
export const OTP_PER_PHONE_WINDOW_MS = 10 * 60_000;
export const OTP_PER_PHONE_MAX = 5;
const REFRESH_TTL_MS = 30 * 24 * 3600 * 1000;
/**
 * After a normal refresh swaps a token, the swapped token is accepted once more for strictly less than this many
 * seconds (database clock), so a lost reply does not sign the person out. Anything else is treated as reuse.
 */
export const REFRESH_GRACE_SECONDS = 60;
/**
 * The database clock when the statement runs (not when the transaction began, so a lock wait cannot stretch the
 * window), in UTC: the columns are `timestamp(3)` without time zone and Prisma writes dates there in UTC.
 */
const DB_NOW = Prisma.sql`(statement_timestamp() AT TIME ZONE 'UTC')`;
/** Whether a token swapped at `rotatedAt` is still within the grace period at `now`: strictly under 60 s. */
export const graceWindowOpen = (rotatedAt: Prisma.Sql, now: Prisma.Sql) =>
  Prisma.sql`${rotatedAt} > ${now} - make_interval(secs => ${REFRESH_GRACE_SECONDS}::int)`;
const INVITE_TTL_MS = 7 * 24 * 3600 * 1000;

export interface TokenPair {
  accessToken: string;
  refreshToken: string;
  user: { id: string; phone: string | null; platformRoles: string[] };
}

const sha256 = (s: string) => createHash('sha256').update(s).digest('hex');

@Injectable()
export class AuthService {
  private readonly logger = new Logger(AuthService.name);

  constructor(
    private readonly prisma: PrismaService,
    private readonly jwt: JwtService,
    private readonly config: ConfigService,
    private readonly sms: SmsService,
  ) {}

  private phoneOrThrow(raw: string): string {
    const phone = normalizeMyanmarPhone(raw);
    if (!phone) throw new BadRequestException('Invalid Myanmar mobile number');
    return phone;
  }

  async requestOtp(rawPhone: string): Promise<{ expiresInSeconds: number; devCode?: string }> {
    const phone = this.phoneOrThrow(rawPhone);
    const last = await this.prisma.otpChallenge.findFirst({
      where: { phone },
      orderBy: { createdAt: 'desc' },
    });
    if (last && Date.now() - last.createdAt.getTime() < RESEND_COOLDOWN_MS) {
      throw new HttpException('Please wait before requesting another code', HttpStatus.TOO_MANY_REQUESTS);
    }
    const recent = await this.prisma.otpChallenge.count({
      where: { phone, createdAt: { gt: new Date(Date.now() - OTP_PER_PHONE_WINDOW_MS) } },
    });
    if (recent >= OTP_PER_PHONE_MAX) {
      throw new HttpException('Too many codes requested for this number; try again later', HttpStatus.TOO_MANY_REQUESTS);
    }

    const ttl = Number(this.config.get('OTP_TTL_SECONDS') ?? 300);
    const code = randomInt(0, 1_000_000).toString().padStart(6, '0');
    const challenge = await this.prisma.otpChallenge.create({
      data: { phone, codeHash: sha256(`${phone}:${code}`), expiresAt: new Date(Date.now() + ttl * 1000) },
    });

    // Dev shows the code on screen and never sends SMS (saves credit).
    if (this.config.get('OTP_DEV_ECHO') === 'true') {
      this.logger.warn(`DEV OTP for ${phone}: ${code}`);
      return { expiresInSeconds: ttl, devCode: code };
    }
    try {
      await this.sms.sendOtp(phone, code, Math.round(ttl / 60));
    } catch (e) {
      // Don't count a code the user never received against their per-number limit.
      await this.prisma.otpChallenge.delete({ where: { id: challenge.id } }).catch(() => undefined);
      if (e instanceof HttpException) throw e;
      throw new HttpException('Could not send the code. Please try again.', HttpStatus.SERVICE_UNAVAILABLE);
    }
    return { expiresInSeconds: ttl };
  }

  async verifyOtp(rawPhone: string, code: string): Promise<TokenPair> {
    const phone = this.phoneOrThrow(rawPhone);
    const challenge = await this.prisma.otpChallenge.findFirst({
      where: { phone, consumedAt: null, expiresAt: { gt: new Date() } },
      orderBy: { createdAt: 'desc' },
    });
    if (!challenge || challenge.attempts >= MAX_ATTEMPTS) {
      throw new UnauthorizedException('Code expired or too many attempts');
    }
    // Count the attempt atomically before comparing, so parallel guesses can't exceed MAX_ATTEMPTS
    const counted = await this.prisma.otpChallenge.updateMany({
      where: { id: challenge.id, consumedAt: null, attempts: { lt: MAX_ATTEMPTS } },
      data: { attempts: { increment: 1 } },
    });
    if (counted.count === 0) throw new UnauthorizedException('Code expired or too many attempts');

    const expected = Buffer.from(challenge.codeHash, 'hex');
    const actual = Buffer.from(sha256(`${phone}:${code}`), 'hex');
    if (!timingSafeEqual(expected, actual)) throw new UnauthorizedException('Invalid code');

    // Single use: only one request can consume the code
    const consumed = await this.prisma.otpChallenge.updateMany({
      where: { id: challenge.id, consumedAt: null },
      data: { consumedAt: new Date() },
    });
    if (consumed.count === 0) throw new UnauthorizedException('Code expired or too many attempts');

    const user = await this.prisma.user.upsert({
      where: { phone },
      update: {},
      create: { phone, identities: { create: { provider: 'PHONE', subject: phone } } },
    });
    return this.issueTokens(user);
  }

  /**
   * Swaps a refresh token for a new pair. A token swapped by a normal refresh may be presented once more within
   * REFRESH_GRACE_SECONDS of the swap (a lost reply: the app retries with the key it still holds) and gets a fresh
   * pair. The pair from the swap and the pair from that retry are siblings (same parent) and exclude each other:
   * renewing one revokes the other quietly, in the reuse state (`rotated_at` null, so it never gets grace), and a
   * sibling found already renewed means two branches are in use. Any other presentation of a revoked token (a second
   * retry, one at or after the grace period, a retry once the swap's own pair was renewed, a token revoked by
   * sign-out, by reuse detection or as a sibling) is treated as theft: every refresh token of the user is revoked and
   * their grace closed. Every change is a conditional update on the database clock (UTC, as Prisma stores dates),
   * under a lock on the user row, so concurrent presentations cannot both pass and a revocation never misses a pair
   * being issued.
   */
  async refresh(refreshToken: string): Promise<TokenPair> {
    const stored = await this.prisma.refreshToken.findUnique({
      where: { tokenHash: sha256(refreshToken) },
      include: { user: true },
    });
    if (!stored || stored.expiresAt < new Date() || !stored.user.isActive) {
      throw new UnauthorizedException('Invalid refresh token');
    }
    const pair = await this.prisma.$transaction(async (tx) => {
      await this.lockUser(tx, stored.userId);
      const rotated = await tx.$executeRaw`
        UPDATE refresh_tokens SET revoked_at = ${DB_NOW}, rotated_at = ${DB_NOW}
          WHERE id = ${stored.id}::uuid AND revoked_at IS NULL`;
      if (rotated === 1) {
        if (await this.endSibling(tx, stored)) return this.issueTokens(stored.user, tx, stored.id);
      } else {
        // A retry is only for a swap whose pair was never used: once that pair was renewed, this is a second branch
        const branchInUse = await tx.refreshToken.findFirst({ where: { parentId: stored.id, rotatedAt: { not: null } }, select: { id: true } });
        if (!branchInUse) {
          const graced = await tx.$executeRaw`
            UPDATE refresh_tokens SET grace_used_at = ${DB_NOW}
              WHERE id = ${stored.id}::uuid AND grace_used_at IS NULL AND ${graceWindowOpen(Prisma.sql`rotated_at`, DB_NOW)}`;
          if (graced === 1) return this.issueTokens(stored.user, tx, stored.id);
        }
      }
      // Reuse of a revoked token → likely theft: revoke the whole family for this user and close every grace.
      await tx.$executeRaw`
        UPDATE refresh_tokens SET revoked_at = COALESCE(revoked_at, ${DB_NOW}), grace_used_at = COALESCE(grace_used_at, ${DB_NOW})
          WHERE user_id = ${stored.userId}::uuid AND (revoked_at IS NULL OR grace_used_at IS NULL)`;
      return null; // thrown after the commit, so the revocation is kept
    });
    if (!pair) throw new UnauthorizedException('Refresh token reused');
    return pair;
  }

  /**
   * After a normal swap of `token`: revokes its sibling quietly (the other pair from the same parent's swap or
   * retry). Returns false when the sibling had already been renewed itself: two branches in use, which is reuse.
   */
  private async endSibling(tx: Prisma.TransactionClient, token: { id: string; parentId: string | null }): Promise<boolean> {
    if (!token.parentId) return true;
    const sibling = await tx.refreshToken.findFirst({
      where: { parentId: token.parentId, id: { not: token.id } },
      select: { id: true, rotatedAt: true },
    });
    if (!sibling) return true;
    if (sibling.rotatedAt) return false;
    await tx.$executeRaw`
      UPDATE refresh_tokens SET revoked_at = ${DB_NOW}, grace_used_at = COALESCE(grace_used_at, ${DB_NOW})
        WHERE id = ${sibling.id}::uuid AND revoked_at IS NULL`;
    return true;
  }

  /**
   * Ends a session: revokes the given refresh token (unknown tokens are ignored) and closes the grace of the user's
   * tokens swapped within the grace period, so a key replaced just before sign-out cannot bring the session back.
   */
  async logout(refreshToken: string) {
    const tokenHash = sha256(refreshToken);
    const stored = await this.prisma.refreshToken.findUnique({ where: { tokenHash } });
    if (!stored) return;
    await this.prisma.$transaction(async (tx) => {
      await this.lockUser(tx, stored.userId);
      await tx.refreshToken.updateMany({ where: { tokenHash, revokedAt: null }, data: { revokedAt: new Date() } });
      await tx.$executeRaw`
        UPDATE refresh_tokens SET grace_used_at = ${DB_NOW}
          WHERE user_id = ${stored.userId}::uuid AND grace_used_at IS NULL AND ${graceWindowOpen(Prisma.sql`rotated_at`, DB_NOW)}`;
    });
  }

  /**
   * Serialises refresh, reuse detection and sign-out per user, so a revocation always sees a pair issued just
   * before it. FOR NO KEY UPDATE, not FOR UPDATE: it must not block inserts elsewhere that reference the user.
   */
  private async lockUser(tx: Prisma.TransactionClient, userId: string) {
    await tx.$queryRaw`SELECT id FROM users WHERE id = ${userId}::uuid FOR NO KEY UPDATE`;
  }

  /** Portal staff (admins, organizer members) sign in with email + password. */
  async passwordLogin(email: string, password: string): Promise<TokenPair> {
    const user = await this.prisma.user.findUnique({ where: { email: email.trim().toLowerCase() } });
    const ok = await verifyPassword(password, user?.passwordHash);
    if (!user || !ok || !user.isActive) throw new UnauthorizedException('Invalid email or password');
    return this.issueTokens(user);
  }

  /**
   * Creates a one-time invite link (no SMTP yet: the admin copies the link to the invitee).
   * Joining either an organization (orgRole) or the platform staff (platformRole).
   */
  async createInvitation(input: {
    email: string;
    organizationId?: string;
    orgRole?: OrgRole;
    platformRole?: PlatformRole;
    invitedById?: string;
  }): Promise<{ token: string; url: string; expiresAt: Date }> {
    if (!input.orgRole && !input.platformRole) throw new BadRequestException('orgRole or platformRole required');
    if (input.orgRole && !input.organizationId) throw new BadRequestException('organizationId required for orgRole');
    const token = randomBytes(32).toString('base64url');
    const expiresAt = new Date(Date.now() + INVITE_TTL_MS);
    await this.prisma.invitation.create({
      data: {
        email: input.email.trim().toLowerCase(),
        tokenHash: sha256(token),
        organizationId: input.organizationId,
        orgRole: input.orgRole,
        platformRole: input.platformRole,
        invitedById: input.invitedById,
        expiresAt,
      },
    });
    const portal = (this.config.get<string>('PORTAL_URL') ?? 'http://localhost:3001').replace(/\/$/, '');
    return { token, url: `${portal}/invite/${token}`, expiresAt };
  }

  /** Looks up an invite for the accept page (no secrets returned). */
  async getInvitation(token: string) {
    const inv = await this.prisma.invitation.findUnique({
      where: { tokenHash: sha256(token) },
      include: { organization: { select: { name: true } } },
    });
    if (!inv || inv.acceptedAt || inv.expiresAt < new Date()) throw new BadRequestException('Invite is invalid or expired');
    const existing = await this.prisma.user.findUnique({ where: { email: inv.email }, select: { passwordHash: true } });
    return {
      email: inv.email,
      organization: inv.organization?.name ?? null,
      orgRole: inv.orgRole,
      platformRole: inv.platformRole,
      // The invitee already has a password: they confirm it instead of choosing a new one
      existingAccount: !!existing?.passwordHash,
    };
  }

  async acceptInvitation(token: string, password: string, rawName?: string): Promise<TokenPair> {
    // The account's one name (also shown to other attendees in the event community): same rules as My profile,
    // a phone-like name is refused. A blank one is the same as none.
    const displayName = rawName?.trim() ? cleanDisplayName(rawName) : undefined;
    const inv = await this.prisma.invitation.findUnique({ where: { tokenHash: sha256(token) } });
    if (!inv || inv.acceptedAt || inv.expiresAt < new Date()) throw new BadRequestException('Invite is invalid or expired');
    // An invite link only proves someone received it, not that they own the email. If the email already
    // has an account, joining requires that account's current password, and the password is never replaced.
    const current = await this.prisma.user.findUnique({ where: { email: inv.email } });
    if (current?.passwordHash) {
      if (!(await verifyPassword(password, current.passwordHash)) || !current.isActive) {
        throw new BadRequestException('This email already has an Event 360 account. Enter its current password to accept the invite.');
      }
    }
    const passwordHash = current?.passwordHash ? null : await hashPassword(password);

    const user = await this.prisma.$transaction(async (tx) => {
      const existing = await tx.user.findUnique({ where: { email: inv.email } });
      const roles = new Set<PlatformRole>(existing?.platformRoles ?? ['CONSUMER']);
      if (inv.platformRole) roles.add(inv.platformRole);
      const u = existing
        ? await tx.user.update({
            where: { id: existing.id },
            data: {
              platformRoles: [...roles],
              ...(passwordHash && !existing.passwordHash ? { passwordHash } : {}),
              ...(existing.displayName ? {} : { displayName }),
            },
          })
        : await tx.user.create({
            data: {
              email: inv.email,
              passwordHash,
              displayName,
              platformRoles: [...roles],
              identities: { create: { provider: 'EMAIL', subject: inv.email } },
            },
          });
      if (inv.organizationId && inv.orgRole) {
        await tx.organizationMember.upsert({
          where: { organizationId_userId: { organizationId: inv.organizationId, userId: u.id } },
          update: { role: inv.orgRole },
          create: { organizationId: inv.organizationId, userId: u.id, role: inv.orgRole },
        });
      }
      await tx.invitation.update({ where: { id: inv.id }, data: { acceptedAt: new Date() } });
      return u;
    });
    return this.issueTokens(user);
  }

  async me(userId: string) {
    const user = await this.prisma.user.findUnique({
      where: { id: userId },
      include: { memberships: { include: { organization: { select: { id: true, name: true, slug: true, kycStatus: true } } } } },
    });
    if (!user) throw new UnauthorizedException();
    return {
      id: user.id,
      displayName: user.displayName,
      phone: user.phone,
      email: user.email,
      locale: user.locale,
      platformRoles: user.platformRoles,
      organizations: user.memberships.map((m) => ({ ...m.organization, role: m.role })),
    };
  }

  private async issueTokens(
    user: { id: string; phone: string | null; platformRoles: string[] },
    db: Prisma.TransactionClient = this.prisma,
    parentId: string | null = null,
  ): Promise<TokenPair> {
    const accessToken = await this.jwt.signAsync({ sub: user.id, roles: user.platformRoles });
    const refreshToken = randomBytes(48).toString('base64url');
    await db.refreshToken.create({
      data: {
        userId: user.id,
        tokenHash: sha256(refreshToken),
        expiresAt: new Date(Date.now() + REFRESH_TTL_MS),
        parentId,
      },
    });
    return {
      accessToken,
      refreshToken,
      user: { id: user.id, phone: user.phone, platformRoles: user.platformRoles },
    };
  }
}
