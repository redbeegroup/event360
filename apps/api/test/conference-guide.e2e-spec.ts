/**
 * Conference guide, read side, over HTTP against a real PostgreSQL: the event detail, GET /v1/me/tickets groups,
 * GET /v1/me/events/:eventId/info and the transfer reset. Guide rows are written with prisma (the organizer
 * editors are a later task). Skipped when DATABASE_URL is not set.
 */
import { INestApplication, ValidationPipe } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import { randomBytes, randomInt } from 'crypto';
import request from 'supertest';
import { AppModule } from '../src/app.module';
import { AuthService } from '../src/modules/auth/auth.service';
import { NotifyService } from '../src/modules/notifications/notify.service';
import { PrismaService } from '../src/modules/prisma/prisma.service';

const run = process.env.DATABASE_URL ? describe : describe.skip;
jest.setTimeout(90_000);

// Event detail keys before the guide, in response order (the only addition with the switch off is conferenceGuide)
const EVENT_KEYS = [
  'id', 'slug', 'status', 'title', 'titleMy', 'summary', 'summaryMy', 'description', 'descriptionMy', 'rejectionReason',
  'coverImageKey', 'coverImageUrl', 'format', 'visibility', 'isFree', 'minPriceMmk', 'startsAt', 'endsAt', 'publishedAt',
  'category', 'venue', 'seating', 'organization',
  'ageMin', 'dressCode', 'dressCodeMy', 'languages', 'languagesMy', 'parking', 'parkingMy', 'accessibility', 'accessibilityMy',
  'whatToBring', 'whatToBringMy', 'terms', 'termsMy', 'refundPolicy', 'refundPolicyMy',
  'sessions', 'performers', 'media', 'faqs',
  'ticketTypes', 'groupDiscounts', 'soldOut', 'transfersEnabled', 'transferCutoffHours',
];
const SESSION_KEYS = ['id', 'title', 'titleMy', 'description', 'descriptionMy', 'location', 'startsAt', 'endsAt'];
const SESSION_NEW_KEYS = ['kind', 'kindMy', 'dressCode', 'dressCodeMy', 'doorsAt', 'note', 'noteMy', 'groupIds', 'performerIds'];
const PERFORMER_KEYS = ['id', 'name', 'nameMy', 'role', 'roleMy', 'bio', 'bioMy', 'photoKey', 'photoUrl'];
// Ticket item keys of round 1 (old keys + checkedInAt)
const TICKET_KEYS = ['id', 'status', 'createdAt', 'checkedInAt', 'seatKey', 'seatLabel', 'seatLabelMy', 'isComplimentary', 'compLabel', 'ticketType', 'event', 'qr', 'canCancel', 'canTransfer'];
const CARD_KEYS = ['id', 'kind', 'icon', 'title', 'titleMy', 'body', 'bodyMy', 'phones', 'isPublic'];

run('Conference guide data', () => {
  let app: INestApplication;
  let http: ReturnType<typeof request>;
  let prisma: PrismaService;
  let notify: NotifyService;
  const tag = randomBytes(4).toString('hex');
  const bearer = (t: string) => ({ Authorization: `Bearer ${t}` });
  type U = { h: Record<string, string>; phone: string };

  async function consumer(): Promise<U> {
    const phone = `09${randomInt(700_000_000, 799_999_999)}`;
    const r1 = await http.post('/v1/auth/otp/request').send({ phone }).expect(200);
    const r2 = await http.post('/v1/auth/otp/verify').send({ phone, code: r1.body.devCode }).expect(200);
    return { h: bearer(r2.body.accessToken as string), phone: `+95${phone.slice(1)}` };
  }
  async function acceptInvite(url: string) {
    const r = await http.post(`/v1/auth/invitations/${url.split('/invite/')[1]}/accept`).send({ password: 'password-12345', displayName: 'T' }).expect(200);
    return bearer(r.body.accessToken as string);
  }

  let A: Record<string, string>, O: Record<string, string>, orgId: string;
  type Ev = { eventId: string; ttId: string; tt2Id: string };
  async function publishedEvent(name: string): Promise<Ev> {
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
    const mk = async (n: string) => (await http.post(`/v1/organizations/${orgId}/events/${eventId}/ticket-types`).set(O).send({ name: n, priceMmk: 0, quota: 50, maxPerOrder: 4 }).expect(201)).body.id as string;
    const ttId = await mk('Free');
    const tt2Id = await mk('Second');
    await http.post(`/v1/organizations/${orgId}/events/${eventId}/submit`).set(O).expect(200);
    await http.post(`/v1/admin/events/${eventId}/approve`).set(A).expect(200);
    return { eventId, ttId, tt2Id };
  }
  const register = async (u: U, ev: Ev, quantity = 1, ttId = ev.ttId) => {
    await http.post(`/v1/events/${ev.eventId}/registrations`).set(u.h).send({ ticketTypeId: ttId, quantity }).expect(201);
  };
  const mine = async (u: U) => (await http.get('/v1/me/tickets').set(u.h).expect(200)).body as any[];
  const info = (u: U | null, eventId: string) => {
    const r = http.get(`/v1/me/events/${eventId}/info`);
    return u ? r.set(u.h) : r;
  };
  const publicDetail = async (ev: Ev) => (await http.get(`/v1/events/${ev.eventId}`).expect(200)).body;
  const orgDetail = async (ev: Ev) => (await http.get(`/v1/organizations/${orgId}/events/${ev.eventId}`).set(O).expect(200)).body;
  const sw = (ev: Ev, on: boolean) => prisma.event.update({ where: { id: ev.eventId }, data: { conferenceGuide: on } });
  const group = (ev: Ev, name: string, sortOrder: number, extra: object = {}) => prisma.eventGroup.create({ data: { eventId: ev.eventId, name, sortOrder, ...extra } });

  beforeAll(async () => {
    process.env.JWT_ACCESS_SECRET ??= 'e2e-secret';
    process.env.OTP_DEV_ECHO = 'true';
    process.env.SETTINGS_KEY ??= randomBytes(32).toString('base64');
    const mod = await Test.createTestingModule({ imports: [AppModule] }).compile();
    app = mod.createNestApplication();
    app.setGlobalPrefix('v1', { exclude: ['healthz', 'readyz'] });
    app.useGlobalPipes(new ValidationPipe({ whitelist: true, transform: true }));
    await app.init();
    http = new Proxy({} as ReturnType<typeof request>, { get: (_t, m: string) => (request(app.getHttpServer()) as any)[m] });
    prisma = app.get(PrismaService);
    notify = app.get(NotifyService);

    const adm = await app.get(AuthService).createInvitation({ email: `adm-cg-${tag}@e2e.test`, platformRole: 'PLATFORM_ADMIN' });
    A = await acceptInvite(adm.url);
    const org = await http.post('/v1/admin/organizations').set(A).send({ name: `CG Org ${tag}`, slug: `cg-${tag}`, ownerEmail: `own-cg-${tag}@e2e.test` }).expect(201);
    orgId = org.body.organization.id;
    O = await acceptInvite(org.body.inviteUrl);
  });
  afterAll(async () => {
    await notify?.idle();
    await app?.close();
  });

  it('switch off: key snapshot identical (no guide rows, and rows with the switch off)', async () => {
    const ev = await publishedEvent('Off');
    const H = await consumer();
    await register(H, ev);
    const s = await prisma.eventSession.create({ data: { eventId: ev.eventId, title: 'Opening', startsAt: new Date(Date.now() + 11 * 86400e3), endsAt: new Date(Date.now() + 11 * 86400e3 + 3600e3), kind: 'Keynote', note: 'hidden' } });
    const p = await prisma.eventPerformer.create({ data: { eventId: ev.eventId, name: 'Ada' } });

    const check = async () => {
      const pubBody = await publicDetail(ev);
      for (const body of [pubBody, await orgDetail(ev)]) {
        // (the staff view also carries the stored community settings while off)
        const staffOff = body === pubBody ? [] : ['attendeeListMode', 'needsLeads', 'companiesPublic'];
        expect(Object.keys(body)).toEqual([...EVENT_KEYS.slice(0, EVENT_KEYS.indexOf('ticketTypes')), 'conferenceGuide', 'community', ...staffOff, ...EVENT_KEYS.slice(EVENT_KEYS.indexOf('ticketTypes'))]);
        expect(body.conferenceGuide).toBe(false);
        // the staff view always lists the link ids (so a line-up edit can warn); the public detail is today's keys
        expect(Object.keys(body.sessions[0])).toEqual(body === pubBody ? SESSION_KEYS : [...SESSION_KEYS, 'groupIds', 'performerIds']);
        expect(JSON.stringify(body)).not.toContain('hidden');
      }
      const t = (await mine(H))[0];
      expect(Object.keys(t)).toEqual([...TICKET_KEYS, 'groups']);
      expect(t.groups).toEqual([]);
      await info(H, ev.eventId).expect(200).expect([]);
    };
    await check();
    // rows exist but the switch is off: nothing shows
    const g = await group(ev, 'Group A', 0);
    await prisma.sessionGroup.create({ data: { sessionId: s.id, groupId: g.id } });
    await prisma.sessionPerformer.create({ data: { sessionId: s.id, performerId: p.id } });
    await prisma.ticketTypeGroup.create({ data: { ticketTypeId: ev.ttId, groupId: g.id } });
    await prisma.eventDayNote.create({ data: { eventId: ev.eventId, day: new Date('2026-12-10'), body: 'day note' } });
    await prisma.eventInfoCard.create({ data: { eventId: ev.eventId, icon: 'wifi', title: 'Wi-Fi', body: 'secret', isPublic: true } });
    await check();
    const pub = await publicDetail(ev);
    expect(Object.keys(pub.performers[0])).toEqual(PERFORMER_KEYS);
    expect(JSON.stringify(pub)).not.toContain('secret');
  });

  it('switch on: every new key in order, public cards only; holder cards never in the public detail', async () => {
    const ev = await publishedEvent('On');
    await sw(ev, true);
    const day = new Date(Date.now() + 11 * 86400e3);
    const s = await prisma.eventSession.create({
      data: { eventId: ev.eventId, title: 'Opening', startsAt: day, endsAt: new Date(day.getTime() + 3600e3), kind: 'Keynote', kindMy: 'ဟောပြောပွဲ', dressCode: 'Formal', dressCodeMy: 'ဖော်မယ်', doorsAt: new Date(day.getTime() - 1800e3), note: 'Bring ID', noteMy: 'မှတ်ပုံတင်' },
    });
    const gB = await group(ev, 'Group B', 1, { nameMy: 'အုပ်စု ဘီ', color: '#112233' });
    const gA = await group(ev, 'Group A', 0);
    await prisma.sessionGroup.createMany({ data: [{ sessionId: s.id, groupId: gB.id }, { sessionId: s.id, groupId: gA.id }] });
    const p1 = await prisma.eventPerformer.create({ data: { eventId: ev.eventId, name: 'P1', sortOrder: 0 } });
    const p2 = await prisma.eventPerformer.create({ data: { eventId: ev.eventId, name: 'P2', sortOrder: 1 } });
    await prisma.sessionPerformer.createMany({ data: [{ sessionId: s.id, performerId: p2.id, sortOrder: 0 }, { sessionId: s.id, performerId: p1.id, sortOrder: 1 }] });
    // two event days (Yangon), so both notes are in range
    const evRow = await prisma.event.update({ where: { id: ev.eventId }, data: { endsAt: new Date(day.getTime() + 30 * 3600e3), startsAt: day } });
    const d1 = new Date(evRow.startsAt.getTime() + 6.5 * 3600e3).toISOString().slice(0, 10);
    const d2 = new Date(evRow.startsAt.getTime() + 6.5 * 3600e3 + 86400e3).toISOString().slice(0, 10);
    await prisma.eventDayNote.create({ data: { eventId: ev.eventId, day: new Date(d2), title: 'Day two', titleMy: 'နေ့ ၂', body: 'B2', bodyMy: 'B2 my' } });
    await prisma.eventDayNote.create({ data: { eventId: ev.eventId, day: new Date(d1), body: 'B1' } });
    const open = await prisma.eventInfoCard.create({ data: { eventId: ev.eventId, kind: 'CARD', icon: 'info', title: 'Open card', titleMy: 'ဖွင့်', body: 'public text', bodyMy: 'ပြည်သူ', isPublic: true, sortOrder: 1 } });
    const wifi = await prisma.eventInfoCard.create({ data: { eventId: ev.eventId, kind: 'CARD', icon: 'wifi', title: 'Wi-Fi', body: 'code-HOLDER-ONLY', isPublic: false, sortOrder: 0 } });
    const emer = await prisma.eventInfoCard.create({ data: { eventId: ev.eventId, kind: 'EMERGENCY', icon: 'phone', title: 'Medic', phones: [{ label: 'Medic', labelMy: 'ဆရာဝန်', number: '+959111222333' }], isPublic: false, sortOrder: 2 } });

    // the organizer detail is the staff view: groups carry ticketTypeIds and every card is listed (conference-guide-organizer tests)
    for (const staff of [false, true]) {
      const body = staff ? await orgDetail(ev) : await publicDetail(ev);
      const keys = Object.keys(body);
      expect(keys.filter((k) => !EVENT_KEYS.includes(k))).toEqual(['conferenceGuide', 'groups', 'dayNotes', 'infoCards', 'community', ...(staff ? ['attendeeListMode', 'needsLeads', 'companiesPublic'] : [])]);
      expect(body.conferenceGuide).toBe(true);
      expect(body.groups).toEqual([
        { id: gA.id, name: 'Group A', nameMy: null, color: null, ...(staff ? { ticketTypeIds: [] } : {}) },
        { id: gB.id, name: 'Group B', nameMy: 'အုပ်စု ဘီ', color: '#112233', ...(staff ? { ticketTypeIds: [] } : {}) },
      ]);
      expect(Object.keys(body.sessions[0])).toEqual([...SESSION_KEYS, ...SESSION_NEW_KEYS]);
      expect(body.sessions[0]).toMatchObject({ kind: 'Keynote', kindMy: 'ဟောပြောပွဲ', dressCode: 'Formal', dressCodeMy: 'ဖော်မယ်', note: 'Bring ID', noteMy: 'မှတ်ပုံတင်', groupIds: [gA.id, gB.id], performerIds: [p2.id, p1.id] });
      expect(body.sessions[0].doorsAt).toBe(new Date(day.getTime() - 1800e3).toISOString());
      expect(body.dayNotes).toEqual([
        { day: d1, title: null, titleMy: null, body: 'B1', bodyMy: null },
        { day: d2, title: 'Day two', titleMy: 'နေ့ ၂', body: 'B2', bodyMy: 'B2 my' },
      ]);
      expect(Object.keys(body.dayNotes[0])).toEqual(['day', 'title', 'titleMy', 'body', 'bodyMy']);
      expect(Object.keys(body.infoCards[0])).toEqual(CARD_KEYS);
      if (staff) {
        expect(body.infoCards.map((c: any) => c.id)).toEqual([wifi.id, open.id, emer.id]);
        continue;
      }
      expect(body.infoCards).toEqual([{ id: open.id, kind: 'CARD', icon: 'info', title: 'Open card', titleMy: 'ဖွင့်', body: 'public text', bodyMy: 'ပြည်သူ', phones: [], isPublic: true }]);
      const text = JSON.stringify(body);
      for (const secret of ['code-HOLDER-ONLY', wifi.id, emer.id, '+959111222333', 'Medic', 'Wi-Fi']) expect(text).not.toContain(secret);
    }
    // by slug too
    const slug = (await publicDetail(ev)).slug as string;
    const bySlug = (await http.get(`/v1/events/${slug}`).expect(200)).body;
    for (const secret of ['code-HOLDER-ONLY', wifi.id, emer.id, '+959111222333']) expect(JSON.stringify(bySlug)).not.toContain(secret);
  });

  it('tickets: type groups, hand-set overrides, hand-set with none, two tickets each their own, deleted group gone', async () => {
    const ev = await publishedEvent('Tix');
    await sw(ev, true);
    const gA = await group(ev, 'Group A', 0, { nameMy: 'ဧ' });
    const gB = await group(ev, 'Group B', 1, { color: '#abcdef' });
    const gC = await group(ev, 'Group C', 2);
    await prisma.ticketTypeGroup.createMany({ data: [{ ticketTypeId: ev.ttId, groupId: gB.id }, { ticketTypeId: ev.ttId, groupId: gA.id }, { ticketTypeId: ev.tt2Id, groupId: gC.id }] });
    const H = await consumer();
    await register(H, ev, 2);
    await register(H, ev, 1, ev.tt2Id);
    let ts = await mine(H);
    const byType = (id: string) => ts.filter((t) => t.ticketType.id === id);
    const [t1, t2] = byType(ev.ttId);
    const [t3] = byType(ev.tt2Id);
    expect(t1.groups).toEqual([
      { id: gA.id, name: 'Group A', nameMy: 'ဧ', color: null },
      { id: gB.id, name: 'Group B', nameMy: null, color: '#abcdef' },
    ]);
    expect(Object.keys(t1.groups[0])).toEqual(['id', 'name', 'nameMy', 'color']);
    expect(t2.groups.map((g: any) => g.id)).toEqual([gA.id, gB.id]);
    expect(t3.groups.map((g: any) => g.id)).toEqual([gC.id]);

    // hand-set: t1 -> C only, t2 -> none; t3 follows its type
    await prisma.ticket.update({ where: { id: t1.id }, data: { groupsOverridden: true } });
    await prisma.ticketGroup.create({ data: { ticketId: t1.id, groupId: gC.id } });
    await prisma.ticket.update({ where: { id: t2.id }, data: { groupsOverridden: true } });
    ts = await mine(H);
    expect(ts.find((t) => t.id === t1.id).groups.map((g: any) => g.id)).toEqual([gC.id]);
    expect(ts.find((t) => t.id === t2.id).groups).toEqual([]);
    expect(ts.find((t) => t.id === t3.id).groups.map((g: any) => g.id)).toEqual([gC.id]);

    // another holder's ticket of the same type is unaffected by overrides
    const H2 = await consumer();
    await register(H2, ev);
    expect((await mine(H2))[0].groups.map((g: any) => g.id)).toEqual([gA.id, gB.id]);

    // a deleted group disappears everywhere
    await prisma.eventGroup.delete({ where: { id: gC.id } });
    ts = await mine(H);
    expect(ts.find((t) => t.id === t1.id).groups).toEqual([]);
    expect(ts.find((t) => t.id === t3.id).groups).toEqual([]);
    expect((await publicDetail(ev)).groups.map((g: any) => g.id)).toEqual([gA.id, gB.id]);

    // switch off: always []
    await sw(ev, false);
    expect((await mine(H2))[0].groups).toEqual([]);
  });

  it('transfer resets a hand-set ticket', async () => {
    const ev = await publishedEvent('Xfer');
    await sw(ev, true);
    const gA = await group(ev, 'Group A', 0);
    const gB = await group(ev, 'Group B', 1);
    await prisma.ticketTypeGroup.create({ data: { ticketTypeId: ev.ttId, groupId: gA.id } });
    const S = await consumer();
    const R = await consumer();
    await register(S, ev);
    const t = (await mine(S))[0];
    await prisma.ticket.update({ where: { id: t.id }, data: { groupsOverridden: true } });
    await prisma.ticketGroup.create({ data: { ticketId: t.id, groupId: gB.id } });
    expect((await mine(S))[0].groups.map((g: any) => g.id)).toEqual([gB.id]);
    await http.post(`/v1/me/tickets/${t.id}/transfer`).set(S.h).send({ phone: R.phone }).expect(200);
    const row = await prisma.ticket.findUniqueOrThrow({ where: { id: t.id } });
    expect(row.groupsOverridden).toBe(false);
    expect(await prisma.ticketGroup.count({ where: { ticketId: t.id } })).toBe(0);
    expect((await mine(R))[0].groups.map((g: any) => g.id)).toEqual([gA.id]);
  });

  it('info: holder 200 with nine keys in order, by sortOrder; switch off []', async () => {
    const ev = await publishedEvent('Info');
    const H = await consumer();
    await register(H, ev);
    await prisma.eventInfoCard.create({ data: { eventId: ev.eventId, kind: 'EMERGENCY', icon: 'phone', title: 'Medic', phones: [{ label: 'Medic', labelMy: 'ဆရာဝန်', number: '+959111222333' }], sortOrder: 1 } });
    const wifi = await prisma.eventInfoCard.create({ data: { eventId: ev.eventId, icon: 'wifi', title: 'Wi-Fi', titleMy: 'ဝိုင်ဖိုင်', body: 'code-123', bodyMy: 'ကုဒ်', sortOrder: 0 } });
    await info(H, ev.eventId).expect(200).expect([]); // switch still off
    await sw(ev, true);
    const r = await info(H, ev.eventId).expect(200);
    expect(r.body).toHaveLength(2);
    expect(Object.keys(r.body[0])).toEqual(CARD_KEYS);
    expect(r.body[0]).toEqual({ id: wifi.id, kind: 'CARD', icon: 'wifi', title: 'Wi-Fi', titleMy: 'ဝိုင်ဖိုင်', body: 'code-123', bodyMy: 'ကုဒ်', phones: [], isPublic: false });
    expect(r.body[1]).toMatchObject({ kind: 'EMERGENCY', body: null, phones: [{ label: 'Medic', labelMy: 'ဆရာဝန်', number: '+959111222333' }] });
  });

  it('info access: no ticket, refunded-only, VOID-only 403; unknown 404; signed out 401; comp holder 200', async () => {
    const ev = await publishedEvent('InfoAccess');
    await sw(ev, true);
    await prisma.eventInfoCard.create({ data: { eventId: ev.eventId, icon: 'wifi', title: 'Wi-Fi', body: 'code' } });
    const N = await consumer();
    await info(null, ev.eventId).expect(401);
    await info(N, '00000000-0000-4000-8000-000000000001').expect(404);
    await info(null, '00000000-0000-4000-8000-000000000001').expect(401);
    await info(N, ev.eventId).expect(403);
    const V = await consumer();
    await register(V, ev);
    await prisma.ticket.update({ where: { id: (await mine(V))[0].id }, data: { status: 'VOID' } });
    await info(V, ev.eventId).expect(403);
    const R = await consumer();
    await register(R, ev);
    await prisma.ticket.update({ where: { id: (await mine(R))[0].id }, data: { status: 'REFUNDED' } });
    await info(R, ev.eventId).expect(403);
    const G = await consumer();
    await register(G, ev);
    await prisma.ticket.update({ where: { id: (await mine(G))[0].id }, data: { isComplimentary: true, compLabel: 'VIP' } });
    await info(G, ev.eventId).expect(200);
  });
});
