import { BadRequestException, Injectable, NotFoundException } from '@nestjs/common';
import type { Prisma, Profile, User } from '@prisma/client';
import { PrismaService } from '../prisma/prisma.service';
import { checkImage } from '../media/media.module';
import { stripImageMetadata } from './image-strip';
import { assertPlainText, cleanDisplayName } from './names';
import { ContactDto, MyProfileDto, PublicProfileFields, UpdateProfileDto } from './profile.dto';
import { ProfilePhotoStore, StoredPhoto } from './photo-store';

const PHONE_RE = /^\+?[0-9 ()-]{3,30}$/;
const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

/**
 * An http(s) link a person or organizer typed: no whitespace anywhere, and no userinfo (`https://user:pw@host`,
 * `https://good.com@evil.com`), which hides the real host from the reader. An `@` in the path stays fine
 * (`https://medium.com/@name`).
 */
export function isHttpUrl(v: string): boolean {
  if (/[\s\u0085\u180e\u200b]/.test(v)) return false;
  try {
    const u = new URL(v);
    return (u.protocol === 'http:' || u.protocol === 'https:') && !!u.hostname && !u.username && !u.password;
  } catch {
    return false;
  }
}

/** Validates and normalizes the contact list (max 3); anything over a limit is a 400 and nothing is saved. */
export function cleanContacts(items: ContactDto[]): ContactDto[] {
  if (items.length > 3) throw new BadRequestException('At most 3 contact details');
  return items.map((c) => {
    const value = c.value.trim();
    assertPlainText(value, 'Contact');
    if (c.label) assertPlainText(c.label, 'Label');
    const bad = (m: string) => new BadRequestException(m);
    if (c.kind === 'EMAIL' && (value.length > 120 || !EMAIL_RE.test(value))) throw bad('Enter a valid email address (up to 120 characters)');
    if (c.kind === 'PHONE' && !PHONE_RE.test(value)) throw bad('Enter a valid phone number');
    if (c.kind === 'LINK' && (value.length > 200 || !isHttpUrl(value))) throw bad('Enter a link starting with http:// or https:// (up to 200 characters)');
    const label = c.label?.trim() || null;
    if (label && label.length > 40) throw bad('Label must be at most 40 characters');
    return { kind: c.kind, value, label, show: c.show === true };
  });
}

const blankToNull = (v: string | null, what: string): string | null => {
  const t = v?.trim();
  if (!t) return null;
  assertPlainText(t, what);
  return t;
};

@Injectable()
export class ProfileService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly photos: ProfilePhotoStore,
  ) {}

  private dto(user: Pick<User, 'displayName'>, p: Profile | null): MyProfileDto {
    return {
      displayName: user.displayName,
      company: p?.company ?? null,
      jobTitle: p?.jobTitle ?? null,
      headline: p?.headline ?? null,
      photoUrl: p?.photoKey ? `/v1/me/profile/photo?v=${p.updatedAt.getTime()}` : null,
      contacts: ((p?.contacts as unknown as ContactDto[] | undefined) ?? []).map((c) => ({ kind: c.kind, value: c.value, label: c.label ?? null, show: c.show === true })),
      showCompany: p?.showCompany ?? false,
      showJobTitle: p?.showJobTitle ?? false,
      showHeadline: p?.showHeadline ?? false,
      showPhoto: p?.showPhoto ?? false,
      exists: !!p,
    };
  }

  private async load(userId: string): Promise<{ user: User; profile: Profile | null }> {
    const user = await this.prisma.user.findUnique({ where: { id: userId }, include: { profile: true } });
    if (!user) throw new NotFoundException('User not found');
    const { profile, ...rest } = user;
    return { user: rest as User, profile };
  }

  async get(userId: string): Promise<MyProfileDto> {
    const { user, profile } = await this.load(userId);
    return this.dto(user, profile);
  }

  async update(userId: string, d: UpdateProfileDto): Promise<MyProfileDto> {
    let name: string | undefined;
    if (d.displayName !== undefined) {
      if (d.displayName === null) throw new BadRequestException('Name cannot be cleared');
      name = cleanDisplayName(d.displayName);
    }
    const data: Record<string, unknown> = {};
    for (const k of ['company', 'jobTitle', 'headline'] as const) if (d[k] !== undefined) data[k] = d[k] === null ? null : blankToNull(d[k], k);
    if (d.contacts !== undefined) data.contacts = cleanContacts(d.contacts);
    for (const k of ['showCompany', 'showJobTitle', 'showHeadline', 'showPhoto'] as const) if (d[k] !== undefined) data[k] = d[k];

    await this.prisma.$transaction(async (tx) => {
      if (name !== undefined) await tx.user.update({ where: { id: userId }, data: { displayName: name } });
      await tx.profile.upsert({ where: { userId }, create: { userId, ...data }, update: data });
    });
    return this.get(userId);
  }

  /**
   * Locks the person's profile row (creating an empty one when missing) so photo changes by concurrent requests
   * are serialized, and returns the key that was stored. Every caller then updates the row in the same transaction,
   * so the old file is deleted exactly once and a new file is never left unreferenced.
   */
  private async lockPhotoKey(tx: Prisma.TransactionClient, userId: string): Promise<string | null> {
    await tx.$executeRaw`INSERT INTO profiles (id, user_id, updated_at) VALUES (gen_random_uuid(), ${userId}::uuid, now()) ON CONFLICT (user_id) DO NOTHING`;
    const rows = await tx.$queryRaw<{ photo_key: string | null }[]>`SELECT photo_key FROM profiles WHERE user_id = ${userId}::uuid FOR UPDATE`;
    return rows[0]?.photo_key ?? null;
  }

  /**
   * Deletes the profile, its photo file and everything the person has in events. Kept: organizer removals, and
   * reported or removed posts (soft-deleted, for moderation; never shown to holders).
   */
  async delete(userId: string): Promise<void> {
    const old = await this.prisma.$transaction(async (tx) => {
      const key = await this.lockPhotoKey(tx, userId);
      await tx.eventAttendeeListing.deleteMany({ where: { userId, state: { not: 'REMOVED' } } });
      // Reported or removed posts stay for moderation, marked deleted by the author (hidden from everyone else);
      // the rest go, with nothing to keep
      await tx.eventPost.updateMany({ where: { userId, deletedAt: null, OR: [{ removedAt: { not: null } }, { reports: { some: {} } }] }, data: { deletedAt: new Date() } });
      await tx.eventPost.deleteMany({ where: { userId, deletedAt: null } });
      await tx.eventPostReport.deleteMany({ where: { userId } });
      await tx.profile.deleteMany({ where: { userId } });
      return key;
    });
    if (old) await this.photos.delete(old);
  }

  async setPhoto(userId: string, file: Express.Multer.File | undefined): Promise<MyProfileDto> {
    const { mime } = checkImage(file);
    const clean = stripImageMetadata(file!.buffer, mime); // no EXIF/GPS leaves the phone's file
    const key = await this.photos.put(clean, mime);
    let old: string | null;
    try {
      old = await this.prisma.$transaction(async (tx) => {
        const prev = await this.lockPhotoKey(tx, userId);
        await tx.profile.upsert({ where: { userId }, create: { userId, photoKey: key }, update: { photoKey: key } });
        return prev;
      });
    } catch (e) {
      await this.photos.delete(key);
      throw e;
    }
    if (old) await this.photos.delete(old);
    return this.get(userId);
  }

  async clearPhoto(userId: string): Promise<MyProfileDto> {
    const hadRow = await this.prisma.profile.findUnique({ where: { userId }, select: { id: true } });
    if (hadRow) {
      const old = await this.prisma.$transaction(async (tx) => {
        const prev = await this.lockPhotoKey(tx, userId);
        await tx.profile.updateMany({ where: { userId }, data: { photoKey: null, showPhoto: false } });
        return prev;
      });
      if (old) await this.photos.delete(old);
    }
    return this.get(userId);
  }

  /** OWNER ONLY: the person's own photo, whether or not they chose to show it. Never use this for other viewers. */
  async photoBytes(userId: string): Promise<StoredPhoto | null> {
    const p = await this.prisma.profile.findUnique({ where: { userId }, select: { photoKey: true } });
    return p?.photoKey ? this.photos.get(p.photoKey) : null;
  }

  /** For other viewers: the photo only when the person chose to show it, else null. Callers still gate on the event. */
  async sharedPhotoBytes(userId: string): Promise<StoredPhoto | null> {
    const p = await this.prisma.profile.findUnique({ where: { userId }, select: { photoKey: true, showPhoto: true } });
    return p?.showPhoto && p.photoKey ? this.photos.get(p.photoKey) : null;
  }

  /** The only fields of a person that may leave the server for other people; contacts and the account phone never do. */
  toPublicFields(user: Pick<User, 'displayName'>, profile: Profile | null): PublicProfileFields {
    return {
      name: user.displayName ?? '',
      company: profile?.showCompany ? profile.company : null,
      jobTitle: profile?.showJobTitle ? profile.jobTitle : null,
      headline: profile?.showHeadline ? profile.headline : null,
      hasPhoto: !!(profile?.showPhoto && profile.photoKey),
    };
  }
}
