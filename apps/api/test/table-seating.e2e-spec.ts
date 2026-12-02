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
import { PrismaService } from '../src/modules/prisma/prisma.service';
import { EventSeatsService, placeTotals } from '../src/modules/seating/event-seats.service';
import { WaitlistService } from '../src/modules/waitlist/waitlist.service';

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
        z = (await addType(e.id, { name: 'Free table', priceMmk: 0, quota: 1, unit: 'TABLE', maxPerOrder: 4 })).id as string;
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
        p = (await addType(e.id, { name: 'Paid table', priceMmk: 50_000, quota: 1, unit: 'TABLE', maxPerOrder: 10 })).id as string;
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
});
