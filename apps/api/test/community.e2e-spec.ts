/**
 * Event community, task 2: the ticket-holder side over HTTP against a real PostgreSQL. The public event detail
 * additions, /v1/me/events/:eventId/{community,listing,attendees,posts}, the listed-by-default hook and the
 * visibility rules (listing + usable ticket + time window, computed at read time). The photo store is in memory.
 * Skipped when DATABASE_URL is not set.
 */
import { INestApplication, ValidationPipe } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import { randomBytes, randomInt, randomUUID } from 'crypto';
import request from 'supertest';
import { AppModule } from '../src/app.module';
import { AuthService } from '../src/modules/auth/auth.service';
import { listByDefaultIfDue } from '../src/modules/community/listing';
import { ProfilePhotoStore, StoredPhoto } from '../src/modules/community/photo-store';
import { NotifyService } from '../src/modules/notifications/notify.service';
import { PrismaService } from '../src/modules/prisma/prisma.service';

const run = process.env.DATABASE_URL ? describe : describe.skip;
jest.setTimeout(180_000);

class MemoryPhotoStore extends ProfilePhotoStore {
  files = new Map<string, StoredPhoto>();
  private n = 0;
  async put(buf: Buffer, mime: string) {
    const key = `test/private/profile-photos/${++this.n}-${randomBytes(4).toString('hex')}`;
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

// A valid 1×1 PNG (the argument only names the upload)
const png = (_name = 'a') => Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==', 'base64');
const PERSON_KEYS = ['userId', 'name', 'company', 'jobTitle', 'headline', 'photoUrl', 'listedByDefault'];
const COMMUNITY_KEYS = ['listing', 'canJoin', 'attendeeListMode', 'needsLeads', 'companiesPublic', 'readable', 'postingOpen', 'counts', 'myOpenPosts', 'companies'];
const COMPANY_KEYS = ['id', 'name', 'nameMy', 'logoKey', 'logoUrl', 'description', 'descriptionMy', 'website', 'label', 'labelMy', 'groupIds'];
const NOTICE = 'This event lists attendees by name to other attendees. You can hide yourself at any time.';

run('Community: holder side', () => {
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
  const tokenOf = (url: string) => new URL(url).searchParams.get('t')!;
  const pathOf = (url: string) => new URL(url).pathname;

  let A: Record<string, string>, O: Record<string, string>, orgId: string;
  type Ev = { eventId: string; ttId: string; paidId: string };
  async function publishedEvent(name: string, community: object | null = { community: true }): Promise<Ev> {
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
    const eventId = ev.body.id as string;
    const mk = async (n: string, priceMmk: number) => (await http.post(`/v1/organizations/${orgId}/events/${eventId}/ticket-types`).set(O).send({ name: n, priceMmk, quota: 200, maxPerOrder: 4 }).expect(201)).body.id as string;
    const ttId = await mk('Free', 0);
    const paidId = await mk('Paid', 10_000);
    await http.post(`/v1/organizations/${orgId}/events/${eventId}/submit`).set(O).expect(200);
    await http.post(`/v1/admin/events/${eventId}/approve`).set(A).expect(200);
    if (community) await prisma.event.update({ where: { id: eventId }, data: community });
    return { eventId, ttId, paidId };
  }
  const register = async (u: U, ev: Ev, quantity = 1) =>
    (await http.post(`/v1/events/${ev.eventId}/registrations`).set(u.h).send({ ticketTypeId: ev.ttId, quantity }).expect(201)).body as { orderId: string; ticketIds: string[] };
  const order = async (u: U, ev: Ev) => (await http.post(`/v1/events/${ev.eventId}/orders`).set(u.h).send({ items: [{ ticketTypeId: ev.paidId, quantity: 1 }] }).expect(201)).body;
  const pay = async (u: U, orderId: string) => {
    const p = await http.post(`/v1/orders/${orderId}/pay`).set(u.h).send({ provider: 'MOCK' }).expect(200);
    const url = p.body.payment.action.url as string;
    await http.post(`${pathOf(url)}/pay`).type('form').send({ t: tokenOf(url) }).expect(201);
    expect((await http.get(`/v1/orders/${orderId}`).set(u.h).expect(200)).body.status).toBe('PAID');
  };
  const base = (ev: Ev) => `/v1/me/events/${ev.eventId}`;
  const community = (u: U, ev: Ev) => http.get(`${base(ev)}/community`).set(u.h);
  const listing = (u: U, ev: Ev, listed: boolean) => http.put(`${base(ev)}/listing`).set(u.h).send({ listed });
  const attendees = (u: U, ev: Ev, qs = '') => http.get(`${base(ev)}/attendees${qs}`).set(u.h);
  const person = (u: U, ev: Ev, id: string) => http.get(`${base(ev)}/attendees/${id}`).set(u.h);
  const photo = (u: U, ev: Ev, id: string) => http.get(`${base(ev)}/attendees/${id}/photo`).set(u.h);
  const posts = (u: U, ev: Ev, qs = '') => http.get(`${base(ev)}/posts${qs}`).set(u.h);
  const post = (u: U, ev: Ev, body: string, kind = 'NEED') => http.post(`${base(ev)}/posts`).set(u.h).send({ kind, body });
  const ids = (r: { body: { items: { userId: string }[] } }) => r.body.items.map((p) => p.userId);
  const listingRow = (u: U, ev: Ev) => prisma.eventAttendeeListing.findUnique({ where: { eventId_userId: { eventId: ev.eventId, userId: u.id } } });
  const inboxBody = async (u: U, eventId: string) => {
    await notify.idle();
    return prisma.notification.findFirst({ where: { userId: u.id, eventId, kind: 'ticket_confirmed' }, orderBy: { createdAt: 'desc' } });
  };

  beforeAll(async () => {
    process.env.JWT_ACCESS_SECRET ??= 'e2e-secret';
    process.env.OTP_DEV_ECHO = 'true';
    process.env.PAYMENTS_MOCK = 'true';
    process.env.PUBLIC_API_URL ??= 'https://api.example';
    process.env.SETTINGS_KEY ??= randomBytes(32).toString('base64');
    const mod = await Test.createTestingModule({ imports: [AppModule] }).overrideProvider(ProfilePhotoStore).useValue(store).compile();
    app = mod.createNestApplication();
    app.setGlobalPrefix('v1', { exclude: ['healthz', 'readyz'] });
    app.useGlobalPipes(new ValidationPipe({ whitelist: true, transform: true }));
    await app.init();
    http = new Proxy({} as ReturnType<typeof request>, { get: (_t, m: string) => (request(app.getHttpServer()) as any)[m] });
    prisma = app.get(PrismaService);
    notify = app.get(NotifyService);

    const adm = await app.get(AuthService).createInvitation({ email: `adm-cm-${tag}@e2e.test`, platformRole: 'PLATFORM_ADMIN' });
    A = await acceptInvite(adm.url);
    const org = await http.post('/v1/admin/organizations').set(A).send({ name: `CM Org ${tag}`, slug: `cm-${tag}`, ownerEmail: `own-cm-${tag}@e2e.test` }).expect(201);
    orgId = org.body.organization.id;
    O = await acceptInvite(org.body.inviteUrl);
  });
  afterAll(async () => {
    await notify?.idle();
    await app?.close();
  });

  it('switch off: the detail adds only community: false; holder endpoints 404 COMMUNITY_OFF; inbox unchanged', async () => {
    const ev = await publishedEvent('Off', null);
    await prisma.event.update({ where: { id: ev.eventId }, data: { attendeeListMode: 'DEFAULT_LISTED', attendeeListDefaultSince: new Date(Date.now() - 60e3), companiesPublic: true, needsLeads: true } });
    await prisma.eventCompany.create({ data: { eventId: ev.eventId, name: 'Hidden Co' } });
    for (const body of [(await http.get(`/v1/events/${ev.eventId}`).expect(200)).body, (await http.get(`/v1/organizations/${orgId}/events/${ev.eventId}`).set(O).expect(200)).body]) {
      expect(body.community).toBe(false);
      for (const k of ['attendeeListMode', 'needsLeads', 'companiesPublic', 'companies', 'attendeeListDefaultSince']) expect(body).not.toHaveProperty(k);
      expect(Object.keys(body).indexOf('community')).toBe(Object.keys(body).indexOf('conferenceGuide') + 1);
    }
    const H = await consumer();
    await register(H, ev);
    expect(await listingRow(H, ev)).toBeNull(); // no default listing while off
    expect((await inboxBody(H, ev.eventId))!.body).not.toContain(NOTICE);
    for (const r of [community(H, ev), listing(H, ev, true), attendees(H, ev), person(H, ev, H.id), photo(H, ev, H.id), posts(H, ev), post(H, ev, 'hello')]) {
      const res = await r;
      expect(res.status).toBe(404);
      expect(res.body.reasonCode).toBe('COMMUNITY_OFF');
    }
    expect(await listingRow(H, ev)).toBeNull();
  });

  it('detail when on: settings, companies only when public; staff always, plus attendeeListDefaultSince', async () => {
    const ev = await publishedEvent('On', { community: true, needsLeads: true });
    const c = await prisma.eventCompany.create({ data: { eventId: ev.eventId, name: 'Acme', nameMy: 'အက်မီ', logoKey: 'events/logo.png', website: 'https://acme.example', label: 'Gold', sortOrder: 1 } });
    const pub = async () => (await http.get(`/v1/events/${ev.eventId}`).expect(200)).body;
    const org = async () => (await http.get(`/v1/organizations/${orgId}/events/${ev.eventId}`).set(O).expect(200)).body;
    let p = await pub();
    expect(p).toMatchObject({ community: true, attendeeListMode: 'OPT_IN', needsLeads: true, companiesPublic: false });
    expect(p).not.toHaveProperty('companies');
    expect(p).not.toHaveProperty('attendeeListDefaultSince');
    const keys = Object.keys(p);
    expect(keys.slice(keys.indexOf('community'), keys.indexOf('community') + 4)).toEqual(['community', 'attendeeListMode', 'needsLeads', 'companiesPublic']);
    const o = await org();
    expect(o.companies.map((x: any) => x.id)).toEqual([c.id]);
    expect(Object.keys(o.companies[0])).toEqual(COMPANY_KEYS);
    expect(o).toHaveProperty('attendeeListDefaultSince', null);
    await prisma.event.update({ where: { id: ev.eventId }, data: { companiesPublic: true } });
    await new Promise((r) => setTimeout(r, 1100)); // past the public micro-cache
    p = await pub();
    expect(p.companies).toHaveLength(1);
    expect(p.companies[0]).toMatchObject({ name: 'Acme', nameMy: 'အက်မီ', logoKey: 'events/logo.png', website: 'https://acme.example', label: 'Gold', groupIds: [] });
    expect(typeof p.companies[0].logoUrl).toBe('string');
  });

  it('no person or post in the public detail (or its cache)', async () => {
    const ev = await publishedEvent('Pub', { community: true, needsLeads: true, companiesPublic: true });
    const H = await consumer('Secret Person Name');
    await http.put('/v1/me/profile').set(H.h).send({ company: 'SecretCo', showCompany: true }).expect(200);
    await register(H, ev);
    await listing(H, ev, true).expect(200);
    await post(H, ev, 'a secret post body').expect(201);
    for (let i = 0; i < 2; i++) {
      const text = JSON.stringify((await http.get(`/v1/events/${ev.eventId}`).expect(200)).body);
      for (const s of ['Secret Person Name', 'SecretCo', 'a secret post body', H.id, H.phone.slice(-9)]) expect(text).not.toContain(s);
      const list = JSON.stringify((await http.get(`/v1/events?q=${encodeURIComponent(`Pub ${tag}`)}`).expect(200)).body);
      for (const s of ['Secret Person Name', 'a secret post body', H.id]) expect(list).not.toContain(s);
    }
  });

  it('access: signed out 401, unknown event 404, no usable ticket 403 on every holder endpoint', async () => {
    const ev = await publishedEvent('Access', { community: true, needsLeads: true });
    const H = await consumer();
    await register(H, ev);
    await listing(H, ev, true).expect(200);
    const P = (await post(H, ev, 'x').expect(201)).body;
    const N = await consumer();
    const routes = (e: string): [string, string, object?][] => [
      ['get', `/v1/me/events/${e}/community`],
      ['put', `/v1/me/events/${e}/listing`, { listed: true }],
      ['get', `/v1/me/events/${e}/attendees`],
      ['get', `/v1/me/events/${e}/attendees/${H.id}`],
      ['get', `/v1/me/events/${e}/attendees/${H.id}/photo`],
      ['get', `/v1/me/events/${e}/posts`],
      ['post', `/v1/me/events/${e}/posts`, { kind: 'NEED', body: 'hi' }],
      ['delete', `/v1/me/events/${e}/posts/${P.id}`],
      ['post', `/v1/me/events/${e}/posts/${P.id}/report`, {}],
    ];
    for (const [m, path, body] of routes(ev.eventId)) {
      await (http as any)[m](path).send(body ?? {}).expect(401);
      const r = await (http as any)[m](path).set(N.h).send(body ?? {});
      expect([path, r.status]).toEqual([path, 403]);
      expect(r.headers['cache-control']).toBe('private, no-store');
    }
    for (const [m, path, body] of routes(randomUUID())) await (http as any)[m](path).set(H.h).send(body ?? {}).expect(404);
    expect(await listingRow(N, ev)).toBeNull();
    // A ticket of another event is not a ticket of this one
    const other = await publishedEvent('Access2');
    await register(N, other);
    await community(N, ev).expect(403);
  });

  it('join / hide / re-join; a name is needed; REMOVED cannot re-join; hiding works when closed', async () => {
    const ev = await publishedEvent('Join', { community: true });
    const H = await consumer('Ma Hla');
    const V = await consumer();
    await register(H, ev);
    await register(V, ev);
    let r = await community(H, ev).expect(200);
    expect(r.headers['cache-control']).toBe('private, no-store');
    expect(Object.keys(r.body)).toEqual(COMMUNITY_KEYS);
    expect(r.body).toMatchObject({ listing: { state: 'NONE', source: null }, canJoin: true, attendeeListMode: 'OPT_IN', needsLeads: false, readable: true, postingOpen: true, counts: { people: 0, needs: 0, offers: 0 }, myOpenPosts: 0, companies: [] });
    expect(ids(await attendees(V, ev).expect(200))).toEqual([]);

    r = await listing(H, ev, true).expect(200);
    expect(r.body.listing).toEqual({ state: 'LISTED', source: 'JOINED' });
    expect(r.body.counts.people).toBe(1);
    expect(ids(await attendees(V, ev).expect(200))).toEqual([H.id]);

    r = await listing(H, ev, false).expect(200);
    expect(r.body.listing).toEqual({ state: 'HIDDEN', source: 'JOINED' });
    expect(r.body.canJoin).toBe(true);
    expect(ids(await attendees(V, ev).expect(200))).toEqual([]);
    await person(V, ev, H.id).expect(404);

    await listing(H, ev, true).expect(200);
    expect(ids(await attendees(V, ev).expect(200))).toEqual([H.id]);

    // No name, or a whitespace-only name (set outside My profile): cannot join, and a LISTED row shows nothing
    const X = await consumer(null);
    await register(X, ev);
    r = await listing(X, ev, true).expect(400);
    expect(r.body.reasonCode).toBe('NAME_REQUIRED');
    expect(await listingRow(X, ev)).toBeNull();
    await prisma.user.update({ where: { id: X.id }, data: { displayName: '  \t ' } });
    expect((await listing(X, ev, true).expect(400)).body.reasonCode).toBe('NAME_REQUIRED');
    await prisma.eventAttendeeListing.create({ data: { eventId: ev.eventId, userId: X.id, state: 'LISTED', source: 'JOINED' } });
    expect(ids(await attendees(V, ev).expect(200))).toEqual([H.id]);
    await person(V, ev, X.id).expect(404);
    expect((await community(V, ev).expect(200)).body.counts.people).toBe(1);

    // Removed by the organizer: 403 on join, hide changes nothing
    await prisma.eventAttendeeListing.update({ where: { eventId_userId: { eventId: ev.eventId, userId: H.id } }, data: { state: 'REMOVED' } });
    expect((await listing(H, ev, true).expect(403)).body.listing).toBeUndefined();
    r = await listing(H, ev, false).expect(200);
    expect(r.body.listing.state).toBe('REMOVED');
    expect(r.body.canJoin).toBe(false);
    expect((await listingRow(H, ev))!.state).toBe('REMOVED');

    // Closed (7 days after the end): reads 410, hiding still works, joining does not
    const W = await consumer();
    await register(W, ev);
    await listing(W, ev, true).expect(200);
    await prisma.event.update({ where: { id: ev.eventId }, data: { startsAt: new Date(Date.now() - 9 * 86400e3), endsAt: new Date(Date.now() - 8 * 86400e3) } });
    r = await community(V, ev).expect(200);
    expect(r.body).toMatchObject({ readable: false, postingOpen: false, canJoin: false });
    for (const res of [await attendees(V, ev), await person(V, ev, W.id), await photo(V, ev, W.id), await posts(V, ev)]) {
      expect(res.status).toBe(410);
      expect(res.body.reasonCode).toBe('COMMUNITY_CLOSED');
    }
    expect((await listing(W, ev, false).expect(200)).body.listing.state).toBe('HIDDEN');
    expect((await listing(W, ev, true).expect(410)).body.reasonCode).toBe('COMMUNITY_CLOSED');
  });

  it('a cancelled event closes at once', async () => {
    const ev = await publishedEvent('Cancel', { community: true, needsLeads: true });
    const H = await consumer();
    await register(H, ev);
    await listing(H, ev, true).expect(200);
    await prisma.event.update({ where: { id: ev.eventId }, data: { status: 'CANCELLED' } });
    expect((await attendees(H, ev).expect(410)).body.reasonCode).toBe('COMMUNITY_CLOSED');
    expect((await post(H, ev, 'late').expect(409)).body.reasonCode).toBe('POSTING_CLOSED');
  });

  it('default listing only for told self-buyers', async () => {
    const ev = await publishedEvent('Default', { community: true });
    // Before the switch: a free registration and a paid order made before (paid after)
    const before = await consumer();
    await register(before, ev);
    const late = await consumer();
    const lateOrder = await order(late, ev);
    const hidden = await consumer();
    const removed = await consumer();
    await new Promise((r) => setTimeout(r, 20));
    await prisma.event.update({ where: { id: ev.eventId }, data: { attendeeListMode: 'DEFAULT_LISTED', attendeeListDefaultSince: new Date() } });
    await new Promise((r) => setTimeout(r, 20));
    await pay(late, lateOrder.id);
    expect(await listingRow(before, ev)).toBeNull();
    expect(await listingRow(late, ev)).toBeNull();

    // After the switch: free registration and paid checkout are listed by default, and told so in the inbox
    const free = await consumer('Free Buyer');
    await register(free, ev);
    expect(await listingRow(free, ev)).toMatchObject({ state: 'LISTED', source: 'DEFAULT' });
    const inbox = (await inboxBody(free, ev.eventId))!;
    expect(inbox.body).toContain(NOTICE);
    expect(inbox.bodyMy).toContain('ဖျောက်');
    const paid = await consumer('Paid Buyer');
    await pay(paid, (await order(paid, ev)).id);
    expect(await listingRow(paid, ev)).toMatchObject({ state: 'LISTED', source: 'DEFAULT' });
    const V = await consumer();
    await register(V, ev);
    const list = await attendees(V, ev).expect(200);
    expect(ids(list).sort()).toEqual([free.id, paid.id, V.id].sort());
    expect(list.body.items.find((p: any) => p.userId === free.id).listedByDefault).toBe(true);

    // No name (or whitespace) → no listing at all, not one that appears later
    const noName = await consumer(null);
    await register(noName, ev);
    expect(await listingRow(noName, ev)).toBeNull();
    const blank = await consumer(null);
    await prisma.user.update({ where: { id: blank.id }, data: { displayName: '   ' } });
    await register(blank, ev);
    expect(await listingRow(blank, ev)).toBeNull();

    // Existing rows are never changed: HIDDEN and REMOVED stay
    await prisma.eventAttendeeListing.create({ data: { eventId: ev.eventId, userId: hidden.id, state: 'HIDDEN', source: 'JOINED' } });
    await prisma.eventAttendeeListing.create({ data: { eventId: ev.eventId, userId: removed.id, state: 'REMOVED', source: 'JOINED' } });
    await register(hidden, ev);
    await register(removed, ev);
    expect(await listingRow(hidden, ev)).toMatchObject({ state: 'HIDDEN', source: 'JOINED' });
    expect(await listingRow(removed, ev)).toMatchObject({ state: 'REMOVED', source: 'JOINED' });

    // Transfer: the recipient never saw the notice
    const giver = await consumer();
    const t = await register(giver, ev);
    const recipient = await consumer('Recipient');
    await http.post(`/v1/me/tickets/${t.ticketIds[0]}/transfer`).set(giver.h).send({ phone: recipient.local }).expect(200);
    expect(await listingRow(recipient, ev)).toBeNull();

    // Guest tickets (COMP orders) are never listed by default, even through the hook
    const guest = await consumer('Guest');
    const comp = await prisma.order.create({ data: { userId: guest.id, eventId: ev.eventId, status: 'CONFIRMED', channel: 'COMP', subtotalMmk: 0n, totalMmk: 0n, items: { create: { ticketTypeId: ev.ttId, quantity: 1, unitPriceMmk: 0n } } } });
    await prisma.ticket.create({ data: { orderId: comp.id, ticketTypeId: ev.ttId, holderUserId: guest.id, isComplimentary: true } });
    await prisma.$transaction((tx) => listByDefaultIfDue(tx, comp.id));
    expect(await listingRow(guest, ev)).toBeNull();

    // Opt-in event: never by default, and no notice
    const opt = await publishedEvent('OptIn', { community: true });
    const o1 = await consumer();
    await register(o1, opt);
    expect(await listingRow(o1, opt)).toBeNull();
    expect((await inboxBody(o1, opt.eventId))!.body).not.toContain(NOTICE);
  });

  it('losing the ticket hides the person, posts and photo at once (refund, void, transfer)', async () => {
    const ev = await publishedEvent('Lose', { community: true, needsLeads: true });
    const V = await consumer();
    await register(V, ev);
    const people: Record<string, U> = {};
    for (const k of ['refund', 'void', 'transfer']) {
      const u = await consumer(`Lose ${k}`);
      await http.put('/v1/me/profile/photo').set(u.h).attach('file', png(k), { filename: 'p.png', contentType: 'image/png' }).expect(200);
      await http.put('/v1/me/profile').set(u.h).send({ showPhoto: true }).expect(200);
      people[k] = u;
    }
    const paidOrder = await order(people.refund, ev);
    await pay(people.refund, paidOrder.id);
    const voidT = await register(people.void, ev);
    const transferT = await register(people.transfer, ev);
    for (const u of Object.values(people)) {
      await listing(u, ev, true).expect(200);
      await post(u, ev, `post by ${u.name}`).expect(201);
    }
    expect(ids(await attendees(V, ev)).length).toBe(3);
    expect((await posts(V, ev).expect(200)).body.items).toHaveLength(3);
    for (const u of Object.values(people)) {
      const r = await photo(V, ev, u.id).expect(200);
      expect(r.headers['cache-control']).toBe('private, no-store');
    }

    await http.post(`/v1/admin/finance/orders/${paidOrder.id}/refund`).set(A).send({ reason: 'Buyer request' }).expect(200);
    await http.post(`/v1/me/tickets/${voidT.ticketIds[0]}/cancel`).set(people.void.h).expect(200);
    const R = await consumer();
    await http.post(`/v1/me/tickets/${transferT.ticketIds[0]}/transfer`).set(people.transfer.h).send({ phone: R.local }).expect(200);

    expect(ids(await attendees(V, ev).expect(200))).toEqual([]);
    expect((await posts(V, ev).expect(200)).body.items).toEqual([]);
    expect((await community(V, ev).expect(200)).body.counts).toEqual({ people: 0, needs: 0, offers: 0 });
    for (const u of Object.values(people)) {
      await person(V, ev, u.id).expect(404);
      await photo(V, ev, u.id).expect(404);
    }
    // The new holder of the transferred ticket can read, but is not listed
    expect(ids(await attendees(R, ev).expect(200))).toEqual([]);
  });

  it('hidden fields and the account phone are in no holder response; contacts only on the person endpoint', async () => {
    const ev = await publishedEvent('Fields', { community: true, needsLeads: true });
    const H = await consumer('Ko Fields');
    const V = await consumer('Viewer');
    await http
      .put('/v1/me/profile')
      .set(H.h)
      .send({
        company: 'HiddenCompany',
        jobTitle: 'HiddenTitle',
        headline: 'HiddenHeadline',
        contacts: [
          { kind: 'EMAIL', value: 'shown@example.com', label: 'Work', show: true },
          { kind: 'PHONE', value: '+95 9 555 000 111', label: 'HiddenLabel', show: false },
        ],
      })
      .expect(200);
    await http.put('/v1/me/profile/photo').set(H.h).attach('file', png('h'), { filename: 'p.png', contentType: 'image/png' }).expect(200);
    for (const u of [H, V]) {
      await register(u, ev);
      await listing(u, ev, true).expect(200);
    }
    await post(H, ev, 'need a ride').expect(201);
    const all = [await community(H, ev), await community(V, ev), await attendees(V, ev), await attendees(V, ev, '?q=Ko'), await person(V, ev, H.id), await person(H, ev, H.id), await posts(V, ev), await listing(H, ev, true)];
    for (const r of all) {
      expect(r.status).toBe(200);
      expect(r.headers['cache-control']).toBe('private, no-store');
      const text = JSON.stringify(r.body);
      for (const s of ['HiddenCompany', 'HiddenTitle', 'HiddenHeadline', 'HiddenLabel', '555 000 111', H.phone, H.phone.slice(-9), V.phone.slice(-9), H.local]) expect(text).not.toContain(s);
    }
    const list = (await attendees(V, ev)).body.items.find((p: any) => p.userId === H.id);
    expect(Object.keys(list)).toEqual(PERSON_KEYS);
    expect(list).toEqual({ userId: H.id, name: 'Ko Fields', company: null, jobTitle: null, headline: null, photoUrl: null, listedByDefault: false });
    expect(JSON.stringify((await attendees(V, ev)).body)).not.toContain('shown@example.com');
    expect(JSON.stringify((await posts(V, ev)).body)).not.toContain('shown@example.com');
    const p = (await person(V, ev, H.id).expect(200)).body;
    expect(p).toEqual({ ...list, contacts: [{ kind: 'EMAIL', value: 'shown@example.com', label: 'Work' }] });
    // A photo that is not shown: no photo url and 404 for others
    await photo(V, ev, H.id).expect(404);

    // Shown fields appear once marked
    await http.put('/v1/me/profile').set(H.h).send({ showCompany: true, showJobTitle: true, showHeadline: true, showPhoto: true }).expect(200);
    const shown = (await person(V, ev, H.id).expect(200)).body;
    expect(shown).toMatchObject({ company: 'HiddenCompany', jobTitle: 'HiddenTitle', headline: 'HiddenHeadline' });
    expect(shown.photoUrl).toMatch(new RegExp(`^/v1/me/events/${ev.eventId}/attendees/${H.id}/photo\\?v=\\d+$`));
  });

  it('search never matches a hidden field', async () => {
    const ev = await publishedEvent('Search', { community: true });
    const H = await consumer('Daw Search');
    const S = await consumer('Shown Co Person');
    const V = await consumer();
    await http.put('/v1/me/profile').set(H.h).send({ company: 'Zebracorp', jobTitle: 'Llamatitle', headline: 'Yakline', contacts: [{ kind: 'EMAIL', value: 'quokka@example.com', show: true }] }).expect(200);
    await http.put('/v1/me/profile').set(S.h).send({ company: 'Okapi Ltd', showCompany: true, jobTitle: 'Narwhal', showJobTitle: true }).expect(200);
    for (const u of [H, S, V]) await register(u, ev);
    for (const u of [H, S]) await listing(u, ev, true).expect(200);
    const q = async (s: string) => ids(await attendees(V, ev, `?q=${encodeURIComponent(s)}`).expect(200));
    expect(await q('zebra')).toEqual([]);
    expect(await q('llama')).toEqual([]);
    expect(await q('yak')).toEqual([]);
    expect(await q('quokka')).toEqual([]);
    expect(await q(H.phone.slice(-6))).toEqual([]);
    expect(await q('narwhal')).toEqual([]); // job title is not searched
    expect(await q('okapi')).toEqual([S.id]);
    expect(await q('daw sea')).toEqual([H.id]);
    expect(await q('%')).toEqual([]);
  });

  it('attendee list: 50 a page by name, cursor', async () => {
    const ev = await publishedEvent('Pages', { community: true });
    const V = await consumer();
    await register(V, ev);
    const names = Array.from({ length: 53 }, (_, i) => `P${String(i).padStart(3, '0')} ${tag}`);
    const order0 = await prisma.order.create({ data: { userId: V.id, eventId: ev.eventId, status: 'CONFIRMED', subtotalMmk: 0n, totalMmk: 0n, items: { create: { ticketTypeId: ev.ttId, quantity: 53, unitPriceMmk: 0n } } } });
    const users = [];
    for (const n of names.slice().reverse()) {
      const u = await prisma.user.create({ data: { displayName: n } });
      await prisma.ticket.create({ data: { orderId: order0.id, ticketTypeId: ev.ttId, holderUserId: u.id } });
      await prisma.eventAttendeeListing.create({ data: { eventId: ev.eventId, userId: u.id, state: 'LISTED', source: 'JOINED' } });
      users.push(u);
    }
    const p1 = (await attendees(V, ev).expect(200)).body;
    expect(p1.items).toHaveLength(50);
    expect(p1.items.map((x: any) => x.name)).toEqual(names.slice(0, 50));
    expect(typeof p1.nextCursor).toBe('string');
    const p2 = (await attendees(V, ev, `?cursor=${encodeURIComponent(p1.nextCursor)}`).expect(200)).body;
    expect(p2.items.map((x: any) => x.name)).toEqual(names.slice(50));
    expect(p2.nextCursor).toBeNull();
    await attendees(V, ev, '?cursor=garbage').expect(400);
  });

  it('posts: list newest first, limit, delete own, report once, closed', async () => {
    const ev = await publishedEvent('Posts', { community: true, needsLeads: true });
    const H = await consumer('Poster');
    const V = await consumer('Reader');
    const N = await consumer('Not Listed');
    for (const u of [H, V, N]) await register(u, ev);
    for (const u of [H, V]) await listing(u, ev, true).expect(200);

    expect((await post(N, ev, 'not joined').expect(403)).body.reasonCode).toBe('JOIN_FIRST');
    await post(H, ev, '').expect(400);
    await post(H, ev, '   ').expect(400);
    await post(H, ev, 'x'.repeat(281)).expect(400);
    await post(H, ev, 'x', 'OTHER').expect(400);
    const made: any[] = [];
    for (let i = 0; i < 5; i++) {
      const r = await post(H, ev, ` post ${i} `, i % 2 ? 'OFFER' : 'NEED').expect(201);
      expect(r.headers['cache-control']).toBe('private, no-store');
      made.push(r.body);
    }
    expect(made[0]).toMatchObject({ kind: 'NEED', body: 'post 0', mine: true, reportedByMe: false });
    expect(made[0].author).toMatchObject({ userId: H.id, name: 'Poster' });
    expect((await post(H, ev, 'six').expect(409)).body.reasonCode).toBe('POST_LIMIT');
    expect(await prisma.eventPost.count({ where: { eventId: ev.eventId, userId: H.id } })).toBe(5);

    let list = (await posts(V, ev).expect(200)).body;
    expect(list.items.map((p: any) => p.body)).toEqual(['post 4', 'post 3', 'post 2', 'post 1', 'post 0']);
    expect(list.items.every((p: any) => p.mine === false)).toBe(true);
    expect((await posts(V, ev, '?kind=OFFER').expect(200)).body.items.map((p: any) => p.body)).toEqual(['post 3', 'post 1']);
    const c = (await community(H, ev).expect(200)).body;
    expect(c).toMatchObject({ myOpenPosts: 5, counts: { people: 2, needs: 3, offers: 2 } });

    // Delete own frees a slot; others' posts are 404
    await http.delete(`${base(ev)}/posts/${made[4].id}`).set(V.h).expect(404);
    await http.delete(`${base(ev)}/posts/${made[4].id}`).set(H.h).expect(204);
    await http.delete(`${base(ev)}/posts/${made[4].id}`).set(H.h).expect(404);
    await post(H, ev, 'again').expect(201);
    // A removed post does not count toward the limit
    await prisma.eventPost.update({ where: { id: made[0].id }, data: { removedAt: new Date() } });
    await post(H, ev, 'after removal').expect(201);
    expect((await post(H, ev, 'over').expect(409)).body.reasonCode).toBe('POST_LIMIT');
    list = (await posts(V, ev).expect(200)).body;
    expect(list.items.map((p: any) => p.id)).not.toContain(made[0].id);

    // Report: once, not own, reason ≤ 200
    await http.post(`${base(ev)}/posts/${made[1].id}/report`).set(H.h).send({}).expect(400);
    await http.post(`${base(ev)}/posts/${made[1].id}/report`).set(V.h).send({ reason: 'x'.repeat(201) }).expect(400);
    await http.post(`${base(ev)}/posts/${made[1].id}/report`).set(V.h).send({ reason: 'spam' }).expect(200);
    await http.post(`${base(ev)}/posts/${made[1].id}/report`).set(V.h).send({}).expect(409);
    await http.post(`${base(ev)}/posts/${made[0].id}/report`).set(V.h).send({}).expect(404); // removed
    list = (await posts(V, ev).expect(200)).body;
    expect(list.items.find((p: any) => p.id === made[1].id).reportedByMe).toBe(true);
    // Reading does not need a listing; a hidden author's posts are not shown, and return when listed again
    expect((await posts(N, ev).expect(200)).body.items.length).toBeGreaterThan(0);
    await listing(H, ev, false).expect(200);
    expect((await posts(N, ev).expect(200)).body.items).toEqual([]);
    await http.post(`${base(ev)}/posts/${made[2].id}/report`).set(V.h).send({}).expect(404);
    await listing(H, ev, true).expect(200);
    expect((await posts(N, ev).expect(200)).body.items.length).toBeGreaterThan(0);

    // Cursor: 30 a page
    const many = await prisma.eventPost.createManyAndReturn({ data: Array.from({ length: 35 }, (_, i) => ({ eventId: ev.eventId, userId: V.id, kind: 'OFFER' as const, body: `bulk ${i}`, createdAt: new Date(Date.now() - (i + 1) * 60e3) })) });
    const p1 = (await posts(N, ev).expect(200)).body;
    expect(p1.items).toHaveLength(30);
    const p2 = (await posts(N, ev, `?cursor=${encodeURIComponent(p1.nextCursor)}`).expect(200)).body;
    expect(p2.nextCursor).toBeNull();
    expect(new Set([...p1.items, ...p2.items].map((p: any) => p.id)).size).toBe(p1.items.length + p2.items.length);
    expect([...p1.items, ...p2.items].filter((p: any) => p.body.startsWith('bulk')).length).toBe(many.length);

    // needs and leads off: 404
    await prisma.event.update({ where: { id: ev.eventId }, data: { needsLeads: false } });
    await post(H, ev, 'off').expect(404);
    await posts(V, ev).expect(404);
    await prisma.event.update({ where: { id: ev.eventId }, data: { needsLeads: true } });

    // After the end: posting closed, reading still open for 7 days
    await prisma.event.update({ where: { id: ev.eventId }, data: { startsAt: new Date(Date.now() - 5 * 3600e3), endsAt: new Date(Date.now() - 3600e3) } });
    expect((await post(V, ev, 'late').expect(409)).body.reasonCode).toBe('POSTING_CLOSED');
    expect((await community(V, ev).expect(200)).body).toMatchObject({ readable: true, postingOpen: false });
    await posts(V, ev).expect(200);
  });

  it('photo route follows visibility', async () => {
    const ev = await publishedEvent('Photo', { community: true });
    const H = await consumer('Photo Person');
    const V = await consumer();
    await http.put('/v1/me/profile/photo').set(H.h).attach('file', png('z'), { filename: 'p.png', contentType: 'image/png' }).expect(200);
    await http.put('/v1/me/profile').set(H.h).send({ showPhoto: true }).expect(200);
    for (const u of [H, V]) await register(u, ev);
    await photo(V, ev, H.id).expect(404); // not listed
    await listing(H, ev, true).expect(200);
    const r = await photo(V, ev, H.id).expect(200);
    expect(r.headers['cache-control']).toBe('private, no-store');
    expect(r.headers['x-content-type-options']).toBe('nosniff');
    expect(r.headers['content-type']).toBe('image/png');
    expect((r.body as Buffer).length).toBeGreaterThan(0);
    // Another event where H is not listed: 404 even though H holds a ticket there
    const ev2 = await publishedEvent('Photo2', { community: true });
    for (const u of [H, V]) await register(u, ev2);
    await photo(V, ev2, H.id).expect(404);
    await listing(H, ev, false).expect(200);
    await photo(V, ev, H.id).expect(404);
    await listing(H, ev, true).expect(200);
    await http.put('/v1/me/profile').set(H.h).send({ showPhoto: false }).expect(200);
    await photo(V, ev, H.id).expect(404);
    expect((await person(V, ev, H.id).expect(200)).body.photoUrl).toBeNull();
  });
});
