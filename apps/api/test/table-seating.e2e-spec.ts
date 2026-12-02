/**
 * Ticket types and counters for tables on seat maps (ballroom fixture), over HTTP against a real PostgreSQL.
 * Skipped when DATABASE_URL is not set.
 */
import { INestApplication, ValidationPipe } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import { randomBytes, randomInt } from 'crypto';
import { readFileSync } from 'fs';
import { join } from 'path';
import request from 'supertest';
import { AppModule } from '../src/app.module';
import { AuthService } from '../src/modules/auth/auth.service';
import { normalizeMyanmarPhone } from '../src/modules/auth/phone';
import { NotifyService } from '../src/modules/notifications/notify.service';
import { TicketTokenService } from '../src/modules/tickets/ticket-token.service';
import { SmsService } from '../src/modules/notifications/sms.service';
import { PrismaService } from '../src/modules/prisma/prisma.service';
import { PaymentsService } from '../src/modules/payments/payments.service';
import { EventSeatsService, placeTotals } from '../src/modules/seating/event-seats.service';
import { WaitlistService } from '../src/modules/waitlist/waitlist.service';
import { expireHold } from './expire-hold';

const run = process.env.DATABASE_URL ? describe : describe.skip;
jest.setTimeout(90_000);

run('Table seating: ticket types, assignments, counters', () => {
  let app: INestApplication;
  let http: ReturnType<typeof request>;
  let prisma: PrismaService;
  const tag = randomBytes(4).toString('hex');
  const bearer = (t: string) => ({ Authorization: `Bearer ${t}` });
  const ballroom = JSON.parse(readFileSync(join(__dirname, '../src/modules/seating/__fixtures__/ballroom.json'), 'utf8'));
  // The same map without its tables: rows (S) and standing (B) only
  const rowsOnly = { ...ballroom, sections: ballroom.sections.filter((s: { kind: string }) => s.kind !== 'TABLES') };
  let A: Record<string, string>, O: Record<string, string>, orgId: string, ballroomVersion: string, rowsVersion: string;

  async function acceptInvite(url: string) {
    const r = await http.post(`/v1/auth/invitations/${url.split('/invite/')[1]}/accept`).send({ password: 'password-12345', displayName: 'T' }).expect(200);
    return bearer(r.body.accessToken as string);
  }
  const newPhone = () => `09${randomInt(700_000_000, 799_999_999)}`;
  async function login(phone = newPhone()) {
    const r1 = await http.post('/v1/auth/otp/request').send({ phone }).expect(200);
    const r2 = await http.post('/v1/auth/otp/verify').send({ phone, code: r1.body.devCode }).expect(200);
    return { ...bearer(r2.body.accessToken as string), phone } as Record<string, string>;
  }
  const base = (eventId: string) => `/v1/organizations/${orgId}/events/${eventId}`;
  const seating = (eventId: string) => `${base(eventId)}/seating`;
  const ttRow = (id: string) => prisma.ticketType.findUniqueOrThrow({ where: { id } });
  const placesOf = (eventId: string, section: string, row: string) => prisma.eventSeat.findMany({ where: { eventId, sectionKey: section, rowLabel: row }, orderBy: { seatKey: 'asc' } });
  const keysOf = async (eventId: string, section: string, row: string) => (await placesOf(eventId, section, row)).map((s) => s.seatKey);

  async function publishMap(name: string, layout: unknown) {
    const m = await http.post('/v1/admin/seat-maps').set(A).send({ venueName: `${name} ${tag}`, city: 'Yangon' }).expect(201);
    await http.put(`/v1/admin/seat-maps/${m.body.id}/draft`).set(A).send({ layout }).expect(200);
    return (await http.post(`/v1/admin/seat-maps/${m.body.id}/publish`).set(A).expect(200)).body.id as string;
  }
  async function newEvent(title: string) {
    const cats = await http.get('/v1/categories').expect(200);
    const start = new Date(Date.now() + 5 * 86400e3);
    const ev = await http
      .post(`/v1/organizations/${orgId}/events`)
      .set(O)
      .send({ categoryId: cats.body[0].children[0].id, title: `${title} ${tag}`, format: 'IN_PERSON', startsAt: start.toISOString(), endsAt: new Date(start.getTime() + 3 * 3600e3).toISOString() })
      .expect(201);
    return ev.body.id as string;
  }
  const publish = (id: string) => prisma.event.update({ where: { id }, data: { status: 'PUBLISHED', publishedAt: new Date() } });
  const addType = async (eventId: string, b: object) => (await http.post(`${base(eventId)}/ticket-types`).set(O).send(b).expect(201)).body;
  const assign = (eventId: string, rules: object[]) => http.put(`${seating(eventId)}/assignments`).set(O).send({ rules });

  /** Ballroom event: table type X (per table, 300,000), by-the-seat type Y (10,000), row type R (20,000). Nothing assigned yet. */
  async function ballroomEvent(title: string, version = ballroomVersion) {
    const id = await newEvent(title);
    const x = (await addType(id, { name: 'Table', priceMmk: 300_000, quota: 1, unit: 'TABLE' })).id as string;
    const y = (await addType(id, { name: 'Seat', priceMmk: 10_000, quota: 1, maxPerOrder: 4 })).id as string;
    const r = (await addType(id, { name: 'Row', priceMmk: 20_000, quota: 1, maxPerOrder: 4 })).id as string;
    await http.put(`${seating(id)}/map`).set(O).send({ seatMapVersionId: version }).expect(200);
    return { id, x, y, r };
  }
  /** Direct DB claim of every place of a table: how a whole table sells until the checkout learns tables. */
  const claim = (eventId: string, section: string, row: string, status: 'SOLD' | 'CHECKOUT_HOLD' | 'GUEST_HOLD' | 'WAITLIST_HOLD') =>
    prisma.eventSeat.updateMany({ where: { eventId, sectionKey: section, rowLabel: row }, data: { status } });
  const recount = (eventId: string) => prisma.$transaction((tx) => app.get(EventSeatsService).recountTicketTypes(tx, eventId));

  beforeAll(async () => {
    process.env.JWT_ACCESS_SECRET ??= 'e2e-secret';
    process.env.OTP_DEV_ECHO = 'true';
    process.env.PAYMENTS_MOCK = 'true';
    process.env.SETTINGS_KEY ??= randomBytes(32).toString('base64');
    const mod = await Test.createTestingModule({ imports: [AppModule] }).compile();
    app = mod.createNestApplication();
    app.setGlobalPrefix('v1', { exclude: ['healthz', 'readyz'] });
    app.useGlobalPipes(new ValidationPipe({ whitelist: true, transform: true }));
    await app.init();
    http = new Proxy({} as ReturnType<typeof request>, { get: (_t, m: string) => (request(app.getHttpServer()) as any)[m] });
    prisma = app.get(PrismaService);
    const adm = await app.get(AuthService).createInvitation({ email: `adm-tb-${tag}@e2e.test`, platformRole: 'PLATFORM_ADMIN' });
    A = await acceptInvite(adm.url);
    const org = await http.post('/v1/admin/organizations').set(A).send({ name: `Table Org ${tag}`, slug: `table-${tag}`, ownerEmail: `own-tb-${tag}@e2e.test` }).expect(201);
    orgId = org.body.organization.id;
    O = await acceptInvite(org.body.inviteUrl);
    ballroomVersion = await publishMap('Ballroom', ballroom);
    rowsVersion = await publishMap('Ballroom rows', rowsOnly);
  });
  afterAll(async () => {
    await app.get(NotifyService).idle();
    await app?.close();
  });

  it('migration leaves every existing row as it was', async () => {
    // A rows-and-standing event as the seating suite builds them, with its counters as they stand
    const id = await newEvent('Before push');
    const std = (await addType(id, { name: 'Std', priceMmk: 10_000, quota: 1 })).id as string;
    const floor = (await addType(id, { name: 'Floor', priceMmk: 5_000, quota: 50 })).id as string;
    await http.put(`${seating(id)}/map`).set(O).send({ seatMapVersionId: rowsVersion }).expect(200);
    await assign(id, [{ sectionKey: 'S', ticketTypeId: std }, { sectionKey: 'B', ticketTypeId: floor }]).expect(200);
    const before = await prisma.ticketType.findMany({ where: { eventId: id }, orderBy: { id: 'asc' } });
    expect(before.map((t) => t.quota).sort()).toEqual([20, 50]);
    // Counters stay as they are for rows and standing; the new columns hold their defaults
    const after = await prisma.ticketType.findMany({ where: { eventId: id }, orderBy: { id: 'asc' } });
    expect(after).toEqual(before);
    for (const t of after) expect(t.unit).toBe('SEAT');
    expect((await prisma.organization.findUniqueOrThrow({ where: { id: orgId } })).directSaleFeeBp).toBe(0);
    // responses of such types and organizations are as before: no `unit`, no fee key
    const patched = await http.patch(`${base(id)}/ticket-types/${std}`).set(O).send({ name: 'Std 2' }).expect(200);
    expect('unit' in patched.body).toBe(false);
    expect('directSaleFeeBp' in (await http.get(`/v1/admin/organizations/${orgId}`).set(A).expect(200)).body).toBe(false);
  });

  it('TABLE type only on tables', async () => {
    const ev = await ballroomEvent('Only tables');
    const bad = (rules: object[]) => assign(ev.id, rules).expect(400).expect((r) => expect(r.body.reasonCode).toBe('TABLE_TYPE_NEEDS_TABLES'));
    await bad([{ sectionKey: 'S', ticketTypeId: ev.x }]); // rows section
    await bad([{ sectionKey: 'S', rowLabel: '1', ticketTypeId: ev.x }]); // a row
    await bad([{ sectionKey: 'B', ticketTypeId: ev.x }]); // standing
    // a row rule needs a real table label
    await assign(ev.id, [{ sectionKey: 'T', rowLabel: '99', ticketTypeId: ev.y }]).expect(400);
    // the TABLES section takes a section rule, or a row rule on a table; by-the-seat and table types both fit
    await assign(ev.id, [{ sectionKey: 'T', ticketTypeId: ev.x }, { sectionKey: 'T', rowLabel: '11', ticketTypeId: ev.y }, { sectionKey: 'S', ticketTypeId: ev.r }]).expect(200);
    expect((await placesOf(ev.id, 'T', '12'))[0].ticketTypeId).toBe(ev.x);
    expect((await placesOf(ev.id, 'T', '11'))[0].ticketTypeId).toBe(ev.y);
    // TABLES counts as seated: a type that sold without seats cannot join a table section
    const loose = await newEvent('Loose');
    const t = (await addType(loose, { name: 'Loose', priceMmk: 0, quota: 5, maxPerOrder: 5 })).id as string;
    await http.put(`${seating(loose)}/map`).set(O).send({ seatMapVersionId: ballroomVersion }).expect(200);
    await prisma.ticketType.update({ where: { id: t }, data: { sold: 2 } });
    await assign(loose, [{ sectionKey: 'T', ticketTypeId: t }]).expect(409);
  });

  it('TABLE type counts tables', async () => {
    const ev = await ballroomEvent('Counts');
    await assign(ev.id, [{ sectionKey: 'T', ticketTypeId: ev.x }]).expect(200);
    expect(await ttRow(ev.x)).toMatchObject({ quota: 12, sold: 0, held: 0, offered: 0 });
    // one whole table sold by a direct claim, one held
    await claim(ev.id, 'T', '12', 'SOLD');
    await claim(ev.id, 'T', '11', 'CHECKOUT_HOLD');
    await recount(ev.id);
    expect(await ttRow(ev.x)).toMatchObject({ quota: 12, sold: 1, held: 1, offered: 0 });
    await claim(ev.id, 'T', '10', 'WAITLIST_HOLD');
    await recount(ev.id);
    expect(await ttRow(ev.x)).toMatchObject({ quota: 12, sold: 1, held: 1, offered: 1 });
    const o = (await http.get(seating(ev.id)).set(O).expect(200)).body;
    expect(o.counts[ev.x].tables).toEqual({ available: 9, held: 1, guest: 0, sold: 1, comp: 0, total: 12 });
    expect(o.counts[ev.x]).toMatchObject({ available: 90, sold: 10, held: 4, offered: 10 }); // places, as today
    // a rows type has no `tables` key
    await assign(ev.id, [{ sectionKey: 'T', ticketTypeId: ev.y }, { sectionKey: 'S', ticketTypeId: ev.r }]).expect(409); // table 12 sold
  });

  it('rows still count places', async () => {
    const ev = await ballroomEvent('Rows');
    await assign(ev.id, [{ sectionKey: 'S', ticketTypeId: ev.r }, { sectionKey: 'T', ticketTypeId: ev.y }]).expect(200);
    expect(await ttRow(ev.r)).toMatchObject({ quota: 20 });
    expect(await ttRow(ev.y)).toMatchObject({ quota: 114 });
    const o = (await http.get(seating(ev.id)).set(O).expect(200)).body;
    expect(o.counts[ev.r].tables).toBeUndefined();
    expect(o.counts[ev.y].tables).toBeUndefined();
  });

  describe('type change refused while a table is in use', () => {
    const setups: [string, (id: string) => Promise<unknown>][] = [
      ['guest hold', (id) => claim(id, 'T', '12', 'GUEST_HOLD')],
      ['checkout hold', (id) => claim(id, 'T', '12', 'CHECKOUT_HOLD')],
      ['sold', (id) => claim(id, 'T', '12', 'SOLD')],
      ['waitlist hold', (id) => claim(id, 'T', '12', 'WAITLIST_HOLD')],
    ];
    for (const [name, setup] of setups) {
      it(`${name} -> 409 TABLE_IN_USE`, async () => {
        const ev = await ballroomEvent(`Change ${name}`);
        await assign(ev.id, [{ sectionKey: 'T', ticketTypeId: ev.x }, { sectionKey: 'S', ticketTypeId: ev.r }]).expect(200);
        await setup(ev.id);
        await recount(ev.id);
        const before = await prisma.eventSeat.findMany({ where: { eventId: ev.id }, orderBy: { seatKey: 'asc' } });
        const r = await assign(ev.id, [{ sectionKey: 'T', ticketTypeId: ev.y }, { sectionKey: 'S', ticketTypeId: ev.r }]).expect(409);
        expect(r.body).toMatchObject({ reasonCode: 'TABLE_IN_USE', tables: ['T:12'] });
        expect(await prisma.eventSeat.findMany({ where: { eventId: ev.id }, orderBy: { seatKey: 'asc' } })).toEqual(before);
        // a row change in the same save is not refused alone, nor a table nobody holds
        await assign(ev.id, [{ sectionKey: 'T', ticketTypeId: ev.x }, { sectionKey: 'T', rowLabel: '11', ticketTypeId: ev.y }, { sectionKey: 'S', ticketTypeId: ev.y }]).expect(200);
        expect((await placesOf(ev.id, 'S', '1'))[0].ticketTypeId).toBe(ev.y);
        expect((await placesOf(ev.id, 'T', '11'))[0].ticketTypeId).toBe(ev.y);
        expect((await placesOf(ev.id, 'T', '12'))[0].ticketTypeId).toBe(ev.x);
        // the same rules again change nothing and are fine
        await assign(ev.id, [{ sectionKey: 'T', ticketTypeId: ev.x }, { sectionKey: 'T', rowLabel: '11', ticketTypeId: ev.y }, { sectionKey: 'S', ticketTypeId: ev.y }]).expect(200);
      });
    }

    it('a comp (guest ticket) -> 409 TABLE_IN_USE', async () => {
      const ev = await ballroomEvent('Change comp');
      await assign(ev.id, [{ sectionKey: 'T', ticketTypeId: ev.x }]).expect(200);
      const keys = await keysOf(ev.id, 'T', '12');
      await http.post(`${seating(ev.id)}/hold`).set(O).send({ seats: keys, label: 'VIP' }).expect(201);
      await http.post(`${seating(ev.id)}/comps`).set(O).send({ seats: keys, guestName: 'Daw Mya', phone: newPhone() }).expect(201);
      const r = await assign(ev.id, [{ sectionKey: 'T', ticketTypeId: ev.y }]).expect(409);
      expect(r.body).toMatchObject({ reasonCode: 'TABLE_IN_USE', tables: ['T:12'] });
      // a row rule moving the table only changes its effective type: refused as well
      const r2 = await assign(ev.id, [{ sectionKey: 'T', ticketTypeId: ev.x }, { sectionKey: 'T', rowLabel: '12', ticketTypeId: ev.y }]).expect(409);
      expect(r2.body.tables).toEqual(['T:12']);
    });

    it('a free table can change type', async () => {
      const ev = await ballroomEvent('Change free');
      await assign(ev.id, [{ sectionKey: 'T', ticketTypeId: ev.x }]).expect(200);
      await assign(ev.id, [{ sectionKey: 'T', ticketTypeId: ev.y }]).expect(200);
      expect((await placesOf(ev.id, 'T', '1'))[0].ticketTypeId).toBe(ev.y);
    });
  });

  describe('unit', () => {
    const patch = (eventId: string, typeId: string, b: object) => http.patch(`${base(eventId)}/ticket-types/${typeId}`).set(O).send(b);

    it('unit cannot change once used', async () => {
      const ev = await ballroomEvent('Unit');
      // unused: free to change, and back
      await patch(ev.id, ev.y, { unit: 'TABLE' }).expect(200);
      await patch(ev.id, ev.y, { unit: 'SEAT' }).expect(200);
      // with seats
      await assign(ev.id, [{ sectionKey: 'T', ticketTypeId: ev.y }]).expect(200);
      const r = await patch(ev.id, ev.y, { unit: 'TABLE' }).expect(409);
      expect(r.body.reasonCode).toBe('UNIT_LOCKED');
      await patch(ev.id, ev.y, { unit: 'SEAT' }).expect(200); // not a change
      await patch(ev.id, ev.y, { name: 'Seat renamed' }).expect(200);
      expect((await ttRow(ev.y)).unit).toBe('SEAT');
      // sold or held anything
      const sold = (await addType(ev.id, { name: 'Sold', priceMmk: 0, quota: 5 })).id as string;
      await prisma.ticketType.update({ where: { id: sold }, data: { sold: 1 } });
      await patch(ev.id, sold, { unit: 'TABLE' }).expect(409);
      const held = (await addType(ev.id, { name: 'Held', priceMmk: 0, quota: 5 })).id as string;
      await prisma.ticketType.update({ where: { id: held }, data: { held: 1 } });
      await patch(ev.id, held, { unit: 'TABLE' }).expect(409);
      const offered = (await addType(ev.id, { name: 'Offered', priceMmk: 0, quota: 5 })).id as string;
      await prisma.ticketType.update({ where: { id: offered }, data: { offered: 1 } });
      await patch(ev.id, offered, { unit: 'TABLE' }).expect(409);
      // waiting or offered entries
      const waiting = (await addType(ev.id, { name: 'Waiting', priceMmk: 0, quota: 5 })).id as string;
      const buyer = await login();
      const user = await prisma.user.findFirstOrThrow({ where: { phone: normalizeMyanmarPhone(buyer.phone)! } });
      await prisma.waitlistEntry.create({ data: { ticketTypeId: waiting, userId: user.id, quantity: 1, status: 'WAITING' } });
      const w = await patch(ev.id, waiting, { unit: 'TABLE' }).expect(409);
      expect(w.body.reasonCode).toBe('UNIT_LOCKED');
      await prisma.waitlistEntry.updateMany({ where: { ticketTypeId: waiting }, data: { status: 'OFFERED' } });
      await patch(ev.id, waiting, { unit: 'TABLE' }).expect(409);
      // an entry that is over does not lock it
      await prisma.waitlistEntry.updateMany({ where: { ticketTypeId: waiting }, data: { status: 'LEFT' } });
      await patch(ev.id, waiting, { unit: 'TABLE' }).expect(200);
    });

    it('new TABLE type defaults to 2 per order; others stay at 10', async () => {
      const id = await newEvent('Defaults');
      const t = await addType(id, { name: 'T', priceMmk: 100, quota: 1, unit: 'TABLE' });
      expect(t).toMatchObject({ unit: 'TABLE', maxPerOrder: 2 });
      expect((await addType(id, { name: 'T3', priceMmk: 100, quota: 1, unit: 'TABLE', maxPerOrder: 3 })).maxPerOrder).toBe(3);
      const s = await addType(id, { name: 'S', priceMmk: 100, quota: 1 });
      expect(s).toMatchObject({ maxPerOrder: 10 });
      expect('unit' in s).toBe(false);
      await http.post(`${base(id)}/ticket-types`).set(O).send({ name: 'Bad', priceMmk: 1, quota: 1, unit: 'BOX' }).expect(400);
    });

    it('event bodies add `unit` only for table types, and `remaining` counts tables', async () => {
      const ev = await ballroomEvent('Event body');
      await assign(ev.id, [{ sectionKey: 'T', ticketTypeId: ev.x }, { sectionKey: 'S', ticketTypeId: ev.r }]).expect(200);
      await publish(ev.id);
      const body = (await http.get(`/v1/events/${ev.id}`).expect(200)).body;
      const byId = new Map<string, any>(body.ticketTypes.map((t: any) => [t.id, t]));
      expect(byId.get(ev.x)).toMatchObject({ unit: 'TABLE', quota: 12, remaining: 12, seated: true });
      expect('unit' in byId.get(ev.r)).toBe(false);
      expect('unit' in byId.get(ev.y)).toBe(false);
    });
  });

  it('table-only types are listed apart', async () => {
    const ev = await ballroomEvent('Listed apart');
    // R on the stalls, X whole tables on T, Y by the seat on the VIP tables
    await assign(ev.id, [{ sectionKey: 'S', ticketTypeId: ev.r }, { sectionKey: 'T', ticketTypeId: ev.x }, { sectionKey: 'V', ticketTypeId: ev.y }]).expect(200);
    await publish(ev.id);
    const a = (await http.get(`/v1/events/${ev.id}/seats`).expect(200)).body;
    expect(a.types.map((t: any) => t.id)).toEqual([ev.r]);
    const apart = a.tableTypes as any[];
    expect(new Set(apart.map((t) => t.id))).toEqual(new Set([ev.x, ev.y]));
    const x = apart.find((t) => t.id === ev.x);
    expect(x).toMatchObject({ unit: 'TABLE', places: 10, priceMmk: 300_000 });
    const y = apart.find((t) => t.id === ev.y);
    expect('unit' in y).toBe(false);
    expect('places' in y).toBe(false);
    expect(Object.keys(y).sort()).toEqual(['basePriceMmk', 'color', 'id', 'name', 'nameMy', 'nextPrice', 'priceMmk']);
    expect(a.seatTypes).toHaveLength(145);
    expect(a.status).toHaveLength(145);
    // the chars index [...types, ...tableTypes]
    const all = [...a.types, ...apart];
    const typeAt = (i: number) => all[parseInt(a.seatTypes[i], 36)]?.id;
    expect(typeAt(0)).toBe(ev.r);
    expect(typeAt(20)).toBe(ev.x); // T:1:1
    expect(typeAt(20 + 100 + 4 + 10 - 1)).toBe(ev.x); // T:12:10
    expect(typeAt(134)).toBe(ev.y); // V:A:1
    expect(a.seatTypes.slice(134, 145).split('').every((c: string) => all[parseInt(c, 36)].id === ev.y)).toBe(true);
    // a copy of the map without tables: the same first 20 chars, the same layout prefix
    const copy = await ballroomEvent('Rows copy', rowsVersion);
    await assign(copy.id, [{ sectionKey: 'S', ticketTypeId: copy.r }]).expect(200);
    await publish(copy.id);
    const c = (await http.get(`/v1/events/${copy.id}/seats`).expect(200)).body;
    expect(c.tableTypes).toBeUndefined();
    expect(c.seatTypes.slice(0, 20)).toBe(a.seatTypes.slice(0, 20));
    expect(c.status.slice(0, 20)).toBe(a.status.slice(0, 20));
    // a tables-only event: no row type, every type apart; key absent when empty (above)
    const only = await ballroomEvent('Tables only');
    await assign(only.id, [{ sectionKey: 'T', ticketTypeId: only.x }]).expect(200);
    await publish(only.id);
    const t = (await http.get(`/v1/events/${only.id}/seats`).expect(200)).body;
    expect(t.types).toEqual([]);
    expect(t.tableTypes.map((x: any) => x.id)).toEqual([only.x]);
  });

  it('a rows-only event never gains tableTypes, and a type without seats stays in types', async () => {
    const ev = await ballroomEvent('Rows only keys', rowsVersion);
    await assign(ev.id, [{ sectionKey: 'S', ticketTypeId: ev.r }]).expect(200);
    await publish(ev.id);
    const a = (await http.get(`/v1/events/${ev.id}/seats`).expect(200)).body;
    expect('tableTypes' in a).toBe(false);
    expect(a.types.map((t: any) => t.id)).toEqual([ev.r]);
  });

  it('unit stays locked while a rule names the type, even with every seat sold under another type', async () => {
    const ev = await ballroomEvent('Rule locks');
    await assign(ev.id, [{ sectionKey: 'T', ticketTypeId: ev.y }]).expect(200);
    // the seats leave the type (sold under another one), the rule stays
    await prisma.eventSeat.updateMany({ where: { eventId: ev.id }, data: { ticketTypeId: ev.r, status: 'SOLD' } });
    expect(await prisma.eventSeat.count({ where: { ticketTypeId: ev.y } })).toBe(0);
    const r = await http.patch(`${base(ev.id)}/ticket-types/${ev.y}`).set(O).send({ unit: 'TABLE' }).expect(409);
    expect(r.body.reasonCode).toBe('UNIT_LOCKED');
  });

  it('a TABLE type is never sold by quantity', async () => {
    const id = await newEvent('No quantity');
    const free = (await addType(id, { name: 'Free table', priceMmk: 0, quota: 3, unit: 'TABLE' })).id as string;
    const paid = (await addType(id, { name: 'Paid table', priceMmk: 50_000, quota: 3, unit: 'TABLE' })).id as string;
    const ok = (await addType(id, { name: 'Plain', priceMmk: 0, quota: 3 })).id as string;
    await publish(id);
    const B = await login();
    for (const t of [free, paid]) {
      const r = await http.post(`/v1/events/${id}/registrations`).set(B).send({ ticketTypeId: t, quantity: 1 }).expect(400);
      expect(r.body.reasonCode).toBe('TABLE_NEEDS_SEATS');
      const o = await http.post(`/v1/events/${id}/orders`).set(B).send({ items: [{ ticketTypeId: t, quantity: 1 }] }).expect(400);
      expect(o.body.reasonCode).toBe('TABLE_NEEDS_SEATS');
    }
    // a mixed order is refused whole
    await http.post(`/v1/events/${id}/orders`).set(B).send({ items: [{ ticketTypeId: ok, quantity: 1 }, { ticketTypeId: free, quantity: 1 }] }).expect(400);
    expect((await ttRow(free)).sold).toBe(0);
    expect(await prisma.order.count({ where: { eventId: id } })).toBe(0);
    // the plain type still registers
    await http.post(`/v1/events/${id}/registrations`).set(B).send({ ticketTypeId: ok, quantity: 1 }).expect(201);
  });

  it('placeTotals counts places, comps out, standing from counters', async () => {
    const ev = await ballroomEvent('Totals');
    const stand = (await addType(ev.id, { name: 'Bar', priceMmk: 1000, quota: 50 })).id as string;
    await assign(ev.id, [{ sectionKey: 'T', ticketTypeId: ev.x }, { sectionKey: 'S', ticketTypeId: ev.r }, { sectionKey: 'B', ticketTypeId: stand }]).expect(200);
    await prisma.ticketType.update({ where: { id: stand }, data: { quota: 50, sold: 7 } });
    await claim(ev.id, 'T', '12', 'SOLD');
    await recount(ev.id);
    const t = await prisma.$transaction((tx) => placeTotals(tx, ev.id));
    // seated: T (114) + S (20) = 134 on offer, 10 sold; Bar standing 50 / 7; Seat type (y) unseated, quota 1 / 0
    expect(t).toEqual({ soldPlaces: 10 + 7, capacityPlaces: 134 + 50 + 1 });
  });

  describe('a TABLE type on no table yet', () => {
    it('is left out of place totals', async () => {
      const ev = await ballroomEvent('Unassigned totals');
      await prisma.ticketType.update({ where: { id: ev.x }, data: { quota: 5 } });
      await assign(ev.id, [{ sectionKey: 'S', ticketTypeId: ev.r }]).expect(200);
      const t = await prisma.$transaction((tx) => placeTotals(tx, ev.id));
      // seated: S (20); Seat type (y) unseated, quota 1; the table type X (quota 5, no seats) counts nothing
      expect(t).toEqual({ soldPlaces: 0, capacityPlaces: 20 + 1 });
    });

    it('reads remaining 0 in the event body, so the event can read sold out', async () => {
      const ev = await ballroomEvent('Unassigned body');
      await prisma.ticketType.update({ where: { id: ev.x }, data: { quota: 5 } });
      await assign(ev.id, [{ sectionKey: 'S', ticketTypeId: ev.r }, { sectionKey: 'V', ticketTypeId: ev.y }]).expect(200);
      await publish(ev.id);
      let body = (await http.get(`/v1/events/${ev.id}`).expect(200)).body;
      let byId = new Map<string, any>(body.ticketTypes.map((t: any) => [t.id, t]));
      expect(byId.get(ev.x)).toMatchObject({ unit: 'TABLE', quota: 5, remaining: 0, seated: false });
      expect(byId.get(ev.r).remaining).toBeGreaterThan(0);
      expect(body.soldOut).toBe(false);
      // every seat sold: sold out, though the table type still has quota
      await claim(ev.id, 'S', '1', 'SOLD');
      await claim(ev.id, 'S', '2', 'SOLD');
      await prisma.eventSeat.updateMany({ where: { eventId: ev.id, sectionKey: 'V' }, data: { status: 'SOLD' } });
      await recount(ev.id);
      body = (await http.get(`/v1/events/${ev.id}`).expect(200)).body;
      byId = new Map<string, any>(body.ticketTypes.map((t: any) => [t.id, t]));
      expect(byId.get(ev.r).remaining).toBe(0);
      expect(byId.get(ev.y).remaining).toBe(0);
      expect(body.soldOut).toBe(true);
      // once on tables it counts its tables again
      await assign(ev.id, [{ sectionKey: 'S', ticketTypeId: ev.r }, { sectionKey: 'V', ticketTypeId: ev.y }, { sectionKey: 'T', ticketTypeId: ev.x }]).expect(200);
      body = (await http.get(`/v1/events/${ev.id}`).expect(200)).body;
      expect(body.ticketTypes.find((t: any) => t.id === ev.x)).toMatchObject({ quota: 12, remaining: 12, seated: true });
      expect(body.soldOut).toBe(false);
    });
  });

  describe('no route moves part of a whole table', () => {
    /** Every seat of the event and its types' counters: a refusal must leave both exactly as they were. */
    const snapshot = async (eventId: string) => ({
      seats: await prisma.eventSeat.findMany({ where: { eventId }, orderBy: { seatKey: 'asc' } }),
      types: await prisma.ticketType.findMany({ where: { eventId }, orderBy: { id: 'asc' }, select: { id: true, quota: true, sold: true, held: true, offered: true } }),
    });
    const refused = (r: request.Response, tables: string[]) => {
      expect(r.status).toBe(409);
      expect(r.body).toMatchObject({ reasonCode: 'WHOLE_TABLE', tables });
      expect('takenSeats' in r.body).toBe(false);
    };
    /** Published ballroom event: T whole tables (X), V by the seat (Y), S rows (R); `extra` rules come first. */
    async function tablesEvent(title: string, extra: (ev: { id: string; x: string; y: string; r: string }) => Promise<object[]> = async () => []) {
      const ev = await ballroomEvent(title);
      await assign(ev.id, [...(await extra(ev)), { sectionKey: 'T', ticketTypeId: ev.x }, { sectionKey: 'V', ticketTypeId: ev.y }, { sectionKey: 'S', ticketTypeId: ev.r }]).expect(200);
      await publish(ev.id);
      return ev;
    }
    const userOf = async (b: Record<string, string>) => prisma.user.findFirstOrThrow({ where: { phone: normalizeMyanmarPhone(b.phone)! } });

    it('createOrder with 3 of 10 places -> 409 WHOLE_TABLE, nothing held', async () => {
      const ev = await tablesEvent('Part buy');
      const before = await snapshot(ev.id);
      const B = await login();
      const keys = (await keysOf(ev.id, 'T', '12')).slice(0, 3);
      refused(await http.post(`/v1/events/${ev.id}/orders`).set(B).send({ seats: keys }), ['T:12']);
      // with a row seat and a by-the-seat place in the same order: still refused whole
      refused(await http.post(`/v1/events/${ev.id}/orders`).set(B).send({ seats: [...keys, 'S:1:1', 'V:A:1'] }), ['T:12']);
      expect(await snapshot(ev.id)).toEqual(before);
      expect(await prisma.order.count({ where: { eventId: ev.id } })).toBe(0);
    });

    it('guest hold of 1 place -> 409', async () => {
      const ev = await tablesEvent('Part hold');
      const before = await snapshot(ev.id);
      refused(await http.post(`${seating(ev.id)}/hold`).set(O).send({ seats: ['T:12:1'], label: 'VIP' }), ['T:12']);
      expect(await snapshot(ev.id)).toEqual(before);
    });

    it('release 1 place of a held table -> 409', async () => {
      const ev = await tablesEvent('Part release');
      await http.post(`${seating(ev.id)}/hold`).set(O).send({ seats: await keysOf(ev.id, 'T', '12'), label: 'VIP' }).expect(201);
      const before = await snapshot(ev.id);
      refused(await http.post(`${seating(ev.id)}/release`).set(O).send({ seats: ['T:12:4'] }), ['T:12']);
      expect(await snapshot(ev.id)).toEqual(before);
      // the whole table releases
      await http.post(`${seating(ev.id)}/release`).set(O).send({ seats: await keysOf(ev.id, 'T', '12') }).expect(200);
      expect((await placesOf(ev.id, 'T', '12')).every((s) => s.status === 'AVAILABLE')).toBe(true);
    });

    it('guest tickets on 2 of 10 held places -> 409', async () => {
      const ev = await tablesEvent('Part issue');
      const keys = await keysOf(ev.id, 'T', '12');
      await http.post(`${seating(ev.id)}/hold`).set(O).send({ seats: keys, label: 'VIP' }).expect(201);
      const before = await snapshot(ev.id);
      refused(await http.post(`${seating(ev.id)}/comps`).set(O).send({ seats: keys.slice(0, 2), guestName: 'Daw Mya', phone: newPhone() }), ['T:12']);
      expect(await snapshot(ev.id)).toEqual(before);
      expect(await prisma.order.count({ where: { eventId: ev.id } })).toBe(0);
    });

    it('free ticket cancel of a table place -> 409, and canCancel is false', async () => {
      // A free whole-table type on table 11 (4 places), bought whole
      let z = '';
      const ev = await tablesEvent('Part cancel', async (e) => {
        z = (await addType(e.id, { name: 'Free table', priceMmk: 0, quota: 1, unit: 'TABLE' })).id as string;
        return [{ sectionKey: 'T', rowLabel: '11', ticketTypeId: z }];
      });
      const B = await login();
      await http.post(`/v1/events/${ev.id}/orders`).set(B).send({ seats: await keysOf(ev.id, 'T', '11') }).expect(201);
      expect((await placesOf(ev.id, 'T', '11')).every((s) => s.status === 'SOLD')).toBe(true);
      const mine = (await http.get('/v1/me/tickets').set(B).expect(200)).body.filter((t: any) => t.event.id === ev.id);
      expect(mine).toHaveLength(4);
      for (const t of mine) expect(t.canCancel).toBe(false);
      const before = await snapshot(ev.id);
      const r = await http.post(`/v1/me/tickets/${mine[0].id}/cancel`).set(B).expect(409);
      expect(r.body.message).toBe("A place at a whole table can't be cancelled on its own");
      expect(await snapshot(ev.id)).toEqual(before);
      expect(await prisma.ticket.count({ where: { ticketTypeId: z, status: 'VALID' } })).toBe(4);
    });

    it('waitlist join on the table type -> 409 NO_WAITLIST_FOR_TABLES', async () => {
      const ev = await tablesEvent('No line');
      // sold out, so only the unit stands in the way
      await prisma.eventSeat.updateMany({ where: { eventId: ev.id, ticketTypeId: ev.x }, data: { status: 'SOLD' } });
      await recount(ev.id);
      const B = await login();
      const r = await http.post(`/v1/ticket-types/${ev.x}/waitlist`).set(B).send({ quantity: 1 }).expect(409);
      expect(r.body.reasonCode).toBe('NO_WAITLIST_FOR_TABLES');
      expect(await prisma.waitlistEntry.count({ where: { ticketTypeId: ev.x } })).toBe(0);
    });

    it('a released whole table with people waiting for another type goes back whole', async () => {
      let p = '';
      const ev = await tablesEvent('Back whole', async (e) => {
        p = (await addType(e.id, { name: 'Paid table', priceMmk: 50_000, quota: 1, unit: 'TABLE' })).id as string;
        return [{ sectionKey: 'T', rowLabel: '10', ticketTypeId: p }];
      });
      // People wait for the rows type, and (rows left from before the rule) for the table types themselves
      const W = await userOf(await login());
      for (const t of [ev.r, ev.x, p]) await prisma.waitlistEntry.create({ data: { ticketTypeId: t, userId: W.id, quantity: 1, status: 'WAITING' } });
      // assignments: seats newly on sale for a table type are not kept for the line
      await assign(ev.id, [{ sectionKey: 'T', rowLabel: '10', ticketTypeId: p }, { sectionKey: 'T', ticketTypeId: ev.x }, { sectionKey: 'V', ticketTypeId: ev.y }, { sectionKey: 'S', ticketTypeId: ev.r }]).expect(200);
      expect(await prisma.eventSeat.count({ where: { eventId: ev.id, sectionKey: 'T', status: { not: 'AVAILABLE' } } })).toBe(0);
      // guest release
      const k12 = await keysOf(ev.id, 'T', '12');
      await http.post(`${seating(ev.id)}/hold`).set(O).send({ seats: k12, label: 'VIP' }).expect(201);
      await http.post(`${seating(ev.id)}/release`).set(O).send({ seats: k12 }).expect(200);
      expect((await placesOf(ev.id, 'T', '12')).map((s) => s.status)).toEqual(Array(10).fill('AVAILABLE'));
      // a checkout hold cancelled by the buyer
      const B = await login();
      const k10 = await keysOf(ev.id, 'T', '10');
      const o = await http.post(`/v1/events/${ev.id}/orders`).set(B).send({ seats: k10 }).expect(201);
      expect((await placesOf(ev.id, 'T', '10')).every((s) => s.status === 'CHECKOUT_HOLD')).toBe(true);
      await http.post(`/v1/orders/${o.body.id}/cancel`).set(B).expect(200);
      expect((await placesOf(ev.id, 'T', '10')).map((s) => s.status)).toEqual(Array(10).fill('AVAILABLE'));
      // the waiting-list sweeper: a table type's reserved places all go back, nobody is offered part of a table
      await claim(ev.id, 'T', '9', 'WAITLIST_HOLD');
      await recount(ev.id);
      await app.get(WaitlistService).assignOffers(new Date());
      expect((await placesOf(ev.id, 'T', '9')).map((s) => s.status)).toEqual(Array(10).fill('AVAILABLE'));
      expect(await prisma.waitlistEntry.count({ where: { ticketTypeId: { in: [ev.x, p] }, status: { not: 'WAITING' } } })).toBe(0);
      expect(await ttRow(ev.x)).toMatchObject({ quota: 11, sold: 0, held: 0, offered: 0 });
      expect(await ttRow(p)).toMatchObject({ quota: 1, sold: 0, held: 0, offered: 0 });
    });

    it('by-the-seat table: hold or buy one place works', async () => {
      const ev = await tablesEvent('By the seat');
      await http.post(`${seating(ev.id)}/hold`).set(O).send({ seats: ['V:A:1'], label: 'VIP' }).expect(201);
      await http.post(`${seating(ev.id)}/release`).set(O).send({ seats: ['V:A:1'] }).expect(200);
      const B = await login();
      await http.post(`/v1/events/${ev.id}/orders`).set(B).send({ seats: ['V:A:2'] }).expect(201);
      expect((await prisma.eventSeat.findFirstOrThrow({ where: { eventId: ev.id, seatKey: 'V:A:2' } })).status).toBe('CHECKOUT_HOLD');
      expect((await prisma.eventSeat.findFirstOrThrow({ where: { eventId: ev.id, seatKey: 'V:A:1' } })).status).toBe('AVAILABLE');
    });
  });
  describe('guest tickets on tables', () => {
    async function guestEvent(title: string) {
      const ev = await ballroomEvent(title);
      await assign(ev.id, [{ sectionKey: 'T', ticketTypeId: ev.x }, { sectionKey: 'V', ticketTypeId: ev.y }, { sectionKey: 'S', ticketTypeId: ev.r }]).expect(200);
      await publish(ev.id);
      return ev;
    }
    const guestsOf = async (eventId: string) => (await http.get(`${seating(eventId)}/guests`).set(O).expect(200)).body as any[];
    const statuses = async (eventId: string, row: string, section = 'T') => (await placesOf(eventId, section, row)).map((s) => s.status);
    const snap = async (eventId: string) => ({
      seats: await prisma.eventSeat.findMany({ where: { eventId }, orderBy: { seatKey: 'asc' } }),
      tickets: await prisma.ticket.findMany({ where: { ticketType: { eventId } }, orderBy: { id: 'asc' } }),
    });

    it('guest hold, issue and revoke on a whole table', async () => {
      const ev = await guestEvent('Guest table');
      const keys = await keysOf(ev.id, 'T', '12');
      expect(keys).toHaveLength(10);
      const sendSms = jest.spyOn(app.get(SmsService), 'send');
      try {
        await http.post(`${seating(ev.id)}/hold`).set(O).send({ seats: keys, label: 'VIP' }).expect(201);
        expect(await statuses(ev.id, '12')).toEqual(Array(10).fill('GUEST_HOLD'));
        const phone = newPhone();
        const r = await http.post(`${seating(ev.id)}/comps`).set(O).send({ seats: keys, guestName: 'Daw Mya', phone }).expect(201);
        expect(r.body.tickets).toHaveLength(10);
        await app.get(NotifyService).idle();
        const guest = await prisma.user.findFirstOrThrow({ where: { phone: normalizeMyanmarPhone(phone)! } });
        // one order, one phone, one inbox message; push and inbox only, never SMS
        expect(await prisma.order.count({ where: { eventId: ev.id, channel: 'COMP' } })).toBe(1);
        expect(await prisma.notification.count({ where: { userId: guest.id, kind: 'ticket_received' } })).toBe(1);
        expect(sendSms).not.toHaveBeenCalled();
        // comps stay out of sold, and the table counts as comp
        expect(await ttRow(ev.x)).toMatchObject({ quota: 11, sold: 0, held: 0 });
        const o = (await http.get(seating(ev.id)).set(O).expect(200)).body;
        expect(o.counts[ev.x].tables).toMatchObject({ comp: 1, sold: 0, guest: 0, total: 12 });
        // the guest list tells which table each place belongs to; row places have none
        const rows = (await guestsOf(ev.id)).filter((g) => g.orderId === r.body.orderId);
        expect(rows).toHaveLength(10);
        for (const g of rows) expect(g.tableKey).toBe('T:12');
      } finally {
        sendSms.mockRestore();
      }
    });

    it('revoking one guest ticket of a whole table is refused', async () => {
      const ev = await guestEvent('Revoke one');
      const keys = await keysOf(ev.id, 'T', '12');
      await http.post(`${seating(ev.id)}/hold`).set(O).send({ seats: keys, label: 'VIP' }).expect(201);
      await http.post(`${seating(ev.id)}/comps`).set(O).send({ seats: keys, guestName: 'Daw Mya', phone: newPhone() }).expect(201);
      const before = await snap(ev.id);
      const g = (await guestsOf(ev.id)).filter((x) => x.tableKey === 'T:12');
      for (const body of [undefined, {}, { wholeTable: false }]) {
        const r = await http.post(`${seating(ev.id)}/comps/${g[0].id}/revoke`).set(O).send(body as object).expect(409);
        expect(r.body).toMatchObject({ reasonCode: 'WHOLE_TABLE', tables: ['T:12'] });
        expect('takenSeats' in r.body).toBe(false);
      }
      expect(await snap(ev.id)).toEqual(before);
    });

    it('whole revoke returns the table to GUEST_HOLD together, and it releases whole', async () => {
      const ev = await guestEvent('Revoke whole');
      const keys = await keysOf(ev.id, 'T', '12');
      await http.post(`${seating(ev.id)}/hold`).set(O).send({ seats: keys, label: 'VIP' }).expect(201);
      const r = await http.post(`${seating(ev.id)}/comps`).set(O).send({ seats: keys, guestName: 'Daw Mya', phone: newPhone() }).expect(201);
      const g = (await guestsOf(ev.id)).filter((x) => x.tableKey === 'T:12');
      await http.post(`${seating(ev.id)}/comps/${g[3].id}/revoke`).set(O).send({ wholeTable: true }).expect(200);
      expect(await statuses(ev.id, '12')).toEqual(Array(10).fill('GUEST_HOLD'));
      expect((await prisma.ticket.findMany({ where: { orderId: r.body.orderId } })).every((t) => t.status === 'VOID')).toBe(true);
      expect((await prisma.order.findUniqueOrThrow({ where: { id: r.body.orderId } })).status).toBe('CANCELLED');
      expect((await placesOf(ev.id, 'T', '12')).every((s) => s.holdLabel === 'VIP' && s.ticketId === null && s.orderId === null)).toBe(true);
      // revoking again: already revoked, nothing moves
      await http.post(`${seating(ev.id)}/comps/${g[3].id}/revoke`).set(O).send({ wholeTable: true }).expect(409);
      // the held whole table releases whole, under the current rule
      await http.post(`${seating(ev.id)}/release`).set(O).send({ seats: keys }).expect(200);
      expect(await statuses(ev.id, '12')).toEqual(Array(10).fill('AVAILABLE'));
      expect(await ttRow(ev.x)).toMatchObject({ quota: 12, sold: 0, held: 0 });
    });

    it('whole revoke with one place checked in -> 409, all still VALID', async () => {
      const ev = await guestEvent('Revoke checked in');
      const keys = await keysOf(ev.id, 'T', '12');
      await http.post(`${seating(ev.id)}/hold`).set(O).send({ seats: keys, label: 'VIP' }).expect(201);
      await http.post(`${seating(ev.id)}/comps`).set(O).send({ seats: keys, guestName: 'Daw Mya', phone: newPhone() }).expect(201);
      const g = (await guestsOf(ev.id)).filter((x) => x.tableKey === 'T:12');
      await prisma.ticket.update({ where: { id: g[7].id }, data: { status: 'CHECKED_IN' } });
      const before = await snap(ev.id);
      const r = await http.post(`${seating(ev.id)}/comps/${g[0].id}/revoke`).set(O).send({ wholeTable: true }).expect(409);
      expect(r.body.reasonCode).toBe('GUEST_ALREADY_CHECKED_IN');
      expect(await snap(ev.id)).toEqual(before);
      expect(await prisma.ticket.count({ where: { id: { in: g.map((x) => x.id) }, status: 'VALID' } })).toBe(9);
    });

    it('by-the-seat table: single revoke works as today, rows carry no tableKey', async () => {
      const ev = await guestEvent('Revoke by seat');
      await http.post(`${seating(ev.id)}/hold`).set(O).send({ seats: ['V:A:1', 'V:A:2', 'S:1:1'], label: 'VIP' }).expect(201);
      await http.post(`${seating(ev.id)}/comps`).set(O).send({ seats: ['V:A:1', 'V:A:2', 'S:1:1'], guestName: 'Daw Mya', phone: newPhone() }).expect(201);
      const g = await guestsOf(ev.id);
      const one = g.find((x) => x.seatKey === 'V:A:1');
      expect(one.tableKey).toBe('V:A'); // a place of a table, though sold by the seat
      expect('tableKey' in g.find((x) => x.seatKey === 'S:1:1')).toBe(false);
      await http.post(`${seating(ev.id)}/comps/${one.id}/revoke`).set(O).send({}).expect(200);
      expect((await prisma.eventSeat.findFirstOrThrow({ where: { eventId: ev.id, seatKey: 'V:A:1' } })).status).toBe('GUEST_HOLD');
      expect((await prisma.eventSeat.findFirstOrThrow({ where: { eventId: ev.id, seatKey: 'V:A:2' } })).status).toBe('SOLD');
      // a row seat revokes with no body, as old callers send
      const row = g.find((x) => x.seatKey === 'S:1:1');
      await http.post(`${seating(ev.id)}/comps/${row.id}/revoke`).set(O).expect(200);
    });
    it('whole revoke: counters back, old QR rejected at the gate', async () => {
      const ev = await guestEvent('Revoke counters');
      const keys = await keysOf(ev.id, 'T', '12');
      await http.post(`${seating(ev.id)}/hold`).set(O).send({ seats: keys, label: 'VIP' }).expect(201);
      await http.post(`${seating(ev.id)}/comps`).set(O).send({ seats: keys, guestName: 'Daw Mya', phone: newPhone() }).expect(201);
      let o = (await http.get(seating(ev.id)).set(O).expect(200)).body;
      expect(o.counts[ev.x].tables).toMatchObject({ comp: 1, guest: 0 });
      const g = (await guestsOf(ev.id)).filter((x) => x.tableKey === 'T:12');
      const t0 = await prisma.ticket.findUniqueOrThrow({ where: { id: g[0].id } });
      const oldQr = app.get(TicketTokenService).sign({ tid: t0.id, eid: ev.id, tt: t0.ticketTypeId, v: t0.qrVersion });
      await http.post(`${seating(ev.id)}/comps/${g[0].id}/revoke`).set(O).send({ wholeTable: true }).expect(200);
      o = (await http.get(seating(ev.id)).set(O).expect(200)).body;
      expect(o.counts[ev.x].tables).toMatchObject({ comp: 0, guest: 1, sold: 0, total: 12 });
      expect(o.counts[ev.x]).toMatchObject({ comp: 0, guest: 10 });
      const scan = await http.post(`/v1/crew/events/${ev.id}/scan`).set(O).send({ qr: oldQr }).expect(200);
      expect(scan.body.result).toBe('INVALID');
    });

    it('whole revoke is complete or refused', async () => {
      const ev = await guestEvent('Revoke complete');
      const keys = await keysOf(ev.id, 'T', '12');
      await http.post(`${seating(ev.id)}/hold`).set(O).send({ seats: keys, label: 'VIP' }).expect(201);
      await http.post(`${seating(ev.id)}/comps`).set(O).send({ seats: keys, guestName: 'Daw Mya', phone: newPhone() }).expect(201);
      const g = (await guestsOf(ev.id)).filter((x) => x.tableKey === 'T:12');
      // a bad state built by hand: one place's ticket is no longer a comp
      await prisma.ticket.update({ where: { id: g[9].id }, data: { isComplimentary: false } });
      const before = await snap(ev.id);
      const r = await http.post(`${seating(ev.id)}/comps/${g[0].id}/revoke`).set(O).send({ wholeTable: true }).expect(409);
      expect(r.body).toMatchObject({ reasonCode: 'WHOLE_TABLE', tables: ['T:12'] });
      expect(await snap(ev.id)).toEqual(before);
    });

    it('wholeTable on a by-the-seat table or a row seat revokes just that ticket', async () => {
      const ev = await guestEvent('Whole flag, by seat');
      const seats = ['V:A:1', 'V:A:2', 'S:1:1', 'S:1:2'];
      await http.post(`${seating(ev.id)}/hold`).set(O).send({ seats, label: 'VIP' }).expect(201);
      await http.post(`${seating(ev.id)}/comps`).set(O).send({ seats, guestName: 'Daw Mya', phone: newPhone() }).expect(201);
      const g = await guestsOf(ev.id);
      const id = (k: string) => g.find((x) => x.seatKey === k).id as string;
      await http.post(`${seating(ev.id)}/comps/${id('V:A:1')}/revoke`).set(O).send({ wholeTable: true }).expect(200);
      await http.post(`${seating(ev.id)}/comps/${id('S:1:1')}/revoke`).set(O).send({ wholeTable: true }).expect(200);
      const st = async (k: string) => (await prisma.eventSeat.findFirstOrThrow({ where: { eventId: ev.id, seatKey: k } })).status;
      expect([await st('V:A:1'), await st('V:A:2'), await st('S:1:1'), await st('S:1:2')]).toEqual(['GUEST_HOLD', 'SOLD', 'GUEST_HOLD', 'SOLD']);
    });
  });
  describe('buying tables', () => {
    const tokenOf = (url: string) => new URL(url).searchParams.get('t')!;
    const pathOf = (url: string) => new URL(url).pathname;
    const svc = () => app.get(PaymentsService);
    const buy = (eventId: string, B: Record<string, string>, body: object) => http.post(`/v1/events/${eventId}/orders`).set(B).send(body);
    /** Starts a mock payment; `finish` completes it (the provider's page). */
    async function startPay(B: Record<string, string>, orderId: string) {
      const p = await http.post(`/v1/orders/${orderId}/pay`).set(B).send({ provider: 'MOCK' }).expect(200);
      const url = p.body.payment.action.url as string;
      return { finish: () => http.post(`${pathOf(url)}/pay`).type('form').send({ t: tokenOf(url) }).expect(201) };
    }
    const pay = async (B: Record<string, string>, orderId: string) => (await startPay(B, orderId)).finish();
    /** Published ballroom event: T whole tables (X, 300,000 per table), V by the seat (Y), S rows (R); 5 % commission. */
    async function tablesEvent(title: string, extra: (ev: { id: string; x: string; y: string; r: string }) => Promise<object[]> = async () => []) {
      const ev = await ballroomEvent(title);
      await assign(ev.id, [...(await extra(ev)), { sectionKey: 'T', ticketTypeId: ev.x }, { sectionKey: 'V', ticketTypeId: ev.y }, { sectionKey: 'S', ticketTypeId: ev.r }]).expect(200);
      await prisma.feeRule.create({ data: { scope: 'EVENT', scopeId: ev.id, percentBp: 500 } });
      await publish(ev.id);
      return ev;
    }
    const T12 = { key: 'T:12', label: 'Ballroom · Table 12', labelMy: 'ခန်းမ · စားပွဲ 12', places: 10 };
    const statuses = async (eventId: string, row: string, section = 'T') => (await placesOf(eventId, section, row)).map((s) => s.status);
    const balanced = async (refIds: string[]) => {
      const all = await prisma.ledgerEntry.findMany({ where: { refId: { in: refIds } } });
      expect(all.length).toBeGreaterThan(0);
      expect(all.reduce((s, l) => s + l.debitMmk, 0n)).toBe(all.reduce((s, l) => s + l.creditMmk, 0n));
      return all;
    };

    it('buy a whole table', async () => {
      const ev = await tablesEvent('Buy table');
      const B = await login();
      const keys = await keysOf(ev.id, 'T', '12');
      const o = await buy(ev.id, B, { seats: keys }).expect(201);
      expect(o.body).toMatchObject({ status: 'PENDING_PAYMENT', subtotalMmk: 300_000, discountMmk: 0, totalMmk: 300_000 });
      expect(o.body.items).toHaveLength(1);
      expect(o.body.items[0]).toMatchObject({ ticketTypeId: ev.x, quantity: 1, unitPriceMmk: 300_000, unit: 'TABLE', tables: [T12] });
      expect(o.body.items[0].seats.map((s: any) => s.seatKey)).toEqual(keys);
      expect(await ttRow(ev.x)).toMatchObject({ held: 1, sold: 0 });
      await pay(B, o.body.id);
      const paid = await http.get(`/v1/orders/${o.body.id}`).set(B).expect(200);
      expect(paid.body.status).toBe('PAID');
      expect(paid.body.ticketIds).toHaveLength(10);
      expect(await statuses(ev.id, '12')).toEqual(Array(10).fill('SOLD'));
      expect(await ttRow(ev.x)).toMatchObject({ held: 0, sold: 1 });
      // commission on the total, ledger balanced
      const row = await prisma.order.findUniqueOrThrow({ where: { id: o.body.id } });
      expect(row.commissionMmk).toBe(15_000n);
      const lines = await balanced([o.body.id]);
      const by = (a: string) => lines.find((l) => l.account === a)!;
      expect(by('provider_clearing:MOCK').debitMmk).toBe(300_000n);
      expect(by('platform_commission').creditMmk).toBe(15_000n);
      expect(by(`organizer_payable:${orgId}`).creditMmk).toBe(285_000n);
    });

    it('two buyers racing for one table: exactly one wins', async () => {
      let z = '';
      const ev = await tablesEvent('Race', async (e) => {
        z = (await addType(e.id, { name: 'Free table', priceMmk: 0, quota: 1, unit: 'TABLE' })).id as string;
        return [{ sectionKey: 'T', rowLabel: '12', ticketTypeId: z }];
      });
      const keys = await keysOf(ev.id, 'T', '12');
      const buyers = await Promise.all(Array.from({ length: 20 }, () => login()));
      const res = await Promise.all(buyers.map((B) => buy(ev.id, B, { seats: keys })));
      expect(res.map((r) => r.status).sort()).toEqual([201, ...Array(19).fill(409)]);
      expect(await statuses(ev.id, '12')).toEqual(Array(10).fill('SOLD'));
      expect(await prisma.ticket.count({ where: { ticketTypeId: z } })).toBe(10);
      expect(await ttRow(z)).toMatchObject({ sold: 1, held: 0 });
    });

    it('hold expiry frees the whole table', async () => {
      const ev = await tablesEvent('Expiry');
      const B = await login();
      const o = await buy(ev.id, B, { seats: await keysOf(ev.id, 'T', '12') }).expect(201);
      expect(await statuses(ev.id, '12')).toEqual(Array(10).fill('CHECKOUT_HOLD'));
      await expireHold(prisma, svc(), o.body.id);
      expect(await statuses(ev.id, '12')).toEqual(Array(10).fill('AVAILABLE'));
      expect(await ttRow(ev.x)).toMatchObject({ held: 0, sold: 0 });
    });

    it('late payment after expiry re-claims the whole table or goes to review', async () => {
      const ev = await tablesEvent('Late');
      // the table still free: the late payment takes it whole
      const B = await login();
      const o = await buy(ev.id, B, { seats: await keysOf(ev.id, 'T', '12') }).expect(201);
      const p = await startPay(B, o.body.id);
      await expireHold(prisma, svc(), o.body.id);
      expect(await statuses(ev.id, '12')).toEqual(Array(10).fill('AVAILABLE'));
      await p.finish();
      const done = await prisma.order.findUniqueOrThrow({ where: { id: o.body.id }, include: { tickets: true } });
      expect(done).toMatchObject({ status: 'PAID', needsReview: false });
      expect(done.tickets).toHaveLength(10);
      expect(await statuses(ev.id, '12')).toEqual(Array(10).fill('SOLD'));
      expect(await ttRow(ev.x)).toMatchObject({ held: 0, sold: 1 });
      // one place taken meanwhile (the table went by the seat after the hold expired): review, nothing issued
      const B2 = await login();
      const o2 = await buy(ev.id, B2, { seats: await keysOf(ev.id, 'T', '5') }).expect(201);
      const p2 = await startPay(B2, o2.body.id);
      await expireHold(prisma, svc(), o2.body.id);
      await assign(ev.id, [{ sectionKey: 'T', rowLabel: '5', ticketTypeId: ev.y }, { sectionKey: 'T', ticketTypeId: ev.x }, { sectionKey: 'V', ticketTypeId: ev.y }, { sectionKey: 'S', ticketTypeId: ev.r }]).expect(200);
      const C = await login();
      await buy(ev.id, C, { seats: ['T:5:3'] }).expect(201);
      await p2.finish();
      const late = await prisma.order.findUniqueOrThrow({ where: { id: o2.body.id }, include: { tickets: true } });
      expect(late).toMatchObject({ status: 'PAID', needsReview: true });
      expect(late.tickets).toHaveLength(0);
      expect(await prisma.eventSeat.count({ where: { eventId: ev.id, orderId: o2.body.id } })).toBe(0);
      const t5 = await placesOf(ev.id, 'T', '5');
      expect(t5.filter((s) => s.seatKey !== 'T:5:3').map((s) => s.status)).toEqual(Array(9).fill('AVAILABLE'));
      expect(t5.find((s) => s.seatKey === 'T:5:3')!.status).toBe('CHECKOUT_HOLD');
      await balanced([o.body.id, o2.body.id]);
    });

    it('a late payment whose table is now split between types goes to review whole', async () => {
      const ev = await tablesEvent('Late split');
      const B = await login();
      const o = await buy(ev.id, B, { seats: await keysOf(ev.id, 'T', '12') }).expect(201);
      const p = await startPay(B, o.body.id);
      await expireHold(prisma, svc(), o.body.id);
      // the table goes back on sale and a guest hold takes it whole
      await http.post(`${seating(ev.id)}/hold`).set(O).send({ seats: await keysOf(ev.id, 'T', '12'), label: 'VIP' }).expect(201);
      await p.finish();
      const late = await prisma.order.findUniqueOrThrow({ where: { id: o.body.id }, include: { tickets: true } });
      expect(late).toMatchObject({ status: 'PAID', needsReview: true });
      expect(late.tickets).toHaveLength(0);
      expect(await statuses(ev.id, '12')).toEqual(Array(10).fill('GUEST_HOLD'));
    });

    it('admin refund returns the whole table', async () => {
      const ev = await tablesEvent('Refund');
      const B = await login();
      const o = await buy(ev.id, B, { seats: await keysOf(ev.id, 'T', '12') }).expect(201);
      await pay(B, o.body.id);
      expect(await ttRow(ev.x)).toMatchObject({ sold: 1 });
      const r = await http.post(`/v1/admin/finance/orders/${o.body.id}/refund`).set(A).send({ reason: 'Buyer request' }).expect(200);
      expect(r.body).toMatchObject({ status: 'REFUNDED' });
      expect(r.body.refunds[0]).toMatchObject({ amountMmk: 300_000 });
      expect(await prisma.ticket.count({ where: { orderId: o.body.id, status: 'REFUNDED' } })).toBe(10);
      expect(await statuses(ev.id, '12')).toEqual(Array(10).fill('AVAILABLE'));
      expect(await ttRow(ev.x)).toMatchObject({ sold: 0, held: 0 });
      const refunds = (await prisma.refund.findMany({ where: { orderId: o.body.id } })).map((x) => x.id);
      await balanced([o.body.id, ...refunds]);
    });

    it('by-the-seat table bought by two buyers', async () => {
      let w = '';
      const ev = await tablesEvent('Two buyers', async (e) => {
        w = (await addType(e.id, { name: 'Place', priceMmk: 10_000, quota: 1, maxPerOrder: 5 })).id as string;
        return [{ sectionKey: 'T', rowLabel: '12', ticketTypeId: w }];
      });
      const keys = await keysOf(ev.id, 'T', '12');
      const B1 = await login();
      const B2 = await login();
      const o1 = await buy(ev.id, B1, { seats: keys.slice(0, 5) }).expect(201);
      const o2 = await buy(ev.id, B2, { seats: keys.slice(5) }).expect(201);
      for (const o of [o1, o2]) {
        expect(o.body.items).toHaveLength(1);
        expect(o.body.items[0]).toMatchObject({ ticketTypeId: w, quantity: 5, unitPriceMmk: 10_000 });
        expect('unit' in o.body.items[0]).toBe(false);
        expect('tables' in o.body.items[0]).toBe(false);
        expect(o.body.totalMmk).toBe(50_000);
      }
      // the same place for both: one wins
      await buy(ev.id, await login(), { seats: [keys[0]] }).expect(409);
      expect(await statuses(ev.id, '12')).toEqual(Array(10).fill('CHECKOUT_HOLD'));
    });

    it('mixed order', async () => {
      const ev = await tablesEvent('Mixed');
      const B = await login();
      const keys = await keysOf(ev.id, 'T', '12');
      const o = await buy(ev.id, B, { seats: ['S:1:1', 'S:1:2', ...keys] }).expect(201);
      expect(o.body.items).toHaveLength(2);
      const byType = new Map<string, any>(o.body.items.map((i: any) => [i.ticketTypeId, i]));
      expect(byType.get(ev.r)).toMatchObject({ quantity: 2, unitPriceMmk: 20_000 });
      expect('unit' in byType.get(ev.r)).toBe(false);
      expect(byType.get(ev.x)).toMatchObject({ quantity: 1, unitPriceMmk: 300_000, unit: 'TABLE', tables: [T12] });
      expect(o.body).toMatchObject({ subtotalMmk: 340_000, totalMmk: 340_000 });
      await pay(B, o.body.id);
      expect(await prisma.ticket.count({ where: { orderId: o.body.id } })).toBe(12);
      expect((await prisma.order.findUniqueOrThrow({ where: { id: o.body.id } })).commissionMmk).toBe(17_000n);
    });

    it('limits count tables', async () => {
      let f = '';
      const ev = await tablesEvent('Limits', async (e) => {
        f = (await addType(e.id, { name: 'Free table', priceMmk: 0, quota: 1, unit: 'TABLE' })).id as string; // default: 2 per order
        return [{ sectionKey: 'T', rowLabel: '1', ticketTypeId: f }, { sectionKey: 'T', rowLabel: '2', ticketTypeId: f }, { sectionKey: 'T', rowLabel: '3', ticketTypeId: f }, { sectionKey: 'T', rowLabel: '4', ticketTypeId: f }, { sectionKey: 'T', rowLabel: '6', ticketTypeId: f }];
      });
      const k = async (...tables: string[]) => (await Promise.all(tables.map((t) => keysOf(ev.id, 'T', t)))).flat();
      const B = await login();
      // 3 tables in one order: over the per-order limit
      await buy(ev.id, B, { seats: await k('1', '2', '3') }).expect(400);
      // 2, then 1 more: over the per-person limit
      await buy(ev.id, B, { seats: await k('1', '2') }).expect(201);
      const r = await buy(ev.id, B, { seats: await k('3') }).expect(409);
      expect(r.body.message).toMatch(/limit is 2/);
      // passing places on changes nothing: B is still at 2, the receiver at 0
      const C = await login();
      const mine = (await http.get('/v1/me/tickets').set(B).expect(200)).body.filter((t: any) => t.event.id === ev.id && t.seatKey?.startsWith('T:1:'));
      expect(mine).toHaveLength(10);
      for (const t of mine) await http.post(`/v1/me/tickets/${t.id}/transfer`).set(B).send({ phone: C.phone }).expect((x) => expect(x.status).toBeLessThan(300));
      await buy(ev.id, B, { seats: await k('3') }).expect(409);
      await buy(ev.id, C, { seats: await k('3', '4') }).expect(201);
      // 49 keys: refused by the request check
      const D = await login();
      const many = await k('7', '8', '9', '10', '5');
      expect(many).toHaveLength(50);
      await buy(ev.id, D, { seats: many.slice(0, 49) }).expect(400);
      // 21 row places (20 stalls + 1 by-the-seat place): over 20
      await prisma.ticketType.updateMany({ where: { id: { in: [ev.r, ev.y] } }, data: { maxPerOrder: 50 } });
      const stalls = [...(await keysOf(ev.id, 'S', '1')), ...(await keysOf(ev.id, 'S', '2'))];
      expect(stalls).toHaveLength(20);
      const r21 = await buy(ev.id, D, { seats: [...stalls, 'V:A:1'] }).expect(400);
      expect(r21.body.message).toMatch(/20/);
      // 20 row places and a table (30 places) is fine
      const ok = await buy(ev.id, D, { seats: [...stalls, ...(await k('12'))] }).expect(201);
      expect(ok.body.items.map((i: any) => i.quantity).sort((a: number, b: number) => a - b)).toEqual([1, 20]);
    });

    it('group discount ignores whole tables', async () => {
      const ev = await tablesEvent('Group');
      await http.put(`${base(ev.id)}/group-discounts`).set(O).send({ tiers: [{ minQuantity: 4, percentBp: 1000 }] }).expect((x) => expect(x.status).toBeLessThan(300));
      const B = await login();
      // 1 table + 3 seats: 4 "tickets" but only 3 seats: no tier
      const a = await buy(ev.id, B, { seats: [...(await keysOf(ev.id, 'T', '12')), 'S:1:1', 'S:1:2', 'S:1:3'] }).expect(201);
      expect(a.body).toMatchObject({ subtotalMmk: 360_000, discountMmk: 0, totalMmk: 360_000, groupDiscountBp: null });
      // 4 seats + a table: 10 % of the seats only
      const C = await login();
      const c = await buy(ev.id, C, { seats: ['S:2:1', 'S:2:2', 'S:2:3', 'S:2:4', ...(await keysOf(ev.id, 'T', '11'))] }).expect(201);
      expect(c.body).toMatchObject({ subtotalMmk: 380_000, discountMmk: 8_000, totalMmk: 372_000, groupDiscountBp: 1000, discountSource: 'GROUP' });
    });

    it('promo preview = checkout total for a table', async () => {
      const ev = await tablesEvent('Promo');
      await http.post(`${base(ev.id)}/promo-codes`).set(O).send({ code: 'TBL10', kind: 'PERCENT', value: 10 }).expect(201);
      const seats = [...(await keysOf(ev.id, 'T', '12')), 'S:2:1'];
      const B = await login();
      const pv = await http.post(`/v1/events/${ev.id}/promo-check`).set(B).send({ code: 'TBL10', seats }).expect((x) => expect(x.status).toBeLessThan(300));
      expect(pv.body).toMatchObject({ valid: true, subtotalMmk: 320_000, discountMmk: 32_000, totalMmk: 288_000, discountSource: 'PROMO' });
      const o = await buy(ev.id, B, { seats, promoCode: 'TBL10' }).expect(201);
      expect(o.body).toMatchObject({ subtotalMmk: pv.body.subtotalMmk, discountMmk: pv.body.discountMmk, totalMmk: pv.body.totalMmk });
    });

    it('promo preview refuses part of a whole table, as checkout does', async () => {
      const ev = await tablesEvent('Preview part');
      await http.post(`${base(ev.id)}/promo-codes`).set(O).send({ code: 'PART10', kind: 'PERCENT', value: 10 }).expect(201);
      const B = await login();
      const part = (await keysOf(ev.id, 'T', '12')).slice(0, 3);
      const pv = await http.post(`/v1/events/${ev.id}/promo-check`).set(B).send({ code: 'PART10', seats: part }).expect(409);
      expect(pv.body).toMatchObject({ reasonCode: 'WHOLE_TABLE', tables: ['T:12'] });
      const o = await buy(ev.id, B, { seats: part, promoCode: 'PART10' }).expect(409);
      expect(o.body).toMatchObject({ reasonCode: 'WHOLE_TABLE', tables: ['T:12'] });
    });

    it('the per-person table limit refusal carries TABLE_LIMIT and the limit', async () => {
      const ev = await tablesEvent('Table limit');
      const B = await login();
      await buy(ev.id, B, { seats: [...(await keysOf(ev.id, 'T', '11')), ...(await keysOf(ev.id, 'T', '12'))] }).expect(201);
      const r = await buy(ev.id, B, { seats: await keysOf(ev.id, 'T', '10') }).expect(409);
      expect(r.body).toMatchObject({ reasonCode: 'TABLE_LIMIT', limit: 2 });
      expect(r.body.message).toBe('You already have 2 Table table(s); the limit is 2 per person');
    });

    it('best available offers whole tables nearest the stage', async () => {
      // table 11 (the nearest) is by the seat here, so X's nearest are 5 and then 12
      const ev = await tablesEvent('Best', async (e) => [{ sectionKey: 'T', rowLabel: '11', ticketTypeId: e.y }]);
      const url = `/v1/events/${ev.id}/seats/best`;
      const one = await http.post(url).send({ ticketTypeId: ev.x, quantity: 1 }).expect(200);
      expect(one.body.seats).toEqual(await keysOf(ev.id, 'T', '5').then((k) => k.sort((a, b) => a.localeCompare(b, 'en', { numeric: true }))));
      const two = await http.post(url).send({ ticketTypeId: ev.x, quantity: 2 }).expect(200);
      expect(two.body.seats).toHaveLength(20);
      expect(new Set(two.body.seats.map((k: string) => k.split(':').slice(0, 2).join(':')))).toEqual(new Set(['T:5', 'T:12']));
      // the offer is a whole table that checkout accepts
      const B = await login();
      await buy(ev.id, B, { seats: two.body.seats }).expect(201);
      // more tables than one order may take: 400
      await http.post(url).send({ ticketTypeId: ev.x, quantity: 3 }).expect(400);
      // a by-the-seat type keeps today's algorithm: places together at one table
      const y = await http.post(url).send({ ticketTypeId: ev.y, quantity: 3 }).expect(200);
      expect(new Set(y.body.seats.map((k: string) => k.split(':').slice(0, 2).join(':'))).size).toBe(1);
      // none free: 409
      await prisma.eventSeat.updateMany({ where: { eventId: ev.id, ticketTypeId: ev.x, status: 'AVAILABLE', NOT: { sectionKey: 'T', rowLabel: '1' } }, data: { status: 'SOLD' } });
      await prisma.eventSeat.updateMany({ where: { eventId: ev.id, sectionKey: 'T', rowLabel: '1', seatLabel: '1' }, data: { status: 'SOLD' } });
      await http.post(url).send({ ticketTypeId: ev.x, quantity: 1 }).expect(409);
    });

    it('a place at a whole table is never cancelled alone', async () => {
      // free table type, and a paid table made free by a 100 % promo
      let z = '';
      const ev = await tablesEvent('No cancel', async (e) => {
        z = (await addType(e.id, { name: 'Free table', priceMmk: 0, quota: 1, unit: 'TABLE' })).id as string;
        return [{ sectionKey: 'T', rowLabel: '11', ticketTypeId: z }];
      });
      await http.post(`${base(ev.id)}/promo-codes`).set(O).send({ code: 'ALLFREE', kind: 'PERCENT', value: 100 }).expect(201);
      const B = await login();
      await buy(ev.id, B, { seats: await keysOf(ev.id, 'T', '11') }).expect(201);
      const p = await buy(ev.id, B, { seats: await keysOf(ev.id, 'T', '12'), promoCode: 'ALLFREE' }).expect(201);
      expect(p.body).toMatchObject({ status: 'CONFIRMED', totalMmk: 0 });
      const mine = (await http.get('/v1/me/tickets').set(B).expect(200)).body.filter((t: any) => t.event.id === ev.id);
      expect(mine).toHaveLength(14);
      for (const t of mine) expect(t.canCancel).toBe(false);
      for (const t of [mine.find((x: any) => x.seatKey.startsWith('T:11:')), mine.find((x: any) => x.seatKey.startsWith('T:12:'))]) {
        await http.post(`/v1/me/tickets/${t.id}/cancel`).set(B).expect(409);
      }
      expect(await prisma.ticket.count({ where: { holderUserId: (await prisma.user.findFirstOrThrow({ where: { phone: normalizeMyanmarPhone(B.phone)! } })).id, status: 'VALID', ticketType: { eventId: ev.id } } })).toBe(14);
      expect(await statuses(ev.id, '12')).toEqual(Array(10).fill('SOLD'));
    });

    it('ticket shows wholeTable and price 0', async () => {
      const ev = await tablesEvent('Ticket price');
      const B = await login();
      const o = await buy(ev.id, B, { seats: [...(await keysOf(ev.id, 'T', '12')), 'S:1:5'] }).expect(201);
      await pay(B, o.body.id);
      const mine = (await http.get('/v1/me/tickets').set(B).expect(200)).body.filter((t: any) => t.event.id === ev.id);
      expect(mine).toHaveLength(11);
      const places = mine.filter((t: any) => t.seatKey.startsWith('T:12:'));
      expect(places).toHaveLength(10);
      for (const t of places) {
        expect(t.ticketType.priceMmk).toBe(0);
        expect(t.wholeTable).toEqual({ ...T12, priceMmk: 300_000 });
      }
      const row = mine.find((t: any) => t.seatKey === 'S:1:5');
      expect(row.ticketType.priceMmk).toBe(20_000);
      expect('wholeTable' in row).toBe(false);
    });

    it("responses without tables keep today's keys", async () => {
      // a rows event as before tables: no TABLE type anywhere
      const id = await newEvent('Keys');
      const ev = { id, r: (await addType(id, { name: 'Row', priceMmk: 20_000, quota: 1, maxPerOrder: 4 })).id as string };
      await http.put(`${seating(id)}/map`).set(O).send({ seatMapVersionId: rowsVersion }).expect(200);
      await assign(ev.id, [{ sectionKey: 'S', ticketTypeId: ev.r }]).expect(200);
      await publish(ev.id);
      const B = await login();
      const o = await buy(ev.id, B, { seats: ['S:1:1'] }).expect(201);
      const k = (x: object) => Object.keys(x).sort();
      expect(k(o.body)).toEqual(['createdAt', 'discountMmk', 'discountSource', 'event', 'groupDiscountBp', 'holdExpiresAt', 'id', 'items', 'paidAt', 'payment', 'payments', 'status', 'subtotalMmk', 'ticketIds', 'totalMmk']);
      expect(k(o.body.items[0])).toEqual(['name', 'nameMy', 'quantity', 'seats', 'ticketTypeId', 'unitPriceMmk']);
      await pay(B, o.body.id);
      const t = (await http.get('/v1/me/tickets').set(B).expect(200)).body.find((x: any) => x.event.id === ev.id);
      expect(k(t)).toEqual(['canCancel', 'canTransfer', 'checkedInAt', 'compLabel', 'createdAt', 'event', 'groups', 'id', 'isComplimentary', 'qr', 'seatKey', 'seatLabel', 'seatLabelMy', 'status', 'ticketType']);
      expect(k(t.ticketType)).toEqual(['id', 'name', 'nameMy', 'priceMmk']);
      const e = (await http.get(`/v1/events/${ev.id}`).expect(200)).body;
      expect(k(e)).toEqual(['accessibility', 'accessibilityMy', 'ageMin', 'category', 'community', 'conferenceGuide', 'coverImageKey', 'coverImageUrl', 'description', 'descriptionMy', 'dressCode', 'dressCodeMy', 'endsAt', 'faqs', 'format', 'groupDiscounts', 'id', 'isFree', 'languages', 'languagesMy', 'media', 'minPriceMmk', 'organization', 'parking', 'parkingMy', 'performers', 'publishedAt', 'refundPolicy', 'refundPolicyMy', 'rejectionReason', 'seating', 'sessions', 'slug', 'soldOut', 'startsAt', 'status', 'summary', 'summaryMy', 'terms', 'termsMy', 'ticketTypes', 'title', 'titleMy', 'transferCutoffHours', 'transfersEnabled', 'venue', 'visibility', 'whatToBring', 'whatToBringMy'].sort());
      expect(k(e.ticketTypes[0])).toEqual(['basePriceMmk', 'color', 'deliveryMode', 'id', 'maxPerOrder', 'name', 'nameMy', 'nextPrice', 'priceMmk', 'priceSteps', 'quota', 'remaining', 'salesEndAt', 'salesStartAt', 'seated', 'sold'].sort());
      const s = (await http.get(`/v1/events/${ev.id}/seats`).expect(200)).body;
      expect(k(s)).toEqual(['layout', 'seatTypes', 'status', 'types', 'versionId']);
      expect(k(s.types[0])).toEqual(['basePriceMmk', 'color', 'id', 'name', 'nameMy', 'nextPrice', 'priceMmk']);
      const best = (await http.post(`/v1/events/${ev.id}/seats/best`).send({ ticketTypeId: ev.r, quantity: 2 }).expect(200)).body;
      expect(k(best)).toEqual(['seats']);
    });

    it('a late payment that got nothing does not count toward the table limit', async () => {
      const ev = await tablesEvent('Late limit');
      const B = await login();
      const two = [...(await keysOf(ev.id, 'T', '1')), ...(await keysOf(ev.id, 'T', '2'))];
      const o = await buy(ev.id, B, { seats: two }).expect(201);
      const p = await startPay(B, o.body.id);
      await expireHold(prisma, svc(), o.body.id);
      // table 1 is guest-held meanwhile: the late payment goes to review, nothing issued
      await http.post(`${seating(ev.id)}/hold`).set(O).send({ seats: await keysOf(ev.id, 'T', '1'), label: 'VIP' }).expect(201);
      await p.finish();
      const late = await prisma.order.findUniqueOrThrow({ where: { id: o.body.id }, include: { tickets: true } });
      expect(late).toMatchObject({ status: 'PAID', needsReview: true });
      expect(late.tickets).toHaveLength(0);
      // limit 2 per person: the buyer can still buy tables while the refund waits
      await buy(ev.id, B, { seats: await keysOf(ev.id, 'T', '3') }).expect(201);
    });

    it('best available never offers more tables than one order can take', async () => {
      const garden = {
        width: 1200,
        height: 600,
        stage: { x: 450, y: 20, w: 300, h: 40, label: 'Stage' },
        sections: [{ key: 'G', name: 'Garden', kind: 'TABLES', x: 100, y: 150, tables: Array.from({ length: 6 }, (_, i) => ({ label: String(i + 1), shape: 'ROUND', places: 12, x: 80 + i * 160, y: 100 })) }],
      };
      const version = await publishMap('Garden', garden);
      const id = await newEvent('Garden');
      const g = (await addType(id, { name: 'Garden table', priceMmk: 100_000, quota: 1, unit: 'TABLE', maxPerOrder: 5 })).id as string;
      await http.put(`${seating(id)}/map`).set(O).send({ seatMapVersionId: version }).expect(200);
      await assign(id, [{ sectionKey: 'G', ticketTypeId: g }]).expect(200);
      await publish(id);
      // 5 asked (within the limit of 5), 5 × 12 = 60 places: 4 tables (48 places) offered
      const best = await http.post(`/v1/events/${id}/seats/best`).send({ ticketTypeId: g, quantity: 5 }).expect(200);
      expect(best.body.seats).toHaveLength(48);
      expect(new Set(best.body.seats.map((k: string) => k.split(':').slice(0, 2).join(':'))).size).toBe(4);
      // and the offer checks out
      const o = await buy(id, await login(), { seats: best.body.seats }).expect(201);
      expect(o.body.items[0]).toMatchObject({ ticketTypeId: g, quantity: 4, unitPriceMmk: 100_000 });
      expect(o.body.totalMmk).toBe(400_000);
    });

    it('promo preview applies the checkout caps and refuses tables by quantity', async () => {
      const ev = await tablesEvent('Preview caps');
      await http.post(`${base(ev.id)}/promo-codes`).set(O).send({ code: 'CAP10', kind: 'PERCENT', value: 10 }).expect(201);
      const B = await login();
      const check = (body: object) => http.post(`/v1/events/${ev.id}/promo-check`).set(B).send({ code: 'CAP10', ...body });
      // 49 keys
      const many = (await Promise.all(['1', '2', '3', '4', '5'].map((t) => keysOf(ev.id, 'T', t)))).flat();
      await check({ seats: many.slice(0, 49) }).expect(400);
      // 21 places not of a TABLE type (20 stalls + 1 by-the-seat place); 20 and a table are fine
      const stalls = [...(await keysOf(ev.id, 'S', '1')), ...(await keysOf(ev.id, 'S', '2'))];
      const r = await check({ seats: [...stalls, 'V:A:1'] }).expect(400);
      expect(r.body.message).toMatch(/20/);
      await check({ seats: [...stalls, ...(await keysOf(ev.id, 'T', '12'))] }).expect((x) => expect(x.status).toBeLessThan(300));
      // a TABLE type by quantity: as checkout
      const q = await check({ items: [{ ticketTypeId: ev.x, quantity: 1 }] }).expect(400);
      expect(q.body.reasonCode).toBe('TABLE_NEEDS_SEATS');
      const o = await buy(ev.id, B, { items: [{ ticketTypeId: ev.x, quantity: 1 }] }).expect(400);
      expect(o.body.reasonCode).toBe('TABLE_NEEDS_SEATS');
    });

    it('a client without the capability header gets the same answers', async () => {
      const ev = await tablesEvent('Caps');
      await http.post(`${base(ev.id)}/promo-codes`).set(O).send({ code: 'CAPS10', kind: 'PERCENT', value: 10 }).expect(201);
      const caps = { 'X-E360-Caps': 'tables' };
      const B = await login();
      const both = async (call: (h: Record<string, string>) => Promise<request.Response>) => {
        const a = await call({});
        const b = await call(caps);
        expect(b.status).toBe(a.status);
        expect(b.status).toBeLessThan(300);
        expect(b.body).toEqual(a.body);
        return b;
      };
      const seats = await keysOf(ev.id, 'T', '12');
      await both((h) => http.get(`/v1/events/${ev.id}`).set(h));
      await both((h) => http.get(`/v1/events/${ev.id}/seats`).set(h));
      await both((h) => http.post(`/v1/events/${ev.id}/seats/best`).set(h).send({ ticketTypeId: ev.x, quantity: 1 }));
      await both((h) => http.post(`/v1/events/${ev.id}/promo-check`).set(B).set(h).send({ code: 'CAPS10', seats }));
      // checkout with the header: same answer as without (an idempotent retry returns the same order)
      const key = randomBytes(8).toString('hex');
      const o = await both((h) => http.post(`/v1/events/${ev.id}/orders`).set(B).set(h).send({ seats, idempotencyKey: key }));
      await both((h) => http.get(`/v1/orders/${o.body.id}`).set(B).set(h));
      await pay(B, o.body.id);
      await both((h) => http.get('/v1/me/tickets').set(B).set(h));
    });
  });
});
