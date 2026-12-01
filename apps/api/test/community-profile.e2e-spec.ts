/**
 * Event community, task 1: "My profile" and the private profile photo, over HTTP against a real PostgreSQL.
 * The photo store is replaced by an in-memory one. Skipped when DATABASE_URL is not set.
 */
import { INestApplication, ValidationPipe } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import { randomBytes, randomInt } from 'crypto';
import request from 'supertest';
import { AppModule } from '../src/app.module';
import { AuthService } from '../src/modules/auth/auth.service';
import { ProfilePhotoStore, StoredPhoto } from '../src/modules/community/photo-store';
import { ProfileService } from '../src/modules/community/profile.service';
import { stripImageMetadata } from '../src/modules/community/image-strip';
import { NotifyService } from '../src/modules/notifications/notify.service';
import { PrismaService } from '../src/modules/prisma/prisma.service';
import { jpeg, png as fixturePng } from './community-images';

const run = process.env.DATABASE_URL ? describe : describe.skip;
jest.setTimeout(90_000);

class MemoryPhotoStore extends ProfilePhotoStore {
  files = new Map<string, StoredPhoto>();
  private n = 0;
  async put(buf: Buffer, mime: string) {
    const key = `${process.env.S3_PREFIX ?? 'dev'}/private/profile-photos/${++this.n}-${randomBytes(4).toString('hex')}.png`;
    this.files.set(key, { body: buf, contentType: mime });
    return key;
  }
  async get(key: string) {
    return this.files.get(key) ?? null;
  }
  async delete(key: string) {
    this.files.delete(key);
  }
}

const png = (_tail = 'a') => fixturePng();
const PROFILE_KEYS = ['displayName', 'company', 'jobTitle', 'headline', 'photoUrl', 'contacts', 'showCompany', 'showJobTitle', 'showHeadline', 'showPhoto', 'exists'];

run('Community: my profile', () => {
  let app: INestApplication;
  let http: ReturnType<typeof request>;
  let prisma: PrismaService;
  let notify: NotifyService;
  const store = new MemoryPhotoStore();
  const tag = randomBytes(4).toString('hex');
  const bearer = (t: string) => ({ Authorization: `Bearer ${t}` });
  type U = { h: Record<string, string>; phone: string; id: string };

  async function consumer(): Promise<U> {
    const phone = `09${randomInt(700_000_000, 799_999_999)}`;
    const r1 = await http.post('/v1/auth/otp/request').send({ phone }).expect(200);
    const r2 = await http.post('/v1/auth/otp/verify').send({ phone, code: r1.body.devCode }).expect(200);
    const u = await prisma.user.findFirstOrThrow({ where: { phone: `+95${phone.slice(1)}` } });
    return { h: bearer(r2.body.accessToken as string), phone, id: u.id };
  }
  const acceptInvite = async (url: string) => {
    const r = await http.post(`/v1/auth/invitations/${url.split('/invite/')[1]}/accept`).send({ password: 'password-12345', displayName: 'T' }).expect(200);
    return bearer(r.body.accessToken as string);
  };
  const put = (u: U, body: object) => http.put('/v1/me/profile').set(u.h).send(body);
  const upload = (u: U, buf: Buffer, type = 'image/png') => http.put('/v1/me/profile/photo').set(u.h).attach('file', buf, { filename: 'p.png', contentType: type });

  let A: Record<string, string>, O: Record<string, string>, orgId: string;
  async function event(name: string): Promise<string> {
    const cats = await http.get('/v1/categories').expect(200);
    const start = new Date(Date.now() + 10 * 86400e3);
    const ev = await http
      .post(`/v1/organizations/${orgId}/events`)
      .set(O)
      .send({
        categoryId: cats.body[0].children[0].id,
        title: `${name} ${tag}`,
        format: 'IN_PERSON',
        venue: { name: 'Old Hall', city: 'Yangon' },
        startsAt: start.toISOString(),
        endsAt: new Date(start.getTime() + 3 * 3600e3).toISOString(),
      })
      .expect(201);
    return ev.body.id as string;
  }

  beforeAll(async () => {
    process.env.JWT_ACCESS_SECRET ??= 'e2e-secret';
    process.env.OTP_DEV_ECHO = 'true';
    process.env.SETTINGS_KEY ??= randomBytes(32).toString('base64');
    const mod = await Test.createTestingModule({ imports: [AppModule] }).overrideProvider(ProfilePhotoStore).useValue(store).compile();
    app = mod.createNestApplication();
    app.setGlobalPrefix('v1', { exclude: ['healthz', 'readyz'] });
    app.useGlobalPipes(new ValidationPipe({ whitelist: true, transform: true }));
    await app.init();
    http = new Proxy({} as ReturnType<typeof request>, { get: (_t, m: string) => (request(app.getHttpServer()) as any)[m] });
    prisma = app.get(PrismaService);
    notify = app.get(NotifyService);

    const adm = await app.get(AuthService).createInvitation({ email: `adm-cp-${tag}@e2e.test`, platformRole: 'PLATFORM_ADMIN' });
    A = await acceptInvite(adm.url);
    const org = await http.post('/v1/admin/organizations').set(A).send({ name: `CP Org ${tag}`, slug: `cp-${tag}`, ownerEmail: `own-cp-${tag}@e2e.test` }).expect(201);
    orgId = org.body.organization.id;
    O = await acceptInvite(org.body.inviteUrl);
  });
  afterAll(async () => {
    await notify?.idle();
    await app?.close();
  });

  it('round trip: empty profile, save, read back, null clears, missing keeps', async () => {
    const u = await consumer();
    const r0 = await http.get('/v1/me/profile').set(u.h).expect(200);
    expect(Object.keys(r0.body)).toEqual(PROFILE_KEYS);
    expect(r0.headers['cache-control']).toBe('private, no-store');
    expect(r0.body).toMatchObject({ displayName: null, company: null, contacts: [], showCompany: false, showPhoto: false, photoUrl: null, exists: false });

    const contacts = [
      { kind: 'EMAIL', value: 'ko@example.com', label: 'Work', show: true },
      { kind: 'PHONE', value: '+95 9 123 456 789', label: null, show: false },
      { kind: 'LINK', value: 'https://example.com/ko', label: null, show: true },
    ];
    const r1 = await put(u, { displayName: '  Ko Aung 2 ', company: 'Acme', jobTitle: 'CTO', headline: 'Builds things', contacts, showCompany: true, showHeadline: true }).expect(200);
    expect(r1.headers['cache-control']).toBe('private, no-store');
    expect(r1.body).toMatchObject({ displayName: 'Ko Aung 2', company: 'Acme', jobTitle: 'CTO', headline: 'Builds things', contacts, showCompany: true, showJobTitle: false, showHeadline: true, showPhoto: false, exists: true });
    expect((await prisma.user.findUniqueOrThrow({ where: { id: u.id } })).displayName).toBe('Ko Aung 2');
    expect((await http.get('/v1/me/profile').set(u.h).expect(200)).body).toEqual(r1.body);

    // missing keeps; null clears; empty string clears
    const r2 = await put(u, { headline: null, jobTitle: '  ' }).expect(200);
    expect(r2.body).toMatchObject({ displayName: 'Ko Aung 2', company: 'Acme', jobTitle: null, headline: null, showCompany: true });
    expect(r2.body.contacts).toEqual(contacts);
    // the name is never cleared
    await put(u, { displayName: null }).expect(400);
    await put(u, { displayName: '' }).expect(400);
    expect((await http.get('/v1/me/profile').set(u.h).expect(200)).body.displayName).toBe('Ko Aung 2');
  });

  it('names: phone-like, too long and empty are 400; digits inside a name are fine', async () => {
    const u = await consumer();
    for (const displayName of ['09 123 456 789', '+95 9 ၁၂၃ ၄၅၆ ၇၈၉', 'x'.repeat(61), '', '   ']) {
      await put(u, { displayName }).expect(400);
    }
    expect((await prisma.user.findUniqueOrThrow({ where: { id: u.id } })).displayName).toBeNull();
    await put(u, { displayName: 'Ko Aung 2' }).expect(200);
    await put(u, { displayName: 'x'.repeat(60) }).expect(200);
  });

  it('limits: contacts, headline, company, contact formats are 400 and nothing is saved', async () => {
    const u = await consumer();
    await put(u, { displayName: 'Mg Mg', company: 'Keep' }).expect(200);
    const c = (kind: string, value: string, label: string | null = null) => ({ kind, value, label, show: true });
    const bad: object[] = [
      { contacts: [c('EMAIL', 'a@b.co'), c('EMAIL', 'b@b.co'), c('EMAIL', 'c@b.co'), c('EMAIL', 'd@b.co')] },
      { headline: 'h'.repeat(161) },
      { company: 'c'.repeat(81) },
      { jobTitle: 'j'.repeat(81) },
      { contacts: [c('EMAIL', 'not-an-email')] },
      { contacts: [c('EMAIL', `${'a'.repeat(120)}@b.co`)] },
      { contacts: [c('PHONE', 'call me')] },
      { contacts: [c('PHONE', '12')] },
      { contacts: [c('LINK', 'ftp://example.com')] },
      { contacts: [c('LINK', `https://example.com/${'a'.repeat(200)}`)] },
      { contacts: [c('LINK', 'https://example.com', 'l'.repeat(41))] },
      { contacts: [{ kind: 'FAX', value: '123', label: null, show: true }] },
    ];
    for (const b of bad) await put(u, { company: 'Changed', ...b }).expect(400);
    const after = (await http.get('/v1/me/profile').set(u.h).expect(200)).body;
    expect(after).toMatchObject({ company: 'Keep', headline: null, contacts: [] });
    await put(u, { headline: 'h'.repeat(160), contacts: [c('PHONE', '(09) 123-456'), c('LINK', 'http://x.io', 'l'.repeat(40))] }).expect(200);
  });

  it('the account phone and email never appear in the profile', async () => {
    const u = await consumer();
    await prisma.user.update({ where: { id: u.id }, data: { email: `acct-${tag}-${u.id.slice(0, 6)}@e2e.test` } });
    await put(u, { displayName: 'Ko Aung', company: 'Acme' }).expect(200);
    await upload(u, png()).expect(200);
    for (const res of [await http.get('/v1/me/profile').set(u.h).expect(200), await put(u, { headline: 'hi' }).expect(200)]) {
      const text = JSON.stringify(res.body);
      expect(text).not.toContain(u.phone.slice(1));
      expect(text).not.toContain('acct-');
      expect(text).not.toContain('+95');
    }
  });

  it('private photo never via the public route', async () => {
    const u = await consumer();
    await put(u, { displayName: 'Photo Person' }).expect(200);
    const bytes = png('one');
    const r = await upload(u, bytes).expect(200);
    expect(r.headers['cache-control']).toBe('private, no-store');
    expect(r.body.photoUrl).toMatch(/^\/v1\/me\/profile\/photo\?v=\d+$/);
    expect(Object.keys(r.body)).toEqual(PROFILE_KEYS);
    const key = (await prisma.profile.findUniqueOrThrow({ where: { userId: u.id } })).photoKey!;
    expect(key).toContain('/private/profile-photos/');

    const own = await http.get('/v1/me/profile/photo').set(u.h).expect(200);
    expect(own.headers['cache-control']).toBe('private, no-store');
    expect(own.headers['content-type']).toContain('image/png');
    expect(Buffer.from(own.body).equals(stripImageMetadata(bytes, 'image/png'))).toBe(true);

    // the public, unauthenticated, cacheable route must not serve it, under any spelling of the key
    const prefix = process.env.S3_PREFIX ?? 'dev';
    expect(key.startsWith(`${prefix}/private/profile-photos/`)).toBe(true);
    for (const k of [key, `${prefix}/images/../private/profile-photos/${key.split('/').pop()}`]) {
      const pub = await http.get(`/v1/media/${k}`);
      expect(pub.status).toBe(404);
      expect(pub.headers['cache-control']).toBe('no-store');
      expect(pub.headers.location).toBeUndefined();
    }
    await http.get('/v1/me/profile/photo').expect(401);
  });

  it('photo upload checks: type, magic bytes, size, missing file', async () => {
    const u = await consumer();
    await upload(u, Buffer.from('not an image at all'), 'image/png').expect(400);
    await upload(u, png(), 'text/plain').expect(400);
    await http.put('/v1/me/profile/photo').set(u.h).expect(400);
    await upload(u, Buffer.concat([png(), Buffer.alloc(5 * 1024 * 1024)])).expect(413);
    expect((await http.get('/v1/me/profile').set(u.h).expect(200)).body.photoUrl).toBeNull();
    await http.get('/v1/me/profile/photo').set(u.h).expect(404);
  });

  it('replaced or deleted photo file is gone', async () => {
    const u = await consumer();
    await upload(u, png('first')).expect(200);
    const k1 = (await prisma.profile.findUniqueOrThrow({ where: { userId: u.id } })).photoKey!;
    expect(store.files.has(k1)).toBe(true);
    await put(u, { showPhoto: true }).expect(200);
    await upload(u, png('second')).expect(200);
    const k2 = (await prisma.profile.findUniqueOrThrow({ where: { userId: u.id } })).photoKey!;
    expect(k2).not.toBe(k1);
    expect(store.files.has(k1)).toBe(false);
    expect(store.files.has(k2)).toBe(true);
    const r = await http.delete('/v1/me/profile/photo').set(u.h).expect(200);
    expect(r.body).toMatchObject({ photoUrl: null, showPhoto: false, exists: true });
    expect(store.files.has(k2)).toBe(false);
    await http.get('/v1/me/profile/photo').set(u.h).expect(404);
    // deleting the whole profile removes the file too
    await upload(u, png('third')).expect(200);
    const k3 = (await prisma.profile.findUniqueOrThrow({ where: { userId: u.id } })).photoKey!;
    await http.delete('/v1/me/profile').set(u.h).expect(204);
    expect(store.files.has(k3)).toBe(false);
  });

  it('profile delete clears every event (an organizer removal is kept)', async () => {
    const u = await consumer();
    const other = await consumer();
    await put(u, { displayName: 'Leaver', company: 'Acme', showCompany: true }).expect(200);
    await upload(u, png()).expect(200);
    const [e1, e2, e3] = [await event('Del1'), await event('Del2'), await event('Del3')];
    await prisma.eventAttendeeListing.createMany({
      data: [
        { eventId: e1, userId: u.id, state: 'LISTED', source: 'JOINED' },
        { eventId: e2, userId: u.id, state: 'HIDDEN', source: 'DEFAULT' },
        { eventId: e3, userId: u.id, state: 'REMOVED', source: 'JOINED' },
        { eventId: e1, userId: other.id, state: 'LISTED', source: 'JOINED' },
      ],
    });
    const mine1 = await prisma.eventPost.create({ data: { eventId: e1, userId: u.id, kind: 'NEED', body: 'mine' } });
    const theirs = await prisma.eventPost.create({ data: { eventId: e1, userId: other.id, kind: 'OFFER', body: 'theirs' } });
    await prisma.eventPostReport.create({ data: { postId: theirs.id, userId: u.id } }); // reported someone
    await prisma.eventPostReport.create({ data: { postId: mine1.id, userId: other.id } }); // someone reported them

    await http.delete('/v1/me/profile').set(u.h).expect(204);

    expect(await prisma.profile.findUnique({ where: { userId: u.id } })).toBeNull();
    const left = await prisma.eventAttendeeListing.findMany({ where: { userId: u.id } });
    expect(left.map((l) => [l.eventId, l.state])).toEqual([[e3, 'REMOVED']]);
    // a reported post stays for moderation, marked deleted by the author (review fix); nothing else of theirs is left
    expect((await prisma.eventPost.findMany({ where: { userId: u.id } })).map((p) => [p.id, p.deletedAt !== null])).toEqual([[mine1.id, true]]);
    expect(await prisma.eventPostReport.count({ where: { userId: u.id } })).toBe(0);
    expect(await prisma.eventPostReport.count({ where: { postId: mine1.id } })).toBe(1);
    // other people are untouched
    expect(await prisma.eventAttendeeListing.count({ where: { userId: other.id } })).toBe(1);
    expect(await prisma.eventPost.count({ where: { id: theirs.id } })).toBe(1);
    expect(await prisma.eventPostReport.count({ where: { postId: theirs.id } })).toBe(0);
    // the account keeps its name; the profile reads as empty again; deleting twice is fine
    const after = (await http.get('/v1/me/profile').set(u.h).expect(200)).body;
    expect(after).toMatchObject({ displayName: 'Leaver', company: null, exists: false, photoUrl: null });
    await http.delete('/v1/me/profile').set(u.h).expect(204);
  });

  it('uploaded photos are stored without EXIF / GPS / XMP', async () => {
    const u = await consumer();
    const src = jpeg(6);
    expect(src.includes(Buffer.from('GPSLatitudeRef'))).toBe(true);
    await upload(u, src, 'image/jpeg').expect(200);
    const key = (await prisma.profile.findUniqueOrThrow({ where: { userId: u.id } })).photoKey!;
    const stored = store.files.get(key)!.body;
    for (const m of ['GPS', 'secret-home', 'xap', 'comment-with-location']) expect(stored.includes(Buffer.from(m))).toBe(false);
    const served = await http.get('/v1/me/profile/photo').set(u.h).expect(200);
    expect(Buffer.from(served.body).equals(stored)).toBe(true);
    // too large in pixels
    await upload(u, jpeg(1, [7000, 10]), 'image/jpeg').expect(400);
  });

  it('text fields refuse control characters, NUL and bidi overrides; links must be http(s)', async () => {
    const u = await consumer();
    await put(u, { displayName: 'Safe Name' }).expect(200);
    const c = (kind: string, value: string, label: string | null = null) => ({ kind, value, label, show: true });
    for (const b of [
      { displayName: 'Ko\u0000Aung' },
      { displayName: 'evil\u202egnp' },
      { company: 'Acme\u0000' },
      { company: 'Ac\u202eme' },
      { jobTitle: 'CTO\nboss' },
      { headline: 'a\u200bb' },
      { contacts: [c('EMAIL', 'a@b.co', 'la\u0000bel')] },
      { contacts: [c('LINK', 'javascript:alert(1)')] },
      { contacts: [c('LINK', 'https://')] },
      { contacts: [c('LINK', 'https://exa mple.com')] },
      { contacts: [c('PHONE', '+95 9\u0000123')] },
    ]) {
      const r = await put(u, b);
      expect([JSON.stringify(b), r.status]).toEqual([JSON.stringify(b), 400]);
    }
    await put(u, { company: 'က\u200dက', contacts: [c('LINK', 'https://example.com/a?b=1')] }).expect(200);
    expect((await http.get('/v1/me/profile').set(u.h).expect(200)).body.displayName).toBe('Safe Name');
  });

  it('phone numbers in disguise are refused as names', async () => {
    const u = await consumer();
    for (const displayName of ['ဝ၉ ၁၂၃ ၄၅၆ ၇၈၉', '09/123/456/789', '09_123_456_789', '09–123–456–789', '09,123,456,789', '０９１２３４５６７８９', '09\u200b123\u200b456\u200b789']) {
      await put(u, { displayName }).expect(400);
    }
    await put(u, { displayName: 'ဝင်းမြင့်' }).expect(200);
  });

  it('concurrent photo changes leave exactly one stored file', async () => {
    const u = await consumer();
    const svc = app.get(ProfileService);
    const f = () => ({ buffer: png(), mimetype: 'image/png' }) as Express.Multer.File;
    const before = store.files.size;
    await Promise.all([svc.setPhoto(u.id, f()), svc.setPhoto(u.id, f()), svc.setPhoto(u.id, f())]);
    expect(store.files.size).toBe(before + 1);
    const key = (await prisma.profile.findUniqueOrThrow({ where: { userId: u.id } })).photoKey!;
    expect(store.files.has(key)).toBe(true);
    // a delete racing a replace: whatever the order, no file is left without a profile pointing at it
    await Promise.all([svc.delete(u.id), svc.setPhoto(u.id, f()), svc.clearPhoto(u.id)]);
    const p = await prisma.profile.findUnique({ where: { userId: u.id } });
    expect(store.files.size).toBe(before + (p?.photoKey ? 1 : 0));
    if (p?.photoKey) expect(store.files.has(p.photoKey)).toBe(true);
  });

  it('photo bytes for other viewers need showPhoto; the owner path does not', async () => {
    const u = await consumer();
    const svc = app.get(ProfileService);
    await upload(u, png()).expect(200);
    expect(await svc.photoBytes(u.id)).not.toBeNull();
    expect(await svc.sharedPhotoBytes(u.id)).toBeNull();
    await put(u, { showPhoto: true }).expect(200);
    expect(await svc.sharedPhotoBytes(u.id)).not.toBeNull();
    const p = await prisma.profile.findUniqueOrThrow({ where: { userId: u.id } });
    expect(svc.toPublicFields({ displayName: 'X' }, p).hasPhoto).toBe(true);
    await put(u, { showPhoto: false }).expect(200);
    expect(await svc.sharedPhotoBytes(u.id)).toBeNull();
  });

  it('signed out is 401 on every profile route', async () => {
    await http.get('/v1/me/profile').expect(401);
    await http.put('/v1/me/profile').send({ headline: 'x' }).expect(401);
    await http.delete('/v1/me/profile').expect(401);
    await http.put('/v1/me/profile/photo').attach('file', png(), { filename: 'p.png', contentType: 'image/png' }).expect(401);
    await http.delete('/v1/me/profile/photo').expect(401);
    await http.get('/v1/me/profile/photo').expect(401);
  });
});
