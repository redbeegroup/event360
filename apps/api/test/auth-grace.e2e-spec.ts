/**
 * Refresh-token grace period: a token swapped by a normal refresh works once more within 60 seconds of the swap
 * (database clock, UTC), for a lost reply. The pair from the swap and the pair from the retry are siblings and
 * exclude each other: renewing one revokes the other, and presenting the other later (or both having been renewed)
 * is reuse. Reuse ends every session of that user. All against the real SQL. Skipped when DATABASE_URL is not set.
 */
import { INestApplication, ValidationPipe } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { JwtService } from '@nestjs/jwt';
import { Test } from '@nestjs/testing';
import { Prisma, PrismaClient } from '@prisma/client';
import { createHash, randomInt } from 'crypto';
import request from 'supertest';
import { AppModule } from '../src/app.module';
import { corsOptions } from '../src/common/cors';
import { AuthService, graceWindowOpen, REFRESH_GRACE_SECONDS } from '../src/modules/auth/auth.service';
import { REFRESH_GRACE_HEADER } from '../src/modules/auth/refresh-grace.middleware';
import { SmsService } from '../src/modules/notifications/sms.service';
import { PrismaService } from '../src/modules/prisma/prisma.service';

const run = process.env.DATABASE_URL ? describe : describe.skip;
jest.setTimeout(90_000);

interface Pair {
  accessToken: string;
  refreshToken: string;
  user: { id: string };
}

run('Refresh grace period', () => {
  let app: INestApplication;
  let http: ReturnType<typeof request>;
  let prisma: PrismaService;
  const hash = (t: string) => createHash('sha256').update(t).digest('hex');

  beforeAll(async () => {
    process.env.JWT_ACCESS_SECRET ??= 'e2e-secret';
    process.env.OTP_DEV_ECHO = 'true';
    const mod = await Test.createTestingModule({ imports: [AppModule] }).compile();
    app = mod.createNestApplication();
    app.enableCors(corsOptions('https://allowed.e2e.test,https://other.e2e.test'));
    app.setGlobalPrefix('v1', { exclude: ['healthz', 'readyz'] });
    app.useGlobalPipes(new ValidationPipe({ whitelist: true, transform: true }));
    await app.init();
    http = new Proxy({} as ReturnType<typeof request>, { get: (_t, m: string) => (request(app.getHttpServer()) as any)[m] });
    prisma = app.get(PrismaService);
  });
  afterAll(async () => {
    await app?.close();
  });

  const signIn = async (): Promise<Pair> => {
    const phone = `09${randomInt(700_000_000, 799_999_999)}`;
    const r = await http.post('/v1/auth/otp/request').send({ phone }).expect(200);
    return (await http.post('/v1/auth/otp/verify').send({ phone, code: r.body.devCode }).expect(200)).body;
  };
  const refresh = (t: Pair) => http.post('/v1/auth/refresh').send({ refreshToken: t.refreshToken });
  const ok = async (t: Pair): Promise<Pair> => {
    const r = await refresh(t).expect(200);
    expect(Object.keys(r.body).sort()).toEqual(['accessToken', 'refreshToken', 'user']);
    return r.body;
  };
  const reused = async (t: Pair) => expect((await refresh(t).expect(401)).body.message).toBe('Refresh token reused');
  const live = (userId: string) => prisma.refreshToken.count({ where: { userId, revokedAt: null } });
  const row = (t: Pair) => prisma.refreshToken.findUniqueOrThrow({ where: { tokenHash: hash(t.refreshToken) } });
  /** Moves a token's swap time back on the database clock (UTC, as the columns are stored). */
  const swappedAgo = (t: Pair, seconds: number) =>
    prisma.$executeRaw`UPDATE refresh_tokens
      SET rotated_at = (statement_timestamp() AT TIME ZONE 'UTC') - make_interval(secs => ${seconds}::int)
      WHERE token_hash = ${hash(t.refreshToken)}`;
  const me = (t: Pair) => http.get('/v1/auth/me').set({ Authorization: `Bearer ${t.accessToken}` });
  /** Every refresh token of the user is revoked, and every one of them presented now is reuse. */
  const allEnded = async (userId: string, ...tokens: Pair[]) => {
    expect(await live(userId)).toBe(0);
    for (const t of tokens) await reused(t);
    expect(await live(userId)).toBe(0);
  };

  describe('the window', () => {
    it('is strictly under 60 seconds (the real SQL on a fixed clock)', async () => {
      expect(REFRESH_GRACE_SECONDS).toBe(60);
      const open = async (rotated: string, now: string) => {
        const [r] = await prisma.$queryRaw<{ open: boolean }[]>`
          SELECT ${graceWindowOpen(Prisma.sql`${rotated}::timestamp(3)`, Prisma.sql`${now}::timestamp(3)`)} AS open`;
        return r.open;
      };
      expect(await open('2026-12-02 10:00:00.000', '2026-12-02 10:00:00.000')).toBe(true);
      expect(await open('2026-12-02 10:00:00.000', '2026-12-02 10:00:59.999')).toBe(true);
      expect(await open('2026-12-02 10:00:00.000', '2026-12-02 10:01:00.000')).toBe(false);
      expect(await open('2026-12-02 10:00:00.000', '2026-12-02 10:01:00.001')).toBe(false);
      expect(await open('2026-12-02 10:00:00.000', '2026-12-02 10:01:01.000')).toBe(false);
    });

    it('replay after 60 s ends every session', async () => {
      const a = await signIn();
      const b = await ok(a);
      await swappedAgo(a, 59);
      await ok(a);

      const x = await signIn();
      const y = await ok(x);
      await swappedAgo(x, 60);
      await reused(x);
      await allEnded(x.user.id, y);

      const p = await signIn();
      const q = await ok(p);
      await swappedAgo(p, 61);
      await reused(p);
      await allEnded(p.user.id, q);

      expect(await live(a.user.id)).toBe(2); // b and the grace pair, untouched by the others
      await ok(b);
    });

    it('holds when the database session is not in UTC', async () => {
      const yangon = new PrismaClient({ datasourceUrl: `${process.env.DATABASE_URL}${process.env.DATABASE_URL!.includes('?') ? '&' : '?'}connection_limit=1` });
      try {
        await yangon.$executeRawUnsafe(`SET TimeZone = 'Asia/Yangon'`);
        expect((await yangon.$queryRaw<{ tz: string }[]>`SELECT current_setting('TimeZone') AS tz`)[0].tz).toBe('Asia/Yangon');
        const auth = new AuthService(yangon as any, app.get(JwtService), app.get(ConfigService), app.get(SmsService));

        const a = await signIn();
        const b = await auth.refresh(a.refreshToken);
        const r = await row(a);
        expect(Math.abs(r.rotatedAt!.getTime() - Date.now())).toBeLessThan(10_000); // stored in UTC
        await swappedAgo(a, 59);
        await expect(auth.refresh(a.refreshToken)).resolves.toMatchObject({ user: { id: a.user.id } });

        const x = await signIn();
        await auth.refresh(x.refreshToken);
        await swappedAgo(x, 61);
        await expect(auth.refresh(x.refreshToken)).rejects.toThrow('Refresh token reused');
        expect(await live(x.user.id)).toBe(0);

        // Sign-out under the same session closes the grace of a token swapped seconds ago
        const p = await signIn();
        const q = await auth.refresh(p.refreshToken);
        await swappedAgo(p, 5);
        await auth.logout(q.refreshToken);
        await expect(auth.refresh(p.refreshToken)).rejects.toThrow('Refresh token reused');
        expect(b.user.id).toBe(a.user.id);
      } finally {
        await yangon.$disconnect();
      }
    });
  });

  describe('lost reply', () => {
    it('the retry works and keeps working across later renewals; the unused pair is revoked quietly', async () => {
      const a = await signIn();
      const b = await ok(a); // the reply never arrives
      const c = await ok(a);
      expect(c.refreshToken).not.toBe(b.refreshToken);
      await me(c).expect(200);
      let t = c;
      for (let i = 0; i < 4; i++) t = await ok(t);
      expect(await live(a.user.id)).toBe(1);
      expect(await row(b)).toMatchObject({ rotatedAt: null, graceUsedAt: expect.any(Date) });
      expect((await row(b)).revokedAt).toBeTruthy();
      await ok(t);
    });

    it('a second retry ends every session', async () => {
      const a = await signIn();
      const b = await ok(a);
      const c = await ok(a);
      await reused(a);
      await allEnded(a.user.id, b, c);
    });
  });

  describe('siblings exclude each other', () => {
    it('the first swap\'s pair renews; the retry\'s pair is then reuse and ends every session', async () => {
      const a = await signIn();
      const b = await ok(a);
      const c = await ok(a);
      const b2 = await ok(b);
      expect(await live(a.user.id)).toBe(1);
      await reused(c);
      await allEnded(a.user.id, b2);
    });

    it('the retry\'s pair renews; the first swap\'s pair is then reuse and ends every session', async () => {
      const a = await signIn();
      const b = await ok(a);
      const c = await ok(a);
      const c2 = await ok(c);
      expect(await live(a.user.id)).toBe(1);
      await reused(b);
      await allEnded(a.user.id, c2);
    });

    it('attacker first: caught when the second branch is next presented', async () => {
      // The attacker swaps the stolen key; the owner's renewal gets the grace pair
      const a = await signIn();
      const attacker = await ok(a);
      const owner = await ok(a);
      const owner2 = await ok(owner); // the attacker's pair is revoked quietly
      await reused(attacker);
      await allEnded(a.user.id, owner2);

      // Same, but the attacker renews before the owner does: the owner's renewal is the detection
      const x = await signIn();
      const att = await ok(x);
      const own = await ok(x);
      const att2 = await ok(att);
      await reused(own);
      await allEnded(x.user.id, att2);
    });

    it('owner first: caught when the second branch is next presented', async () => {
      // The owner swaps; the attacker replays the stolen old key within 60 s and gets the grace pair
      const a = await signIn();
      const owner = await ok(a);
      const attacker = await ok(a);
      const owner2 = await ok(owner); // the attacker's pair is revoked quietly
      await reused(attacker);
      await allEnded(a.user.id, owner2);

      // Same, but the attacker renews first: the owner's next renewal is the detection
      const x = await signIn();
      const own = await ok(x);
      const att = await ok(x);
      const att2 = await ok(att);
      await reused(own);
      await allEnded(x.user.id, att2);
    });

    it('no retry once the first swap\'s pair has itself been renewed', async () => {
      const a = await signIn();
      const b = await ok(a);
      const b2 = await ok(b);
      await reused(a); // within 60 s of the swap, but that branch is already in use
      await allEnded(a.user.id, b2);
    });

    it('defence in depth: a sibling found already renewed when the other renews is reuse', async () => {
      // Not reachable through the API (the first renewal revokes the sibling, and a retry is refused once the swap's
      // pair was renewed), so the state is made in the database to pin the guard itself: b (renewed) and c (live)
      // are made siblings, then c is renewed.
      const a = await signIn();
      const b = await ok(a);
      const c = await ok(b);
      const parent = (await row(a)).id;
      await prisma.refreshToken.updateMany({ where: { tokenHash: { in: [hash(b.refreshToken), hash(c.refreshToken)] } }, data: { parentId: parent } });
      await reused(c);
      expect(await live(a.user.id)).toBe(0);
    });

    it('a three-deep chain still ends in detection as soon as two branches are both used', async () => {
      const chain = async () => {
        const a = await signIn();
        const b = await ok(a);
        const c = await ok(a); // grace: c is b's sibling
        const d = await ok(c); // b revoked quietly
        const e = await ok(c); // grace: e is d's sibling
        return { a, b, c, d, e };
      };
      // d renews, e is then reuse
      let k = await chain();
      expect(await live(k.a.user.id)).toBe(2);
      const d2 = await ok(k.d);
      await reused(k.e);
      await allEnded(k.a.user.id, d2, k.b, k.c, k.d, k.a);

      // e renews, d is then reuse
      k = await chain();
      const e2 = await ok(k.e);
      await reused(k.d);
      await allEnded(k.a.user.id, e2);

      // the quietly revoked b from the first level is reuse
      k = await chain();
      await reused(k.b);
      await allEnded(k.a.user.id, k.d, k.e);

      // the root, a third time, is reuse
      k = await chain();
      await reused(k.a);
      await allEnded(k.a.user.id, k.d, k.e);
    });
  });

  describe('no grace after a reuse or a sign-out', () => {
    it('theft detected; a token swapped 5 s earlier cannot then be used', async () => {
      const a = await signIn();
      const b = await ok(a);
      await swappedAgo(a, 120);
      await ok(b);
      await swappedAgo(b, 5);
      await reused(a);
      await allEnded(a.user.id, b);
    });

    it('sign-out of the new token: the token it replaced cannot bring the session back', async () => {
      const x = await signIn();
      const y = await ok(x);
      await http.post('/v1/auth/logout').send({ refreshToken: y.refreshToken }).expect(204);
      await reused(x);
      expect(await live(x.user.id)).toBe(0);
    });

    it('a token revoked by sign-out is never in grace', async () => {
      const p = await signIn();
      await http.post('/v1/auth/logout').send({ refreshToken: p.refreshToken }).expect(204);
      expect((await row(p)).rotatedAt).toBeNull();
      await reused(p);
    });
  });

  describe('concurrency', () => {
    it('concurrent double refresh: the pair the client keeps is a working session', async () => {
      const a = await signIn();
      const [r1, r2] = await Promise.all([refresh(a), refresh(a)]);
      expect([r1.status, r2.status]).toEqual([200, 200]);
      expect(r1.body.refreshToken).not.toBe(r2.body.refreshToken);
      let t: Pair = r2.body; // the client keeps the reply it processed last
      for (let i = 0; i < 3; i++) t = await ok(t);
      await me(t).expect(200);
      expect(await live(a.user.id)).toBe(1);
    });

    it('three concurrent retries with a swapped token: exactly one gets a pair', async () => {
      const a = await signIn();
      const b = await ok(a);
      const results = await Promise.all([0, 1, 2].map(() => refresh(a)));
      expect(results.filter((r) => r.status === 200)).toHaveLength(1);
      expect(results.filter((r) => r.status === 401 && r.body.message === 'Refresh token reused')).toHaveLength(2);
      await allEnded(a.user.id, b, results.find((r) => r.status === 200)!.body);
    });

    it('a refresh waits for the user row lock, so a revocation never misses a pair being issued', async () => {
      const a = await signIn();
      let settled = false;
      await prisma.$transaction(
        async (tx) => {
          await tx.$queryRaw`SELECT id FROM users WHERE id = ${a.user.id}::uuid FOR NO KEY UPDATE`;
          void refresh(a).then(() => {
            settled = true;
          });
          await new Promise((r) => setTimeout(r, 500));
          expect(settled).toBe(false);
        },
        { timeout: 10_000 },
      );
      for (let i = 0; i < 50 && !settled; i++) await new Promise((r) => setTimeout(r, 50));
      expect(settled).toBe(true);
      expect(await live(a.user.id)).toBe(1);
    });
  });

  it('grace and siblings are per user, never across users', async () => {
    const a = await signIn();
    const aNext = await ok(a);
    const before = await prisma.refreshToken.findMany({ where: { userId: a.user.id }, orderBy: { id: 'asc' } });

    const x = await signIn();
    const y = await ok(x);
    const z = await ok(x);
    await ok(y);
    await reused(z);
    await reused(x);
    await http.post('/v1/auth/logout').send({ refreshToken: y.refreshToken }).expect(204);
    expect(await live(x.user.id)).toBe(0);

    expect(await prisma.refreshToken.findMany({ where: { userId: a.user.id }, orderBy: { id: 'asc' } })).toEqual(before);
    const aGrace = await ok(a); // a's own grace is still there
    await ok(aNext); // and its sibling rules are its own
    await reused(aGrace);
  });

  describe('the server advertises the grace (apps retry a lost refresh only when they have seen it)', () => {
    const graceHeader = (r: request.Response) => expect(r.headers['x-e360-refresh-grace']).toBe('1');

    it('on an authenticated JSON response, a 401, an unknown route and the refresh response itself', async () => {
      expect(REFRESH_GRACE_HEADER).toBe('X-E360-Refresh-Grace');
      const a = await signIn();
      const meOk = await me(a).expect(200);
      expect(meOk.headers['content-type']).toMatch(/json/);
      graceHeader(meOk);
      graceHeader(await http.get('/v1/auth/me').expect(401));
      graceHeader(await refresh({ ...a, refreshToken: 'not-a-token' }).expect(401));
      graceHeader(await http.get('/v1/no-such-route').expect(404));
      const r = await refresh(a).expect(200);
      graceHeader(r);
      graceHeader(await http.get('/healthz'));
    });

    it('is exposed to the web app by CORS for an allowed origin, and not for others', async () => {
      const a = await signIn();
      const r = await me(a).set('Origin', 'https://allowed.e2e.test').expect(200);
      expect(r.headers['access-control-allow-origin']).toBe('https://allowed.e2e.test');
      expect(r.headers['access-control-expose-headers']?.split(',').map((h: string) => h.trim())).toContain(REFRESH_GRACE_HEADER);
      graceHeader(r);
      const pre = await http
        .options('/v1/auth/refresh')
        .set('Origin', 'https://allowed.e2e.test')
        .set('Access-Control-Request-Method', 'POST')
        .set('Access-Control-Request-Headers', 'content-type');
      expect(pre.status).toBeLessThan(300);
      expect(pre.headers['access-control-allow-origin']).toBe('https://allowed.e2e.test');
      const other = await me(a).set('Origin', 'https://evil.e2e.test').expect(200);
      expect(other.headers['access-control-allow-origin']).toBeUndefined();
    });
  });

  it('an expired token or an inactive user is refused as before', async () => {
    const a = await signIn();
    await ok(a);
    await prisma.refreshToken.update({ where: { tokenHash: hash(a.refreshToken) }, data: { expiresAt: new Date(Date.now() - 1000) } });
    expect((await refresh(a).expect(401)).body.message).toBe('Invalid refresh token');

    const x = await signIn();
    const y = await ok(x);
    await prisma.user.update({ where: { id: x.user.id }, data: { isActive: false } });
    expect((await refresh(x).expect(401)).body.message).toBe('Invalid refresh token');
    expect((await refresh(y).expect(401)).body.message).toBe('Invalid refresh token');
    const rows = await prisma.refreshToken.findMany({ where: { userId: x.user.id } });
    expect(rows.every((r) => r.graceUsedAt === null)).toBe(true);
  });
});
