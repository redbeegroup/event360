/**
 * Shared set-up for the table ticket sharing suites: one app against the local PostgreSQL, a platform admin A, an
 * organization with its owner O and a crew member C, the published ballroom map, and helpers that make the events
 * the suites share places of. Every row is new (tagged slugs and titles, numbers from `uniquePhone()`), so the
 * suites can assert on their own rows only.
 */
import { INestApplication, ValidationPipe } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import type { User } from '@prisma/client';
import { randomBytes } from 'crypto';
import { readFileSync } from 'fs';
import { join } from 'path';
import request from 'supertest';
import { AppModule } from '../src/app.module';
import { AuthService } from '../src/modules/auth/auth.service';
import { normalizeMyanmarPhone } from '../src/modules/auth/phone';
import { NotifyService } from '../src/modules/notifications/notify.service';
import { PrismaService } from '../src/modules/prisma/prisma.service';
import { uniquePhone } from './unique-phone';

export type Headers = Record<string, string>;
/** A signed-in consumer: `h` goes to `.set(h)`; `phone` as typed (09…), `user.phone` normalised. */
export interface H {
  token: string;
  user: User;
  h: Headers;
  phone: string;
}

export interface SharingCtx {
  app: INestApplication;
  http: ReturnType<typeof request>;
  prisma: PrismaService;
  notify: NotifyService;
  tag: string;
  /** Platform admin. */
  A: Headers;
  adminId: string;
  /** The organization, its owner O and a crew member C. */
  orgId: string;
  O: Headers;
  ownerId: string;
  C: Headers;
  crewId: string;
  /** Signs in by OTP (a new number unless one is given); the account is made on first sign-in. */
  login(phone?: string): Promise<H>;
  /** Published ballroom event; table 12 (10 places) sold directly to a new host H: `places` in seat order. */
  tableEvent(): Promise<{ eventId: string; orgId: string; host: H; places: string[] }>;
  /** Published free event, one type (quota 50). */
  freeEvent(maxPerOrder?: number): Promise<{ eventId: string; ttId: string }>;
  /** Published paid event, one type at 10,000 (quota 50, 10 per order); `buy` pays through the mock provider. */
  paidEvent(): Promise<{ eventId: string; ttId: string; buy(h: H, n: number): Promise<string> }>;
  /** Guest hold and guest tickets of table 11 (4 places) for `phone`, on `eventId` (a ballroom event) or a new one. */
  compTable(phone: string, eventId?: string): Promise<{ eventId: string; orderId: string; places: string[] }>;
  close(): Promise<void>;
}

const bearer = (t: string) => ({ Authorization: `Bearer ${t}` });
const seatOrder = (a: string | null, b: string | null) => (a ?? '').localeCompare(b ?? '', 'en', { numeric: true });

export async function bootSharing(): Promise<SharingCtx> {
  process.env.JWT_ACCESS_SECRET ??= 'e2e-secret';
  process.env.OTP_DEV_ECHO = 'true';
  process.env.PAYMENTS_MOCK = 'true';
  process.env.SETTINGS_KEY ??= randomBytes(32).toString('base64');
  const mod = await Test.createTestingModule({ imports: [AppModule] }).compile();
  const app = mod.createNestApplication();
  app.setGlobalPrefix('v1', { exclude: ['healthz', 'readyz'] });
  app.useGlobalPipes(new ValidationPipe({ whitelist: true, transform: true }));
  await app.init();
  const http = new Proxy({} as ReturnType<typeof request>, { get: (_t, m: string) => (request(app.getHttpServer()) as any)[m] });
  const prisma = app.get(PrismaService);
  const notify = app.get(NotifyService);
  const tag = randomBytes(4).toString('hex');
  const ballroom = JSON.parse(readFileSync(join(__dirname, '../src/modules/seating/__fixtures__/ballroom.json'), 'utf8'));

  async function acceptInvite(url: string, displayName: string) {
    const r = await http.post(`/v1/auth/invitations/${url.split('/invite/')[1]}/accept`).send({ password: 'password-12345', displayName }).expect(200);
    return bearer(r.body.accessToken as string);
  }
  async function login(phone = uniquePhone()): Promise<H> {
    const r1 = await http.post('/v1/auth/otp/request').send({ phone }).expect(200);
    const r2 = await http.post('/v1/auth/otp/verify').send({ phone, code: r1.body.devCode }).expect(200);
    const token = r2.body.accessToken as string;
    const user = await prisma.user.findFirstOrThrow({ where: { phone: normalizeMyanmarPhone(phone)! } });
    return { token, user, h: bearer(token), phone };
  }

  const adm = await app.get(AuthService).createInvitation({ email: `adm-sh-${tag}@e2e.test`, platformRole: 'PLATFORM_ADMIN' });
  const A = await acceptInvite(adm.url, 'Admin Person');
  const adminId = (await prisma.user.findFirstOrThrow({ where: { email: `adm-sh-${tag}@e2e.test` } })).id;
  const org = await http.post('/v1/admin/organizations').set(A).send({ name: `Sharing Org ${tag}`, slug: `sh-${tag}`, ownerEmail: `own-sh-${tag}@e2e.test` }).expect(201);
  const orgId = org.body.organization.id as string;
  const O = await acceptInvite(org.body.inviteUrl, 'Owner Person');
  const ownerId = (await prisma.user.findFirstOrThrow({ where: { email: `own-sh-${tag}@e2e.test` } })).id;
  const inv = await http.post(`/v1/organizations/${orgId}/invitations`).set(O).send({ email: `crew-sh-${tag}@e2e.test`, role: 'CREW' }).expect(201);
  const C = await acceptInvite(inv.body.inviteUrl, 'Door Person');
  const crewId = (await prisma.user.findFirstOrThrow({ where: { email: `crew-sh-${tag}@e2e.test` } })).id;
  const m = await http.post('/v1/admin/seat-maps').set(A).send({ venueName: `Ballroom SH ${tag}`, city: 'Yangon' }).expect(201);
  await http.put(`/v1/admin/seat-maps/${m.body.id}/draft`).set(A).send({ layout: ballroom }).expect(200);
  const ballroomVersion = (await http.post(`/v1/admin/seat-maps/${m.body.id}/publish`).set(A).expect(200)).body.id as string;

  let n = 0;
  const base = (eventId: string) => `/v1/organizations/${orgId}/events/${eventId}`;
  async function newEvent(title: string, venue: boolean) {
    const cats = await http.get('/v1/categories').expect(200);
    const start = new Date(Date.now() + 5 * 86400e3);
    const e = await http
      .post(`/v1/organizations/${orgId}/events`)
      .set(O)
      .send({
        categoryId: cats.body[0].children[0].id,
        title: `${title} ${++n} ${tag}`,
        format: 'IN_PERSON',
        ...(venue ? { venue: { name: 'Hall', city: 'Yangon' } } : {}),
        startsAt: start.toISOString(),
        endsAt: new Date(start.getTime() + 3 * 3600e3).toISOString(),
      })
      .expect(201);
    return e.body.id as string;
  }
  const addType = async (eventId: string, b: object) => (await http.post(`${base(eventId)}/ticket-types`).set(O).send(b).expect(201)).body.id as string;
  async function approve(eventId: string) {
    await http.post(`${base(eventId)}/submit`).set(O).expect(200);
    await http.post(`/v1/admin/events/${eventId}/approve`).set(A).expect(200);
  }

  /** Ballroom event: T whole tables (300,000 per table), V by the seat, S rows; published. */
  async function ballroomEvent() {
    const eventId = await newEvent('Ballroom', false);
    const x = await addType(eventId, { name: 'Table', priceMmk: 300_000, quota: 1, unit: 'TABLE' });
    const y = await addType(eventId, { name: 'Seat', priceMmk: 10_000, quota: 1, maxPerOrder: 4 });
    const r = await addType(eventId, { name: 'Row', priceMmk: 10_000, quota: 1, maxPerOrder: 4 });
    await http.put(`${base(eventId)}/seating/map`).set(O).send({ seatMapVersionId: ballroomVersion }).expect(200);
    await http
      .put(`${base(eventId)}/seating/assignments`)
      .set(O)
      .send({ rules: [{ sectionKey: 'T', ticketTypeId: x }, { sectionKey: 'V', ticketTypeId: y }, { sectionKey: 'S', ticketTypeId: r }] })
      .expect(200);
    await prisma.feeRule.create({ data: { scope: 'EVENT', scopeId: eventId, percentBp: 500 } });
    await prisma.event.update({ where: { id: eventId }, data: { status: 'PUBLISHED', publishedAt: new Date() } });
    return eventId;
  }
  const tableKeys = async (eventId: string, row: string) =>
    (await prisma.eventSeat.findMany({ where: { eventId, sectionKey: 'T', rowLabel: row } })).map((s) => s.seatKey).sort((a, b) => seatOrder(a, b));
  const ticketsInSeatOrder = async (orderId: string) =>
    (await prisma.ticket.findMany({ where: { orderId } })).sort((a, b) => seatOrder(a.seatKey, b.seatKey)).map((t) => t.id);

  async function tableEvent() {
    const eventId = await ballroomEvent();
    const host = await login();
    const seats = await tableKeys(eventId, '12');
    const r = await http
      .post(`${base(eventId)}/seating/direct-sales`)
      .set(O)
      .send({ seats, phone: host.phone, buyerName: 'Host Co', amountMmk: 250_000, method: 'BANK_TRANSFER' })
      .expect(201);
    return { eventId, orgId, host, places: await ticketsInSeatOrder(r.body.orderId as string) };
  }

  async function freeEvent(maxPerOrder = 4) {
    const eventId = await newEvent('Free', true);
    const ttId = await addType(eventId, { name: 'Free', priceMmk: 0, quota: 50, maxPerOrder });
    await approve(eventId);
    return { eventId, ttId };
  }

  async function paidEvent() {
    const eventId = await newEvent('Paid', true);
    const ttId = await addType(eventId, { name: 'Standard', priceMmk: 10_000, quota: 50, maxPerOrder: 10 });
    await approve(eventId);
    await prisma.feeRule.create({ data: { scope: 'EVENT', scopeId: eventId, percentBp: 500 } });
    async function buy(h: H, count: number) {
      const o = await http.post(`/v1/events/${eventId}/orders`).set(h.h).send({ items: [{ ticketTypeId: ttId, quantity: count }] }).expect(201);
      const p = await http.post(`/v1/orders/${o.body.id}/pay`).set(h.h).send({ provider: 'MOCK' }).expect(200);
      const url = new URL(p.body.payment.action.url as string);
      await http.post(`${url.pathname}/pay`).type('form').send({ t: url.searchParams.get('t') }).expect(201);
      return o.body.id as string;
    }
    return { eventId, ttId, buy };
  }

  async function compTable(phone: string, eventId?: string) {
    const id = eventId ?? (await ballroomEvent());
    const seats = await tableKeys(id, '11');
    await http.post(`${base(id)}/seating/hold`).set(O).send({ seats, label: 'VIP' }).expect(201);
    const r = await http.post(`${base(id)}/seating/comps`).set(O).send({ seats, guestName: 'Daw Mya', phone }).expect(201);
    const orderId = r.body.orderId as string;
    return { eventId: id, orderId, places: await ticketsInSeatOrder(orderId) };
  }

  async function close() {
    await notify.idle();
    await app.close();
  }

  return { app, http, prisma, notify, tag, A, adminId, orgId, O, ownerId, C, crewId, login, tableEvent, freeEvent, paidEvent, compTable, close };
}
