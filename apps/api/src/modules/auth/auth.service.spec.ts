import { UnauthorizedException } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { JwtService } from '@nestjs/jwt';
import { Prisma } from '@prisma/client';
import { AuthService, REFRESH_GRACE_SECONDS } from './auth.service';

/** Minimal in-memory Prisma double covering the calls AuthService makes. */
function makePrisma() {
  const otps: any[] = [];
  const users: any[] = [];
  const refresh: any[] = [];
  let seq = 0;
  const id = () => `id-${++seq}`;
  const latest = (rows: any[]) => [...rows].sort((a, b) => b.createdAt - a.createdAt)[0] ?? null;
  /** The database clock (now()) as the raw statements see it; tests move it forward. */
  const clock = { now: Date.now() };
  const self = {
    otps,
    users,
    refresh,
    clock,
    otpChallenge: {
      findFirst: async ({ where }: any) =>
        latest(
          otps.filter(
            (o) =>
              o.phone === where.phone &&
              (where.consumedAt === undefined || o.consumedAt === null) &&
              (!where.expiresAt || o.expiresAt > where.expiresAt.gt),
          ),
        ),
      count: async ({ where }: any) => otps.filter((o) => o.phone === where.phone && o.createdAt > where.createdAt.gt).length,
      create: async ({ data }: any) => {
        const row = { id: id(), attempts: 0, consumedAt: null, createdAt: new Date(), ...data };
        otps.push(row);
        return row;
      },
      delete: async ({ where }: any) => {
        const i = otps.findIndex((o) => o.id === where.id);
        return otps.splice(i, 1)[0];
      },
      updateMany: async ({ where, data }: any) => {
        const row = otps.find(
          (o) =>
            o.id === where.id &&
            (where.consumedAt === undefined || o.consumedAt === null) &&
            (where.attempts?.lt === undefined || o.attempts < where.attempts.lt),
        );
        if (!row) return { count: 0 };
        if (data.attempts?.increment) row.attempts += data.attempts.increment;
        if (data.consumedAt) row.consumedAt = data.consumedAt;
        return { count: 1 };
      },
      update: async ({ where, data }: any) => {
        const row = otps.find((o) => o.id === where.id);
        if (data.attempts?.increment) row.attempts += data.attempts.increment;
        if (data.consumedAt) row.consumedAt = data.consumedAt;
        return row;
      },
    },
    user: {
      upsert: async ({ where, create }: any) => {
        let u = users.find((x) => x.phone === where.phone);
        if (!u) {
          u = { id: id(), phone: create.phone, platformRoles: ['CONSUMER'], isActive: true };
          users.push(u);
        }
        return u;
      },
    },
    refreshToken: {
      create: async ({ data }: any) => {
        const row = { id: id(), revokedAt: null, rotatedAt: null, graceUsedAt: null, parentId: null, ...data };
        refresh.push(row);
        return row;
      },
      findUnique: async ({ where }: any) => {
        const r = refresh.find((x) => x.tokenHash === where.tokenHash);
        return r ? { ...r, user: users.find((u) => u.id === r.userId) } : null;
      },
      findFirst: async ({ where }: any) =>
        refresh.find(
          (r) =>
            r.parentId === where.parentId &&
            (where.id?.not === undefined || r.id !== where.id.not) &&
            (where.rotatedAt?.not !== null || r.rotatedAt !== null),
        ) ?? null,
      updateMany: async ({ where, data }: any) => {
        const rows = refresh.filter(
          (r) =>
            (where.userId === undefined || r.userId === where.userId) &&
            (where.tokenHash === undefined || r.tokenHash === where.tokenHash) &&
            r.revokedAt === null,
        );
        rows.forEach((r) => Object.assign(r, data));
        return { count: rows.length };
      },
    },
    // The raw statements AuthService runs, matched by their SQL and applied with the double's own clock (`clock`),
    // standing in for the database clock. The real SQL is exercised in test/auth-grace.e2e-spec.ts.
    $queryRaw: async (strings: TemplateStringsArray, ...values: any[]) => {
      const sql = Prisma.sql(strings, ...values).text;
      if (!/FROM users WHERE id = \$1::uuid FOR NO KEY UPDATE/.test(sql)) throw new Error(`unexpected query: ${sql}`);
      return [];
    },
    $executeRaw: async (strings: TemplateStringsArray, ...rest: any[]) => {
      const q = Prisma.sql(strings, ...rest);
      const values = q.values as any[];
      const sql = q.text.replace(/\s+/g, ' ').replaceAll(`(statement_timestamp() AT TIME ZONE 'UTC')`, 'NOW').trim();
      const now = new Date(clock.now);
      const window = 'rotated_at > NOW - make_interval(secs => $2::int)';
      const inWindow = (r: any) => r.rotatedAt !== null && r.rotatedAt.getTime() > now.getTime() - values[1] * 1000;
      let rows: any[];
      if (sql === 'UPDATE refresh_tokens SET revoked_at = NOW, rotated_at = NOW WHERE id = $1::uuid AND revoked_at IS NULL') {
        rows = refresh.filter((r) => r.id === values[0] && r.revokedAt === null);
        rows.forEach((r) => Object.assign(r, { revokedAt: now, rotatedAt: now }));
      } else if (sql === `UPDATE refresh_tokens SET grace_used_at = NOW WHERE id = $1::uuid AND grace_used_at IS NULL AND ${window}`) {
        rows = refresh.filter((r) => r.id === values[0] && r.graceUsedAt === null && inWindow(r));
        rows.forEach((r) => Object.assign(r, { graceUsedAt: now }));
      } else if (sql === 'UPDATE refresh_tokens SET revoked_at = NOW, grace_used_at = COALESCE(grace_used_at, NOW) WHERE id = $1::uuid AND revoked_at IS NULL') {
        rows = refresh.filter((r) => r.id === values[0] && r.revokedAt === null);
        rows.forEach((r) => Object.assign(r, { revokedAt: now, graceUsedAt: r.graceUsedAt ?? now }));
      } else if (
        sql ===
        'UPDATE refresh_tokens SET revoked_at = COALESCE(revoked_at, NOW), grace_used_at = COALESCE(grace_used_at, NOW) WHERE user_id = $1::uuid AND (revoked_at IS NULL OR grace_used_at IS NULL)'
      ) {
        rows = refresh.filter((r) => r.userId === values[0] && (r.revokedAt === null || r.graceUsedAt === null));
        rows.forEach((r) => Object.assign(r, { revokedAt: r.revokedAt ?? now, graceUsedAt: r.graceUsedAt ?? now }));
      } else if (sql === `UPDATE refresh_tokens SET grace_used_at = NOW WHERE user_id = $1::uuid AND grace_used_at IS NULL AND ${window}`) {
        rows = refresh.filter((r) => r.userId === values[0] && r.graceUsedAt === null && inWindow(r));
        rows.forEach((r) => Object.assign(r, { graceUsedAt: now }));
      } else {
        throw new Error(`unexpected statement: ${sql}`);
      }
      return rows.length;
    },
    $transaction: async (fn: (tx: any) => Promise<any>) => fn(self),
  };
  return self;
}

describe('AuthService (phone OTP)', () => {
  const config = new ConfigService({ OTP_DEV_ECHO: 'true', OTP_TTL_SECONDS: '300' });
  const jwt = new JwtService({ secret: 'test' });
  let prisma: ReturnType<typeof makePrisma>;
  let svc: AuthService;

  beforeEach(() => {
    prisma = makePrisma();
    svc = new AuthService(prisma as any, jwt, config, { sendOtp: jest.fn() } as any);
  });

  it('issues tokens for a correct code and consumes it', async () => {
    const { devCode } = await svc.requestOtp('09123456789');
    const res = await svc.verifyOtp('+959123456789', devCode!);
    expect(res.user.phone).toBe('+959123456789');
    expect(await jwt.verifyAsync(res.accessToken)).toMatchObject({ sub: res.user.id });
    await expect(svc.verifyOtp('09123456789', devCode!)).rejects.toBeInstanceOf(UnauthorizedException);
  });

  it('locks the challenge after too many wrong attempts', async () => {
    const { devCode } = await svc.requestOtp('09123456789');
    const wrong = devCode === '000000' ? '111111' : '000000';
    for (let i = 0; i < 5; i++) {
      await expect(svc.verifyOtp('09123456789', wrong)).rejects.toThrow('Invalid code');
    }
    await expect(svc.verifyOtp('09123456789', devCode!)).rejects.toThrow('too many attempts');
  });

  it('rate-limits resend within the cooldown', async () => {
    await svc.requestOtp('09123456789');
    await expect(svc.requestOtp('09123456789')).rejects.toThrow('Please wait');
  });

  it('rotates refresh tokens; a swapped token works once more, then the family is revoked on reuse', async () => {
    const { devCode } = await svc.requestOtp('09123456789');
    const first = await svc.verifyOtp('09123456789', devCode!);
    const second = await svc.refresh(first.refreshToken);
    expect(second.refreshToken).not.toBe(first.refreshToken);
    // A lost reply: the app retries with the swapped token within the grace period and gets a fresh pair
    const third = await svc.refresh(first.refreshToken);
    expect(third.refreshToken).not.toBe(second.refreshToken);
    await expect(svc.refresh(first.refreshToken)).rejects.toThrow('reused');
    await expect(svc.refresh(second.refreshToken)).rejects.toThrow('reused');
    await expect(svc.refresh(third.refreshToken)).rejects.toThrow('reused');
  });
});

describe('AuthService (refresh grace period)', () => {
  const config = new ConfigService({ OTP_DEV_ECHO: 'true', OTP_TTL_SECONDS: '300' });
  const jwt = new JwtService({ secret: 'test' });
  let prisma: ReturnType<typeof makePrisma>;
  let svc: AuthService;
  const signIn = async (phone: string) => svc.verifyOtp(phone, (await svc.requestOtp(phone)).devCode!);
  const liveTokens = (userId: string) => prisma.refresh.filter((r) => r.userId === userId && r.revokedAt === null);

  beforeEach(() => {
    prisma = makePrisma();
    svc = new AuthService(prisma as any, jwt, config, { sendOtp: jest.fn() } as any);
  });

  it('is 60 seconds', () => {
    expect(REFRESH_GRACE_SECONDS).toBe(60);
  });

  it('a lost-reply retry succeeds once; its pair keeps working and the unused first pair is revoked quietly', async () => {
    const a = await signIn('09123456789');
    const b = await svc.refresh(a.refreshToken); // the reply is lost
    prisma.clock.now += 59_999;
    const c = await svc.refresh(a.refreshToken);
    expect(c.user.id).toBe(a.user.id);
    expect(await jwt.verifyAsync(c.accessToken)).toMatchObject({ sub: a.user.id });
    let t = c;
    for (let i = 0; i < 3; i++) t = await svc.refresh(t.refreshToken);
    expect(liveTokens(a.user.id)).toHaveLength(1);
    await expect(svc.refresh(b.refreshToken)).rejects.toThrow('Refresh token reused');
    expect(liveTokens(a.user.id)).toHaveLength(0);
  });

  it('the first swap\'s pair and the retry\'s pair exclude each other', async () => {
    const a = await signIn('09123456789');
    const b = await svc.refresh(a.refreshToken);
    const c = await svc.refresh(a.refreshToken);
    const b2 = await svc.refresh(b.refreshToken);
    expect(liveTokens(a.user.id).map((r) => r.id)).toHaveLength(1);
    await expect(svc.refresh(c.refreshToken)).rejects.toThrow('Refresh token reused');
    expect(liveTokens(a.user.id)).toHaveLength(0);
    await expect(svc.refresh(b2.refreshToken)).rejects.toThrow('Refresh token reused');
  });

  it('no retry once the first swap\'s pair has itself been renewed', async () => {
    const a = await signIn('09123456789');
    const b = await svc.refresh(a.refreshToken);
    await svc.refresh(b.refreshToken);
    await expect(svc.refresh(a.refreshToken)).rejects.toThrow('Refresh token reused');
    expect(liveTokens(a.user.id)).toHaveLength(0);
  });

  it('a second retry ends every session of the user', async () => {
    const a = await signIn('09123456789');
    const b = await svc.refresh(a.refreshToken);
    await svc.refresh(a.refreshToken);
    await expect(svc.refresh(a.refreshToken)).rejects.toThrow('Refresh token reused');
    expect(liveTokens(a.user.id)).toHaveLength(0);
    await expect(svc.refresh(b.refreshToken)).rejects.toThrow('Refresh token reused');
  });

  it.each([60_000, 61_000])('a retry %i ms after the swap ends every session of the user', async (ms) => {
    const a = await signIn('09123456789');
    const b = await svc.refresh(a.refreshToken);
    prisma.clock.now += ms;
    await expect(svc.refresh(a.refreshToken)).rejects.toThrow('Refresh token reused');
    expect(liveTokens(a.user.id)).toHaveLength(0);
    await expect(svc.refresh(b.refreshToken)).rejects.toThrow('Refresh token reused');
  });

  it('a token revoked by sign-out gets no grace', async () => {
    const a = await signIn('09123456789');
    await svc.logout(a.refreshToken);
    await expect(svc.refresh(a.refreshToken)).rejects.toThrow('Refresh token reused');
  });

  it('a token swapped just before sign-out cannot bring the session back', async () => {
    const a = await signIn('09123456789');
    const b = await svc.refresh(a.refreshToken);
    prisma.clock.now += 5_000;
    await svc.logout(b.refreshToken);
    await expect(svc.refresh(a.refreshToken)).rejects.toThrow('Refresh token reused');
    expect(liveTokens(a.user.id)).toHaveLength(0);
  });

  it('after theft is detected, a token swapped moments earlier gets no grace', async () => {
    const a = await signIn('09123456789');
    const b = await svc.refresh(a.refreshToken); // swapped long ago
    prisma.clock.now += 120_000;
    const c = await svc.refresh(b.refreshToken); // swapped 5 s before the theft
    prisma.clock.now += 5_000;
    await expect(svc.refresh(a.refreshToken)).rejects.toThrow('Refresh token reused');
    await expect(svc.refresh(b.refreshToken)).rejects.toThrow('Refresh token reused');
    await expect(svc.refresh(c.refreshToken)).rejects.toThrow('Refresh token reused');
    expect(liveTokens(a.user.id)).toHaveLength(0);
  });

  it('never touches another user\'s tokens', async () => {
    const a = await signIn('09123456789');
    const x = await signIn('09987654321');
    const y = await svc.refresh(x.refreshToken);
    await svc.refresh(x.refreshToken);
    await expect(svc.refresh(x.refreshToken)).rejects.toThrow('reused');
    expect(liveTokens(x.user.id)).toHaveLength(0);
    await expect(svc.refresh(y.refreshToken)).rejects.toThrow('reused');
    expect(liveTokens(a.user.id)).toHaveLength(1);
    expect(prisma.refresh.find((r) => r.userId === a.user.id)).toMatchObject({ revokedAt: null, rotatedAt: null, graceUsedAt: null });
    await expect(svc.refresh(a.refreshToken)).resolves.toMatchObject({ user: { id: a.user.id } });
  });

  it('an expired token or an inactive user is refused as before, without grace', async () => {
    const a = await signIn('09123456789');
    await svc.refresh(a.refreshToken);
    prisma.refresh.find((r) => r.userId === a.user.id && r.rotatedAt)!.expiresAt = new Date(Date.now() - 1000);
    await expect(svc.refresh(a.refreshToken)).rejects.toThrow('Invalid refresh token');

    const x = await signIn('09987654321');
    const y = await svc.refresh(x.refreshToken);
    prisma.users.find((u) => u.id === x.user.id).isActive = false;
    await expect(svc.refresh(x.refreshToken)).rejects.toThrow('Invalid refresh token');
    await expect(svc.refresh(y.refreshToken)).rejects.toThrow('Invalid refresh token');
    await expect(svc.refresh('unknown')).rejects.toThrow('Invalid refresh token');
  });
});

describe('AuthService (production: code sent by SMS)', () => {
  const config = new ConfigService({ OTP_DEV_ECHO: 'false', OTP_TTL_SECONDS: '300' });
  const jwt = new JwtService({ secret: 'test' });

  it('sends the code by SMS and never returns it', async () => {
    const prisma = makePrisma();
    const sms = { sendOtp: jest.fn().mockResolvedValue({ messageId: 'm1' }) };
    const svc = new AuthService(prisma as any, jwt, config, sms as any);
    const r = await svc.requestOtp('09123456789');
    expect(r).toEqual({ expiresInSeconds: 300 });
    expect(sms.sendOtp).toHaveBeenCalledWith('+959123456789', expect.stringMatching(/^\d{6}$/), 5);
    const code = sms.sendOtp.mock.calls[0][1];
    await expect(svc.verifyOtp('09123456789', code)).resolves.toMatchObject({ user: { phone: '+959123456789' } });
  });

  it('a failed send returns 503 and does not use up the cooldown/limit', async () => {
    const prisma = makePrisma();
    const sms = { sendOtp: jest.fn().mockRejectedValueOnce(new Error('timeout')).mockResolvedValue({}) };
    const svc = new AuthService(prisma as any, jwt, config, sms as any);
    await expect(svc.requestOtp('09123456789')).rejects.toMatchObject({ status: 503 });
    expect(prisma.otps).toHaveLength(0);
    await expect(svc.requestOtp('09123456789')).resolves.toEqual({ expiresInSeconds: 300 }); // no "please wait"
  });
});
