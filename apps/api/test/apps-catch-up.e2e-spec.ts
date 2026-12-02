/**
 * Apps catch-up, task 1: door staff get a ticket holder's groups (labels only) with every crew ticket view and in
 * the offline manifest; the "post reported" notice carries a link the organizer app opens. Real PostgreSQL.
 * Skipped when DATABASE_URL is not set.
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
jest.setTimeout(120_000);

const TICKET_KEYS = ['id', 'code', 'status', 'holderName', 'phoneLast4', 'seat', 'seatMy', 'isComplimentary', 'ticketType', 'checkedIn'];
const MANIFEST_TICKET_KEYS = ['id', 'code', 'tt', 'v', 'status', 'holderName', 'phoneLast4', 'seat', 'seatMy', 'checkedInAt'];
const MANIFEST_KEYS = ['eventId', 'generatedAt', 'publicKey', 'ticketTypes', 'tickets'];
const keys = (o: object) => Object.keys(o).sort();
const withExtra = (base: string[], ...extra: string[]) => [...base, ...extra].sort();

run('Apps catch-up: door staff groups and the post-reported link', () => {
  let app: INestApplication;
  let http: ReturnType<typeof request>;
  let prisma: PrismaService;
  let notify: NotifyService;
  const tag = randomBytes(4).toString('hex');
  const bearer = (t: string) => ({ Authorization: `Bearer ${t}` });
  const accept = async (url: string, displayName = 'Test') =>
    bearer((await http.post(`/v1/auth/invitations/${url.split('/invite/')[1]}/accept`).send({ password: 'password-12345', displayName }).expect(200)).body.accessToken);
  const consumer = async () => {
    const p = `09${randomInt(700_000_000, 799_999_999)}`;
    const r1 = await http.post('/v1/auth/otp/request').send({ phone: p }).expect(200);
    return bearer((await http.post('/v1/auth/otp/verify').send({ phone: p, code: r1.body.devCode }).expect(200)).body.accessToken);
  };

  let A: Record<string, string>;
  let orgId: string;
  let O: Record<string, string>;
  let CR: Record<string, string>;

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
    notify = app.get(NotifyService);
    const inv = await app.get(AuthService).createInvitation({ email: `admin-ac-${tag}@e2e.test`, platformRole: 'PLATFORM_ADMIN' });
    A = await accept(inv.url);
    const created = await http.post('/v1/admin/organizations').set(A).send({ name: `AC Org ${tag}`, slug: `ac-${tag}`, ownerEmail: `owner-ac-${tag}@e2e.test` }).expect(201);
    orgId = created.body.organization.id;
    O = await accept(created.body.inviteUrl);
    const ci = await http.post(`/v1/organizations/${orgId}/invitations`).set(O).send({ email: `crew-ac-${tag}@e2e.test`, role: 'CREW' }).expect(201);
    CR = await accept(ci.body.inviteUrl, 'Door Aung');
  });

  afterEach(() => jest.restoreAllMocks());
  afterAll(() => app?.close());

  /** A published free event with two ticket types, three tickets (A, A, B), a volunteer token and a crew account. */
  async function mkEvent(name: string, guide: boolean) {
    const cats = await http.get('/v1/categories').expect(200);
    const start = new Date(Date.now() + 2 * 36e5);
    const ev = await http
      .post(`/v1/organizations/${orgId}/events`)
      .set(O)
      .send({ categoryId: cats.body[0].children[0].id, title: `${name} ${tag}`, format: 'IN_PERSON', startsAt: start.toISOString(), endsAt: new Date(start.getTime() + 4 * 36e5).toISOString(), venue: { name: 'Hall', city: 'Yangon' } })
      .expect(201);
    const eventId = ev.body.id as string;
    const tt = async (n: string) => (await http.post(`/v1/organizations/${orgId}/events/${eventId}/ticket-types`).set(O).send({ name: n, priceMmk: 0, quota: 50, maxPerOrder: 4 }).expect(201)).body.id as string;
    const ttA = await tt('Type A');
    const ttB = await tt('Type B');
    await http.post(`/v1/organizations/${orgId}/events/${eventId}/submit`).set(O).expect(200);
    await http.post(`/v1/admin/events/${eventId}/approve`).set(A).expect(200);
    if (guide) await prisma.event.update({ where: { id: eventId }, data: { conferenceGuide: true } });
    const C = await consumer();
    await http.post(`/v1/events/${eventId}/registrations`).set(C).send({ ticketTypeId: ttA, quantity: 2 }).expect(201);
    await http.post(`/v1/events/${eventId}/registrations`).set(C).send({ ticketTypeId: ttB, quantity: 1 }).expect(201);
    const mine = (await http.get('/v1/me/tickets').set(C).expect(200)).body.filter((t: any) => t.event.id === eventId);
    const byType = (id: string) => mine.filter((t: any) => t.ticketType.id === id);
    const code = await http.post(`/v1/organizations/${orgId}/events/${eventId}/crew-codes`).set(O).send({ label: 'Vol' }).expect(201);
    const red = await http.post('/v1/crew/redeem').send({ code: code.body.code, deviceName: 'Phone' }).expect(200);
    return { eventId, ttA, ttB, a: byType(ttA), b: byType(ttB)[0], V: bearer(red.body.accessToken) };
  }
  const crew = (eventId: string, path: string) => `/v1/crew/events/${eventId}/${path}`;
  const g = (x: { id: string; name: string; nameMy: string | null; color: string | null }) => ({ id: x.id, name: x.name, nameMy: x.nameMy, color: x.color });

  it('door staff see groups on scan, lookup and manifest', async () => {
    const ev = await mkEvent('Guided', true);
    const g1 = await prisma.eventGroup.create({ data: { eventId: ev.eventId, name: 'Speakers', nameMy: 'ဧည့်ရှင်', color: '#112233', sortOrder: 0 } });
    const g2 = await prisma.eventGroup.create({ data: { eventId: ev.eventId, name: 'Press', sortOrder: 1 } });
    // Created in reverse so the order must come from sortOrder
    await prisma.ticketTypeGroup.create({ data: { ticketTypeId: ev.ttA, groupId: g2.id } });
    await prisma.ticketTypeGroup.create({ data: { ticketTypeId: ev.ttA, groupId: g1.id } });
    const both = [g(g1), g(g2)];
    const [t1, t2] = ev.a;
    const qr = t1.qr as string;

    for (const who of [CR, ev.V]) {
      const s = await http.post(crew(ev.eventId, 'scan')).set(who).send({ qr }).expect(200);
      expect(s.body.ticket.groups).toEqual(both);
      await http.post(crew(ev.eventId, `tickets/${t1.id}/undo`)).set(who).expect(200);
    }
    // by type: B has none
    expect((await http.post(crew(ev.eventId, `tickets/${ev.b.id}/checkin`)).set(CR).send({}).expect(200)).body.ticket.groups).toEqual([]);
    const undo = await http.post(crew(ev.eventId, `tickets/${ev.b.id}/undo`)).set(CR).expect(200);
    expect(undo.body.ticket.groups).toEqual([]);
    // a duplicate scan still carries groups
    const manual = await http.post(crew(ev.eventId, `tickets/${t1.id}/checkin`)).set(CR).send({}).expect(200);
    expect(manual.body).toMatchObject({ result: 'ACCEPTED', ticket: { groups: both } });
    const dup = await http.post(crew(ev.eventId, 'scan')).set(CR).send({ qr }).expect(200);
    expect(dup.body).toMatchObject({ result: 'ALREADY_CHECKED_IN', ticket: { groups: both } });
    expect(manual.body.ticket.groups).toEqual(both);
    expect((await http.post(crew(ev.eventId, `tickets/${t1.id}/undo`)).set(CR).expect(200)).body.ticket.groups).toEqual(both);

    // lookup
    const find = async (id: string) => (await http.get(crew(ev.eventId, 'search')).query({ q: id.slice(0, 8) }).set(CR).expect(200)).body.find((t: any) => t.id === id);
    expect((await find(t1.id)).groups).toEqual(both);
    expect((await find(ev.b.id)).groups).toEqual([]);

    // moved by hand: t2 is in Press only; ticket B moved to none stays []; t1 moved to none -> []
    await prisma.ticket.update({ where: { id: t2.id }, data: { groupsOverridden: true } });
    await prisma.ticketGroup.create({ data: { ticketId: t2.id, groupId: g2.id } });
    await prisma.ticket.update({ where: { id: t1.id }, data: { groupsOverridden: true } });
    expect((await find(t2.id)).groups).toEqual([g(g2)]);
    expect((await find(t1.id)).groups).toEqual([]);
    const scanMoved = await http.post(crew(ev.eventId, 'scan')).set(ev.V).send({ qr: t2.qr }).expect(200);
    expect(scanMoved.body.ticket.groups).toEqual([g(g2)]);
    const movedNone = await http.post(crew(ev.eventId, `tickets/${t1.id}/checkin`)).set(ev.V).send({}).expect(200);
    expect(movedNone.body.ticket.groups).toEqual([]);
    await http.post(crew(ev.eventId, `tickets/${t1.id}/undo`)).set(ev.V).expect(200);

    // sync: same groups on each result
    const sync = await http
      .post(crew(ev.eventId, 'sync'))
      .set(ev.V)
      .send({ scans: [{ clientId: 'x', qr: ev.a[0].qr }, { clientId: 'y', ticketId: ev.b.id, method: 'MANUAL' }, { clientId: 'z', ticketId: t2.id, method: 'MANUAL' }] })
      .expect(200);
    const res = Object.fromEntries(sync.body.results.map((r: any) => [r.clientId, r]));
    expect(res.x.ticket.groups).toEqual([]); // t1 was moved to none
    expect(res.y.ticket.groups).toEqual([]);
    expect(res.z.ticket.groups).toEqual([g(g2)]);

    // manifest: the event's groups in order; effective ids per ticket, for a crew account and a volunteer alike
    for (const who of [CR, ev.V]) {
      const man = (await http.get(crew(ev.eventId, 'manifest')).set(who).expect(200)).body;
      expect(man.groups).toEqual(both);
      const ids = Object.fromEntries(man.tickets.map((t: any) => [t.id, t.groupIds]));
      expect(ids).toEqual({ [t1.id]: [], [t2.id]: [g2.id], [ev.b.id]: [] });
    }
    // restore t1 to its type's groups
    await prisma.ticket.update({ where: { id: t1.id }, data: { groupsOverridden: false } });
    const man = (await http.get(crew(ev.eventId, 'manifest')).set(CR).expect(200)).body;
    expect(man.tickets.find((t: any) => t.id === t1.id).groupIds).toEqual([g1.id, g2.id]);
  });

  it('guide off: groups empty, nothing else changes', async () => {
    const ev = await mkEvent('Unguided', false);
    // Groups left over from an earlier guide must not leak
    const g1 = await prisma.eventGroup.create({ data: { eventId: ev.eventId, name: 'Old' } });
    await prisma.ticketTypeGroup.create({ data: { ticketTypeId: ev.ttA, groupId: g1.id } });
    const [t1] = ev.a;
    const s = await http.post(crew(ev.eventId, 'scan')).set(CR).send({ qr: t1.qr }).expect(200);
    expect(s.body.ticket.groups).toEqual([]);
    expect(keys(s.body.ticket)).toEqual(withExtra(TICKET_KEYS, 'groups'));
    const found = (await http.get(crew(ev.eventId, 'search')).query({ q: t1.id.slice(0, 8) }).set(CR).expect(200)).body[0];
    expect(keys(found)).toEqual(withExtra(TICKET_KEYS, 'groups'));
    expect(found.groups).toEqual([]);
    const man = (await http.get(crew(ev.eventId, 'manifest')).set(CR).expect(200)).body;
    expect(keys(man)).toEqual(withExtra(MANIFEST_KEYS, 'groups'));
    expect(man.groups).toEqual([]);
    for (const t of man.tickets) {
      expect(keys(t)).toEqual(withExtra(MANIFEST_TICKET_KEYS, 'groupIds'));
      expect(t.groupIds).toEqual([]);
    }
    // no group queries at all while the guide is off: scan, search, sync, manifest, undo
    const spies = [jest.spyOn(prisma.ticketGroup, 'findMany'), jest.spyOn(prisma.ticketTypeGroup, 'findMany'), jest.spyOn(prisma.eventGroup, 'findMany')];
    await http.post(crew(ev.eventId, 'scan')).set(CR).send({ qr: ev.a[1].qr }).expect(200);
    await http.get(crew(ev.eventId, 'search')).query({ q: ev.a[1].id.slice(0, 8) }).set(CR).expect(200);
    await http.post(crew(ev.eventId, 'sync')).set(ev.V).send({ scans: [{ clientId: 'a', qr: ev.a[0].qr }, { clientId: 'b', ticketId: ev.b.id, method: 'MANUAL' }] }).expect(200);
    await http.get(crew(ev.eventId, 'manifest')).set(CR).expect(200);
    await http.post(crew(ev.eventId, `tickets/${t1.id}/undo`)).set(CR).expect(200);
    for (const sp of spies) expect(sp).not.toHaveBeenCalled();
  });

  it('event-code token gets group names and nothing more', async () => {
    const ev = await mkEvent('CodeKeys', true);
    const g1 = await prisma.eventGroup.create({ data: { eventId: ev.eventId, name: 'VIP', nameMy: 'ဗီအိုင်ပီ', color: '#abcdef' } });
    await prisma.ticketTypeGroup.create({ data: { ticketTypeId: ev.ttA, groupId: g1.id } });
    const [t1] = ev.a;
    const groupKeys = ['color', 'id', 'name', 'nameMy'];
    const shape = async (who: Record<string, string>) => {
      const sc = (await http.post(crew(ev.eventId, 'scan')).set(who).send({ qr: t1.qr }).expect(200)).body;
      await http.post(crew(ev.eventId, `tickets/${t1.id}/undo`)).set(who).expect(200);
      const se = (await http.get(crew(ev.eventId, 'search')).query({ q: t1.id.slice(0, 8) }).set(who).expect(200)).body[0];
      const man = (await http.get(crew(ev.eventId, 'manifest')).set(who).expect(200)).body;
      return { sc, se, man };
    };
    const v = await shape(ev.V);
    expect(keys(v.sc)).toEqual(['result', 'ticket']);
    expect(keys(v.sc.ticket)).toEqual(withExtra(TICKET_KEYS, 'groups'));
    expect(keys(v.se)).toEqual(withExtra(TICKET_KEYS, 'groups'));
    expect(keys(v.sc.ticket.groups[0])).toEqual(groupKeys);
    expect(v.sc.ticket.groups).toEqual([g(g1)]);
    expect(keys(v.man)).toEqual(withExtra(MANIFEST_KEYS, 'groups'));
    expect(keys(v.man.groups[0])).toEqual(groupKeys);
    for (const t of v.man.tickets) expect(keys(t)).toEqual(withExtra(MANIFEST_TICKET_KEYS, 'groupIds'));
    // the same as a crew member's
    const m = await shape(CR);
    expect(keys(m.sc.ticket)).toEqual(keys(v.sc.ticket));
    expect(m.sc.ticket.groups).toEqual(v.sc.ticket.groups);
    expect(m.man.groups).toEqual(v.man.groups);
    expect(keys(m.man.tickets[0])).toEqual(keys(v.man.tickets[0]));
  });

  it('sync computes groups once for the whole batch, keeping order and duplicate handling', async () => {
    const ev = await mkEvent('SyncBatch', true);
    const g1 = await prisma.eventGroup.create({ data: { eventId: ev.eventId, name: 'One', sortOrder: 0 } });
    const g2 = await prisma.eventGroup.create({ data: { eventId: ev.eventId, name: 'Two', sortOrder: 1 } });
    await prisma.ticketTypeGroup.create({ data: { ticketTypeId: ev.ttA, groupId: g1.id } });
    const [t1, t2] = ev.a;
    await prisma.ticket.update({ where: { id: t2.id }, data: { groupsOverridden: true } });
    await prisma.ticketGroup.create({ data: { ticketId: t2.id, groupId: g2.id } });
    const now = Date.now();
    const at = (s: number) => new Date(now - s * 1000).toISOString();
    const scansOf = (n: number) => {
      const out: any[] = [];
      for (let i = 0; i < n; i++) {
        const t = [t1, t2, ev.b][i % 3];
        out.push({ clientId: `c${i}`, ...(i % 2 ? { qr: t.qr } : { ticketId: t.id, method: 'MANUAL' }), scannedAt: at(100 - i) });
      }
      return out;
    };
    const queries = () => [prisma.ticketGroup, prisma.ticketTypeGroup, prisma.eventGroup];
    const count = async (n: number) => {
      jest.restoreAllMocks();
      const spies = queries().map((m) => jest.spyOn(m, 'findMany'));
      const r = await http.post(crew(ev.eventId, 'sync')).set(ev.V).send({ scans: scansOf(n).reverse() }).expect(200);
      return { calls: spies.reduce((a, sp) => a + sp.mock.calls.length, 0), body: r.body };
    };
    const small = await count(3);
    // undo all so the large batch starts fresh again
    for (const t of [t1, t2, ev.b]) await http.post(crew(ev.eventId, `tickets/${t.id}/undo`)).set(CR).expect(200);
    const big = await count(21);
    expect(small.calls).toBeLessThanOrEqual(2);
    expect(big.calls).toBe(small.calls);
    // results in the order the scans happened (oldest first), first of each ticket accepted, the rest duplicates
    const r = big.body.results;
    expect(r.map((x: any) => x.clientId)).toEqual(scansOf(21).map((x) => x.clientId));
    r.forEach((x: any, i: number) => expect(x.result).toBe(i < 3 ? 'ACCEPTED' : 'ALREADY_CHECKED_IN'));
    const want: Record<string, any[]> = { [t1.id]: [g(g1)], [t2.id]: [g(g2)], [ev.b.id]: [] };
    for (const x of r) expect(x.ticket.groups).toEqual(want[x.ticket.id]);
  });

  it('another event\'s tickets and groups never reach door staff', async () => {
    const ev = await mkEvent('Mine', true);
    const other = await mkEvent('Theirs', true);
    const secret = await prisma.eventGroup.create({ data: { eventId: other.eventId, name: 'Secret' } });
    const own = await prisma.eventGroup.create({ data: { eventId: ev.eventId, name: 'Own' } });
    await prisma.ticketTypeGroup.create({ data: { ticketTypeId: other.ttA, groupId: secret.id } });
    // Stray links (the write routes never make them): a foreign group on this event's type and on a hand-set ticket
    await prisma.ticketTypeGroup.create({ data: { ticketTypeId: ev.ttA, groupId: own.id } });
    await prisma.ticketTypeGroup.create({ data: { ticketTypeId: ev.ttA, groupId: secret.id } });
    const [t1, t2] = ev.a;
    await prisma.ticket.update({ where: { id: t2.id }, data: { groupsOverridden: true } });
    await prisma.ticketGroup.createMany({ data: [{ ticketId: t2.id, groupId: own.id }, { ticketId: t2.id, groupId: secret.id }] });
    const foreign = other.a[0];
    // WRONG_EVENT: no ticket, nothing of the other event
    const w = await http.post(crew(ev.eventId, 'scan')).set(ev.V).send({ qr: foreign.qr }).expect(200);
    expect(w.body.result).toBe('WRONG_EVENT');
    expect(w.body.ticket).toBeNull();
    expect(JSON.stringify(w.body)).not.toMatch(/Secret|groups/);
    // another event's ticket by id: sync says INVALID with no ticket; manual check-in is a 404
    const sy = await http.post(crew(ev.eventId, 'sync')).set(ev.V).send({ scans: [{ clientId: 'f', ticketId: foreign.id, method: 'MANUAL' }] }).expect(200);
    expect(sy.body.results[0]).toMatchObject({ clientId: 'f', result: 'INVALID', ticket: null });
    await http.post(crew(ev.eventId, `tickets/${foreign.id}/checkin`)).set(ev.V).send({}).expect(404);
    expect((await prisma.ticket.findUniqueOrThrow({ where: { id: foreign.id } })).status).toBe('VALID');
    // only this event's groups are ever shown, on every path
    const s1 = await http.post(crew(ev.eventId, 'scan')).set(ev.V).send({ qr: t1.qr }).expect(200);
    expect(s1.body.ticket.groups).toEqual([g(own)]);
    const found = (await http.get(crew(ev.eventId, 'search')).query({ q: t2.id.slice(0, 8) }).set(CR).expect(200)).body[0];
    expect(found.groups).toEqual([g(own)]);
    const man = (await http.get(crew(ev.eventId, 'manifest')).set(CR).expect(200)).body;
    expect(man.groups.map((x: any) => x.id)).toEqual([own.id]);
    for (const t of man.tickets) expect(t.groupIds).toEqual(t.id === ev.b.id ? [] : [own.id]);
    const sy2 = await http.post(crew(ev.eventId, 'sync')).set(ev.V).send({ scans: [{ clientId: 'k', qr: t2.qr }] }).expect(200);
    expect(sy2.body.results[0].ticket.groups).toEqual([g(own)]);
  });

  it('post reported links to the event\'s posts', async () => {
    const ev = await mkEvent('Reported', false);
    const e = await prisma.event.findUniqueOrThrow({ where: { id: ev.eventId } });
    await notify.postReported(e);
    await notify.eventReviewed(e, true);
    await notify.idle();
    const rep = await prisma.notification.findMany({ where: { eventId: e.id, kind: 'org_post_reported' } });
    expect(rep.length).toBeGreaterThan(0);
    for (const n of rep) {
      expect(n.link).toBe(`/event/${e.id}?org=${e.organizationId}&tab=community&view=posts`);
      expect(n.title).toBe('A post was reported');
      expect(n.body).toBe(`Someone reported a post in ${e.title}. Open Community to review it.`);
      expect(n.bodyMy).toContain('အသိုင်းအဝိုင်း');
      expect(n.bodyMy).not.toContain('Portal');
    }
    const ok = await prisma.notification.findMany({ where: { eventId: e.id, kind: 'org_event_approved' } });
    expect(ok.length).toBeGreaterThan(0);
    for (const n of ok) expect(n.link).toBe(`/event/${e.id}`);
  });
});
