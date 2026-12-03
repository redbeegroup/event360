/**
 * Direct sales: seats or whole tables an organizer sold outside Event 360, the admin-set fee on their listed price,
 * negative balances, payments received, and the reports that must leave the typed amounts out. Over HTTP against a
 * real PostgreSQL; every assertion is scoped to rows this suite creates. Skipped when DATABASE_URL is not set.
 */
import { INestApplication, ValidationPipe } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import { randomBytes } from 'crypto';
import { readFileSync } from 'fs';
import { join } from 'path';
import request from 'supertest';
import { AppModule } from '../src/app.module';
import { AuthService } from '../src/modules/auth/auth.service';
import { normalizeMyanmarPhone } from '../src/modules/auth/phone';
import { NotifyService } from '../src/modules/notifications/notify.service';
import { loggedSmsNumber, SmsService } from '../src/modules/notifications/sms.service';
import { PrismaService } from '../src/modules/prisma/prisma.service';
import { TicketTokenService } from '../src/modules/tickets/ticket-token.service';
import { uniquePhone } from './unique-phone';

const run = process.env.DATABASE_URL ? describe : describe.skip;
jest.setTimeout(120_000);

type H = Record<string, string>;
type Org = { orgId: string; O: H; M: H; F: H; C: H; ownerId: string };
type Ev = { org: Org; id: string; x: string; y: string; r: string };

run('Direct sales', () => {
  let app: INestApplication;
  let http: ReturnType<typeof request>;
  let prisma: PrismaService;
  const tag = randomBytes(4).toString('hex');
  const bearer = (t: string) => ({ Authorization: `Bearer ${t}` });
  const ballroom = JSON.parse(readFileSync(join(__dirname, '../src/modules/seating/__fixtures__/ballroom.json'), 'utf8'));
  let A: H, adminId: string, ballroomVersion: string, main: Org;
  let orgN = 0;

  async function acceptInvite(url: string, displayName = 'T') {
    const r = await http.post(`/v1/auth/invitations/${url.split('/invite/')[1]}/accept`).send({ password: 'password-12345', displayName }).expect(200);
    return bearer(r.body.accessToken as string);
  }
  const newPhone = uniquePhone;
  async function login(phone = newPhone()): Promise<H> {
    const r1 = await http.post('/v1/auth/otp/request').send({ phone }).expect(200);
    const r2 = await http.post('/v1/auth/otp/verify').send({ phone, code: r1.body.devCode }).expect(200);
    return { ...bearer(r2.body.accessToken as string), phone };
  }
  const userOf = (phone: string) => prisma.user.findFirstOrThrow({ where: { phone: normalizeMyanmarPhone(phone)! } });

  async function makeOrg(): Promise<Org> {
    const n = ++orgN;
    const org = await http.post('/v1/admin/organizations').set(A).send({ name: `Direct Org ${n} ${tag}`, slug: `ds${n}-${tag}`, ownerEmail: `own${n}-ds-${tag}@e2e.test` }).expect(201);
    const orgId = org.body.organization.id as string;
    const O = await acceptInvite(org.body.inviteUrl, 'Owner Person');
    const member = async (role: string, who: string) => {
      const inv = await http.post(`/v1/organizations/${orgId}/invitations`).set(O).send({ email: `${who}${n}-ds-${tag}@e2e.test`, role }).expect(201);
      return acceptInvite(inv.body.inviteUrl, `${who} person`);
    };
    const ownerId = (await prisma.user.findFirstOrThrow({ where: { email: `own${n}-ds-${tag}@e2e.test` } })).id;
    return { orgId, O, M: await member('ORG_MANAGER', 'mgr'), F: await member('ORG_FINANCE', 'fin'), C: await member('CREW', 'crew'), ownerId };
  }
  const base = (ev: { org: Org; id: string }) => `/v1/organizations/${ev.org.orgId}/events/${ev.id}`;
  const ds = (ev: { org: Org; id: string }) => `${base(ev)}/seating/direct-sales`;
  const setRate = (org: Org, directSaleFeeBp: number) => http.put(`/v1/admin/organizations/${org.orgId}/direct-sale-fee`).set(A).send({ directSaleFeeBp }).expect(200);
  const keysOf = async (eventId: string, section: string, row: string) =>
    (await prisma.eventSeat.findMany({ where: { eventId, sectionKey: section, rowLabel: row }, orderBy: { seatKey: 'asc' } })).map((s) => s.seatKey);
  const statuses = async (eventId: string, keys: string[]) => (await prisma.eventSeat.findMany({ where: { eventId, seatKey: { in: keys } }, orderBy: { seatKey: 'asc' } })).map((s) => s.status);
  const ttRow = (id: string) => prisma.ticketType.findUniqueOrThrow({ where: { id } });

  /**
   * Published ballroom event of `org`: T whole tables (X, 300,000 per table), V by the seat (Y, 10,000), S rows
   * (R, 10,000, 4 per person); 5 % commission on online sales.
   */
  async function ballroomEvent(org: Org, title: string): Promise<Ev> {
    const cats = await http.get('/v1/categories').expect(200);
    const start = new Date(Date.now() + 5 * 86400e3);
    const e = await http
      .post(`/v1/organizations/${org.orgId}/events`)
      .set(org.O)
      .send({ categoryId: cats.body[0].children[0].id, title: `${title} ${tag}`, format: 'IN_PERSON', startsAt: start.toISOString(), endsAt: new Date(start.getTime() + 3 * 3600e3).toISOString() })
      .expect(201);
    const id = e.body.id as string;
    const add = async (b: object) => (await http.post(`/v1/organizations/${org.orgId}/events/${id}/ticket-types`).set(org.O).send(b).expect(201)).body.id as string;
    const x = await add({ name: 'Table', priceMmk: 300_000, quota: 1, unit: 'TABLE' });
    const y = await add({ name: 'Seat', priceMmk: 10_000, quota: 1, maxPerOrder: 4 });
    const r = await add({ name: 'Row', priceMmk: 10_000, quota: 1, maxPerOrder: 4 });
    const s = `/v1/organizations/${org.orgId}/events/${id}/seating`;
    await http.put(`${s}/map`).set(org.O).send({ seatMapVersionId: ballroomVersion }).expect(200);
    await http.put(`${s}/assignments`).set(org.O).send({ rules: [{ sectionKey: 'T', ticketTypeId: x }, { sectionKey: 'V', ticketTypeId: y }, { sectionKey: 'S', ticketTypeId: r }] }).expect(200);
    await prisma.feeRule.create({ data: { scope: 'EVENT', scopeId: id, percentBp: 500 } });
    await prisma.event.update({ where: { id }, data: { status: 'PUBLISHED', publishedAt: new Date() } });
    return { org, id, x, y, r };
  }
  const sale = (seats: string[], extra: object = {}) => ({ seats, phone: newPhone(), buyerName: 'Acme Co', amountMmk: 250_000, method: 'BANK_TRANSFER', note: 'INV-1', ...extra });
  const record = (ev: Ev, body: object, h?: H) => http.post(ds(ev)).set(h ?? ev.org.O).send(body);
  const preview = (ev: Ev, body: object, h?: H) => http.post(`${ds(ev)}?dryRun=1`).set(h ?? ev.org.O).send(body);
  const cancel = (ev: Ev, orderId: string, outcome: 'ON_SALE' | 'ON_HOLD', h?: H) => http.post(`${ds(ev)}/${orderId}/cancel`).set(h ?? ev.org.O).send({ outcome });
  const ledgerOf = (refId: string) => prisma.ledgerEntry.findMany({ where: { refId }, orderBy: { createdAt: 'asc' } });
  const qrOf = async (ticketId: string) => {
    const t = await prisma.ticket.findUniqueOrThrow({ where: { id: ticketId }, include: { ticketType: { select: { eventId: true } } } });
    return app.get(TicketTokenService).sign({ tid: t.id, eid: t.ticketType.eventId, tt: t.ticketTypeId, v: t.qrVersion });
  };

  // online checkout helpers (mock wallet)
  const buy = (eventId: string, B: H, body: object) => http.post(`/v1/events/${eventId}/orders`).set(B).send(body);
  async function pay(B: H, orderId: string) {
    const p = await http.post(`/v1/orders/${orderId}/pay`).set(B).send({ provider: 'MOCK' }).expect(200);
    const url = new URL(p.body.payment.action.url as string);
    await http.post(`${url.pathname}/pay`).type('form').send({ t: url.searchParams.get('t') }).expect(201);
  }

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
    const adm = await app.get(AuthService).createInvitation({ email: `adm-ds-${tag}@e2e.test`, platformRole: 'PLATFORM_ADMIN' });
    A = await acceptInvite(adm.url);
    adminId = (await prisma.user.findFirstOrThrow({ where: { email: `adm-ds-${tag}@e2e.test` } })).id;
    const m = await http.post('/v1/admin/seat-maps').set(A).send({ venueName: `Ballroom DS ${tag}`, city: 'Yangon' }).expect(201);
    await http.put(`/v1/admin/seat-maps/${m.body.id}/draft`).set(A).send({ layout: ballroom }).expect(200);
    ballroomVersion = (await http.post(`/v1/admin/seat-maps/${m.body.id}/publish`).set(A).expect(200)).body.id as string;
    main = await makeOrg();
  });
  afterAll(async () => {
    await app.get(NotifyService).idle();
    await app?.close();
  });

  describe('record and cancel', () => {
    it('record, list and cancel', async () => {
      const ev = await ballroomEvent(main, 'Record');
      const t12 = await keysOf(ev.id, 'T', '12');
      const rows = ['S:1:1', 'S:1:2'];
      const body = sale([...t12, ...rows], { buyerName: 'Golden Co', amountMmk: 250_000, method: 'CASH', note: 'Receipt 7' });
      const r = await record(ev, body).expect(201);
      const buyer = await userOf(body.phone);
      expect(r.body).toMatchObject({
        status: 'CONFIRMED',
        buyer: { name: 'Golden Co' },
        places: 12,
        tables: 1,
        amountMmk: 250_000,
        amountTyped: true,
        method: 'CASH',
        note: 'Receipt 7',
        listedPriceMmk: 320_000,
        feeBp: 0,
        feeMmk: 0,
        recordedBy: { id: main.ownerId, name: 'Owner Person' },
        cancelledAt: null,
        cancelOutcome: null,
      });
      expect(r.body.buyer.phone).toContain('•••');
      expect(r.body.buyer.phone).not.toBe(buyer.phone);
      expect(r.body.seats.map((s: any) => s.seatKey)).toEqual([...t12, ...rows]);
      expect(r.body.seats[0]).toMatchObject({ label: 'Ballroom · Table 12 · Seat 1', labelMy: expect.any(String) });
      // the order: confirmed, DIRECT, typed total, no commission; lines grouped like checkout at 0 Ks; one ticket per place
      const o = await prisma.order.findUniqueOrThrow({ where: { id: r.body.orderId }, include: { items: true, tickets: true } });
      expect(o).toMatchObject({ status: 'CONFIRMED', channel: 'DIRECT', userId: buyer.id, totalMmk: 250_000n, subtotalMmk: 250_000n, commissionMmk: 0n, discountMmk: 0n });
      expect(o.items.map((i) => [i.ticketTypeId, i.quantity, i.unitPriceMmk, i.seatKeys.length]).sort()).toEqual([[ev.x, 1, 0n, 10], [ev.r, 2, 0n, 2]].sort());
      expect(o.tickets).toHaveLength(12);
      expect(o.tickets.every((t) => t.holderUserId === buyer.id && !t.isComplimentary && t.status === 'VALID')).toBe(true);
      expect(await statuses(ev.id, [...t12, ...rows])).toEqual(Array(12).fill('SOLD'));
      expect(await ttRow(ev.x)).toMatchObject({ sold: 1 });
      expect(await ttRow(ev.r)).toMatchObject({ sold: 2 });
      // listed for the organizer (viewers too)
      const list = await http.get(ds(ev)).set(main.F).expect(200);
      expect(list.body).toHaveLength(1);
      expect(list.body[0]).toEqual(r.body);

      // cancel keeping the seats on hold: label "Direct sale cancelled", the old QR stops working
      const oldQr = await qrOf(o.tickets[0].id);
      const versions = new Map(o.tickets.map((t) => [t.id, t.qrVersion]));
      const c = await cancel(ev, r.body.orderId, 'ON_HOLD').expect(200);
      expect(c.body).toMatchObject({ status: 'CANCELLED', cancelOutcome: 'ON_HOLD', cancelledAt: expect.any(String) });
      const held = await prisma.eventSeat.findMany({ where: { eventId: ev.id, seatKey: { in: [...t12, ...rows] } } });
      expect(held.every((s) => s.status === 'GUEST_HOLD' && s.holdLabel === 'Direct sale cancelled' && !s.orderId && !s.ticketId)).toBe(true);
      expect(held.find((s) => s.seatKey === t12[0])!.ticketTypeId).toBe(ev.x);
      const after = await prisma.ticket.findMany({ where: { orderId: r.body.orderId } });
      expect(after.every((t) => t.status === 'VOID' && t.qrVersion === versions.get(t.id)! + 1)).toBe(true);
      expect((await prisma.order.findUniqueOrThrow({ where: { id: r.body.orderId } })).status).toBe('CANCELLED');
      expect(await ttRow(ev.x)).toMatchObject({ sold: 0 });
      const scan = await http.post(`/v1/crew/events/${ev.id}/scan`).set(main.O).send({ qr: oldQr }).expect(200);
      // intended change: the old QR of a cancelled sale's ticket answers VOID (was INVALID / outdated_qr)
      expect(scan.body.result).toBe('VOID');
      expect((await http.get(ds(ev)).set(main.O).expect(200)).body[0]).toMatchObject({ status: 'CANCELLED', cancelOutcome: 'ON_HOLD' });

      // the held seats can be sold directly again; this time cancelled back on sale
      const r2 = await record(ev, sale(t12)).expect(201);
      await cancel(ev, r2.body.orderId, 'ON_SALE').expect(200);
      expect(await statuses(ev.id, t12)).toEqual(Array(10).fill('AVAILABLE'));
      expect((await prisma.eventSeat.findFirstOrThrow({ where: { eventId: ev.id, seatKey: t12[0] } })).holdLabel).toBeNull();
      // the list: newest first
      expect((await http.get(ds(ev)).set(main.O).expect(200)).body.map((x: any) => x.orderId)).toEqual([r2.body.orderId, r.body.orderId]);
    });

    it('validation: unknown seats, seats without a type, taken seats, bad phone', async () => {
      const ev = await ballroomEvent(main, 'Validate');
      await record(ev, sale(['S:1:99'])).expect(400);
      await record(ev, sale(['S:1:1'], { phone: '12345' })).expect(400);
      await record(ev, sale([])).expect(400);
      await record(ev, sale(['S:1:1'], { amountMmk: -1 })).expect(400);
      await record(ev, sale(['S:1:1'], { amountMmk: 1.5 })).expect(400);
      await record(ev, sale(['S:1:1'], { method: 'CHEQUE' })).expect(400);
      await record(ev, sale(['S:1:1'], { buyerName: '  ' })).expect(400);
      await record(ev, sale(['S:1:1'], { note: 'x'.repeat(201) })).expect(400);
      await prisma.eventSeat.updateMany({ where: { eventId: ev.id, seatKey: 'S:2:1' }, data: { ticketTypeId: null, status: 'UNSOLD' } });
      const noType = await record(ev, sale(['S:2:1'])).expect(400);
      expect(noType.body.reasonCode).toBe('SEAT_HAS_NO_TYPE');
      await record(ev, sale(['S:1:1'])).expect(201);
      const taken = await record(ev, sale(['S:1:1', 'S:1:2'])).expect(409);
      expect(taken.body).toMatchObject({ reasonCode: 'SEATS_NOT_AVAILABLE', takenSeats: ['S:1:1'] });
      expect(await statuses(ev.id, ['S:1:2'])).toEqual(['AVAILABLE']);
      // a seat on the organizer's guest hold can be sold directly
      await http.post(`${base(ev)}/seating/hold`).set(main.O).send({ seats: ['S:2:5'], label: 'VIP' }).expect(201);
      await record(ev, sale(['S:2:5'])).expect(201);
      // the order is not the organizer's to see in another organization
      const other = await makeOrg();
      await http.get(`/v1/organizations/${other.orgId}/events/${ev.id}/seating/direct-sales`).set(other.O).expect(404);
    });

    it('cancel refused after check-in', async () => {
      const ev = await ballroomEvent(main, 'Checked in');
      const r = await record(ev, sale(['S:1:1', 'S:1:2'])).expect(201);
      const t = await prisma.ticket.findFirstOrThrow({ where: { orderId: r.body.orderId, seatKey: 'S:1:1' } });
      const scan = await http.post(`/v1/crew/events/${ev.id}/scan`).set(main.O).send({ qr: await qrOf(t.id) }).expect(200);
      expect(scan.body.result).toBe('ACCEPTED');
      const c = await cancel(ev, r.body.orderId, 'ON_SALE').expect(409);
      expect(c.body.reasonCode).toBe('ALREADY_CHECKED_IN');
      expect(await prisma.ticket.count({ where: { orderId: r.body.orderId, status: 'VALID' } })).toBe(1);
      expect(await statuses(ev.id, ['S:1:1', 'S:1:2'])).toEqual(['SOLD', 'SOLD']);
      // already cancelled → 409; unknown order → 404
      const r2 = await record(ev, sale(['S:2:1'])).expect(201);
      await cancel(ev, r2.body.orderId, 'ON_SALE').expect(200);
      expect((await cancel(ev, r2.body.orderId, 'ON_SALE').expect(409)).body.reasonCode).toBe('DIRECT_SALE_CANCELLED');
      await cancel(ev, '00000000-0000-4000-8000-000000000000', 'ON_SALE').expect(404);
      await http.post(`${ds(ev)}/${r2.body.orderId}/cancel`).set(main.O).send({ outcome: 'GONE' }).expect(400);
    });

    it('0 Ks is allowed', async () => {
      const ev = await ballroomEvent(main, 'Zero');
      const r = await record(ev, sale(['S:1:1'], { amountMmk: 0 })).expect(201);
      expect(r.body).toMatchObject({ amountMmk: 0, places: 1, tables: 0, listedPriceMmk: 10_000 });
      expect((await prisma.order.findUniqueOrThrow({ where: { id: r.body.orderId } })).totalMmk).toBe(0n);
    });

    it('outside the sales window ok, ended or cancelled event 409', async () => {
      const ev = await ballroomEvent(main, 'Window');
      await prisma.ticketType.updateMany({ where: { eventId: ev.id }, data: { salesEndAt: new Date(Date.now() - 86400e3) } });
      await record(ev, sale(['S:1:1'])).expect(201);
      await prisma.ticketType.updateMany({ where: { eventId: ev.id }, data: { salesEndAt: null, salesStartAt: new Date(Date.now() + 86400e3) } });
      await record(ev, sale(['S:1:2'])).expect(201);
      // a draft event (not yet on sale) takes direct sales too
      await prisma.event.update({ where: { id: ev.id }, data: { status: 'DRAFT' } });
      await record(ev, sale(['S:1:3'])).expect(201);
      for (const status of ['CANCELLED', 'COMPLETED'] as const) {
        await prisma.event.update({ where: { id: ev.id }, data: { status } });
        expect((await record(ev, sale(['S:1:4'])).expect(409)).body.reasonCode).toBe('EVENT_ENDED');
        expect((await preview(ev, sale(['S:1:4'])).expect(409)).body.reasonCode).toBe('EVENT_ENDED');
      }
      expect(await statuses(ev.id, ['S:1:4'])).toEqual(['AVAILABLE']);
    });

    it('only owners and managers record or cancel; each leaves an audit row', async () => {
      const ev = await ballroomEvent(main, 'Roles');
      const buyer = await login();
      for (const h of [main.F, main.C, buyer]) {
        await record(ev, sale(['S:1:1']), h).expect(403);
        await preview(ev, sale(['S:1:1']), h).expect(403);
      }
      await http.post(ds(ev)).send(sale(['S:1:1'])).expect(401);
      expect(await statuses(ev.id, ['S:1:1'])).toEqual(['AVAILABLE']);
      const byM = await record(ev, sale(['S:1:1']), main.M).expect(201);
      const byO = await record(ev, sale(['S:1:2'])).expect(201);
      for (const h of [main.F, main.C, buyer]) await cancel(ev, byM.body.orderId, 'ON_SALE', h).expect(403);
      await http.get(ds(ev)).set(main.F).expect(200);
      await http.get(ds(ev)).set(main.C).expect(403);
      await http.get(ds(ev)).set(buyer).expect(403);
      await cancel(ev, byM.body.orderId, 'ON_SALE', main.O).expect(200);
      await cancel(ev, byO.body.orderId, 'ON_HOLD', main.M).expect(200);
      const mId = byM.body.recordedBy.id as string;
      const audit = await prisma.auditLog.findMany({ where: { entityId: { in: [byM.body.orderId, byO.body.orderId] } }, orderBy: { createdAt: 'asc' } });
      expect(audit.map((a) => [a.action, a.entityId, a.actorId])).toEqual([
        ['direct_sale.record', byM.body.orderId, mId],
        ['direct_sale.record', byO.body.orderId, main.ownerId],
        ['direct_sale.cancel', byM.body.orderId, main.ownerId],
        ['direct_sale.cancel', byO.body.orderId, mId],
      ]);
      expect(audit[0].data).toMatchObject({ eventId: ev.id, amountMmk: 250_000, method: 'BANK_TRANSFER', places: 1, listedPriceMmk: 10_000, feeMmk: 0 });
      expect(audit[3].data).toMatchObject({ outcome: 'ON_HOLD' });
    });

    it('a direct sale of part of a whole table is refused', async () => {
      const ev = await ballroomEvent(main, 'Part');
      const t12 = await keysOf(ev.id, 'T', '12');
      for (const req of [record, preview]) {
        const r = await req(ev, sale([...t12.slice(0, 3), 'S:1:1'])).expect(409);
        expect(r.body).toMatchObject({ reasonCode: 'WHOLE_TABLE', tables: ['T:12'] });
      }
      expect(await statuses(ev.id, [...t12, 'S:1:1'])).toEqual(Array(11).fill('AVAILABLE'));
      // by-the-seat table: one place is fine
      await record(ev, sale(['V:A:1'])).expect(201);
    });

    it('a direct sale and a checkout racing for one table: one wins', async () => {
      const ev = await ballroomEvent(main, 'Race');
      for (const row of ['1', '2', '3']) {
        const keys = await keysOf(ev.id, 'T', row);
        const buyers = await Promise.all(Array.from({ length: 6 }, () => login()));
        const res = await Promise.all([record(ev, sale(keys)), ...buyers.map((B) => buy(ev.id, B, { seats: keys })), record(ev, sale(keys))]);
        expect(res.filter((x) => x.status === 201)).toHaveLength(1);
        expect(res.every((x) => x.status === 201 || x.status === 409)).toBe(true);
        const seats = await prisma.eventSeat.findMany({ where: { eventId: ev.id, sectionKey: 'T', rowLabel: row } });
        expect(new Set(seats.map((s) => s.orderId)).size).toBe(1);
        expect(seats[0].orderId).not.toBeNull();
        // one order holds the table, whichever won
        const winners = await prisma.order.findMany({ where: { eventId: ev.id, items: { some: { seatKeys: { hasSome: keys } } }, status: { in: ['CONFIRMED', 'PENDING_PAYMENT'] } } });
        expect(winners).toHaveLength(1);
      }
    });

    it('cancel writes the reverse entry once; a repeated record charges nothing', async () => {
      const org = await makeOrg();
      await setRate(org, 500);
      const ev = await ballroomEvent(org, 'Twice');
      const t12 = await keysOf(ev.id, 'T', '12');
      const body = sale(t12, { expectedFeeMmk: 15_000 });
      const [a, b] = await Promise.all([record(ev, body), record(ev, body)]);
      expect([a.status, b.status].sort()).toEqual([201, 409]);
      const ok = a.status === 201 ? a : b;
      expect(ok.body).toMatchObject({ feeBp: 500, feeMmk: 15_000, listedPriceMmk: 300_000 });
      await record(ev, body).expect(409); // resent later: the seats are sold
      let lines = await ledgerOf(ok.body.orderId);
      expect(lines.map((l) => [l.refType, l.account, l.debitMmk, l.creditMmk])).toEqual(
        expect.arrayContaining([
          ['direct_sale_fee', `organizer_payable:${org.orgId}`, 15_000n, 0n],
          ['direct_sale_fee', 'platform_commission', 0n, 15_000n],
        ]),
      );
      expect(lines).toHaveLength(2);
      expect(await prisma.ledgerEntry.count({ where: { account: `organizer_payable:${org.orgId}` } })).toBe(1);
      const [c1, c2] = await Promise.all([cancel(ev, ok.body.orderId, 'ON_SALE'), cancel(ev, ok.body.orderId, 'ON_HOLD')]);
      expect([c1.status, c2.status].sort()).toEqual([200, 409]);
      await cancel(ev, ok.body.orderId, 'ON_SALE').expect(409);
      lines = await ledgerOf(ok.body.orderId);
      expect(lines).toHaveLength(4);
      expect(lines.filter((l) => l.refType === 'direct_sale_fee_void').map((l) => [l.account, l.debitMmk, l.creditMmk])).toEqual(
        expect.arrayContaining([
          [`organizer_payable:${org.orgId}`, 0n, 15_000n],
          ['platform_commission', 15_000n, 0n],
        ]),
      );
      const net = lines.filter((l) => l.account === `organizer_payable:${org.orgId}`).reduce((s, l) => s + l.creditMmk - l.debitMmk, 0n);
      expect(net).toBe(0n);
    });
  });

  describe('the buyer', () => {
    it('direct-sale buyer gets inbox and push, never SMS', async () => {
      const ev = await ballroomEvent(main, 'Inbox');
      const notify = app.get(NotifyService);
      await notify.idle();
      const toUsers = jest.spyOn(notify, 'toUsers');
      const send = jest.spyOn(app.get(SmsService), 'send');
      const t0 = new Date();
      try {
        const body = sale([...(await keysOf(ev.id, 'T', '11')), 'S:1:1']);
        await record(ev, body).expect(201);
        await notify.idle();
        const buyer = await userOf(body.phone);
        expect(toUsers.mock.calls.filter(([ids]) => ids.includes(buyer.id))).toHaveLength(1);
        const [, n] = toUsers.mock.calls.find(([ids]) => ids.includes(buyer.id))!;
        expect(n.sms).toBeUndefined();
        const inbox = await prisma.notification.findMany({ where: { userId: buyer.id } });
        expect(inbox).toHaveLength(1);
        expect(inbox[0]).toMatchObject({ kind: 'ticket_received', eventId: ev.id, link: '/tickets' });
        expect(inbox[0].body).toContain('5 tickets');
        expect(inbox[0].bodyMy).toBeTruthy();
        expect(send.mock.calls.filter(([to]) => to === buyer.phone)).toHaveLength(0);
        expect(await prisma.smsLog.count({ where: { createdAt: { gte: t0 }, to: loggedSmsNumber(buyer.phone!) } })).toBe(0);
      } finally {
        toUsers.mockRestore();
        send.mockRestore();
      }
    });

    it('the old QR after a transfer is out of date; once the sale is cancelled it is VOID', async () => {
      const ev = await ballroomEvent(main, 'OldQr');
      await prisma.event.update({ where: { id: ev.id }, data: { transfersEnabled: true, transferCutoffHours: 0 } });
      const B = await login();
      const r = await record(ev, sale(['S:1:1', 'S:1:2'], { phone: B.phone })).expect(201);
      const t = await prisma.ticket.findFirstOrThrow({ where: { orderId: r.body.orderId, seatKey: 'S:1:2' } });
      const oldQr = await qrOf(t.id);
      await http.post(`/v1/me/tickets/${t.id}/transfer`).set(B).send({ phone: newPhone() }).expect(200);
      const now = await prisma.ticket.findUniqueOrThrow({ where: { id: t.id } });
      expect(now).toMatchObject({ status: 'VALID', qrVersion: t.qrVersion + 1 });
      const scan = () => http.post(`/v1/crew/events/${ev.id}/scan`).set(main.O).send({ qr: oldQr }).expect(200);
      expect((await scan()).body).toMatchObject({ result: 'INVALID', reason: 'outdated_qr' });
      await cancel(ev, r.body.orderId, 'ON_SALE').expect(200);
      expect((await scan()).body.result).toBe('VOID');
    });

    it('holders after a transfer told on cancel', async () => {
      const ev = await ballroomEvent(main, 'Holders');
      await prisma.event.update({ where: { id: ev.id }, data: { transfersEnabled: true, transferCutoffHours: 0 } });
      const B = await login();
      const r = await record(ev, sale(['S:1:1', 'S:1:2'], { phone: B.phone })).expect(201);
      const t = await prisma.ticket.findFirstOrThrow({ where: { orderId: r.body.orderId, seatKey: 'S:1:2' } });
      const friend = newPhone();
      await http.post(`/v1/me/tickets/${t.id}/transfer`).set(B).send({ phone: friend }).expect(200);
      const notify = app.get(NotifyService);
      await notify.idle();
      const send = jest.spyOn(app.get(SmsService), 'send');
      try {
        await cancel(ev, r.body.orderId, 'ON_SALE').expect(200);
        await notify.idle();
        const buyer = await userOf(B.phone);
        const other = await userOf(friend);
        for (const u of [buyer, other]) {
          const n = await prisma.notification.findMany({ where: { userId: u.id, kind: 'ticket_cancelled' } });
          expect(n).toHaveLength(1);
          expect(n[0]).toMatchObject({ eventId: ev.id });
        }
        expect(send.mock.calls.filter(([to]) => to === buyer.phone || to === other.phone)).toHaveLength(0);
      } finally {
        send.mockRestore();
      }
    });

    it('direct-sale tickets transfer like bought tickets, are never complimentary and never listed by default', async () => {
      const ev = await ballroomEvent(main, 'Listing');
      await prisma.event.update({ where: { id: ev.id }, data: { transfersEnabled: true, transferCutoffHours: 0, community: true, attendeeListMode: 'DEFAULT_LISTED', attendeeListDefaultSince: new Date(Date.now() - 86400e3) } });
      const B = await login();
      const buyer = await userOf(B.phone);
      await prisma.user.update({ where: { id: buyer.id }, data: { displayName: 'Daw Hla Hla' } }); // a real name: listable
      const r = await record(ev, sale(['S:1:1', 'S:1:2'], { phone: B.phone })).expect(201);
      expect(await prisma.eventAttendeeListing.count({ where: { eventId: ev.id, userId: buyer.id } })).toBe(0);
      const mine = (await http.get('/v1/me/tickets').set(B).expect(200)).body.filter((t: any) => t.event.id === ev.id);
      expect(mine).toHaveLength(2);
      for (const t of mine) {
        expect(t).toMatchObject({ isComplimentary: false, directSale: true, canTransfer: true, canCancel: false });
        expect(t.ticketType.priceMmk).toBe(0);
        expect(t.qr).toBeTruthy();
      }
      const t1 = mine.find((t: any) => t.seatKey === 'S:1:1');
      await http.post(`/v1/me/tickets/${t1.id}/transfer`).set(B).send({ phone: newPhone() }).expect(200);
      expect((await prisma.ticket.findUniqueOrThrow({ where: { id: t1.id } })).transferCount).toBe(1);
      expect(await prisma.eventAttendeeListing.count({ where: { eventId: ev.id } })).toBe(0);
      // a whole table bought directly: the ticket names its table with no price
      const T = await login();
      await record(ev, sale(await keysOf(ev.id, 'T', '11'), { phone: T.phone })).expect(201);
      const places = (await http.get('/v1/me/tickets').set(T).expect(200)).body.filter((t: any) => t.event.id === ev.id);
      expect(places).toHaveLength(4);
      expect(places[0]).toMatchObject({ directSale: true, wholeTable: { key: 'T:11', places: 4, priceMmk: null }, ticketType: { priceMmk: 0 } });
      // bought online: no directSale key, the place keeps its price
      const P = await login();
      const bought = await buy(ev.id, P, { seats: ['S:2:1'] }).expect(201);
      await pay(P, bought.body.id);
      const own = (await http.get('/v1/me/tickets').set(P).expect(200)).body.find((t: any) => t.event.id === ev.id);
      expect('directSale' in own).toBe(false);
      expect(own.ticketType.priceMmk).toBe(10_000);
      expect(r.body.places).toBe(2);
    });

    it('a place of a direct sale is never cancelled by its holder', async () => {
      const ev = await ballroomEvent(main, 'Holder cancel');
      for (const amountMmk of [0, 50_000]) {
        const B = await login();
        const seat = amountMmk ? 'S:2:1' : 'S:2:2';
        await record(ev, sale([seat], { phone: B.phone, amountMmk })).expect(201);
        const t = (await http.get('/v1/me/tickets').set(B).expect(200)).body.find((x: any) => x.event.id === ev.id);
        expect(t.canCancel).toBe(false);
        await http.post(`/v1/me/tickets/${t.id}/cancel`).set(B).expect(409);
        expect((await prisma.ticket.findUniqueOrThrow({ where: { id: t.id } })).status).toBe('VALID');
        expect(await statuses(ev.id, [seat])).toEqual(['SOLD']);
      }
    });

    it('direct-sale tickets do not count toward the per-person limit', async () => {
      const ev = await ballroomEvent(main, 'Limit');
      await prisma.ticketType.update({ where: { id: ev.r }, data: { priceMmk: 0n } });
      const B = await login();
      await record(ev, sale(['S:1:1', 'S:1:2', 'S:1:3', 'S:1:4'], { phone: B.phone })).expect(201); // R allows 4 per person
      await buy(ev.id, B, { seats: ['S:2:1', 'S:2:2'] }).expect(201);
      // tables too: two tables bought directly, then the online limit of 2 still open
      await record(ev, sale([...(await keysOf(ev.id, 'T', '1')), ...(await keysOf(ev.id, 'T', '2'))], { phone: B.phone })).expect(201);
      await buy(ev.id, B, { seats: [...(await keysOf(ev.id, 'T', '3')), ...(await keysOf(ev.id, 'T', '4'))] }).expect(201);
    });

    it('admin refund does not apply to a direct sale', async () => {
      const ev = await ballroomEvent(main, 'Refund');
      const r = await record(ev, sale(['S:1:1'])).expect(201);
      await http.post(`/v1/admin/finance/orders/${r.body.orderId}/refund`).set(A).send({ reason: 'no payment here' }).expect(409);
      expect((await prisma.order.findUniqueOrThrow({ where: { id: r.body.orderId } })).status).toBe('CONFIRMED');
    });
  });

  describe('fee', () => {
    it('no fee and no ledger row for a free organizer', async () => {
      const org = await makeOrg();
      const ev = await ballroomEvent(org, 'Free org');
      const p = await preview(ev, sale(await keysOf(ev.id, 'T', '12'))).expect(200);
      expect(p.body).toEqual({ dryRun: true, reReviewRequired: false, places: 10, tables: 1, listedPriceMmk: 300_000, feeBp: 0, feeMmk: 0 });
      // no previewed fee needed when there is none
      const r = await record(ev, sale(await keysOf(ev.id, 'T', '12'))).expect(201);
      expect(r.body).toMatchObject({ feeBp: 0, feeMmk: 0, listedPriceMmk: 300_000 });
      expect(await ledgerOf(r.body.orderId)).toHaveLength(0);
      await cancel(ev, r.body.orderId, 'ON_SALE').expect(200);
      expect(await ledgerOf(r.body.orderId)).toHaveLength(0);
      expect(await prisma.ledgerEntry.count({ where: { account: `organizer_payable:${org.orgId}` } })).toBe(0);
      // a free organizer's org body has no fee key
      expect('directSaleFeeBp' in (await http.get(`/v1/organizations/${org.orgId}`).set(org.O).expect(200)).body).toBe(false);
    });

    it('fee is the rate on the listed price, whatever is typed', async () => {
      const org = await makeOrg();
      await setRate(org, 500);
      const ev = await ballroomEvent(org, 'Rate');
      const t12 = await keysOf(ev.id, 'T', '12');
      // 2 row seats at 10,000 + a table at 300,000, typed 1 Ks → listed 320,000, fee 16,000
      const body = sale([...t12, 'S:1:1', 'S:1:2'], { amountMmk: 1 });
      const p = await preview(ev, body).expect(200);
      expect(p.body).toEqual({ dryRun: true, reReviewRequired: false, places: 12, tables: 1, listedPriceMmk: 320_000, feeBp: 500, feeMmk: 16_000 });
      const r = await record(ev, { ...body, expectedFeeMmk: 16_000 }).expect(201);
      expect(r.body).toMatchObject({ amountMmk: 1, listedPriceMmk: 320_000, feeBp: 500, feeMmk: 16_000 });
      const row = await prisma.directSale.findUniqueOrThrow({ where: { orderId: r.body.orderId } });
      expect(row).toMatchObject({ listedPriceMmk: 320_000n, feeBp: 500, feeMmk: 16_000n });
      // a free type adds nothing
      const free = (await http.post(`${base(ev)}/ticket-types`).set(org.O).send({ name: 'Free', priceMmk: 0, quota: 1 }).expect(201)).body.id as string;
      await http.put(`${base(ev)}/seating/assignments`).set(org.O).send({ rules: [{ sectionKey: 'T', ticketTypeId: ev.x }, { sectionKey: 'V', ticketTypeId: ev.y }, { sectionKey: 'S', ticketTypeId: ev.r }, { sectionKey: 'V', rowLabel: 'B', ticketTypeId: free }] }).expect(200);
      expect((await preview(ev, sale(['V:B:1', 'V:B:2', 'S:2:1'])).expect(200)).body).toMatchObject({ listedPriceMmk: 10_000, feeMmk: 500 });
      expect((await preview(ev, sale(['V:B:1'])).expect(200)).body).toMatchObject({ listedPriceMmk: 0, feeMmk: 0 });
      // a price step in force counts
      await prisma.ticketPriceStep.create({ data: { ticketTypeId: ev.r, startsAt: new Date(Date.now() - 60_000), priceMmk: 12_000n } });
      await prisma.ticketPriceStep.create({ data: { ticketTypeId: ev.r, startsAt: new Date(Date.now() + 86400e3), priceMmk: 99_000n } });
      expect((await preview(ev, sale(['S:2:1'])).expect(200)).body).toMatchObject({ listedPriceMmk: 12_000, feeMmk: 600 });
      // a table type is priced per table
      const two = [...(await keysOf(ev.id, 'T', '1')), ...(await keysOf(ev.id, 'T', '11'))];
      expect((await preview(ev, sale(two)).expect(200)).body).toMatchObject({ places: 14, tables: 2, listedPriceMmk: 600_000, feeMmk: 30_000 });
      // rounding half up on the listed price
      await setRate(org, 333);
      expect((await preview(ev, sale(['V:A:1'])).expect(200)).body).toMatchObject({ listedPriceMmk: 10_000, feeBp: 333, feeMmk: 333 });
    });

    it('the dry run shows the fee and saves nothing', async () => {
      const org = await makeOrg();
      await setRate(org, 500);
      const ev = await ballroomEvent(org, 'Dry');
      const body = sale(await keysOf(ev.id, 'T', '12'));
      const users = await prisma.user.count({ where: { phone: normalizeMyanmarPhone(body.phone)! } });
      const notify = app.get(NotifyService);
      const toUsers = jest.spyOn(notify, 'toUsers');
      try {
        const p = await preview(ev, body).expect(200);
        expect(p.body).toMatchObject({ dryRun: true, feeMmk: 15_000 });
        await notify.idle();
        expect(toUsers).not.toHaveBeenCalled();
      } finally {
        toUsers.mockRestore();
      }
      expect(await prisma.order.count({ where: { eventId: ev.id } })).toBe(0);
      expect(await prisma.directSale.count({ where: { eventId: ev.id } })).toBe(0);
      expect(await prisma.user.count({ where: { phone: normalizeMyanmarPhone(body.phone)! } })).toBe(users);
      expect(await statuses(ev.id, body.seats)).toEqual(Array(10).fill('AVAILABLE'));
      expect(await prisma.ledgerEntry.count({ where: { account: `organizer_payable:${org.orgId}` } })).toBe(0);
      expect(await prisma.auditLog.count({ where: { action: 'direct_sale.record', data: { path: ['eventId'], equals: ev.id } } })).toBe(0);
      // the dry run checks what the save checks
      await record(ev, { ...body, expectedFeeMmk: 15_000 }).expect(201);
      expect((await preview(ev, body).expect(409)).body.reasonCode).toBe('SEATS_NOT_AVAILABLE');
      // other organizer routes still refuse a dry run
      await http.post(`${base(ev)}/seating/hold?dryRun=1`).set(org.O).send({ seats: ['S:1:1'], label: 'x' }).expect(400);
    });

    it('a save without the previewed fee is refused', async () => {
      const org = await makeOrg();
      await setRate(org, 500);
      const ev = await ballroomEvent(org, 'Unseen');
      const body = sale(['S:1:1', 'S:1:2']);
      const missing = await record(ev, body).expect(400);
      expect(missing.body).toMatchObject({ reasonCode: 'FEE_NOT_PREVIEWED', feeMmk: 1_000 });
      const changed = await record(ev, { ...body, expectedFeeMmk: 900 }).expect(409);
      expect(changed.body).toMatchObject({ reasonCode: 'FEE_CHANGED', feeMmk: 1_000, feeBp: 500, listedPriceMmk: 20_000 });
      // the rate changed between preview and save
      const p = await preview(ev, body).expect(200);
      await setRate(org, 600);
      expect((await record(ev, { ...body, expectedFeeMmk: p.body.feeMmk }).expect(409)).body.reasonCode).toBe('FEE_CHANGED');
      expect(await prisma.order.count({ where: { eventId: ev.id } })).toBe(0);
      expect(await statuses(ev.id, body.seats)).toEqual(['AVAILABLE', 'AVAILABLE']);
      await record(ev, { ...body, expectedFeeMmk: 1_200 }).expect(201);
      // with no fee, a sent expected fee must still match
      await setRate(org, 0);
      expect((await record(ev, sale(['S:2:1'], { expectedFeeMmk: 500 })).expect(409)).body.reasonCode).toBe('FEE_CHANGED');
      await record(ev, sale(['S:2:1'], { expectedFeeMmk: 0 })).expect(201);
    });

    it('rate change does not touch earlier sales', async () => {
      const org = await makeOrg();
      await setRate(org, 500);
      const ev = await ballroomEvent(org, 'Change');
      const r = await record(ev, sale(['S:1:1'], { expectedFeeMmk: 500 })).expect(201);
      await setRate(org, 1_000);
      const listed = (await http.get(ds(ev)).set(org.O).expect(200)).body[0];
      expect(listed).toMatchObject({ feeBp: 500, feeMmk: 500 });
      // cancelled under the new rate: the frozen fee is reversed, not the new one
      await cancel(ev, r.body.orderId, 'ON_SALE').expect(200);
      const v = (await ledgerOf(r.body.orderId)).filter((l) => l.refType === 'direct_sale_fee_void');
      expect(v.find((l) => l.account === `organizer_payable:${org.orgId}`)!.creditMmk).toBe(500n);
      const r2 = await record(ev, sale(['S:1:1'], { expectedFeeMmk: 1_000 })).expect(201);
      expect(r2.body).toMatchObject({ feeBp: 1_000, feeMmk: 1_000 });
    });

    it('only the admin sets the rate', async () => {
      const org = await makeOrg();
      const put = (h: H, v: unknown) => http.put(`/v1/admin/organizations/${org.orgId}/direct-sale-fee`).set(h).send({ directSaleFeeBp: v });
      for (const h of [org.O, org.M, org.F, org.C]) await put(h, 500).expect(403);
      await put(A, -1).expect(400);
      await put(A, 10_001).expect(400);
      await put(A, 1.5).expect(400);
      const r = await put(A, 250).expect(200);
      expect(r.body).toEqual({ id: org.orgId, directSaleFeeBp: 250 });
      // organizer bodies show it now (it is non-zero), and their own writes never change it
      expect((await http.get(`/v1/organizations/${org.orgId}`).set(org.O).expect(200)).body.directSaleFeeBp).toBe(250);
      expect((await http.get(`/v1/admin/organizations/${org.orgId}`).set(A).expect(200)).body.directSaleFeeBp).toBe(250);
      await http.patch(`/v1/organizations/${org.orgId}/profile`).set(org.O).send({ description: 'hi', directSaleFeeBp: 0 }).expect(200);
      expect((await prisma.organization.findUniqueOrThrow({ where: { id: org.orgId } })).directSaleFeeBp).toBe(250);
      const audit = await prisma.auditLog.findMany({ where: { action: 'org.direct_sale_fee', entityId: org.orgId } });
      expect(audit).toHaveLength(1);
      expect(audit[0]).toMatchObject({ actorId: adminId, entityType: 'organization', data: { from: 0, to: 250 } });
      await put(A, 0).expect(200);
      expect('directSaleFeeBp' in (await http.get(`/v1/organizations/${org.orgId}`).set(org.O).expect(200)).body).toBe(false);
    });
  });
  describe('balances', () => {
    const summary = (org: Org, h?: H) => http.get(`/v1/organizations/${org.orgId}/payouts/summary`).set(h ?? org.O).expect(200);
    const adminSummary = (org: Org) => http.get(`/v1/admin/finance/organizations/${org.orgId}/summary`).set(A).expect(200);
    const balanceOf = async (org: Org) => (await http.get('/v1/admin/finance/balances').set(A).expect(200)).body.find((b: any) => b.organizationId === org.orgId);
    const payout = (org: Org, amountMmk: number) => http.post(`/v1/admin/finance/organizations/${org.orgId}/payouts`).set(A).send({ amountMmk, paidAt: new Date().toISOString(), method: 'BANK' });
    const received = (org: Org, amountMmk: number, h: H = A) =>
      http.post(`/v1/admin/finance/organizations/${org.orgId}/payments-received`).set(h).send({ amountMmk, receivedAt: new Date().toISOString(), reference: 'KBZ-77', note: 'fees' });

    it('balance goes negative, shows as owed, recovers through an online sale', async () => {
      const org = await makeOrg();
      await setRate(org, 1_000);
      const ev = await ballroomEvent(org, 'Negative');
      await record(ev, sale(await keysOf(ev.id, 'T', '12'), { expectedFeeMmk: 30_000, amountMmk: 280_000 })).expect(201);
      let s = (await summary(org)).body;
      expect(s).toMatchObject({ earnedMmk: 0, directSaleFeesMmk: 30_000, receivedMmk: 0, paidOutMmk: 0, owedMmk: -30_000, reconciled: true, events: [] });
      expect(s.directSales).toEqual({ count: 1, amountMmk: 280_000, listedPriceMmk: 300_000, feesMmk: 30_000 });
      expect((await adminSummary(org)).body.owedMmk).toBe(-30_000);
      expect(await balanceOf(org)).toMatchObject({ owedMmk: -30_000, directSaleFeesMmk: 30_000, grossMmk: 0, commissionMmk: 0 });
      // no payout while negative
      const refused = await payout(org, 1_000).expect(409);
      expect(refused.body).toMatchObject({ reasonCode: 'BALANCE_NEGATIVE', owedMmk: -30_000 });
      expect(await prisma.payout.count({ where: { organizationId: org.orgId } })).toBe(0);
      // recording another direct sale still works
      await record(ev, sale(['S:1:1'], { expectedFeeMmk: 1_000 })).expect(201);
      expect((await summary(org)).body.owedMmk).toBe(-31_000);
      // a paid online order pays it down: a table at 300,000, 5 % commission → earned 285,000
      const B = await login();
      const o = await buy(ev.id, B, { seats: await keysOf(ev.id, 'T', '11') }).expect(201);
      await pay(B, o.body.id);
      s = (await summary(org)).body;
      expect(s).toMatchObject({ earnedMmk: 285_000, directSaleFeesMmk: 31_000, owedMmk: 254_000, reconciled: true });
      expect(s.events).toEqual([expect.objectContaining({ eventId: ev.id, grossMmk: 300_000, commissionMmk: 15_000, netMmk: 285_000 })]);
      const ok = await payout(org, 254_000).expect(201);
      expect(ok.body.owedMmk).toBe(0);
      // over-paying from zero stays allowed (as today); from below zero it is refused
      expect((await payout(org, 1_000).expect(201)).body.owedMmk).toBe(-1_000);
      await payout(org, 1_000).expect(409);
      // the organizer's CSV adds the new columns after today's
      const csv = (await http.get(`/v1/organizations/${org.orgId}/payouts/summary.csv`).set(org.O).expect(200)).text as string;
      expect(csv).toContain('earned_mmk,paid_out_mmk,owed_mmk,direct_sale_fees_mmk,received_mmk');
      expect(csv).toContain('"285000","255000","-1000","31000","0"');
    });

    it('admin records a payment received', async () => {
      const org = await makeOrg();
      await setRate(org, 1_000);
      const ev = await ballroomEvent(org, 'Received');
      await record(ev, sale(await keysOf(ev.id, 'T', '12'), { expectedFeeMmk: 30_000 })).expect(201);
      for (const h of [org.O, org.M, org.F, org.C]) await received(org, 1_000, h).expect(403);
      for (const h of [org.O, org.F]) await http.get(`/v1/admin/finance/organizations/${org.orgId}/payments-received`).set(h).expect(403);
      await received(org, 0).expect(400);
      await http.post(`/v1/admin/finance/organizations/${org.orgId}/payments-received`).set(A).send({ amountMmk: 1_000, receivedAt: new Date().toISOString() }).expect(400); // reference needed
      const tooMuch = (await received(org, 30_001).expect(409)).body;
      // owedMmk keeps its sign (negative: the organizer owes Event 360; the organizer app and portal read it that way);
      // the human message states the positive amount the organizer owes
      expect(tooMuch).toMatchObject({ reasonCode: 'MORE_THAN_OWED', owedMmk: -30_000 });
      expect(tooMuch.message).toBe('More than the organizer owes: the organizer owes Event 360 30,000 MMK');
      const r = await received(org, 10_000).expect(201);
      expect(r.body).toMatchObject({ amountMmk: 10_000, reference: 'KBZ-77', note: 'fees', owedMmk: -20_000 });
      const lines = await prisma.ledgerEntry.findMany({ where: { refType: 'org_payment', refId: r.body.id } });
      expect(lines.map((l) => [l.account, l.debitMmk, l.creditMmk]).sort()).toEqual([[`organizer_payable:${org.orgId}`, 0n, 10_000n], ['payouts_cash', 10_000n, 0n]].sort());
      expect(await prisma.auditLog.count({ where: { action: 'org_payment.record', entityId: r.body.id, actorId: adminId } })).toBe(1);
      expect((await summary(org)).body).toMatchObject({ receivedMmk: 10_000, directSaleFeesMmk: 30_000, owedMmk: -20_000 });
      expect(await balanceOf(org)).toMatchObject({ receivedMmk: 10_000, owedMmk: -20_000 });
      // two at once for the rest of the debt: one only
      const both = await Promise.all([received(org, 20_000), received(org, 20_000)]);
      expect(both.map((x) => x.status).sort()).toEqual([201, 409]);
      expect((await summary(org)).body.owedMmk).toBe(0);
      await received(org, 1).expect(409);
      const list = (await http.get(`/v1/admin/finance/organizations/${org.orgId}/payments-received`).set(A).expect(200)).body;
      expect(list).toHaveLength(2);
      expect(list[0]).toMatchObject({ amountMmk: expect.any(Number), reference: 'KBZ-77' });
      await http.get('/v1/admin/finance/organizations/00000000-0000-4000-8000-000000000000/payments-received').set(A).expect(404);
      await received({ ...org, orgId: '00000000-0000-4000-8000-000000000000' }, 5).expect(404);
    });

    it('admin finance per organizer: count, typed amount, listed price, fees', async () => {
      const org = await makeOrg();
      const ev = await ballroomEvent(org, 'Per org');
      // a free organizer with direct sales only still shows
      await record(ev, sale(['S:1:1', 'S:1:2'], { amountMmk: 5_000 })).expect(201);
      expect(await balanceOf(org)).toMatchObject({ owedMmk: 0, orders: 0, directSaleFeesMmk: 0, directSales: { count: 1, amountMmk: 5_000, listedPriceMmk: 20_000, feesMmk: 0 } });
      await setRate(org, 500);
      const t = await record(ev, sale(await keysOf(ev.id, 'T', '12'), { amountMmk: 1, expectedFeeMmk: 15_000 })).expect(201);
      const c = await record(ev, sale(['S:2:1'], { amountMmk: 9_000, expectedFeeMmk: 500 })).expect(201);
      await cancel(ev, c.body.orderId, 'ON_SALE').expect(200); // cancelled: out of every figure
      const row = await balanceOf(org);
      expect(row).toMatchObject({ directSaleFeesMmk: 15_000, owedMmk: -15_000, directSales: { count: 2, amountMmk: 5_001, listedPriceMmk: 320_000, feesMmk: 15_000 } });
      expect(t.body.feeMmk).toBe(15_000);
      const csv = (await http.get('/v1/admin/finance/balances.csv').set(A).expect(200)).text as string;
      expect(csv.split('\n')[0]).toBe('organization,organization_id,orders,gross_mmk,refunded_mmk,commission_mmk,paid_out_mmk,owed_mmk,direct_sale_fees_mmk,received_mmk,direct_sales,direct_sale_amount_mmk,direct_sale_listed_mmk,direct_sales_above_listed');
      expect(csv).toContain(`"${org.orgId}","0","0","0","0","0","-15000","15000","0","2","5001","320000","0"`);
      // an organizer with no direct sales has no directSales key
      const plain = await makeOrg();
      await http.post(`/v1/admin/finance/organizations/${plain.orgId}/payouts`).set(A).send({ amountMmk: 1, paidAt: new Date().toISOString(), method: 'CASH' }).expect(201);
      const p = await balanceOf(plain);
      expect(p).toBeDefined();
      expect('directSales' in p).toBe(false);
      expect('directSales' in (await summary(plain)).body).toBe(false);
    });
  });
  describe('reports', () => {
    const csvRows = async (ev: Ev) => {
      const text = (await http.get(`${base(ev)}/attendees.csv`).set(ev.org.O).expect(200)).text as string;
      const [head, ...lines] = text.replace(/^\uFEFF/, '').split('\r\n').filter(Boolean);
      const cols = head.split(',');
      return lines.map((l) => Object.fromEntries(l.slice(1, -1).split('","').map((v, i) => [cols[i], v])));
    };
    const today = () => new Date(Date.now() + 6.5 * 3600e3).toISOString().slice(0, 10);
    const daily = async (org: Org) => (await app.get(NotifyService).dailyFigures(today())).get(org.orgId);

    it('direct-sale amounts are in no revenue, payout or daily figure', async () => {
      const org = await makeOrg();
      await setRate(org, 500);
      const ev = await ballroomEvent(org, 'Exclusions');
      await http.post(`${base(ev)}/promo-codes`).set(org.O).send({ code: `DS${tag}`.slice(0, 24), kind: 'FIXED', value: 1_000 }).expect(201);
      // online: a whole table (4 places) at 300,000 with a code, paid; 5 % commission
      const B = await login();
      const o = await buy(ev.id, B, { seats: await keysOf(ev.id, 'T', '11'), promoCode: `DS${tag}`.slice(0, 24) }).expect(201);
      await pay(B, o.body.id);
      const D = await login();
      const figures = async () => {
        const sales = (await http.get(`${base(ev)}/sales`).set(org.O).expect(200)).body;
        const dash = (await http.get(`${base(ev)}/dashboard`).set(org.O).expect(200)).body;
        const sum = (await http.get(`/v1/organizations/${org.orgId}/payouts/summary`).set(org.O).expect(200)).body;
        const bal = (await http.get('/v1/admin/finance/balances').set(A).expect(200)).body.find((b: any) => b.organizationId === org.orgId);
        const orders = async (status?: string) =>
          (await http.get(`/v1/organizations/${org.orgId}/events/${ev.id}/orders${status ? `?status=${status}` : ''}`).set(org.O).expect(200)).body.orders.map((x: any) => x.id);
        const admin = (await http.get(`/v1/admin/finance/orders?q=${encodeURIComponent(`Exclusions ${tag}`)}`).set(A).expect(200)).body.map((x: any) => x.id);
        const mine = (await http.get('/v1/me/orders').set(D).expect(200)).body.map((x: any) => x.id);
        const promos = (await http.get(`${base(ev)}/promo-codes`).set(org.O).expect(200)).body.map((p: any) => [p.orders, p.revenueMmk, p.discountGivenMmk]);
        return {
          sales: { ...sales, ticketTypes: sales.ticketTypes.map((t: any) => [t.id, t.revenueMmk]), directSales: undefined },
          dash: { ...dash.totals, ticketsSold: undefined, daily: dash.daily.map((d: any) => [d.day, d.orders, d.revenueMmk]) },
          day: await daily(org),
          sum: { earnedMmk: sum.earnedMmk, eventsNetMmk: sum.eventsNetMmk, reconciled: sum.reconciled, events: sum.events, paidOutMmk: sum.paidOutMmk },
          bal: { orders: bal.orders, grossMmk: bal.grossMmk, refundedMmk: bal.refundedMmk, commissionMmk: bal.commissionMmk, paidOutMmk: bal.paidOutMmk },
          owed: sum.owedMmk as number,
          orders: { all: await orders(), paid: await orders('paid'), incomplete: await orders('incomplete') },
          admin,
          mine,
          promos,
        };
      };
      const before = await figures();
      expect(before.sales).toMatchObject({ paidOrders: 1, grossMmk: 299_000 });
      expect(before.day).toEqual({ orders: 1, tickets: 4, revenue: 299_000n });
      // direct: a table and two rows typed 999,999 by D, and one cancelled (its typed amount must vanish too)
      const t12 = await keysOf(ev.id, 'T', '12');
      const d1 = await record(ev, sale([...t12, 'S:1:1', 'S:1:2'], { phone: D.phone, amountMmk: 999_999, expectedFeeMmk: 16_000 })).expect(201);
      const d2 = await record(ev, sale(['S:2:1'], { phone: D.phone, amountMmk: 77_777, expectedFeeMmk: 500 })).expect(201);
      await cancel(ev, d2.body.orderId, 'ON_SALE').expect(200);
      const after = await figures();
      // revenue, commission, payouts, daily notice, order lists, buyer's own lists, promo stats: all as before
      expect(after.sales).toEqual(before.sales);
      expect(after.dash).toEqual(before.dash);
      expect(after.day).toEqual(before.day);
      expect(after.sum).toEqual(before.sum);
      expect(after.bal).toEqual(before.bal);
      expect(after.orders).toEqual(before.orders);
      expect(after.admin).toEqual(before.admin);
      expect(after.admin).not.toContain(d1.body.orderId);
      expect(after.mine).toEqual([]);
      expect(after.promos).toEqual(before.promos);
      // only the fee reaches what is owed, on its own line
      expect(after.owed).toBe(before.owed - 16_000);
      await http.get(`/v1/organizations/${org.orgId}/events/${ev.id}/orders/${d1.body.orderId}`).set(org.O).expect(404);
      // the direct lines, apart
      const sales = (await http.get(`${base(ev)}/sales`).set(org.O).expect(200)).body;
      expect(sales.directSales).toEqual({ count: 1, places: 12, amountMmk: 999_999 });
      const dash = (await http.get(`${base(ev)}/dashboard`).set(org.O).expect(200)).body;
      expect(dash.directSales).toEqual({ count: 1, places: 12, amountMmk: 999_999 });
      expect(dash.totals.ticketsSold).toBe(16); // places: 4 online + 12 direct
      const sum = (await http.get(`/v1/organizations/${org.orgId}/payouts/summary`).set(org.O).expect(200)).body;
      expect(sum.directSales).toEqual({ count: 1, amountMmk: 999_999, listedPriceMmk: 320_000, feesMmk: 16_000 });
      // attendee CSV: no price on direct-sale tickets
      const rows = await csvRows(ev);
      const direct = rows.filter((r) => r.order === d1.body.orderId.slice(0, 8));
      expect(direct).toHaveLength(12);
      expect(direct.every((r) => r.price_mmk === '' && r.complimentary === '')).toBe(true);
      // the buyer's tickets are still in My tickets
      expect((await http.get('/v1/me/tickets').set(D).expect(200)).body.filter((t: any) => t.event.id === ev.id && t.status === 'VALID')).toHaveLength(12);
      // an event without direct sales has no directSales keys
      const plain = await ballroomEvent(org, 'Plain');
      expect('directSales' in (await http.get(`${base(plain)}/sales`).set(org.O).expect(200)).body).toBe(false);
      expect('directSales' in (await http.get(`${base(plain)}/dashboard`).set(org.O).expect(200)).body).toBe(false);
    });

    it('figures count places, not tables', async () => {
      const org = await makeOrg();
      const ev = await ballroomEvent(org, 'Places');
      const B = await login();
      const o = await buy(ev.id, B, { seats: [...(await keysOf(ev.id, 'T', '11')), 'S:1:1'] }).expect(201);
      await pay(B, o.body.id);
      // the organizer's sales: the order counts 5 places, not 1 table + 1 seat
      const sales = (await http.get(`${base(ev)}/sales`).set(org.O).expect(200)).body;
      expect(sales.recent.find((x: any) => x.id === o.body.id).quantity).toBe(5);
      expect(sales.ticketTypes.find((t: any) => t.id === ev.x)).toMatchObject({ sold: 1, quota: 12, unit: 'TABLE' });
      expect('unit' in sales.ticketTypes.find((t: any) => t.id === ev.r)).toBe(false);
      const list = (await http.get(`/v1/organizations/${org.orgId}/events/${ev.id}/orders`).set(org.O).expect(200)).body.orders;
      expect(list.find((x: any) => x.id === o.body.id).quantity).toBe(5);
      const detail = (await http.get(`/v1/organizations/${org.orgId}/events/${ev.id}/orders/${o.body.id}`).set(org.O).expect(200)).body;
      expect(detail.quantity).toBe(5);
      const table = detail.items.find((i: any) => i.ticketTypeId === ev.x);
      expect(table).toMatchObject({ quantity: 1, unitPriceMmk: 300_000, unit: 'TABLE', tables: [{ key: 'T:11', label: 'Ballroom · Table 11', labelMy: expect.any(String), places: 4 }] });
      expect(table.seats).toHaveLength(4);
      const row = detail.items.find((i: any) => i.ticketTypeId === ev.r);
      expect('unit' in row || 'tables' in row).toBe(false);
      // attendee CSV: a 300,000 table is not 4 rows of 300,000
      const rows = (await csvRows(ev)).filter((r) => r.order === o.body.id.slice(0, 8));
      expect(rows.map((r) => r.price_mmk).sort()).toEqual(['', '', '', '', '10000']);
      // dashboard and daily notice in places; totals across types from the seats
      const dash = (await http.get(`${base(ev)}/dashboard`).set(org.O).expect(200)).body;
      expect(dash.totals).toMatchObject({ orders: 1, ticketsSold: 5, capacity: 145, revenueMmk: 310_000 });
      expect(dash.daily.reduce((n: number, d: any) => n + d.tickets, 0)).toBe(5);
      expect(dash.ticketTypes.find((t: any) => t.id === ev.x)).toMatchObject({ sold: 1, quota: 12, unit: 'TABLE' });
      expect(await daily(org)).toEqual({ orders: 1, tickets: 5, revenue: 310_000n });
    });

    it('sales milestones count places', async () => {
      const org = await makeOrg();
      const ev = await ballroomEvent(org, 'Milestones');
      const notify = app.get(NotifyService);
      const halfSold = async () => {
        await notify.idle();
        return prisma.notification.findMany({ where: { userId: org.ownerId, eventId: ev.id, kind: 'org_half_sold' } });
      };
      // all 20 row seats and the 11 by-the-seat places: 31 of 145 places (counting tables as 1 would say 31 of 43)
      const rows = [...(await keysOf(ev.id, 'S', '1')), ...(await keysOf(ev.id, 'S', '2'))];
      await record(ev, sale(rows)).expect(201);
      await record(ev, sale([...(await keysOf(ev.id, 'V', 'A')), ...(await keysOf(ev.id, 'V', 'B'))])).expect(201);
      expect(await halfSold()).toHaveLength(0);
      expect((await prisma.event.findUniqueOrThrow({ where: { id: ev.id } })).salesMilestone).toBe(0);
      // five whole tables more: 81 of 145
      const five = (await Promise.all(['1', '2', '3', '4', '5'].map((t) => keysOf(ev.id, 'T', t)))).flat();
      await record(ev, sale(five)).expect(201);
      const n = await halfSold();
      expect(n).toHaveLength(1);
      expect(n[0].body).toContain('81 of 145');
    });
  });
  describe('round 1', () => {
    const pastStart = (id: string) => prisma.event.update({ where: { id }, data: { startsAt: new Date(Date.now() - 60_000) } });
    const usersWith = (phone: string) => prisma.user.count({ where: { phone: normalizeMyanmarPhone(phone)! } });

    it('cancel refused once the event has started or completed; a cancelled event stays cancellable', async () => {
      const org = await makeOrg();
      await setRate(org, 500);
      const ev = await ballroomEvent(org, 'Started');
      const a = await record(ev, sale(['S:1:1'], { expectedFeeMmk: 500 })).expect(201);
      const b = await record(ev, sale(['S:1:2'], { expectedFeeMmk: 500 })).expect(201);
      await pastStart(ev.id);
      expect((await cancel(ev, a.body.orderId, 'ON_SALE').expect(409)).body.reasonCode).toBe('EVENT_STARTED');
      await prisma.event.update({ where: { id: ev.id }, data: { startsAt: new Date(Date.now() + 86400e3), status: 'COMPLETED' } });
      expect((await cancel(ev, a.body.orderId, 'ON_HOLD').expect(409)).body.reasonCode).toBe('EVENT_STARTED');
      expect(await prisma.ticket.count({ where: { orderId: a.body.orderId, status: 'VALID' } })).toBe(1);
      expect((await ledgerOf(a.body.orderId)).filter((l) => l.refType === 'direct_sale_fee_void')).toHaveLength(0);
      // cancelled before its start (the start has passed since): still cancellable; back on sale means freed, never
      // kept for the waiting list
      await prisma.event.update({ where: { id: ev.id }, data: { status: 'CANCELLED', cancelledAt: new Date(Date.now() - 120_000), startsAt: new Date(Date.now() - 60_000) } });
      const W = await login();
      await prisma.waitlistEntry.create({ data: { ticketTypeId: ev.r, userId: (await userOf(W.phone)).id, quantity: 2 } });
      await cancel(ev, a.body.orderId, 'ON_SALE').expect(200);
      expect(await statuses(ev.id, ['S:1:1'])).toEqual(['AVAILABLE']);
      await cancel(ev, b.body.orderId, 'ON_HOLD').expect(200);
      expect(await statuses(ev.id, ['S:1:2'])).toEqual(['GUEST_HOLD']);
      for (const id of [a.body.orderId, b.body.orderId]) expect((await ledgerOf(id)).filter((l) => l.refType === 'direct_sale_fee_void')).toHaveLength(2);
    });

    it('a failed record creates no account', async () => {
      const org = await makeOrg();
      await setRate(org, 500);
      const ev = await ballroomEvent(org, 'No account');
      const other = await ballroomEvent(main, 'Foreign');
      const tries: [string, (phone: string) => Promise<unknown>][] = [
        ['unknown seat', (phone) => record(ev, sale(['S:9:9'], { phone, expectedFeeMmk: 500 })).expect(400)],
        ['foreign event', (phone) => http.post(`/v1/organizations/${org.orgId}/events/${other.id}/seating/direct-sales`).set(org.O).send(sale(['S:1:1'], { phone, expectedFeeMmk: 500 })).expect(404)],
        ['fee changed', (phone) => record(ev, sale(['S:1:1'], { phone, expectedFeeMmk: 499 })).expect(409)],
        ['fee not previewed', (phone) => record(ev, sale(['S:1:1'], { phone })).expect(400)],
        ['part of a table', (phone) => record(ev, sale(['T:12:1'], { phone, expectedFeeMmk: 15_000 })).expect(409)],
        ['dry run', (phone) => preview(ev, sale(['S:1:1'], { phone })).expect(200)],
      ];
      for (const [, attempt] of tries) {
        const phone = newPhone();
        await attempt(phone);
        expect(await usersWith(phone)).toBe(0);
      }
      // taken seats, refused under the lock: rolled back with the account
      await record(ev, sale(['S:2:1'], { expectedFeeMmk: 500 })).expect(201);
      const late = newPhone();
      await record(ev, sale(['S:2:1'], { phone: late, expectedFeeMmk: 500 })).expect(409);
      expect(await usersWith(late)).toBe(0);
      // two sales to one new number at once: both answered (201 and 201, or 201 and 409), one account, one identity
      const phone = newPhone();
      const res = await Promise.all([record(ev, sale(['S:1:5'], { phone, expectedFeeMmk: 500 })), record(ev, sale(['S:1:6'], { phone, expectedFeeMmk: 500 }))]);
      expect(res.map((r) => r.status)).toEqual([201, 201]);
      expect(await usersWith(phone)).toBe(1);
      expect(await prisma.userIdentity.count({ where: { provider: 'PHONE', subject: normalizeMyanmarPhone(phone)! } })).toBe(1);
      // the new account signs in like any other
      const B = await login(phone);
      expect((await http.get('/v1/me/tickets').set(B).expect(200)).body.filter((t: any) => t.event.id === ev.id)).toHaveLength(2);
    });

    it('a transfer that commits during the cancel: its new holder is the one told', async () => {
      const ev = await ballroomEvent(main, 'Transfer race');
      const B = await login();
      const r = await record(ev, sale(['S:1:1'], { phone: B.phone })).expect(201);
      const t = await prisma.ticket.findFirstOrThrow({ where: { orderId: r.body.orderId } });
      const buyer = await userOf(B.phone);
      const friendPhone = newPhone();
      await login(friendPhone);
      const friend = await userOf(friendPhone);
      const notify = app.get(NotifyService);
      await notify.idle();
      let pending: Promise<request.Response> | undefined;
      // The transfer holds the ticket row (uncommitted) while the cancel reads the order and then waits on that row
      await prisma.$transaction(
        async (tx) => {
          await tx.ticket.update({ where: { id: t.id }, data: { holderUserId: friend.id, qrVersion: { increment: 1 }, transferCount: { increment: 1 } } });
          pending = cancel(ev, r.body.orderId, 'ON_SALE').then((x) => x);
          for (let i = 0; i < 200; i++) {
            const [w] = await prisma.$queryRaw<{ n: number }[]>`
              SELECT count(*)::int AS n FROM pg_stat_activity WHERE wait_event_type = 'Lock' AND query LIKE '%RETURNING holder_user_id%' AND query LIKE '%UPDATE tickets%'`;
            if (w.n > 0) return;
            await new Promise((ok) => setTimeout(ok, 25));
          }
          throw new Error('the cancel never waited on the ticket row');
        },
        { timeout: 20_000 },
      );
      expect((await pending!).status).toBe(200);
      await notify.idle();
      expect(await prisma.notification.count({ where: { userId: friend.id, kind: 'ticket_cancelled', eventId: ev.id } })).toBe(1);
      expect(await prisma.notification.count({ where: { userId: buyer.id, kind: 'ticket_cancelled', eventId: ev.id } })).toBe(0);
    });

    it("the buyer's order view marks a direct sale", async () => {
      const ev = await ballroomEvent(main, 'Order view');
      const B = await login();
      const r = await record(ev, sale(['S:1:1'], { phone: B.phone, amountMmk: 12_345 })).expect(201);
      const v = (await http.get(`/v1/orders/${r.body.orderId}`).set(B).expect(200)).body;
      expect(v).toMatchObject({ id: r.body.orderId, status: 'CONFIRMED', totalMmk: 12_345, directSale: true });
      const o = await buy(ev.id, B, { seats: ['S:2:1'] }).expect(201);
      expect('directSale' in (await http.get(`/v1/orders/${o.body.id}`).set(B).expect(200)).body).toBe(false);
    });

    it('sales typed above their listed price are marked for the admin', async () => {
      const org = await makeOrg();
      const ev = await ballroomEvent(org, 'Above');
      const list = () => http.get(`/v1/admin/finance/organizations/${org.orgId}/direct-sales`);
      for (const h of [org.O, org.M, org.F]) await http.get(`/v1/admin/finance/organizations/${org.orgId}/direct-sales`).set(h).expect(403);
      await http.get('/v1/admin/finance/organizations/00000000-0000-4000-8000-000000000000/direct-sales').set(A).expect(404);
      const balance = async () => (await http.get('/v1/admin/finance/balances').set(A).expect(200)).body.find((b: any) => b.organizationId === org.orgId);
      const below = await record(ev, sale(['S:1:1'], { amountMmk: 10_000 })).expect(201); // equal: not above
      expect('directSalesAboveListed' in (await balance())).toBe(false);
      // the listed price lowered to 0 before recording, the buyer paying 50,000
      await prisma.ticketType.update({ where: { id: ev.y }, data: { priceMmk: 0n } });
      const above = await record(ev, sale(['V:A:1', 'V:A:2'], { amountMmk: 50_000 })).expect(201);
      const gone = await record(ev, sale(['V:A:3'], { amountMmk: 1 })).expect(201);
      await cancel(ev, gone.body.orderId, 'ON_SALE').expect(200);
      expect(await balance()).toMatchObject({ directSalesAboveListed: 2 - 1, directSales: { count: 2, amountMmk: 60_000, listedPriceMmk: 10_000 } });
      const rows = (await list().set(A).expect(200)).body;
      expect(rows.map((x: any) => x.orderId)).toEqual([gone.body.orderId, above.body.orderId, below.body.orderId]);
      expect(rows[1]).toMatchObject({ aboveListed: true, amountMmk: 50_000, listedPriceMmk: 0, feeMmk: 0, places: 2, event: { id: ev.id, title: `Above ${tag}` }, recordedBy: { id: org.ownerId } });
      expect(rows[0]).toMatchObject({ aboveListed: true, status: 'CANCELLED' }); // still listed, out of the count
      expect('aboveListed' in rows[2]).toBe(false);
      // the organizer's own list never carries the mark
      expect((await http.get(ds(ev)).set(org.O).expect(200)).body.some((x: any) => 'aboveListed' in x)).toBe(false);
    });

    it('seats kept on hold by a cancelled direct sale behave like any guest hold', async () => {
      const ev = await ballroomEvent(main, 'Kept');
      const t12 = await keysOf(ev.id, 'T', '12');
      const r = await record(ev, sale([...t12, 'S:1:1', 'S:1:2', 'S:1:3'])).expect(201);
      await cancel(ev, r.body.orderId, 'ON_HOLD').expect(200);
      // release
      await http.post(`${base(ev)}/seating/release`).set(main.O).send({ seats: ['S:1:1'] }).expect(200);
      expect(await statuses(ev.id, ['S:1:1'])).toEqual(['AVAILABLE']);
      // guest tickets (the whole table at once, a part of it refused)
      await http.post(`${base(ev)}/seating/comps`).set(main.O).send({ seats: t12.slice(0, 2), guestName: 'Guest', phone: newPhone() }).expect(409);
      const g = await http.post(`${base(ev)}/seating/comps`).set(main.O).send({ seats: [...t12, 'S:1:2'], guestName: 'Guest', phone: newPhone() }).expect(201);
      expect(g.body.tickets).toHaveLength(11);
      expect((await prisma.ticket.findFirstOrThrow({ where: { orderId: g.body.orderId } })).compLabel).toBe('Direct sale cancelled');
      // another direct sale
      await record(ev, sale(['S:1:3'])).expect(201);
      expect(await statuses(ev.id, ['S:1:3'])).toEqual(['SOLD']);
    });
  });

  describe('after the event', () => {
    const cancelEvent = (ev: Ev) => http.post(`/v1/organizations/${ev.org.orgId}/events/${ev.id}/cancel`).set(ev.org.O).expect(200);
    const voids = async (orderId: string) => (await ledgerOf(orderId)).filter((l) => l.refType === 'direct_sale_fee_void');
    async function feeSale(title: string) {
      const org = await makeOrg();
      await setRate(org, 500);
      const ev = await ballroomEvent(org, title);
      const r = await record(ev, sale(['S:1:1'], { expectedFeeMmk: 500 })).expect(201);
      return { ev, orderId: r.body.orderId as string };
    }

    it('cancelling the event after its start does not let the organizer undo a sale (and its fee)', async () => {
      const { ev, orderId } = await feeSale('Late cancel');
      await prisma.event.update({ where: { id: ev.id }, data: { startsAt: new Date(Date.now() - 60_000) } });
      await cancelEvent(ev);
      const e = await prisma.event.findUniqueOrThrow({ where: { id: ev.id } });
      expect(e.status).toBe('CANCELLED');
      expect(e.cancelledAt!.getTime()).toBeGreaterThan(e.startsAt.getTime());
      for (const h of [ev.org.O, ev.org.M]) expect((await cancel(ev, orderId, 'ON_SALE', h).expect(409)).body.reasonCode).toBe('EVENT_STARTED');
      expect(await voids(orderId)).toHaveLength(0);
      expect(await prisma.ticket.count({ where: { orderId, status: 'VALID' } })).toBe(1);
      // a cancelled event with no recorded cancel time counts as cancelled after its start
      await prisma.event.update({ where: { id: ev.id }, data: { cancelledAt: null } });
      expect((await cancel(ev, orderId, 'ON_HOLD').expect(409)).body.reasonCode).toBe('EVENT_STARTED');
      expect(await voids(orderId)).toHaveLength(0);
    });

    it('an event cancelled before its start: the organizer can still cancel its sales after the start, the fee comes back once', async () => {
      const { ev, orderId } = await feeSale('Early cancel');
      // staff see when the event was cancelled (the portal decides from it whether to offer Cancel); the public page does not
      expect(typeof (await cancelEvent(ev)).body.cancelledAt).toBe('string');
      expect((await http.get(`/v1/events/${ev.id}`)).body.cancelledAt).toBeUndefined();
      // time passes: the start (and the cancel before it) move into the past together
      const e = await prisma.event.findUniqueOrThrow({ where: { id: ev.id } });
      const shift = e.startsAt.getTime() - (Date.now() - 60_000);
      await prisma.event.update({ where: { id: ev.id }, data: { startsAt: new Date(e.startsAt.getTime() - shift), cancelledAt: new Date(e.cancelledAt!.getTime() - shift) } });
      const [a, b] = await Promise.all([cancel(ev, orderId, 'ON_SALE'), cancel(ev, orderId, 'ON_SALE')]);
      expect([a.status, b.status].sort()).toEqual([200, 409]);
      expect(await voids(orderId)).toHaveLength(2);
      const net = (await ledgerOf(orderId)).filter((l) => l.account === `organizer_payable:${ev.org.orgId}`).reduce((s, l) => s + l.creditMmk - l.debitMmk, 0n);
      expect(net).toBe(0n);
    });

    it('the platform admin can cancel a direct sale after the start; the audit row says so', async () => {
      const { ev, orderId } = await feeSale('Admin cancel');
      await prisma.event.update({ where: { id: ev.id }, data: { startsAt: new Date(Date.now() - 60_000) } });
      expect((await cancel(ev, orderId, 'ON_SALE').expect(409)).body.reasonCode).toBe('EVENT_STARTED');
      const r = await cancel(ev, orderId, 'ON_HOLD', A).expect(200);
      expect(r.body).toMatchObject({ status: 'CANCELLED', cancelOutcome: 'ON_HOLD' });
      expect(await voids(orderId)).toHaveLength(2);
      const audit = await prisma.auditLog.findFirstOrThrow({ where: { entityId: orderId, action: 'direct_sale.cancel' } });
      expect(audit.actorId).toBe(adminId);
      expect(audit.data).toMatchObject({ byPlatformAdmin: true, outcome: 'ON_HOLD' });
      // and on a completed or cancelled-after-start event too
      const other = await feeSale('Admin cancel 2');
      await prisma.event.update({ where: { id: other.ev.id }, data: { startsAt: new Date(Date.now() - 60_000), status: 'COMPLETED' } });
      await cancel(other.ev, other.orderId, 'ON_SALE', A).expect(200);
      // an organizer's cancel row has no such key
      const own = await feeSale('Own cancel');
      await cancel(own.ev, own.orderId, 'ON_SALE').expect(200);
      const ownAudit = await prisma.auditLog.findFirstOrThrow({ where: { entityId: own.orderId, action: 'direct_sale.cancel' } });
      expect(ownAudit.data).not.toHaveProperty('byPlatformAdmin');
    });

    it('recording a direct sale once the event has ended is refused', async () => {
      const ev = await ballroomEvent(main, 'Ended');
      await prisma.event.update({ where: { id: ev.id }, data: { startsAt: new Date(Date.now() - 3 * 3600e3), endsAt: new Date(Date.now() - 60_000) } });
      expect((await record(ev, sale(['S:1:1'])).expect(409)).body.reasonCode).toBe('EVENT_ENDED');
      expect((await preview(ev, sale(['S:1:1'])).expect(409)).body.reasonCode).toBe('EVENT_ENDED');
      expect(await statuses(ev.id, ['S:1:1'])).toEqual(['AVAILABLE']);
      // started but not ended: still recorded
      await prisma.event.update({ where: { id: ev.id }, data: { endsAt: new Date(Date.now() + 3600e3) } });
      await record(ev, sale(['S:1:1'])).expect(201);
    });
  });
});
