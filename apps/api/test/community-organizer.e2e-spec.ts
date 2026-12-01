/**
 * Event community, task 3: the organizer and admin side over HTTP against a real PostgreSQL. The community switch
 * and settings (attendee-list mode and its "since" date), the companies editor, attendee-list and posts moderation
 * (Remove / Restore), the admin reports and profile clearing, and the re-review rules. The photo store is in memory.
 * Skipped when DATABASE_URL is not set.
 */
import { INestApplication, ValidationPipe } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import { randomBytes, randomInt, randomUUID } from 'crypto';
import request from 'supertest';
import { AppModule } from '../src/app.module';
import { AuthService } from '../src/modules/auth/auth.service';
import { ProfilePhotoStore, StoredPhoto } from '../src/modules/community/photo-store';
import { isPhoneLike } from '../src/modules/community/names';
import { hasRealName, OBVIOUS_PHONE_SQL, SURE_NAME_SQL } from '../src/modules/community/visibility';
import { NotifyService } from '../src/modules/notifications/notify.service';
import { PrismaService } from '../src/modules/prisma/prisma.service';

const run = process.env.DATABASE_URL ? describe : describe.skip;
jest.setTimeout(240_000);

class MemoryPhotoStore extends ProfilePhotoStore {
  files = new Map<string, StoredPhoto>();
  private n = 0;
  async put(buf: Buffer, mime: string) {
    const key = `test/private/profile-photos/o${++this.n}-${randomBytes(4).toString('hex')}`;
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

const png = () => Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==', 'base64');
const STAFF_PERSON_KEYS = ['userId', 'name', 'company', 'jobTitle', 'headline', 'photoUrl', 'listedByDefault', 'state', 'source', 'visible', 'removedAt'];
const MOD_POST_KEYS = ['id', 'kind', 'body', 'createdAt', 'author', 'removedAt', 'deletedByAuthor', 'reports'];
const IMG_PREFIX = `${(process.env.S3_PREFIX ?? 'dev').replace(/\/+$/, '')}/images/`;

run('Community: organizer and admin side', () => {
  let app: INestApplication;
  let http: ReturnType<typeof request>;
  let prisma: PrismaService;
  let notify: NotifyService;
  const store = new MemoryPhotoStore();
  const tag = randomBytes(4).toString('hex');
  const bearer = (t: string) => ({ Authorization: `Bearer ${t}` });
  type U = { h: Record<string, string>; phone: string; local: string; id: string; name: string | null };

  async function consumer(name: string | null = `Person ${randomBytes(3).toString('hex')}`): Promise<U> {
    const local = `09${randomInt(700_000_000, 799_999_999)}`;
    const r1 = await http.post('/v1/auth/otp/request').send({ phone: local }).expect(200);
    const r2 = await http.post('/v1/auth/otp/verify').send({ phone: local, code: r1.body.devCode }).expect(200);
    const phone = `+95${local.slice(1)}`;
    const u = await prisma.user.findFirstOrThrow({ where: { phone } });
    const h = bearer(r2.body.accessToken as string);
    if (name) await http.put('/v1/me/profile').set(h).send({ displayName: name }).expect(200);
    return { h, phone, local, id: u.id, name };
  }
  const acceptInvite = async (url: string) => {
    const r = await http.post(`/v1/auth/invitations/${url.split('/invite/')[1]}/accept`).send({ password: 'password-12345', displayName: 'T' }).expect(200);
    return bearer(r.body.accessToken as string);
  };

  let A: Record<string, string>;
  type Org = { id: string; O: Record<string, string>; F: Record<string, string>; M: Record<string, string> };
  let UO: Org; // unverified organizer
  let VO: Org; // verified organizer
  type Ev = { org: Org; eventId: string; ttId: string; base: string };

  async function mkOrg(n: string, verified: boolean): Promise<Org> {
    const org = await http.post('/v1/admin/organizations').set(A).send({ name: `CMO ${n} ${tag}`, slug: `cmo${n}-${tag}`, ownerEmail: `own${n}-cmo-${tag}@e2e.test` }).expect(201);
    const id = org.body.organization.id as string;
    const O = await acceptInvite(org.body.inviteUrl);
    const member = async (role: string, k: string) => {
      const inv = await http.post(`/v1/organizations/${id}/invitations`).set(O).send({ email: `${k}${n}-cmo-${tag}@e2e.test`, role }).expect(201);
      return acceptInvite(inv.body.inviteUrl);
    };
    const F = await member('ORG_FINANCE', 'fin');
    const M = await member('ORG_MANAGER', 'mgr');
    if (verified) await prisma.organization.update({ where: { id }, data: { kycStatus: 'APPROVED' } });
    return { id, O, F, M };
  }

  async function publishedEvent(org: Org, name: string, publish = true): Promise<Ev> {
    const cats = await http.get('/v1/categories').expect(200);
    const start = new Date(Date.now() + 10 * 86400e3);
    const ev = await http
      .post(`/v1/organizations/${org.id}/events`)
      .set(org.O)
      .send({ categoryId: cats.body[0].children[0].id, title: `${name} ${tag}`, format: 'IN_PERSON', venue: { name: 'Hall', city: 'Yangon' }, startsAt: start.toISOString(), endsAt: new Date(start.getTime() + 3 * 3600e3).toISOString() })
      .expect(201);
    const eventId = ev.body.id as string;
    const base = `/v1/organizations/${org.id}/events/${eventId}`;
    const ttId = (await http.post(`${base}/ticket-types`).set(org.O).send({ name: 'Free', priceMmk: 0, quota: 200, maxPerOrder: 4 }).expect(201)).body.id as string;
    if (publish) {
      const sub = await http.post(`${base}/submit`).set(org.O).expect(200);
      if (sub.body.status !== 'PUBLISHED') await http.post(`/v1/admin/events/${eventId}/approve`).set(A).expect(200);
    }
    return { org, eventId, ttId, base };
  }
  /** An event with community on (set directly: this is the setup, not the edit under test). */
  async function communityEvent(org: Org, name: string, data: object = {}): Promise<Ev> {
    const ev = await publishedEvent(org, name);
    await prisma.event.update({ where: { id: ev.eventId }, data: { community: true, ...data } });
    return ev;
  }
  const register = async (u: U, ev: Ev, flag = true) =>
    (await http.post(`/v1/events/${ev.eventId}/registrations`).set(u.h).send({ ticketTypeId: ev.ttId, quantity: 1, listNoticeShown: flag }).expect(201)).body as { orderId: string; ticketIds: string[] };
  const holder = (ev: Ev) => `/v1/me/events/${ev.eventId}`;
  const join = (u: U, ev: Ev, listed = true) => http.put(`${holder(ev)}/listing`).set(u.h).send({ listed });
  const holderList = async (u: U, ev: Ev) => ((await http.get(`${holder(ev)}/attendees`).set(u.h).expect(200)).body.items as any[]).map((p) => p.userId);
  const holderPosts = async (u: U, ev: Ev) => ((await http.get(`${holder(ev)}/posts`).set(u.h).expect(200)).body.items as any[]).map((p) => p.id);
  const post = async (u: U, ev: Ev, body: string) => (await http.post(`${holder(ev)}/posts`).set(u.h).send({ kind: 'NEED', body }).expect(201)).body.id as string;
  const listingRow = (u: U, ev: Ev) => prisma.eventAttendeeListing.findUnique({ where: { eventId_userId: { eventId: ev.eventId, userId: u.id } } });
  const status = async (ev: Ev) => (await prisma.event.findUniqueOrThrow({ where: { id: ev.eventId } })).status;
  const setStatus = (ev: Ev, s: 'PUBLISHED' | 'SUBMITTED') => prisma.event.update({ where: { id: ev.eventId }, data: { status: s } });
  const settings = (ev: Ev, body: object, h = ev.org.O) => http.put(`${ev.base}/community`).set(h).send(body);
  const companies = (ev: Ev, items: object[], h = ev.org.O) => http.put(`${ev.base}/companies`).set(h).send({ items });
  const staffList = (ev: Ev, qs = '', h = ev.org.O) => http.get(`${ev.base}/community/attendees${qs}`).set(h);
  const staffIds = async (ev: Ev, qs = '') => ((await staffList(ev, qs).expect(200)).body.items as any[]).map((p) => p.userId);
  const remove = (ev: Ev, userId: string, h = ev.org.O) => http.post(`${ev.base}/community/attendees/${userId}/remove`).set(h).send({});
  const restore = (ev: Ev, userId: string, h = ev.org.O) => http.post(`${ev.base}/community/attendees/${userId}/restore`).set(h).send({});
  const modPosts = (ev: Ev, qs = '', h = ev.org.O) => http.get(`${ev.base}/community/posts${qs}`).set(h);
  const since = async (ev: Ev) => (await prisma.event.findUniqueOrThrow({ where: { id: ev.eventId } })).attendeeListDefaultSince;
  const noPhone = (text: string, ...us: U[]) => {
    for (const u of us) {
      expect(text).not.toContain(u.local.slice(1));
      expect(text).not.toContain(u.phone);
    }
  };

  beforeAll(async () => {
    process.env.JWT_ACCESS_SECRET ??= 'e2e-secret';
    process.env.OTP_DEV_ECHO = 'true';
    process.env.PAYMENTS_MOCK = 'true';
    process.env.PUBLIC_API_URL ??= 'https://api.example';
    process.env.SETTINGS_KEY ??= randomBytes(32).toString('base64');
    const cacheMs = process.env.PUBLIC_CACHE_MS;
    process.env.PUBLIC_CACHE_MS = '60000'; // the public event cache on, to see edits clear it
    const mod = await Test.createTestingModule({ imports: [AppModule] }).overrideProvider(ProfilePhotoStore).useValue(store).compile();
    app = mod.createNestApplication();
    app.setGlobalPrefix('v1', { exclude: ['healthz', 'readyz'] });
    app.useGlobalPipes(new ValidationPipe({ whitelist: true, transform: true }));
    await app.init();
    if (cacheMs === undefined) delete process.env.PUBLIC_CACHE_MS;
    else process.env.PUBLIC_CACHE_MS = cacheMs;
    http = new Proxy({} as ReturnType<typeof request>, { get: (_t, m: string) => (request(app.getHttpServer()) as any)[m] });
    prisma = app.get(PrismaService);
    notify = app.get(NotifyService);
    const adm = await app.get(AuthService).createInvitation({ email: `adm-cmo-${tag}@e2e.test`, platformRole: 'PLATFORM_ADMIN' });
    A = await acceptInvite(adm.url);
    UO = await mkOrg('u', false);
    VO = await mkOrg('v', true);
  });
  afterAll(async () => {
    await notify?.idle();
    await app?.close();
  });

  // ───────────── access ─────────────

  it('every route: finance 403, signed out 401, another organization\'s event 404; owners and managers allowed', async () => {
    const ev = await communityEvent(VO, 'Access', { needsLeads: true });
    const H = await consumer();
    await register(H, ev);
    await join(H, ev).expect(200);
    const P = await post(H, ev, 'hello');
    const routes = (base: string): [string, string, object?][] => [
      ['put', `${base}/community`, { needsLeads: true }],
      ['put', `${base}/companies`, { items: [] }],
      ['get', `${base}/community/attendees`],
      ['get', `${base}/community/attendees/${H.id}`],
      ['get', `${base}/community/attendees/${H.id}/photo`],
      ['post', `${base}/community/attendees/${H.id}/remove`, {}],
      ['post', `${base}/community/attendees/${H.id}/restore`, {}],
      ['get', `${base}/community/posts`],
      ['post', `${base}/community/posts/${P}/remove`, {}],
    ];
    for (const [m, path, body] of routes(ev.base)) {
      await (http as any)[m](path).send(body ?? {}).expect(401);
      const r = await (http as any)[m](path).set(VO.F).send(body ?? {});
      expect([path, r.status]).toEqual([path, 403]);
      const c = await (http as any)[m](path).set(H.h).send(body ?? {});
      expect([path, c.status]).toEqual([path, 403]); // a ticket holder is not staff
    }
    // The other organization's owner, through their own organization: the event is not theirs
    for (const [m, path, body] of routes(`/v1/organizations/${UO.id}/events/${ev.eventId}`)) {
      const r = await (http as any)[m](path).set(UO.O).send(body ?? {});
      expect([path, r.status]).toEqual([path, 404]);
    }
    // ... and through this organization's path: not a member
    for (const [m, path, body] of routes(ev.base)) {
      const r = await (http as any)[m](path).set(UO.O).send(body ?? {});
      expect([path, r.status]).toEqual([path, 403]);
    }
    // A manager may moderate; responses are never cached
    const r = await staffList(ev, '', VO.M).expect(200);
    expect(r.headers['cache-control']).toBe('private, no-store');
    expect(r.body.items.map((p: any) => p.userId)).toEqual([H.id]);
    await settings(ev, { needsLeads: false }, VO.M).expect(200);
  });

  // ───────────── settings ─────────────

  it('settings: switch, mode, needs and leads, companies public; the staff detail plus reReviewRequired', async () => {
    const ev = await publishedEvent(VO, 'Settings');
    let r = await settings(ev, { enabled: true }).expect(200);
    expect(r.body).toMatchObject({ community: true, attendeeListMode: 'OPT_IN', needsLeads: false, companiesPublic: false, companies: [], attendeeListDefaultSince: null, reReviewRequired: false });
    r = await settings(ev, { needsLeads: true, companiesPublic: true }).expect(200);
    expect(r.body).toMatchObject({ needsLeads: true, companiesPublic: true });
    await settings(ev, { attendeeListMode: 'SOMETIMES' }).expect(400);
    await settings(ev, { enabled: 'yes' }).expect(400);
    r = await settings(ev, { enabled: false }).expect(200);
    expect(r.body.community).toBe(false);
    // the staff detail keeps showing the stored settings while off; the public one adds only community: false
    expect(r.body).toMatchObject({ attendeeListMode: 'OPT_IN', needsLeads: true, companiesPublic: true });
    for (const k of ['companies', 'attendeeListDefaultSince']) expect(r.body).not.toHaveProperty(k);
    const pub = (await http.get(`/v1/events/${ev.eventId}`).expect(200)).body;
    expect(pub.community).toBe(false);
    for (const k of ['attendeeListMode', 'needsLeads', 'companiesPublic', 'companies', 'attendeeListDefaultSince']) expect(pub).not.toHaveProperty(k);
    // Not editable once cancelled (as the other editors)
    await prisma.event.update({ where: { id: ev.eventId }, data: { status: 'CANCELLED' } });
    await settings(ev, { enabled: true }).expect(409);
  });

  it('since: set when on + listed by default without review, cleared when it stops; null while SUBMITTED, set by approve', async () => {
    const ev = await publishedEvent(VO, 'Since');
    const t0 = Date.now();
    let r = await settings(ev, { enabled: true, attendeeListMode: 'DEFAULT_LISTED' }).expect(200);
    expect(r.body.reReviewRequired).toBe(false);
    const s1 = await since(ev);
    expect(s1!.getTime()).toBeGreaterThanOrEqual(t0 - 1000);
    expect(new Date(r.body.attendeeListDefaultSince).getTime()).toBe(s1!.getTime());
    await settings(ev, { needsLeads: true }).expect(200);
    expect((await since(ev))!.getTime()).toBe(s1!.getTime()); // unrelated change keeps it
    await settings(ev, { enabled: false }).expect(200);
    expect(await since(ev)).toBeNull();
    await new Promise((res) => setTimeout(res, 20));
    await settings(ev, { enabled: true, attendeeListMode: 'DEFAULT_LISTED' }).expect(200);
    const s2 = await since(ev);
    expect(s2!.getTime()).toBeGreaterThan(s1!.getTime());
    await settings(ev, { attendeeListMode: 'OPT_IN' }).expect(200);
    expect(await since(ev)).toBeNull();

    // A draft: no review, so set at once
    const draft = await publishedEvent(UO, 'SinceDraft', false);
    r = await settings(draft, { enabled: true, attendeeListMode: 'DEFAULT_LISTED' }).expect(200);
    expect(r.body.reReviewRequired).toBe(false);
    expect(await since(draft)).not.toBeNull();

    // Unverified, published: the change goes to review, since stays null until approve
    const un = await communityEvent(UO, 'SinceReview');
    r = await settings(un, { attendeeListMode: 'DEFAULT_LISTED' }).expect(200);
    expect([r.body.reReviewRequired, await status(un), r.body.attendeeListDefaultSince]).toEqual([true, 'SUBMITTED', null]);
    // A ticket is not on sale while in review, and nobody is listed by default before approval
    const t1 = Date.now();
    await http.post(`/v1/admin/events/${un.eventId}/approve`).set(A).expect(200);
    expect(await status(un)).toBe('PUBLISHED');
    expect((await since(un))!.getTime()).toBeGreaterThanOrEqual(t1 - 1000);
    // Approving again later (after an unrelated review) keeps the original date
    const keep = await since(un);
    await setStatus(un, 'SUBMITTED');
    await http.post(`/v1/admin/events/${un.eventId}/approve`).set(A).expect(200);
    expect((await since(un))!.getTime()).toBe(keep!.getTime());
    // Approving an opt-in event never sets it
    const opt = await communityEvent(UO, 'SinceOptIn');
    await setStatus(opt, 'SUBMITTED');
    await http.post(`/v1/admin/events/${opt.eventId}/approve`).set(A).expect(200);
    expect(await since(opt)).toBeNull();
  });

  it('listed by default after approval: a ticket issued after approve is listed (none can be issued while in review)', async () => {
    const un = await communityEvent(UO, 'ApproveList');
    await settings(un, { attendeeListMode: 'DEFAULT_LISTED' }).expect(200);
    await http.post(`/v1/admin/events/${un.eventId}/approve`).set(A).expect(200);
    const B = await consumer();
    await register(B, un);
    expect(await listingRow(B, un)).toMatchObject({ state: 'LISTED', source: 'DEFAULT' });
  });

  it('switch back hides the default-listed, keeps the joined; a hidden person is never listed by default again', async () => {
    const ev = await publishedEvent(VO, 'SwitchBack');
    await settings(ev, { enabled: true, attendeeListMode: 'DEFAULT_LISTED' }).expect(200);
    const D = await consumer();
    const J = await consumer();
    const S = await consumer(); // listed by default, then joined themselves (source becomes JOINED)
    for (const u of [D, J, S]) await register(u, ev);
    expect(await listingRow(D, ev)).toMatchObject({ state: 'LISTED', source: 'DEFAULT' });
    await join(J, ev, false).expect(200);
    await join(J, ev, true).expect(200);
    await join(S, ev, true).expect(200);
    expect(await listingRow(J, ev)).toMatchObject({ state: 'LISTED', source: 'JOINED' });
    expect(await listingRow(S, ev)).toMatchObject({ state: 'LISTED', source: 'JOINED' });
    let r = await settings(ev, { attendeeListMode: 'OPT_IN' }).expect(200);
    expect(r.body.reReviewRequired).toBe(false);
    expect(await listingRow(D, ev)).toMatchObject({ state: 'HIDDEN' });
    expect(await listingRow(J, ev)).toMatchObject({ state: 'LISTED', source: 'JOINED' });
    expect((await holderList(J, ev)).sort()).toEqual([J.id, S.id].sort());
    expect((await http.get(`${holder(ev)}/community`).set(D.h).expect(200)).body.canJoin).toBe(true);
    // Back to listed by default: D bought again after the switch, but their row exists, so they stay hidden
    r = await settings(ev, { attendeeListMode: 'DEFAULT_LISTED' }).expect(200);
    await register(D, ev);
    expect(await listingRow(D, ev)).toMatchObject({ state: 'HIDDEN' });
    expect(await holderList(J, ev)).not.toContain(D.id);
  });

  it('off keeps everything and changes nothing for holders but the 404; on restores it', async () => {
    const ev = await communityEvent(VO, 'OffOn', { needsLeads: true });
    const H = await consumer();
    const V = await consumer();
    await register(H, ev);
    await register(V, ev);
    await join(H, ev).expect(200);
    const P = await post(H, ev, 'still here');
    const csv = async () => (await http.get(`${ev.base}/attendees.csv`).set(ev.org.O).expect(200)).text as string;
    const before = await csv();
    await settings(ev, { enabled: false }).expect(200);
    expect((await http.get(`${holder(ev)}/attendees`).set(V.h).expect(404)).body.reasonCode).toBe('COMMUNITY_OFF');
    expect(await listingRow(H, ev)).toMatchObject({ state: 'LISTED' });
    expect(await csv()).toBe(before);
    await settings(ev, { enabled: true }).expect(200);
    expect(await holderList(V, ev)).toEqual([H.id]);
    expect(await holderPosts(V, ev)).toEqual([P]);
    expect(await csv()).toBe(before);
  });

  // ───────────── companies ─────────────

  it('companies: replace by id, validation (201 items, foreign group or logo 400), off 409, nothing saved on 400', async () => {
    const ev = await publishedEvent(VO, 'Companies');
    let r = await companies(ev, [{ name: 'Acme' }]);
    expect(r.status).toBe(409);
    expect(r.body.reasonCode).toBe('COMMUNITY_OFF');
    await settings(ev, { enabled: true }).expect(200);
    const g = await prisma.eventGroup.create({ data: { eventId: ev.eventId, name: 'Hall A' } });
    const logo = `${IMG_PREFIX}2026/12/logo-${tag}.png`;
    r = await companies(ev, [
      { name: 'Acme', nameMy: 'အက်မီ', logoKey: logo, description: 'We make things', descriptionMy: 'ပစ္စည်း', website: 'https://acme.example', label: 'Gold', labelMy: 'ရွှေ', groupIds: [g.id] },
      { name: 'Beta' },
    ]).expect(200);
    expect(r.body.reReviewRequired).toBe(false);
    expect(r.body.companies.map((c: any) => c.name)).toEqual(['Acme', 'Beta']);
    expect(r.body.companies[0]).toMatchObject({ nameMy: 'အက်မီ', logoKey: logo, website: 'https://acme.example', label: 'Gold', labelMy: 'ရွှေ', groupIds: [g.id] });
    expect(typeof r.body.companies[0].logoUrl).toBe('string');
    const [acme, beta] = r.body.companies;
    // Reorder, edit, add, remove: ids are kept
    r = await companies(ev, [{ id: beta.id, name: 'Beta Ltd' }, { name: 'Gamma' }]).expect(200);
    expect(r.body.companies.map((c: any) => [c.name, c.id === beta.id])).toEqual([['Beta Ltd', true], ['Gamma', false]]);
    expect(await prisma.eventCompany.findUnique({ where: { id: acme.id } })).toBeNull();
    const snapshot = JSON.stringify(r.body.companies);
    const bad: [string, object[]][] = [
      ['201 companies', Array.from({ length: 201 }, (_, i) => ({ name: `C${i}` }))],
      ['empty name', [{ name: '' }]],
      ['blank name', [{ name: '   ' }]],
      ['name 121', [{ name: 'x'.repeat(121) }]],
      ['description 2001', [{ name: 'A', description: 'x'.repeat(2001) }]],
      ['descriptionMy 2001', [{ name: 'A', descriptionMy: 'x'.repeat(2001) }]],
      ['label 41', [{ name: 'A', label: 'x'.repeat(41) }]],
      ['labelMy 41', [{ name: 'A', labelMy: 'x'.repeat(41) }]],
      ['website not http', [{ name: 'A', website: 'ftp://acme.example' }]],
      ['website javascript', [{ name: 'A', website: 'javascript:alert(1)' }]],
      ['website userinfo', [{ name: 'A', website: 'https://good.com@evil.example' }]],
      ['website 201', [{ name: 'A', website: `https://a.example/${'x'.repeat(190)}` }]],
      ['foreign logo', [{ name: 'A', logoKey: 'elsewhere/images/x.png' }]],
      ['private photo as logo', [{ name: 'A', logoKey: 'test/private/profile-photos/x.png' }]],
      ['foreign group', [{ name: 'A', groupIds: [randomUUID()] }]],
      ['unknown id', [{ id: randomUUID(), name: 'A' }]],
      ['duplicate id', [{ id: beta.id, name: 'A' }, { id: beta.id, name: 'B' }]],
    ];
    const other = await communityEvent(VO, 'CompaniesOther');
    const og = await prisma.eventGroup.create({ data: { eventId: other.eventId, name: 'Other' } });
    const oc = await prisma.eventCompany.create({ data: { eventId: other.eventId, name: 'Other Co' } });
    bad.push(['another event\'s group', [{ name: 'A', groupIds: [og.id] }]], ['another event\'s company', [{ id: oc.id, name: 'Mine now' }]]);
    for (const [name, items] of bad) {
      const res = await companies(ev, items);
      expect([name, res.status]).toEqual([name, 400]);
    }
    expect(JSON.stringify((await http.get(ev.base).set(ev.org.O).expect(200)).body.companies)).toBe(snapshot);
    expect((await prisma.eventCompany.findUniqueOrThrow({ where: { id: oc.id } })).name).toBe('Other Co');
    // 200 is fine
    await companies(ev, Array.from({ length: 200 }, (_, i) => ({ name: `C${i}` }))).expect(200);
    expect(await prisma.eventCompany.count({ where: { eventId: ev.eventId } })).toBe(200);
    await companies(ev, []).expect(200);
    expect(await prisma.eventCompany.count({ where: { eventId: ev.eventId } })).toBe(0);
  });

  // ───────────── re-review ─────────────

  it('re-review table (unverified, published); verified never; drafts never', async () => {
    type Case = [string, (ev: Ev) => Promise<unknown>, (ev: Ev) => Promise<{ body: any }>, boolean];
    const cases: Case[] = [
      ['switching on', async () => {}, (ev) => settings(ev, { enabled: true }), true],
      ['switching on with everything', async () => {}, (ev) => settings(ev, { enabled: true, attendeeListMode: 'DEFAULT_LISTED', needsLeads: true, companiesPublic: true }), true],
      ['mode to listed by default', (ev) => on(ev), (ev) => settings(ev, { attendeeListMode: 'DEFAULT_LISTED' }), true],
      ['mode back to opt-in', (ev) => on(ev, { attendeeListMode: 'DEFAULT_LISTED', attendeeListDefaultSince: new Date() }), (ev) => settings(ev, { attendeeListMode: 'OPT_IN' }), true],
      ['companies public, with companies', (ev) => on(ev, {}, 1), (ev) => settings(ev, { companiesPublic: true }), true],
      ['companies holders-only, with companies', (ev) => on(ev, { companiesPublic: true }, 1), (ev) => settings(ev, { companiesPublic: false }), true],
      ['companies public, no companies', (ev) => on(ev), (ev) => settings(ev, { companiesPublic: true }), false],
      ['company change while public', (ev) => on(ev, { companiesPublic: true }, 1), (ev) => companies(ev, [{ name: 'Changed' }]), true],
      ['company added while public', (ev) => on(ev, { companiesPublic: true }), (ev) => companies(ev, [{ name: 'New' }]), true],
      ['companies unchanged while public', (ev) => on(ev, { companiesPublic: true }, 1), async (ev) => companies(ev, [{ id: (await prisma.eventCompany.findFirstOrThrow({ where: { eventId: ev.eventId } })).id, name: 'Co 0' }]), false],
      ['company change while holders-only', (ev) => on(ev, {}, 1), (ev) => companies(ev, [{ name: 'Changed' }]), false],
      ['switching off', (ev) => on(ev, { attendeeListMode: 'DEFAULT_LISTED', companiesPublic: true }, 1), (ev) => settings(ev, { enabled: false }), false],
      ['needs and leads', (ev) => on(ev), (ev) => settings(ev, { needsLeads: true }), false],
      ['same settings again', (ev) => on(ev), (ev) => settings(ev, { enabled: true, attendeeListMode: 'OPT_IN', companiesPublic: false }), false],
      ['mode while off', async () => {}, (ev) => settings(ev, { attendeeListMode: 'DEFAULT_LISTED' }), false],
    ];
    async function on(ev: Ev, data: object = {}, companyCount = 0) {
      await prisma.event.update({ where: { id: ev.eventId }, data: { community: true, ...data } });
      for (let i = 0; i < companyCount; i++) await prisma.eventCompany.create({ data: { eventId: ev.eventId, name: `Co ${i}`, sortOrder: i } });
    }
    for (const [name, setup, act, expected] of cases) {
      const ev = await publishedEvent(UO, `RR ${name}`);
      await setup(ev);
      const r = await act(ev);
      expect([name, (r as any).status, r.body.reReviewRequired, await status(ev)]).toEqual([name, 200, expected, expected ? 'SUBMITTED' : 'PUBLISHED']);
      // A verified organizer is never sent back
      const v = await publishedEvent(VO, `RRV ${name}`);
      await setup(v);
      const rv = await act(v);
      expect([name, (rv as any).status, rv.body.reReviewRequired, await status(v)]).toEqual([name, 200, false, 'PUBLISHED']);
    }
    // A draft is never "sent back"
    const draft = await publishedEvent(UO, 'RR draft', false);
    const r = await settings(draft, { enabled: true, attendeeListMode: 'DEFAULT_LISTED', companiesPublic: true }).expect(200);
    expect([r.body.reReviewRequired, await status(draft)]).toEqual([false, 'DRAFT']);
  });

  it('moderation never re-reviews and works in any status', async () => {
    const ev = await communityEvent(UO, 'ModNoReview', { needsLeads: true });
    const H = await consumer();
    await register(H, ev);
    await join(H, ev).expect(200);
    const P = await post(H, ev, 'p');
    await staffList(ev).expect(200);
    await remove(ev, H.id).expect(200);
    await restore(ev, H.id).expect(200);
    await http.post(`${ev.base}/community/posts/${P}/remove`).set(ev.org.O).send({}).expect(200);
    await modPosts(ev).expect(200);
    expect(await status(ev)).toBe('PUBLISHED');
    for (const s of ['SUBMITTED', 'COMPLETED', 'CANCELLED'] as const) {
      await prisma.event.update({ where: { id: ev.eventId }, data: { status: s } });
      await remove(ev, H.id).expect(200);
      await restore(ev, H.id).expect(200);
      await staffList(ev).expect(200);
      await modPosts(ev).expect(200);
      expect(await status(ev)).toBe(s);
    }
  });

  // ───────────── attendee moderation ─────────────

  it('attendee view: what a holder sees plus who was listed by default and the removed; never hidden people, hidden fields, contacts or the phone', async () => {
    const ev = await publishedEvent(VO, 'StaffList');
    await settings(ev, { enabled: true, attendeeListMode: 'DEFAULT_LISTED' }).expect(200);
    const D = await consumer('Aye Default');
    await http.put('/v1/me/profile').set(D.h).send({ company: 'ShownCo', showCompany: true, jobTitle: 'SecretTitle', showJobTitle: false, headline: 'SecretLine', showHeadline: false, contacts: [{ kind: 'EMAIL', value: 'shown@d.example', label: 'Work', show: true }, { kind: 'LINK', value: 'https://hidden.example', label: 'HiddenLabel', show: false }] }).expect(200);
    await http.put('/v1/me/profile/photo').set(D.h).attach('file', png(), 'a.png').expect(200);
    await http.put('/v1/me/profile').set(D.h).send({ showPhoto: true }).expect(200);
    await register(D, ev);
    const J = await consumer('Bo Joined');
    await http.put('/v1/me/profile').set(J.h).send({ company: 'HiddenCo', showCompany: false }).expect(200);
    await register(J, ev, false);
    await join(J, ev).expect(200);
    const Hd = await consumer('Cho Hidden');
    await register(Hd, ev);
    await join(Hd, ev, false).expect(200);
    const R = await consumer('Daw Removed');
    await http.put('/v1/me/profile').set(R.h).send({ company: 'RemovedCo', showCompany: true, jobTitle: 'RemovedJob', showJobTitle: true, headline: 'RemovedLine', showHeadline: true, contacts: [{ kind: 'EMAIL', value: 'removed@r.example', label: null, show: true }] }).expect(200);
    await http.put('/v1/me/profile/photo').set(R.h).attach('file', png(), 'a.png').expect(200);
    await http.put('/v1/me/profile').set(R.h).send({ showPhoto: true }).expect(200);
    await register(R, ev, false);
    await join(R, ev).expect(200);
    await remove(ev, R.id).expect(200);
    const Gone = await consumer('Eain Refunded'); // listed, then lost the ticket: not what a holder sees
    const o = await register(Gone, ev, false);
    await join(Gone, ev).expect(200);
    await prisma.ticket.updateMany({ where: { orderId: o.orderId }, data: { status: 'VOID' } });
    const Ph = await consumer('Fake'); // a phone-like name stored outside My profile
    await register(Ph, ev, false);
    await join(Ph, ev).expect(200);
    await prisma.user.update({ where: { id: Ph.id }, data: { displayName: Ph.local } });

    const r = await staffList(ev).expect(200);
    expect(r.headers['cache-control']).toBe('private, no-store');
    expect(r.body.nextCursor).toBeNull();
    const items = r.body.items as any[];
    expect(items.map((p) => p.userId)).toEqual([D.id, J.id, R.id]);
    for (const p of items) expect(Object.keys(p)).toEqual(STAFF_PERSON_KEYS);
    const [d, j, rr] = items;
    expect(d).toMatchObject({ name: 'Aye Default', company: 'ShownCo', jobTitle: null, headline: null, listedByDefault: true, state: 'LISTED', source: 'DEFAULT', visible: true });
    expect(d.photoUrl).toMatch(new RegExp(`^${ev.base}/community/attendees/${D.id}/photo\\?v=`));
    expect(j).toMatchObject({ name: 'Bo Joined', company: null, listedByDefault: false, state: 'LISTED', source: 'JOINED', visible: true });
    expect(rr).toMatchObject({ name: 'Daw Removed', company: null, jobTitle: null, headline: null, photoUrl: null, state: 'REMOVED', source: 'JOINED', visible: false });
    expect(new Date(rr.removedAt).getTime()).toBeGreaterThan(Date.now() - 60e3);
    expect(d.removedAt).toBeNull();
    const text = JSON.stringify(r.body);
    for (const s of ['RemovedCo', 'RemovedJob', 'RemovedLine', 'removed@r.example', 'SecretTitle', 'SecretLine', 'HiddenCo', 'shown@d.example', 'hidden.example', 'HiddenLabel', 'Cho Hidden', Hd.id, Gone.id, Ph.id, 'contacts']) expect(text).not.toContain(s);
    noPhone(text, D, J, Hd, R, Gone, Ph);

    // Filters and search (search only looks at what is shown)
    expect(await staffIds(ev, '?state=REMOVED')).toEqual([R.id]);
    expect(await staffIds(ev, '?state=LISTED')).toEqual([D.id, J.id]);
    await staffList(ev, '?state=HIDDEN').expect(400);
    expect(await staffIds(ev, '?q=shownco')).toEqual([D.id]);
    expect(await staffIds(ev, '?q=HiddenCo')).toEqual([]);
    expect(await staffIds(ev, '?q=SecretTitle')).toEqual([]);
    expect(await staffIds(ev, `?q=${Ph.local.slice(2, 8)}`)).toEqual([]);
    expect(await staffIds(ev, '?q=%25')).toEqual([]);
    await staffList(ev, `?q=${'x'.repeat(61)}`).expect(400);
    await staffList(ev, '?cursor=nonsense').expect(400);

    // One person: contacts they show, nothing else
    let one = await http.get(`${ev.base}/community/attendees/${D.id}`).set(ev.org.O).expect(200);
    expect(one.headers['cache-control']).toBe('private, no-store');
    expect(one.body.contacts).toEqual([{ kind: 'EMAIL', value: 'shown@d.example', label: 'Work' }]);
    expect(one.body).toMatchObject({ state: 'LISTED', visible: true });
    noPhone(JSON.stringify(one.body), D);
    one = await http.get(`${ev.base}/community/attendees/${R.id}`).set(ev.org.O).expect(200);
    expect(one.body).toMatchObject({ state: 'REMOVED', company: null, jobTitle: null, headline: null, photoUrl: null, contacts: [] });
    await http.get(`${ev.base}/community/attendees/${R.id}/photo`).set(ev.org.O).expect(404);
    expect(await staffIds(ev, '?q=RemovedCo')).toEqual([]);
    for (const u of [Hd, Gone, Ph]) await http.get(`${ev.base}/community/attendees/${u.id}`).set(ev.org.O).expect(404);
    await http.get(`${ev.base}/community/attendees/${randomUUID()}`).set(ev.org.O).expect(404);
    // Photo: shown only
    const ph = await http.get(`${ev.base}/community/attendees/${D.id}/photo`).set(ev.org.O).expect(200);
    expect(ph.headers['cache-control']).toBe('private, no-store');
    expect(ph.headers['x-content-type-options']).toBe('nosniff');
    await http.get(`${ev.base}/community/attendees/${J.id}/photo`).set(ev.org.O).expect(404);
    await http.get(`${ev.base}/community/attendees/${Hd.id}/photo`).set(ev.org.O).expect(404);
    await http.put('/v1/me/profile').set(D.h).send({ showPhoto: false }).expect(200);
    await http.get(`${ev.base}/community/attendees/${D.id}/photo`).set(ev.org.O).expect(404);

    // No bulk export: there is no CSV of the community list, and the attendees CSV is the same as before
    const csvRes = await http.get(`${ev.base}/community/attendees.csv`).set(ev.org.O);
    expect(csvRes.status).not.toBe(200);
    const csvRes2 = await http.get(`${ev.base}/community/attendees?format=csv`).set(ev.org.O).expect(200);
    expect(csvRes2.headers['content-type']).toMatch(/json/);
    const csv = (await http.get(`${ev.base}/attendees.csv`).set(ev.org.O).expect(200)).text as string;
    expect(csv.split('\r\n')[0]).toBe('\uFEFFticket,holder,phone,ticket_type,price_mmk,status,order,order_status,promo_code,discount,purchased_at_mmt,checked_in_at_mmt,gate,transfers,complimentary,seat');
    for (const s of ['ShownCo', 'shown@d.example', 'LISTED', 'REMOVED', 'DEFAULT']) expect(csv).not.toContain(s);
  });

  it('attendee view pages by 50 like the holder list', async () => {
    const ev = await communityEvent(VO, 'StaffPages');
    const people: U[] = [];
    for (let i = 0; i < 53; i++) {
      const u = await consumer(`Pg ${String(i).padStart(2, '0')} ${tag}`);
      await register(u, ev, false);
      await join(u, ev).expect(200);
      people.push(u);
    }
    const p1 = await staffList(ev).expect(200);
    expect(p1.body.items).toHaveLength(50);
    const p2 = await staffList(ev, `?cursor=${p1.body.nextCursor}`).expect(200);
    expect(p2.body.items).toHaveLength(3);
    expect(p2.body.nextCursor).toBeNull();
    expect([...p1.body.items, ...p2.body.items].map((p: any) => p.userId)).toEqual(people.map((u) => u.id));
  });

  it('remove hides the person and all their posts at once; removed re-join 403; restore then join ok; profile delete keeps the removal', async () => {
    const ev = await communityEvent(VO, 'Remove', { needsLeads: true });
    const H = await consumer();
    const V = await consumer();
    await register(H, ev);
    await register(V, ev);
    await join(H, ev).expect(200);
    await join(V, ev).expect(200);
    const P1 = await post(H, ev, 'one');
    const P2 = await post(H, ev, 'two');
    expect((await holderPosts(V, ev)).sort()).toEqual([P1, P2].sort());
    let r = await remove(ev, H.id).expect(200);
    expect(r.body).toEqual({ userId: H.id, state: 'REMOVED', source: 'JOINED' });
    expect(await holderList(V, ev)).toEqual([V.id]);
    expect(await holderPosts(V, ev)).toEqual([]);
    await http.get(`${holder(ev)}/attendees/${H.id}`).set(V.h).expect(404);
    expect((await http.get(`${holder(ev)}/community`).set(V.h).expect(200)).body.counts).toEqual({ people: 1, needs: 0, offers: 0 });
    expect((await join(H, ev).expect(403)).body.reasonCode).toBe('LISTING_REMOVED');
    expect((await http.post(`${holder(ev)}/posts`).set(H.h).send({ kind: 'NEED', body: 'x' }).expect(403)).body.reasonCode).toBe('JOIN_FIRST');
    await remove(ev, H.id).expect(200); // again: no change

    // Restore: hidden, not listed; the person joins themselves, and their posts come back
    r = await restore(ev, H.id).expect(200);
    expect(r.body).toEqual({ userId: H.id, state: 'HIDDEN', source: 'JOINED' });
    expect(await holderList(V, ev)).toEqual([V.id]);
    expect(await staffIds(ev)).toEqual([V.id]);
    await restore(ev, H.id).expect(404); // only a REMOVED row
    await restore(ev, V.id).expect(404);
    await join(H, ev).expect(200);
    expect((await holderPosts(V, ev)).sort()).toEqual([P1, P2].sort());

    // A ticket holder who never joined: 404, no row made (same as an unknown person)
    const N = await consumer();
    await register(N, ev);
    await remove(ev, N.id).expect(404);
    expect(await listingRow(N, ev)).toBeNull();
    // Somebody with no part in the event: 404, no row
    const X = await consumer();
    await remove(ev, X.id).expect(404);
    await remove(ev, randomUUID()).expect(404);
    expect(await listingRow(X, ev)).toBeNull();
    await restore(ev, X.id).expect(404);

    // Deleting the profile keeps the removal
    await remove(ev, H.id).expect(200);
    await http.delete('/v1/me/profile').set(H.h).expect(204);
    expect(await listingRow(H, ev)).toMatchObject({ state: 'REMOVED' });
    await http.put('/v1/me/profile').set(H.h).send({ displayName: 'New Me' }).expect(200);
    expect((await join(H, ev).expect(403)).body.reasonCode).toBe('LISTING_REMOVED');
    expect(await staffIds(ev, '?state=REMOVED')).toEqual([H.id]);
    // Every action is in the audit log with who did it
    const audit = await prisma.auditLog.findMany({ where: { entityType: 'event', entityId: ev.eventId }, orderBy: { createdAt: 'asc' } });
    expect(audit.map((a) => [a.action, (a.data as any).userId])).toEqual([
      ['community.person.remove', H.id],
      ['community.person.restore', H.id],
      ['community.person.remove', H.id],
    ]);
    expect(audit.every((a) => !!a.actorId)).toBe(true);
  });

  // ───────────── posts moderation ─────────────

  it('posts: removed and author-deleted too, reported first, reports count and reasons; remove hides it from holders', async () => {
    const ev = await communityEvent(VO, 'Posts', { needsLeads: true });
    const H = await consumer('Author One');
    const K = await consumer('Author Two');
    const R1 = await consumer();
    const R2 = await consumer();
    for (const u of [H, K, R1, R2]) {
      await register(u, ev);
      await join(u, ev).expect(200);
    }
    await http.put('/v1/me/profile').set(H.h).send({ company: 'HideCo', showCompany: false }).expect(200);
    const a = await post(H, ev, 'plain old');
    await new Promise((res) => setTimeout(res, 5));
    const b = await post(K, ev, 'reported once');
    await new Promise((res) => setTimeout(res, 5));
    const c = await post(H, ev, 'reported twice then deleted');
    await new Promise((res) => setTimeout(res, 5));
    const d = await post(K, ev, 'newest plain');
    await http.post(`${holder(ev)}/posts/${b}/report`).set(R1.h).send({ reason: 'spam' }).expect(200);
    await http.post(`${holder(ev)}/posts/${c}/report`).set(R1.h).send({ reason: 'rude' }).expect(200);
    await http.post(`${holder(ev)}/posts/${c}/report`).set(R2.h).send({}).expect(200);
    await http.delete(`${holder(ev)}/posts/${c}`).set(H.h).expect(204); // soft: it was reported

    let r = await modPosts(ev).expect(200);
    expect(r.headers['cache-control']).toBe('private, no-store');
    const items = r.body.items as any[];
    expect(items.map((p) => p.id)).toEqual([c, b, d, a]);
    for (const p of items) expect(Object.keys(p)).toEqual(MOD_POST_KEYS);
    expect(items[0]).toMatchObject({ body: 'reported twice then deleted', deletedByAuthor: true, removedAt: null });
    expect(items[0].reports.count).toBe(2);
    expect(items[0].reports.reasons).toEqual(['rude']);
    expect(items[1]).toMatchObject({ deletedByAuthor: false, reports: { count: 1, reasons: ['spam'] } });
    expect(items[3]).toMatchObject({ reports: { count: 0, reasons: [] } });
    expect(items[3].author).toMatchObject({ userId: H.id, name: 'Author One', company: null, state: 'LISTED' });
    const text = JSON.stringify(r.body);
    for (const s of ['HideCo', R1.id, R2.id, 'contacts']) expect(text).not.toContain(s);
    noPhone(text, H, K, R1, R2);

    // Remove: gone for holders, still in moderation, never re-reviewed
    r = await http.post(`${ev.base}/community/posts/${b}/remove`).set(ev.org.O).send({}).expect(200);
    expect(r.body.id).toBe(b);
    expect(r.body.removedAt).not.toBeNull();
    expect(await holderPosts(R1, ev)).toEqual([d, a]);
    expect((await modPosts(ev).expect(200)).body.items.map((p: any) => p.id)).toEqual([c, b, d, a]);
    await http.post(`${ev.base}/community/posts/${randomUUID()}/remove`).set(ev.org.O).send({}).expect(404);
    const other = await communityEvent(VO, 'PostsOther', { needsLeads: true });
    await register(H, other);
    await join(H, other).expect(200);
    const foreign = await post(H, other, 'elsewhere');
    await http.post(`${ev.base}/community/posts/${foreign}/remove`).set(ev.org.O).send({}).expect(404);
    expect((await modPosts(ev).expect(200)).body.items.map((p: any) => p.id)).not.toContain(foreign);
    // A removed author's posts are listed for moderation (with the author's state)
    await http.put('/v1/me/profile').set(K.h).send({ company: 'KCo', showCompany: true }).expect(200);
    expect(((await modPosts(ev).expect(200)).body.items as any[]).find((p) => p.id === d).author.company).toBe('KCo');
    await remove(ev, K.id).expect(200);
    const after = (await modPosts(ev).expect(200)).body.items as any[];
    expect(after.find((p) => p.id === d).author).toMatchObject({ name: 'Author Two', company: null, state: 'REMOVED' });
    expect(JSON.stringify(after)).not.toContain('KCo');
    // ... and so does a hidden author's
    await join(H, ev, false).expect(200);
    await http.put('/v1/me/profile').set(H.h).send({ company: 'HCo', showCompany: true }).expect(200);
    expect(JSON.stringify((await modPosts(ev).expect(200)).body)).not.toContain('HCo');
    expect((await prisma.auditLog.findMany({ where: { entityType: 'event_post', entityId: b } })).map((a) => a.action)).toEqual(['community.post.remove']);
  });

  it('posts moderation pages by 30, reported first across pages', async () => {
    const ev = await communityEvent(VO, 'PostPages', { needsLeads: true });
    const authors: U[] = [];
    for (let i = 0; i < 7; i++) {
      const u = await consumer();
      await register(u, ev);
      await join(u, ev).expect(200);
      authors.push(u);
    }
    const ids: string[] = [];
    for (let i = 0; i < 33; i++) ids.push(await post(authors[i % 7], ev, `p${i}`));
    const R = await consumer();
    await register(R, ev);
    await http.post(`${holder(ev)}/posts/${ids[0]}/report`).set(R.h).send({}).expect(200);
    const p1 = await modPosts(ev).expect(200);
    expect(p1.body.items).toHaveLength(30);
    expect(p1.body.items[0].id).toBe(ids[0]);
    const p2 = await modPosts(ev, `?cursor=${p1.body.nextCursor}`).expect(200);
    expect(p2.body.nextCursor).toBeNull();
    const all = [...p1.body.items, ...p2.body.items].map((p: any) => p.id);
    expect(all).toEqual([ids[0], ...ids.slice(1).reverse()]);
    await modPosts(ev, '?cursor=bad').expect(400);
  });

  // ───────────── admin ─────────────

  it('admin: reports across events, remove a post; organizers and holders 403', async () => {
    const e1 = await communityEvent(VO, 'AdmR1', { needsLeads: true });
    const e2 = await communityEvent(UO, 'AdmR2', { needsLeads: true });
    const H = await consumer('Admin Seen');
    const R = await consumer();
    for (const ev of [e1, e2]) {
      await register(H, ev);
      await register(R, ev);
      await join(H, ev).expect(200);
    }
    const p1 = await post(H, e1, 'first reported');
    const p2 = await post(H, e2, 'second reported');
    await post(H, e2, 'never reported');
    await http.post(`${holder(e1)}/posts/${p1}/report`).set(R.h).send({ reason: 'bad' }).expect(200);
    await new Promise((res) => setTimeout(res, 5));
    await http.post(`${holder(e2)}/posts/${p2}/report`).set(R.h).send({}).expect(200);
    const routes: [string, string, object?][] = [
      ['get', '/v1/admin/community/reports'],
      ['post', `/v1/admin/community/posts/${p1}/remove`, {}],
      ['get', `/v1/admin/community/profiles/${H.id}`],
      ['get', `/v1/admin/community/profiles/${H.id}/photo`],
      ['post', `/v1/admin/community/profiles/${H.id}/clear`, { text: true }],
    ];
    for (const [m, path, body] of routes) {
      await (http as any)[m](path).send(body ?? {}).expect(401);
      for (const h of [VO.O, H.h]) {
        const res = await (http as any)[m](path).set(h).send(body ?? {});
        expect([path, res.status]).toEqual([path, 403]);
      }
    }
    let r = await http.get('/v1/admin/community/reports').set(A).expect(200);
    expect(r.headers['cache-control']).toBe('private, no-store');
    const mine = (r.body.items as any[]).filter((p) => [p1, p2].includes(p.id));
    expect(mine.map((p) => p.id)).toEqual([p2, p1]); // latest report first
    expect(mine[1]).toMatchObject({ body: 'first reported', reports: { count: 1, reasons: ['bad'] }, event: { id: e1.eventId, title: `AdmR1 ${tag}`, organizationId: VO.id } });
    expect((r.body.items as any[]).some((p) => p.body === 'never reported')).toBe(false);
    noPhone(JSON.stringify(r.body), H, R);
    r = await http.post(`/v1/admin/community/posts/${p1}/remove`).set(A).send({}).expect(200);
    expect(r.body.removedAt).not.toBeNull();
    expect(await holderPosts(R, e1)).toEqual([]);
    await http.post(`/v1/admin/community/posts/${randomUUID()}/remove`).set(A).send({}).expect(404);
    // Removal by an admin never sends the event back to review
    expect(await status(e2)).toBe('PUBLISHED');
  });

  it('admin: profile view shows what the person shows; clear text and/or photo (file deleted); never the account phone', async () => {
    const H = await consumer('Clear Me');
    await http.put('/v1/me/profile').set(H.h).send({ company: 'BadCo', showCompany: true, jobTitle: 'HiddenJob', showJobTitle: false, headline: 'Bad line', showHeadline: true, contacts: [{ kind: 'LINK', value: 'https://bad.example', label: null, show: true }, { kind: 'PHONE', value: '09 111 222 333', label: 'Hidden', show: false }] }).expect(200);
    await http.put('/v1/me/profile/photo').set(H.h).attach('file', png(), 'a.png').expect(200);
    await http.put('/v1/me/profile').set(H.h).send({ showPhoto: true }).expect(200);
    const key = (await prisma.profile.findUniqueOrThrow({ where: { userId: H.id } })).photoKey!;
    expect(store.files.has(key)).toBe(true);

    let r = await http.get(`/v1/admin/community/profiles/${H.id}`).set(A).expect(200);
    expect(r.headers['cache-control']).toBe('private, no-store');
    expect(r.body).toMatchObject({ userId: H.id, name: 'Clear Me', company: 'BadCo', jobTitle: null, headline: 'Bad line', contacts: [{ kind: 'LINK', value: 'https://bad.example', label: null }], exists: true });
    expect(r.body.photoUrl).toMatch(new RegExp(`^/v1/admin/community/profiles/${H.id}/photo\\?v=`));
    let text = JSON.stringify(r.body);
    for (const s of ['HiddenJob', '09 111 222 333', 'Hidden"']) expect(text).not.toContain(s);
    noPhone(text, H);
    await http.get(`/v1/admin/community/profiles/${H.id}/photo`).set(A).expect(200);
    await http.get(`/v1/admin/community/profiles/${randomUUID()}`).set(A).expect(404);

    await http.post(`/v1/admin/community/profiles/${H.id}/clear`).set(A).send({}).expect(400);
    await http.post(`/v1/admin/community/profiles/${H.id}/clear`).set(A).send({ photo: false, text: false }).expect(400);
    r = await http.post(`/v1/admin/community/profiles/${H.id}/clear`).set(A).send({ text: true }).expect(200);
    expect(r.body).toMatchObject({ name: 'Clear Me', company: null, jobTitle: null, headline: null, contacts: [] });
    expect(r.body.photoUrl).not.toBeNull();
    const p = await prisma.profile.findUniqueOrThrow({ where: { userId: H.id } });
    expect([p.company, p.jobTitle, p.headline, p.contacts]).toEqual([null, null, null, []]);
    expect(store.files.has(key)).toBe(true);
    text = JSON.stringify(r.body);
    noPhone(text, H);

    r = await http.post(`/v1/admin/community/profiles/${H.id}/clear`).set(A).send({ photo: true }).expect(200);
    expect(r.body.photoUrl).toBeNull();
    expect(store.files.has(key)).toBe(false);
    expect((await prisma.profile.findUniqueOrThrow({ where: { userId: H.id } })).photoKey).toBeNull();
    await http.get(`/v1/admin/community/profiles/${H.id}/photo`).set(A).expect(404);
    // The person's own view agrees
    const own = (await http.get('/v1/me/profile').set(H.h).expect(200)).body;
    expect(own).toMatchObject({ displayName: 'Clear Me', company: null, photoUrl: null, contacts: [], showPhoto: false });
    // A user with no profile row
    const N = await consumer('No Profile Row');
    await prisma.profile.deleteMany({ where: { userId: N.id } });
    r = await http.get(`/v1/admin/community/profiles/${N.id}`).set(A).expect(200);
    expect(r.body).toMatchObject({ name: 'No Profile Row', exists: false, contacts: [], photoUrl: null });
    await http.post(`/v1/admin/community/profiles/${N.id}/clear`).set(A).send({ photo: true, text: true }).expect(200);
    expect(await prisma.profile.findUnique({ where: { userId: N.id } })).toBeNull();
  });
  // ───────────── review fixes ─────────────

  it('remove only for a person on the list or with a post; 404 for anyone else, with no row change', async () => {
    const ev = await communityEvent(VO, 'RemoveWho', { needsLeads: true });
    const Hid = await consumer(); // hid themselves
    await register(Hid, ev);
    await join(Hid, ev).expect(200);
    await join(Hid, ev, false).expect(200);
    const Never = await consumer(); // holds a ticket, never joined
    await register(Never, ev);
    const Ref = await consumer(); // listed, then refunded, no posts
    const o = await register(Ref, ev);
    await join(Ref, ev).expect(200);
    await prisma.ticket.updateMany({ where: { orderId: o.orderId }, data: { status: 'REFUNDED' } });
    const Poster = await consumer(); // posted, then hid
    await register(Poster, ev);
    await join(Poster, ev).expect(200);
    const P = await post(Poster, ev, 'mine');
    await join(Poster, ev, false).expect(200);
    const Deleted = await consumer(); // posted (reported), deleted it, hid
    await register(Deleted, ev);
    await join(Deleted, ev).expect(200);
    const DP = await post(Deleted, ev, 'gone');
    await http.post(`${holder(ev)}/posts/${DP}/report`).set(Never.h).send({}).expect(200);
    await http.delete(`${holder(ev)}/posts/${DP}`).set(Deleted.h).expect(204);
    await join(Deleted, ev, false).expect(200);
    const before = await prisma.eventAttendeeListing.findMany({ where: { eventId: ev.eventId }, orderBy: { userId: 'asc' } });
    for (const u of [Hid, Never, Ref, Deleted]) {
      const r = await remove(ev, u.id);
      expect([u.id, r.status, r.body.message]).toEqual([u.id, 404, 'Person not found']);
    }
    const r = await remove(ev, randomUUID());
    expect([r.status, r.body.message]).toEqual([404, 'Person not found']);
    expect(await prisma.eventAttendeeListing.findMany({ where: { eventId: ev.eventId }, orderBy: { userId: 'asc' } })).toEqual(before);
    // A post in the event (not deleted by its author) is enough, whatever the listing
    await remove(ev, Poster.id).expect(200);
    expect(await listingRow(Poster, ev)).toMatchObject({ state: 'REMOVED' });
    expect(P).toBeTruthy();
  });

  it('scripted remove → read → restore over every ticket holder yields no contact of anyone not already visible', async () => {
    const ev = await communityEvent(VO, 'Script');
    const people: { u: U; visible: boolean }[] = [];
    for (const [i, kind] of ['listed', 'hidden', 'never', 'refunded', 'listed'].entries()) {
      const u = await consumer(`Script ${i}`);
      await http.put('/v1/me/profile').set(u.h).send({ company: `Co${i}-${tag}`, showCompany: true, contacts: [{ kind: 'EMAIL', value: `c${i}-${tag}@s.example`, label: null, show: true }] }).expect(200);
      const o = await register(u, ev, false);
      if (kind !== 'never') await join(u, ev).expect(200);
      if (kind === 'hidden') await join(u, ev, false).expect(200);
      if (kind === 'refunded') await prisma.ticket.updateMany({ where: { orderId: o.orderId }, data: { status: 'REFUNDED' } });
      people.push({ u, visible: kind === 'listed' });
    }
    const seen: string[] = [];
    for (const { u } of people) {
      await remove(ev, u.id);
      const r = await http.get(`${ev.base}/community/attendees/${u.id}`).set(ev.org.O);
      if (r.status === 200) seen.push(JSON.stringify(r.body));
      seen.push(JSON.stringify((await staffList(ev).expect(200)).body));
      await restore(ev, u.id);
    }
    const all = seen.join('\n');
    for (const { u, visible } of people) {
      const i = people.findIndex((p) => p.u === u);
      if (!visible) {
        expect(all).not.toContain(`c${i}-${tag}@s.example`);
        expect(all).not.toContain(`Co${i}-${tag}`);
      }
      noPhone(all, u);
    }
    // The ones who were not on the list have no row made by this
    expect(await listingRow(people[2].u, ev)).toBeNull();
    expect(await listingRow(people[1].u, ev)).toMatchObject({ state: 'HIDDEN' });
  });

  it('settings saves are serialized: concurrent saves never bring back listed by default or an old since after a hide', async () => {
    for (let round = 0; round < 5; round++) {
      const ev = await publishedEvent(VO, `Concurrent ${round}`);
      await settings(ev, { enabled: true, attendeeListMode: 'DEFAULT_LISTED' }).expect(200);
      const D = await consumer();
      await register(D, ev);
      expect(await listingRow(D, ev)).toMatchObject({ state: 'LISTED', source: 'DEFAULT' });
      const [a, b] = await Promise.all([settings(ev, { attendeeListMode: 'OPT_IN' }), settings(ev, { needsLeads: true })]);
      expect([a.status, b.status]).toEqual([200, 200]);
      const e = await prisma.event.findUniqueOrThrow({ where: { id: ev.eventId } });
      expect([e.attendeeListMode, e.attendeeListDefaultSince, e.needsLeads, e.community]).toEqual(['OPT_IN', null, true, true]);
      expect(await listingRow(D, ev)).toMatchObject({ state: 'HIDDEN' });
      // Off and on at the same time: whichever wins, since agrees with the final state
      await settings(ev, { attendeeListMode: 'DEFAULT_LISTED' }).expect(200);
      for (let i = 0; i < 4; i++) {
        const on = { enabled: true, attendeeListMode: 'DEFAULT_LISTED' };
        const rs = await Promise.all([settings(ev, { enabled: false }), settings(ev, on), settings(ev, { enabled: false }), settings(ev, on)]);
        expect(rs.map((x) => x.status)).toEqual([200, 200, 200, 200]);
        const f = await prisma.event.findUniqueOrThrow({ where: { id: ev.eventId } });
        expect([f.community && f.attendeeListMode === 'DEFAULT_LISTED', f.attendeeListDefaultSince !== null]).toEqual([f.community, f.community]);
      }
    }
  });

  it('since: rejected in review, organizer verified, then submit publishes directly: since is set', async () => {
    const org = await mkOrg(`s${randomBytes(2).toString('hex')}`, false);
    const ev = await communityEvent(org, 'SinceSubmit');
    await settings(ev, { attendeeListMode: 'DEFAULT_LISTED' }).expect(200);
    expect([await status(ev), await since(ev)]).toEqual(['SUBMITTED', null]);
    await http.post(`/v1/admin/events/${ev.eventId}/reject`).set(A).send({ reason: 'Please check the attendee list setting' }).expect(200);
    await prisma.organization.update({ where: { id: org.id }, data: { kycStatus: 'APPROVED' } });
    const t = Date.now();
    const r = await http.post(`${ev.base}/submit`).set(org.O).expect(200);
    expect(r.body.status).toBe('PUBLISHED');
    expect((await since(ev))!.getTime()).toBeGreaterThanOrEqual(t - 1000);
    const B = await consumer();
    await register(B, ev);
    expect(await listingRow(B, ev)).toMatchObject({ state: 'LISTED', source: 'DEFAULT' });
  });

  it('companies: the same groups in another order is no change (no re-review); concurrent replaces never fail', async () => {
    const ev = await communityEvent(UO, 'GroupOrder', { companiesPublic: true });
    const g1 = await prisma.eventGroup.create({ data: { eventId: ev.eventId, name: 'G1' } });
    const g2 = await prisma.eventGroup.create({ data: { eventId: ev.eventId, name: 'G2' } });
    const c = await prisma.eventCompany.create({ data: { eventId: ev.eventId, name: 'Co', groupIds: [g1.id, g2.id] } });
    let r = await companies(ev, [{ id: c.id, name: 'Co', groupIds: [g2.id, g1.id] }]).expect(200);
    expect([r.body.reReviewRequired, await status(ev)]).toEqual([false, 'PUBLISHED']);
    r = await companies(ev, [{ id: c.id, name: 'Co', groupIds: [g2.id] }]).expect(200);
    expect([r.body.reReviewRequired, await status(ev)]).toEqual([true, 'SUBMITTED']);

    const v = await communityEvent(VO, 'CompaniesRace');
    const res = await Promise.all(Array.from({ length: 6 }, (_, i) => companies(v, [{ name: `A${i}` }, { name: `B${i}` }])));
    expect(res.map((x) => x.status)).toEqual([200, 200, 200, 200, 200, 200]);
    const names = (await prisma.eventCompany.findMany({ where: { eventId: v.eventId }, orderBy: { sortOrder: 'asc' } })).map((x) => x.name);
    expect(names).toHaveLength(2);
    expect(names[0].slice(1)).toBe(names[1].slice(1));
  });

  it('settings and companies saves drop the cached public event (companies made holders-only are gone at once)', async () => {
    const ev = await communityEvent(VO, 'Cache', { companiesPublic: true });
    await companies(ev, [{ name: 'Public Co' }]).expect(200);
    const slug = (await prisma.event.findUniqueOrThrow({ where: { id: ev.eventId } })).slug;
    for (const key of [ev.eventId, slug]) expect((await http.get(`/v1/events/${key}`).expect(200)).body.companies.map((x: any) => x.name)).toEqual(['Public Co']);
    await companies(ev, [{ name: 'Renamed Co' }]).expect(200);
    for (const key of [ev.eventId, slug]) expect((await http.get(`/v1/events/${key}`).expect(200)).body.companies.map((x: any) => x.name)).toEqual(['Renamed Co']);
    await settings(ev, { companiesPublic: false }).expect(200);
    for (const key of [ev.eventId, slug]) expect((await http.get(`/v1/events/${key}`).expect(200)).body).not.toHaveProperty('companies');
  });
  it('SQL name prefilters agree with the checks in code', async () => {
    const samples = [
      '09 123 456 789', '+95 9 123-456-789', '(09) 123.456,789', '၀၉ ၁၂၃ ၄၅၆ ၇၈၉', '0912345', '12345', '123 45 6', '\t0912345678\n',
      '０９１２３４５６７８', '09​12345678', '09ဝ12345678', 'ဝဝဝဝဝဝ', 'Ko Aung 2', 'မောင်မောင်', 'ဝင်း', 'ၿ123456', 'Ü', '张伟', 'สมชาย', '  ', '...',
    ];
    for (const n of samples) {
      const [row] = await prisma.$queryRaw<{ obvious: boolean; sure: boolean }[]>`SELECT ${n} ~ ${OBVIOUS_PHONE_SQL} AS obvious, ${n} ~ ${SURE_NAME_SQL} AS sure`;
      if (row.obvious) expect([n, isPhoneLike(n)]).toEqual([n, true]);
      if (row.sure) expect([n, hasRealName(n)]).toEqual([n, true]);
    }
    // ... and they do catch the common cases
    const [r] = await prisma.$queryRaw<{ a: boolean; b: boolean; c: boolean }[]>`SELECT ${'09 123 456 789'} ~ ${OBVIOUS_PHONE_SQL} AS a, ${'၀၉ ၁၂၃ ၄၅၆ ၇၈၉'} ~ ${OBVIOUS_PHONE_SQL} AS b, ${'မောင်မောင်'} ~ ${SURE_NAME_SQL} AS c`;
    expect(r).toEqual({ a: true, b: true, c: true });
  });
  it('switching on again without a mode comes back opt-in: default rows hidden, since null, new buyers not listed; an explicit mode is kept', async () => {
    const ev = await publishedEvent(VO, 'BackOn');
    await settings(ev, { enabled: true, attendeeListMode: 'DEFAULT_LISTED' }).expect(200);
    const D = await consumer();
    const J = await consumer();
    await register(D, ev);
    await register(J, ev);
    await join(J, ev).expect(200);
    expect(await listingRow(D, ev)).toMatchObject({ state: 'LISTED', source: 'DEFAULT' });
    let r = await settings(ev, { enabled: false }).expect(200);
    expect(r.body).toMatchObject({ community: false, attendeeListMode: 'DEFAULT_LISTED' }); // the stored mode is shown to staff
    expect(await listingRow(D, ev)).toMatchObject({ state: 'LISTED', source: 'DEFAULT' }); // off keeps rows
    r = await settings(ev, { enabled: true }).expect(200);
    expect(r.body).toMatchObject({ community: true, attendeeListMode: 'OPT_IN', attendeeListDefaultSince: null });
    expect(await since(ev)).toBeNull();
    expect(await listingRow(D, ev)).toMatchObject({ state: 'HIDDEN' });
    expect(await listingRow(J, ev)).toMatchObject({ state: 'LISTED', source: 'JOINED' });
    const N = await consumer();
    await register(N, ev); // with the notice flag, but the event is opt-in now
    expect(await listingRow(N, ev)).toBeNull();
    // Off, then on with listed by default said explicitly: kept, since set now (no review for a verified organizer)
    await settings(ev, { enabled: false }).expect(200);
    const t = Date.now();
    r = await settings(ev, { enabled: true, attendeeListMode: 'DEFAULT_LISTED' }).expect(200);
    expect(r.body.attendeeListMode).toBe('DEFAULT_LISTED');
    expect((await since(ev))!.getTime()).toBeGreaterThanOrEqual(t - 1000);
    const M = await consumer();
    await register(M, ev);
    expect(await listingRow(M, ev)).toMatchObject({ state: 'LISTED', source: 'DEFAULT' });
    // Changing the mode while off is kept when switching on with that same request's mode only
    await settings(ev, { enabled: false }).expect(200);
    await settings(ev, { attendeeListMode: 'DEFAULT_LISTED' }).expect(200);
    r = await settings(ev, { enabled: true, needsLeads: true }).expect(200);
    expect(r.body.attendeeListMode).toBe('OPT_IN');
    // Unverified, published: on again explicitly as listed by default goes to review, since null until approved
    const un = await communityEvent(UO, 'BackOnReview', { attendeeListMode: 'DEFAULT_LISTED', attendeeListDefaultSince: new Date() });
    await settings(un, { enabled: false }).expect(200);
    r = await settings(un, { enabled: true, attendeeListMode: 'DEFAULT_LISTED' }).expect(200);
    expect([r.body.reReviewRequired, await status(un), await since(un)]).toEqual([true, 'SUBMITTED', null]);
  });
  // ───────────── final review fixes ─────────────

  it('profile delete keeps a reported post for moderation (deleted by the author); holders never see it', async () => {
    const ev = await communityEvent(VO, 'DelKeep', { needsLeads: true });
    const H = await consumer('Leaving Author');
    const R = await consumer();
    for (const u of [H, R]) {
      await register(u, ev);
      await join(u, ev).expect(200);
    }
    const reported = await post(H, ev, 'reported then profile deleted');
    const plain = await post(H, ev, 'plain then profile deleted');
    await http.post(`${holder(ev)}/posts/${reported}/report`).set(R.h).send({ reason: 'abuse' }).expect(200);
    await http.delete('/v1/me/profile').set(H.h).expect(204);
    const staff = (await modPosts(ev).expect(200)).body.items as any[];
    expect(staff.map((p) => p.id)).toEqual([reported]);
    expect(staff[0]).toMatchObject({ deletedByAuthor: true, reports: { count: 1, reasons: ['abuse'] } });
    const admin = (await http.get('/v1/admin/community/reports').set(A).expect(200)).body.items as any[];
    expect(admin.find((p) => p.id === reported)).toMatchObject({ deletedByAuthor: true });
    expect(await prisma.eventPost.findUnique({ where: { id: plain } })).toBeNull();
    // H joins again with a new profile: the kept post never comes back for holders
    await http.put('/v1/me/profile').set(H.h).send({ displayName: 'Back Again' }).expect(200);
    await join(H, ev).expect(200);
    expect(await holderPosts(R, ev)).toEqual([]);
    expect((await http.get(`${holder(ev)}/community`).set(R.h).expect(200)).body.counts.needs).toBe(0);
  });

  it('staff person pages: 30 a minute per staff member, 300 a day (429 VIEW_LIMIT), each view audited', async () => {
    const ev = await communityEvent(VO, 'StaffViews');
    const H = await consumer();
    await register(H, ev);
    await join(H, ev).expect(200);
    const one = () => http.get(`${ev.base}/community/attendees/${H.id}`);
    await one().set(VO.O).expect(200);
    const views = await prisma.auditLog.findMany({ where: { action: 'community.person.view', entityId: ev.eventId } });
    expect(views.map((a) => (a.data as any).userId)).toEqual([H.id]);
    const [row] = await prisma.communityDailyCounter.findMany({ where: { key: { startsWith: `staffview:${ev.eventId}:` } } });
    expect(row.count).toBe(1);
    expect(row.key).not.toContain(H.id);
    await prisma.communityDailyCounter.update({ where: { key_day: { key: row.key, day: row.day } }, data: { count: 300 } });
    const r = await one().set(VO.O).expect(429);
    expect(r.body.reasonCode).toBe('VIEW_LIMIT');
    await one().set(VO.M).expect(200); // another staff member has their own budget
    process.env.THROTTLE_INTERNAL = 'true';
    try {
      const M2 = VO.M;
      for (let i = 0; i < 30; i++) await one().set(M2).expect(200); // (the view above was not counted: local calls are only limited with THROTTLE_INTERNAL)
      await one().set(M2).expect(429);
      await staffList(ev, '', M2).expect(200); // other routes have their own limits
    } finally {
      delete process.env.THROTTLE_INTERNAL;
    }
  });

  it('holder person pages: 300 a day per viewer per event (429 VIEW_LIMIT), only a count is kept', async () => {
    const ev = await communityEvent(VO, 'HolderViews');
    const [H, V, W] = [await consumer(), await consumer(), await consumer()];
    for (const u of [H, V, W]) {
      await register(u, ev);
      await join(u, ev).expect(200);
    }
    await http.get(`${holder(ev)}/attendees/${H.id}`).set(V.h).expect(200);
    const rows = await prisma.communityDailyCounter.findMany({ where: { key: { startsWith: `view:${ev.eventId}:` } } });
    expect(rows.map((x) => [x.key, x.count])).toEqual([[`view:${ev.eventId}:${V.id}`, 1]]);
    await prisma.communityDailyCounter.update({ where: { key_day: { key: rows[0].key, day: rows[0].day } }, data: { count: 300 } });
    const r = await http.get(`${holder(ev)}/attendees/${H.id}`).set(V.h).expect(429);
    expect(r.body).toMatchObject({ reasonCode: 'VIEW_LIMIT' });
    expect(r.headers['cache-control']).toBe('private, no-store');
    await http.get(`${holder(ev)}/attendees/${H.id}`).set(W.h).expect(200);
    await http.get(`${holder(ev)}/attendees`).set(V.h).expect(200); // the list is not capped
  });

  it('per-IP backstop is 100× the per-person limit: 11 people behind one address are not blocked', async () => {
    const ev = await communityEvent(VO, 'Venue');
    const people: U[] = [];
    for (let i = 0; i < 11; i++) {
      const u = await consumer();
      await register(u, ev);
      people.push(u);
    }
    process.env.THROTTLE_INTERNAL = 'true';
    try {
      // 11 × 60 = 660 reads of GET community from one address (the old 10× backstop was 600)
      for (const u of people) for (let i = 0; i < 60; i++) await http.get(`${holder(ev)}/community`).set(u.h).expect(200);
      await http.get(`${holder(ev)}/community`).set(people[0].h).expect(429); // the person's own limit still holds
    } finally {
      delete process.env.THROTTLE_INTERNAL;
    }
  });

  it('admin clear can reset the display name: unlisted everywhere until a new name, audited', async () => {
    const ev = await communityEvent(VO, 'NameClear');
    const H = await consumer('Fake Official Name');
    const V = await consumer();
    for (const u of [H, V]) {
      await register(u, ev);
      await join(u, ev).expect(200);
    }
    expect((await holderList(V, ev)).sort()).toEqual([H.id, V.id].sort());
    const r = await http.post(`/v1/admin/community/profiles/${H.id}/clear`).set(A).send({ name: true }).expect(200);
    expect(r.body.name).toBe('');
    expect((await prisma.user.findUniqueOrThrow({ where: { id: H.id } })).displayName).toBeNull();
    expect(await holderList(V, ev)).toEqual([V.id]);
    expect((await join(H, ev, true).expect(400)).body.reasonCode).toBe('NAME_REQUIRED');
    const audit = await prisma.auditLog.findFirstOrThrow({ where: { action: 'community.profile.clear', entityId: H.id } });
    expect(audit.data).toEqual({ photo: false, text: false, name: true });
    await http.put('/v1/me/profile').set(H.h).send({ displayName: 'Real Name' }).expect(200);
    expect((await holderList(V, ev)).sort()).toEqual([H.id, V.id].sort()); // their LISTED row shows them again
  });

  it('posts and reasons: no control or invisible characters (line breaks fine); 20 new posts a day (429 POST_LIMIT_DAY)', async () => {
    const ev = await communityEvent(VO, 'PostText', { needsLeads: true });
    const H = await consumer();
    const R = await consumer();
    for (const u of [H, R]) {
      await register(u, ev);
      await join(u, ev).expect(200);
    }
    for (const body of ['abc‮def', 'zero​width', 'nul\u0000x', 'tab\tx', 'bell\u0007']) {
      const res = await http.post(`${holder(ev)}/posts`).set(H.h).send({ kind: 'NEED', body });
      expect([JSON.stringify(body), res.status]).toEqual([JSON.stringify(body), 400]);
    }
    const ok = await http.post(`${holder(ev)}/posts`).set(H.h).send({ kind: 'NEED', body: 'line one\r\nline two\nမြန်မာ' }).expect(201);
    expect(ok.body.body).toBe('line one\nline two\nမြန်မာ');
    for (const reason of ['x‮y', 'a​b']) await http.post(`${holder(ev)}/posts/${ok.body.id}/report`).set(R.h).send({ reason }).expect(400);
    await http.post(`${holder(ev)}/posts/${ok.body.id}/report`).set(R.h).send({ reason: 'spam\nagain' }).expect(200);
    // Daily cap: counted only when a post is made
    const key = `post:${ev.eventId}:${H.id}`;
    expect((await prisma.communityDailyCounter.findMany({ where: { key } })).map((x) => x.count)).toEqual([1]);
    const [row] = await prisma.communityDailyCounter.findMany({ where: { key } });
    await prisma.communityDailyCounter.update({ where: { key_day: { key, day: row.day } }, data: { count: 20 } });
    await http.delete(`${holder(ev)}/posts/${ok.body.id}`).set(H.h).expect(204); // deleting does not give one back
    const res = await http.post(`${holder(ev)}/posts`).set(H.h).send({ kind: 'OFFER', body: 'one more' }).expect(429);
    expect(res.body.reasonCode).toBe('POST_LIMIT_DAY');
    expect((await prisma.communityDailyCounter.findMany({ where: { key } })).map((x) => x.count)).toEqual([20]); // rolled back
    await http.post(`${holder(ev)}/posts`).set(R.h).send({ kind: 'OFFER', body: 'other person' }).expect(201);
  });

  it('the first report of a post notifies the owners and managers once (inbox, organizer audience, no SMS)', async () => {
    const ev = await communityEvent(VO, 'ReportNotice', { needsLeads: true });
    const H = await consumer();
    const [R1, R2] = [await consumer(), await consumer()];
    for (const u of [H, R1, R2]) {
      await register(u, ev);
      await join(u, ev).expect(200);
    }
    const P = await post(H, ev, 'to be reported');
    const members = await prisma.organizationMember.findMany({ where: { organizationId: VO.id } });
    const sms = await prisma.smsLog.count();
    await http.post(`${holder(ev)}/posts/${P}/report`).set(R1.h).send({ reason: 'secret reason' }).expect(200);
    await http.post(`${holder(ev)}/posts/${P}/report`).set(R2.h).send({}).expect(200);
    await notify.idle();
    const notes = await prisma.notification.findMany({ where: { eventId: ev.eventId, kind: 'org_post_reported' } });
    const byRole = (role: string) => members.filter((m) => m.role === role).map((m) => m.userId).sort();
    expect(notes.map((n) => n.userId).sort()).toEqual([...byRole('ORG_OWNER'), ...byRole('ORG_MANAGER')].sort());
    expect(notes.every((n) => n.audience === 'organizer')).toBe(true);
    for (const n of notes) for (const s of ['to be reported', 'secret reason', H.id, R1.id]) expect(JSON.stringify(n)).not.toContain(s);
    expect(await prisma.smsLog.count()).toBe(sms);
    // A second post's first report notifies again
    const P2 = await post(H, ev, 'another');
    await http.post(`${holder(ev)}/posts/${P2}/report`).set(R1.h).send({}).expect(200);
    await notify.idle();
    expect(await prisma.notification.count({ where: { eventId: ev.eventId, kind: 'org_post_reported' } })).toBe(notes.length * 2);
  });
});
