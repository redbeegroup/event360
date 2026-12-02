/**
 * Refresh-token grace period: a token swapped by a normal refresh works once more within 60 seconds of the swap
 * (database clock), for a lost reply; anything else is treated as reuse and ends every session of that user.
 * Skipped when DATABASE_URL is not set.
 */
import { INestApplication, ValidationPipe } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import { createHash, randomInt } from 'crypto';
import request from 'supertest';
import { AppModule } from '../src/app.module';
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
  /** Moves a token's swap time back on the database clock. */
  const swappedAgo = (t: Pair, seconds: number) =>
    prisma.$executeRaw`UPDATE refresh_tokens SET rotated_at = now() - make_interval(secs => ${seconds}::int) WHERE token_hash = ${hash(t.refreshToken)}`;
  const me = (t: Pair) => http.get('/v1/auth/me').set({ Authorization: `Bearer ${t.accessToken}` });

  it('grace works once', async () => {
    const a = await signIn();
    const b = await ok(a);
    const row = await prisma.refreshToken.findUniqueOrThrow({ where: { tokenHash: hash(a.refreshToken) } });
    expect(row.revokedAt).toBeTruthy();
    expect(row.rotatedAt).toBeTruthy();
    expect(row.graceUsedAt).toBeNull();

    const c = await ok(a); // the reply to the first swap was lost: the retry gets a fresh pair
    expect(c.refreshToken).not.toBe(b.refreshToken);
    expect(c.user.id).toBe(a.user.id);
    await me(c).expect(200);
    const b2 = await ok(b); // the first swap's pair stays valid
    expect(await live(a.user.id)).toBe(2); // b2 and c

    await reused(a); // a second retry: theft, every session ends
    expect(await live(a.user.id)).toBe(0);
    await reused(b2);
    await reused(c);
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
    expect(await live(x.user.id)).toBe(0);
    await reused(y);

    const p = await signIn();
    const q = await ok(p);
    await swappedAgo(p, 61);
    await reused(p);
    expect(await live(p.user.id)).toBe(0);
    await reused(q);

    expect(await live(a.user.id)).toBe(2);
    await ok(b);
  });

  it('no grace after a reuse or a sign-out', async () => {
    // Theft detected; a token swapped 5 s earlier cannot then be used
    const a = await signIn();
    const b = await ok(a);
    await swappedAgo(a, 120);
    await ok(b); // b swapped just now
    await swappedAgo(b, 5);
    await reused(a);
    expect(await live(a.user.id)).toBe(0);
    await reused(b);
    expect(await live(a.user.id)).toBe(0);

    // Sign-out of the new token: the token it replaced cannot bring the session back
    const x = await signIn();
    const y = await ok(x);
    await http.post('/v1/auth/logout').send({ refreshToken: y.refreshToken }).expect(204);
    await reused(x);
    expect(await live(x.user.id)).toBe(0);

    // A token revoked by sign-out itself is never in grace
    const p = await signIn();
    await http.post('/v1/auth/logout').send({ refreshToken: p.refreshToken }).expect(204);
    const row = await prisma.refreshToken.findUniqueOrThrow({ where: { tokenHash: hash(p.refreshToken) } });
    expect(row.rotatedAt).toBeNull();
    await reused(p);
  });

  it('concurrent double refresh', async () => {
    const a = await signIn();
    const [r1, r2] = await Promise.all([refresh(a), refresh(a)]);
    expect([r1.status, r2.status]).toEqual([200, 200]);
    expect(r1.body.refreshToken).not.toBe(r2.body.refreshToken);
    await ok(r1.body);
    await ok(r2.body);
    await reused(a);
    expect(await live(a.user.id)).toBe(0);
  });

  it('two concurrent retries with a swapped token: exactly one gets a pair', async () => {
    const a = await signIn();
    const b = await ok(a);
    const results = await Promise.all([0, 1, 2].map(() => refresh(a)));
    expect(results.filter((r) => r.status === 200)).toHaveLength(1);
    expect(results.filter((r) => r.status === 401 && r.body.message === 'Refresh token reused')).toHaveLength(2);
    expect(await live(a.user.id)).toBe(0); // the reuse ran after the grace pair was stored, so it is revoked too
    await reused(b);
    await reused(results.find((r) => r.status === 200)!.body);
  });

  it('a refresh waits for the user row lock, so a revocation never misses a pair being issued', async () => {
    const a = await signIn();
    let settled = false;
    await prisma.$transaction(
      async (tx) => {
        await tx.$queryRaw`SELECT id FROM users WHERE id = ${a.user.id}::uuid FOR NO KEY UPDATE`;
        const pending = refresh(a).then((r) => {
          settled = true;
          return r;
        });
        await new Promise((r) => setTimeout(r, 500));
        expect(settled).toBe(false);
        // Released on commit; the refresh then completes (checked below)
        void pending;
      },
      { timeout: 10_000 },
    );
    for (let i = 0; i < 50 && !settled; i++) await new Promise((r) => setTimeout(r, 50));
    expect(settled).toBe(true);
    expect(await live(a.user.id)).toBe(1);
  });

  it('grace is per token, never across users', async () => {
    const a = await signIn();
    const aNext = await ok(a);
    const before = await prisma.refreshToken.findMany({ where: { userId: a.user.id }, orderBy: { id: 'asc' } });

    const x = await signIn();
    const y = await ok(x);
    await ok(x);
    await reused(x);
    await reused(y);
    await http.post('/v1/auth/logout').send({ refreshToken: y.refreshToken }).expect(204);

    expect(await prisma.refreshToken.findMany({ where: { userId: a.user.id }, orderBy: { id: 'asc' } })).toEqual(before);
    await ok(a); // a's own grace is still there
    await ok(aNext);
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
