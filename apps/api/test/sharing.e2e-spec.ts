/**
 * Table ticket sharing over HTTP against a real PostgreSQL. Every assertion is scoped to rows this suite creates.
 * Skipped when DATABASE_URL is not set.
 */
import { countToday } from '../src/modules/community/daily-limit';
import { CheckinService } from '../src/modules/checkin/checkin.service';
import { TicketTokenService } from '../src/modules/tickets/ticket-token.service';
import { normalizeMyanmarPhone } from '../src/modules/auth/phone';
import { maskPhone } from '../src/common/util';
import { expandTables } from '../src/modules/seating/layout';
import { readFileSync } from 'fs';
import { join } from 'path';
import { SmsService } from '../src/modules/notifications/sms.service';
import { bootSharing, type H, type SharingCtx } from './sharing-fixture';
import { lockGate, queued } from './lock-gate';
import { uniquePhone } from './unique-phone';

const run = process.env.DATABASE_URL ? describe : describe.skip;
jest.setTimeout(120_000);

run('Sharing: data and door', () => {
  let ctx: SharingCtx;
  beforeAll(async () => {
    ctx = await bootSharing();
  });
  afterAll(async () => {
    await ctx?.close();
  });

  const qrOf = async (ticketId: string, v?: number) => {
    const t = await ctx.prisma.ticket.findUniqueOrThrow({ where: { id: ticketId }, include: { ticketType: { select: { eventId: true } } } });
    return ctx.app.get(TicketTokenService).sign({ tid: t.id, eid: t.ticketType.eventId, tt: t.ticketTypeId, v: v ?? t.qrVersion });
  };
  const scan = (eventId: string, qr: string) => ctx.http.post(`/v1/crew/events/${eventId}/scan`).set(ctx.C).send({ qr }).expect(200);
  const register = async (eventId: string, ttId: string, h: Record<string, string>, quantity: number) => {
    await ctx.http.post(`/v1/events/${eventId}/registrations`).set(h).send({ ticketTypeId: ttId, quantity }).expect(201);
  };
  const ticketsOf = (eventId: string, userId: string) =>
    ctx.prisma.ticket.findMany({ where: { holderUserId: userId, ticketType: { eventId } }, orderBy: { createdAt: 'asc' } });

  it('migration leaves every existing row as it was', async () => {
    const ev = await ctx.freeEvent();
    const B = await ctx.login();
    await register(ev.eventId, ev.ttId, B.h, 2);
    const [t1] = await ticketsOf(ev.eventId, B.user.id);
    await ctx.http.post(`/v1/me/tickets/${t1.id}/transfer`).set(B.h).send({ phone: uniquePhone() }).expect(200);
    const rows = await ctx.prisma.ticketTransfer.findMany({ where: { ticketId: t1.id } });
    expect(rows).toHaveLength(1);
    expect(rows[0].kind).toBe('TRANSFER');

    const table = await ctx.tableEvent();
    const mine = await ctx.prisma.ticket.findMany({ where: { ticketType: { eventId: { in: [ev.eventId, table.eventId] } } } });
    expect(mine).toHaveLength(12);
    for (const t of mine) expect(t).toMatchObject({ hostUserId: null, shareName: null, sharedAt: null, openedAt: null, shareSmsCount: 0 });
  });

  it('countToday counts by', async () => {
    const key = `test_by:${ctx.tag}:${uniquePhone()}`;
    expect(await countToday(ctx.prisma, key, 5)).toBe(5);
    expect(await countToday(ctx.prisma, key)).toBe(6);
  });

  it('a scan only checks in the QR version it read', async () => {
    const ev = await ctx.freeEvent();
    const B = await ctx.login();
    await register(ev.eventId, ev.ttId, B.h, 1);
    const [t] = await ticketsOf(ev.eventId, B.user.id);
    expect(t.qrVersion).toBe(1);
    const svc = ctx.app.get(CheckinService);
    const actor = { userId: ctx.crewId };
    // the place changed hands between reading the code and checking it in
    await ctx.prisma.ticket.update({ where: { id: t.id }, data: { qrVersion: 2 } });
    const stale = await svc['checkIn'](actor, t.id, { method: 'QR' }, false, undefined, 1);
    expect(stale).toMatchObject({ result: 'INVALID', reason: 'outdated_qr', ticket: { id: t.id, status: 'VALID' } });
    expect((await ctx.prisma.ticket.findUniqueOrThrow({ where: { id: t.id } })).status).toBe('VALID');
    expect(await ctx.prisma.checkin.count({ where: { ticketId: t.id } })).toBe(0);

    const ok = await svc['checkIn'](actor, t.id, { method: 'QR' }, false, undefined, 2);
    expect(ok).toMatchObject({ result: 'ACCEPTED', ticket: { id: t.id, status: 'CHECKED_IN' } });
    expect(await ctx.prisma.checkin.count({ where: { ticketId: t.id, isDuplicate: false } })).toBe(1);
  });

  it('existing check-in results are unchanged', async () => {
    const ev = await ctx.freeEvent();
    const B = await ctx.login();
    await register(ev.eventId, ev.ttId, B.h, 4);
    const [a, b, c, d] = await ticketsOf(ev.eventId, B.user.id);
    const fromApp = (await ctx.http.get('/v1/me/tickets').set(B.h).expect(200)).body as { id: string; qr: string }[];

    // a fresh QR, then the same QR again: a duplicate row
    const qrA = fromApp.find((x) => x.id === a.id)!.qr;
    expect((await scan(ev.eventId, qrA)).body).toMatchObject({ result: 'ACCEPTED', ticket: { id: a.id, status: 'CHECKED_IN' } });
    expect((await scan(ev.eventId, qrA)).body).toMatchObject({ result: 'ALREADY_CHECKED_IN', ticket: { id: a.id } });
    expect(await ctx.prisma.checkin.count({ where: { ticketId: a.id, isDuplicate: true } })).toBe(1);
    expect(await ctx.prisma.checkin.count({ where: { ticketId: a.id, isDuplicate: false } })).toBe(1);

    // a VOID ticket's QR (same version, and after the version moved): VOID
    const qrB = await qrOf(b.id);
    await ctx.prisma.ticket.update({ where: { id: b.id }, data: { status: 'VOID' } });
    expect((await scan(ev.eventId, qrB)).body).toMatchObject({ result: 'VOID', ticket: { id: b.id } });
    await ctx.prisma.ticket.update({ where: { id: b.id }, data: { qrVersion: { increment: 1 } } });
    expect((await scan(ev.eventId, qrB)).body).toMatchObject({ result: 'VOID', ticket: { id: b.id } });
    expect(await ctx.prisma.checkin.count({ where: { ticketId: b.id } })).toBe(0);

    // manual check-in by id needs no version
    await ctx.prisma.ticket.update({ where: { id: c.id }, data: { qrVersion: 3 } });
    const manual = await ctx.http.post(`/v1/crew/events/${ev.eventId}/tickets/${c.id}/checkin`).set(ctx.C).send({}).expect(200);
    expect(manual.body).toMatchObject({ result: 'ACCEPTED', ticket: { id: c.id, status: 'CHECKED_IN' } });

    // offline sync of a stale QR: INVALID, nothing checked in; the current QR in the same batch is accepted
    const staleD = await qrOf(d.id);
    await ctx.prisma.ticket.update({ where: { id: d.id }, data: { qrVersion: { increment: 1 } } });
    const now = Date.now();
    const sync = await ctx.http
      .post(`/v1/crew/events/${ev.eventId}/sync`)
      .set(ctx.C)
      .send({
        scans: [
          { clientId: 'stale', qr: staleD, scannedAt: new Date(now - 60_000).toISOString() },
          { clientId: 'fresh', qr: await qrOf(d.id), scannedAt: new Date(now - 30_000).toISOString() },
        ],
      })
      .expect(200);
    const byId = Object.fromEntries(sync.body.results.map((r: any) => [r.clientId, r]));
    expect(byId.stale).toMatchObject({ result: 'INVALID', reason: 'outdated_qr' });
    expect(byId.fresh).toMatchObject({ result: 'ACCEPTED' });
    expect(await ctx.prisma.checkin.count({ where: { ticketId: d.id } })).toBe(1);
  });
});

run('Sharing: sending', () => {
  let ctx: SharingCtx;
  beforeAll(async () => {
    ctx = await bootSharing();
  });
  afterAll(async () => {
    jest.restoreAllMocks();
    await ctx?.close();
  });

  type Place = { ticketId: string; phone: string; name?: string };
  const places = (eventId: string) => `/v1/me/events/${eventId}/places`;
  const send = (h: H, eventId: string, list: Place[], extra: object = {}) => ctx.http.post(`${places(eventId)}/send`).set(h.h).send({ places: list, ...extra });
  const act = (h: H, eventId: string, ticketId: string, what: 'take-back' | 'send-to' | 'release', body: object = {}) =>
    ctx.http.post(`${places(eventId)}/${ticketId}/${what}`).set(h.h).send(body);
  const ticket = (id: string) => ctx.prisma.ticket.findUniqueOrThrow({ where: { id } });
  const tickets = (ids: string[]) => ctx.prisma.ticket.findMany({ where: { id: { in: ids } }, orderBy: { id: 'asc' } });
  const qrOf = async (ticketId: string) => {
    const t = await ctx.prisma.ticket.findUniqueOrThrow({ where: { id: ticketId }, include: { ticketType: { select: { eventId: true } } } });
    return ctx.app.get(TicketTokenService).sign({ tid: t.id, eid: t.ticketType.eventId, tt: t.ticketTypeId, v: t.qrVersion });
  };
  /** The QR the person's app shows (and saves) for a ticket. */
  const appQr = async (h: H, ticketId: string) => {
    const all = (await ctx.http.get('/v1/me/tickets').set(h.h).expect(200)).body as { id: string; qr: string | null }[];
    return all.find((x) => x.id === ticketId)!.qr!;
  };
  const scan = (eventId: string, qr: string) => ctx.http.post(`/v1/crew/events/${eventId}/scan`).set(ctx.C).send({ qr }).expect(200);
  const myanmar = (s: string) => s.replace(/[0-9]/g, (d) => String.fromCharCode(0x1040 + Number(d)));
  const counter = async (key: string) => (await ctx.prisma.$queryRaw<{ count: number }[]>`SELECT count FROM community_daily_counters WHERE key = ${key}`)[0]?.count;
  const sendOne = async (h: H, eventId: string, ticketId: string, to: H, name?: string) => {
    await send(h, eventId, [{ ticketId, phone: to.phone, ...(name ? { name } : {}) }]).expect(200);
  };

  it('send several places, all or nothing', async () => {
    const T = await ctx.tableEvent();
    const [G1, G2] = [await ctx.login(), await ctx.login()];
    const [p1, p2, p3, p4, p5, p6] = T.places;
    const before = await tickets([p1, p2, p3]);
    const r = await send(T.host, T.eventId, [
      { ticketId: p1, phone: G1.phone, name: 'Ko Aung' },
      { ticketId: p2, phone: G2.phone, name: 'Ma Hla' },
      { ticketId: p3, phone: G2.phone },
    ]).expect(200);
    expect(r.body).toEqual({ ok: true, places: 3 });
    const after = await tickets([p1, p2, p3]);
    const want: Record<string, { holder: string; name: string | null }> = { [p1]: { holder: G1.user.id, name: 'Ko Aung' }, [p2]: { holder: G2.user.id, name: 'Ma Hla' }, [p3]: { holder: G2.user.id, name: null } };
    for (const t of after) {
      const b = before.find((x) => x.id === t.id)!;
      expect(t).toMatchObject({ holderUserId: want[t.id].holder, hostUserId: T.host.user.id, shareName: want[t.id].name, openedAt: null, status: 'VALID', qrVersion: b.qrVersion, transferCount: b.transferCount });
      expect(t.sharedAt).toBeInstanceOf(Date);
    }
    const rows = await ctx.prisma.ticketTransfer.findMany({ where: { ticketId: { in: [p1, p2, p3] } } });
    expect(rows).toHaveLength(3);
    for (const row of rows) expect(row).toMatchObject({ kind: 'SHARE', fromUserId: T.host.user.id, toUserId: want[row.ticketId].holder });

    // A request whose third place is no longer valid: refused, the first two untouched
    await ctx.prisma.ticket.update({ where: { id: p6 }, data: { status: 'VOID' } });
    const before2 = await tickets([p4, p5, p6]);
    const bad = await send(T.host, T.eventId, [p4, p5, p6].map((ticketId) => ({ ticketId, phone: G1.phone }))).expect(409);
    expect(bad.body.reasonCode).toBe('PLACE_NOT_SENDABLE');
    expect(await tickets([p4, p5, p6])).toEqual(before2);
    expect(await ctx.prisma.ticketTransfer.count({ where: { ticketId: { in: [p4, p5, p6] } } })).toBe(0);

    // The last place (in update order) is refunded between the checks and the writes: the places already
    // changed in the transaction go back, no account is left for the new number, today's count is not used
    const [q1, q2, q3] = [...T.places.slice(6, 9)].sort();
    const fresh = uniquePhone();
    const key = `places_sent:all:${T.host.user.id}`;
    const count = await counter(key);
    const before3 = await tickets([q1, q2, q3]);
    const findMany = ctx.prisma.ticket.findMany.bind(ctx.prisma.ticket);
    const spy = jest.spyOn(ctx.prisma.ticket, 'findMany').mockImplementationOnce((async (args: any) => {
      const r = await findMany(args);
      await ctx.prisma.ticket.update({ where: { id: q3 }, data: { status: 'REFUNDED' } });
      return r;
    }) as any);
    try {
      const raced = await send(T.host, T.eventId, [
        { ticketId: q1, phone: fresh },
        { ticketId: q2, phone: G1.phone },
        { ticketId: q3, phone: G2.phone },
      ]).expect(409);
      expect(raced.body).toEqual({ message: expect.any(String), reasonCode: 'PLACE_CHANGED' });
    } finally {
      spy.mockRestore();
    }
    expect(await tickets([q1, q2, q3])).toEqual(before3.map((t) => (t.id === q3 ? { ...t, status: 'REFUNDED' } : t)));
    expect(await ctx.prisma.ticketTransfer.count({ where: { ticketId: { in: [q1, q2, q3] } } })).toBe(0);
    expect(await ctx.prisma.user.findUnique({ where: { phone: normalizeMyanmarPhone(fresh)! } })).toBeNull();
    expect(await counter(key)).toBe(count);
  });

  it('the answer is the same for registered and unknown numbers', async () => {
    const T = await ctx.tableEvent();
    const G1 = await ctx.login();
    const unknown = uniquePhone();
    const a = await send(T.host, T.eventId, [{ ticketId: T.places[0], phone: G1.phone, name: 'Guest' }]);
    const b = await send(T.host, T.eventId, [{ ticketId: T.places[1], phone: unknown, name: 'Guest' }]);
    expect(a.status).toBe(200);
    expect(b.status).toBe(a.status);
    expect(b.body).toEqual(a.body);
    const made = await ctx.prisma.user.findUniqueOrThrow({ where: { phone: normalizeMyanmarPhone(unknown)! }, include: { identities: true } });
    expect(made.identities).toEqual([expect.objectContaining({ provider: 'PHONE', subject: made.phone })]);
    expect((await ticket(T.places[1])).holderUserId).toBe(made.id);
  });

  it('own number is refused; a number that is not a number too; nothing is made', async () => {
    const T = await ctx.tableEvent();
    const G1 = await ctx.login();
    for (const phone of [T.host.phone, myanmar(T.host.phone)]) {
      const r = await send(T.host, T.eventId, [{ ticketId: T.places[0], phone: G1.phone }, { ticketId: T.places[1], phone }]).expect(400);
      expect(r.body.reasonCode).toBe('OWN_NUMBER');
    }
    const fresh = uniquePhone();
    const r = await send(T.host, T.eventId, [{ ticketId: T.places[0], phone: fresh }, { ticketId: T.places[1], phone: '12345678' }]).expect(400);
    expect(r.body.reasonCode).toBe('INVALID_PHONE');
    expect(await ctx.prisma.user.findUnique({ where: { phone: normalizeMyanmarPhone(fresh)! } })).toBeNull();
    for (const t of await tickets(T.places.slice(0, 2))) expect(t).toMatchObject({ holderUserId: T.host.user.id, hostUserId: null });
  });

  it('Myanmar digits are accepted', async () => {
    const T = await ctx.tableEvent();
    const G1 = await ctx.login();
    await send(T.host, T.eventId, [{ ticketId: T.places[0], phone: myanmar(G1.phone) }]).expect(200);
    expect(await ticket(T.places[0])).toMatchObject({ holderUserId: G1.user.id, hostUserId: T.host.user.id });
  });

  it('24 places per request', async () => {
    const T = await ctx.tableEvent();
    const before = await tickets(T.places);
    const G1 = await ctx.login();
    const list = (n: number) => Array.from({ length: n }, (_, i) => ({ ticketId: T.places[i % T.places.length], phone: G1.phone }));
    await send(T.host, T.eventId, list(25)).expect(400);
    await send(T.host, T.eventId, []).expect(400);
    // 24 passes the size rule (and is then refused for naming a place twice)
    expect((await send(T.host, T.eventId, list(24)).expect(400)).body.reasonCode).toBe('DUPLICATE_PLACE');
    expect(await tickets(T.places)).toEqual(before);
  });

  it('100 places a day per host', async () => {
    const T = await ctx.tableEvent();
    const G1 = await ctx.login();
    const key = `places_sent:all:${T.host.user.id}`;
    expect(await countToday(ctx.prisma, key, 99)).toBe(99);
    const r = await send(T.host, T.eventId, T.places.slice(0, 2).map((ticketId) => ({ ticketId, phone: G1.phone }))).expect(429);
    expect(r.body.reasonCode).toBe('DAILY_PLACES_LIMIT');
    for (const t of await tickets(T.places.slice(0, 2))) expect(t).toMatchObject({ holderUserId: T.host.user.id, hostUserId: null });
    expect(await counter(key)).toBe(99);
    await send(T.host, T.eventId, [{ ticketId: T.places[0], phone: G1.phone }]).expect(200);
    expect(await counter(key)).toBe(100);
  });

  it('the four action routes share one budget of 10 a minute per person', async () => {
    const T = await ctx.tableEvent();
    const other = await ctx.tableEvent();
    process.env.THROTTLE_INTERNAL = 'true'; // local calls are limited like visitors (all from one address)
    try {
      // 4 sends, 3 take-backs, 2 send-tos, 1 release: 10 actions in all (each refused, which still counts)
      for (let i = 0; i < 4; i++) await send(T.host, T.eventId, [{ ticketId: T.places[0], phone: '0912' }]).expect(400);
      for (let i = 0; i < 3; i++) await act(T.host, T.eventId, T.places[0], 'take-back').expect(404);
      for (let i = 0; i < 2; i++) await act(T.host, T.eventId, T.places[0], 'send-to', { phone: '0912' }).expect(400);
      await act(T.host, T.eventId, T.places[0], 'release').expect(404);
      // the eleventh, on any of the four routes, is throttled
      await send(T.host, T.eventId, [{ ticketId: T.places[0], phone: '0912' }]).expect(429);
      await act(T.host, T.eventId, T.places[0], 'take-back').expect(429);
      await act(T.host, T.eventId, T.places[0], 'send-to', { phone: '0912' }).expect(429);
      await act(T.host, T.eventId, T.places[0], 'release').expect(429);
      // another person on the same address has their own budget; reading is not counted
      await send(other.host, other.eventId, [{ ticketId: other.places[0], phone: '0912' }]).expect(400);
      await ctx.http.get(places(T.eventId)).set(T.host.h).expect(200);
    } finally {
      delete process.env.THROTTLE_INTERNAL;
    }
  });

  it('refused on an ended or cancelled event', async () => {
    const T = await ctx.tableEvent();
    const G1 = await ctx.login();
    const one = [{ ticketId: T.places[0], phone: G1.phone }];
    const ev = await ctx.prisma.event.findUniqueOrThrow({ where: { id: T.eventId } });
    await ctx.prisma.event.update({ where: { id: T.eventId }, data: { startsAt: new Date(Date.now() - 3 * 3600e3), endsAt: new Date(Date.now() - 3600e3) } });
    expect((await send(T.host, T.eventId, one).expect(409)).body.reasonCode).toBe('EVENT_ENDED');
    await ctx.prisma.event.update({ where: { id: T.eventId }, data: { startsAt: ev.startsAt, endsAt: ev.endsAt } });
    for (const status of ['CANCELLED', 'COMPLETED'] as const) {
      await ctx.prisma.event.update({ where: { id: T.eventId }, data: { status } });
      expect((await send(T.host, T.eventId, one).expect(409)).body.reasonCode).toBe('EVENT_ENDED');
    }
    expect(await ticket(T.places[0])).toMatchObject({ holderUserId: T.host.user.id, hostUserId: null });
    expect(await ctx.prisma.user.count({ where: { id: G1.user.id } })).toBe(1);
  });

  it('a refund racing a send: one wins cleanly', async () => {
    const paid = await ctx.paidEvent();
    const G1 = await ctx.login();
    for (let round = 0; round < 6; round++) {
      const B = await ctx.login();
      const orderId = await paid.buy(B, 2);
      const [t1, t2] = await ctx.prisma.ticket.findMany({ where: { orderId }, orderBy: { id: 'asc' } });
      const [refund, sent] = await Promise.all([
        ctx.http.post(`/v1/admin/finance/orders/${orderId}/refund`).set(ctx.A).send({ reason: 'Race test' }),
        send(B, paid.eventId, [{ ticketId: t2.id, phone: G1.phone }, { ticketId: t1.id, phone: G1.phone }]),
      ]);
      expect(refund.status).toBe(200);
      const now = await tickets([t1.id, t2.id]);
      for (const t of now) expect(t.status).toBe('REFUNDED');
      if (sent.status === 200) {
        for (const t of now) expect(t).toMatchObject({ holderUserId: G1.user.id, hostUserId: B.user.id });
      } else {
        expect(sent.status).toBe(409);
        expect(['PLACE_CHANGED', 'PLACE_NOT_SENDABLE']).toContain(sent.body.reasonCode);
        for (const t of now) expect(t).toMatchObject({ holderUserId: B.user.id, hostUserId: null, shareName: null, sharedAt: null });
        expect(await ctx.prisma.ticketTransfer.count({ where: { ticketId: { in: [t1.id, t2.id] } } })).toBe(0);
      }
    }
  });

  it('two sends of the same place: one wins, the other changes nothing', async () => {
    const T = await ctx.tableEvent();
    const [G1, G2] = [await ctx.login(), await ctx.login()];
    for (let round = 0; round < 3; round++) {
      const [shared, a, b] = T.places.slice(round * 3, round * 3 + 3);
      const [ra, rb] = await Promise.all([
        send(T.host, T.eventId, [{ ticketId: a, phone: G1.phone }, { ticketId: shared, phone: G1.phone }]),
        send(T.host, T.eventId, [{ ticketId: shared, phone: G2.phone }, { ticketId: b, phone: G2.phone }]),
      ]);
      expect([ra.status, rb.status].sort()).toEqual([200, 409]);
      const [winner, loserOwn] = ra.status === 200 ? [G1, b] : [G2, a];
      expect(['PLACE_CHANGED', 'PLACE_NOT_SENDABLE']).toContain((ra.status === 409 ? ra : rb).body.reasonCode);
      expect(await ticket(shared)).toMatchObject({ holderUserId: winner.user.id, hostUserId: T.host.user.id });
      expect(await ticket(loserOwn)).toMatchObject({ holderUserId: T.host.user.id, hostUserId: null, sharedAt: null });
      expect(await ctx.prisma.ticketTransfer.count({ where: { ticketId: shared } })).toBe(1);
      expect(await ctx.prisma.ticketTransfer.count({ where: { ticketId: loserOwn } })).toBe(0);
    }
  });

  it('a send racing a door scan: the scan always counts, the send lands whole or not at all', async () => {
    const T = await ctx.tableEvent();
    const G1 = await ctx.login();
    for (const p of T.places.slice(0, 5)) {
      const hostQr = await appQr(T.host, p);
      const [sent, scanned] = await Promise.all([send(T.host, T.eventId, [{ ticketId: p, phone: G1.phone }]), scan(T.eventId, hostQr)]);
      expect(scanned.body.result).toBe('ACCEPTED');
      const t = await ticket(p);
      expect(t.status).toBe('CHECKED_IN');
      if (sent.status === 200) expect(t).toMatchObject({ holderUserId: G1.user.id, hostUserId: T.host.user.id });
      else {
        expect(sent.status).toBe(409);
        expect(t).toMatchObject({ holderUserId: T.host.user.id, hostUserId: null });
      }
    }
  });

  it('one place, two copies: the first scan wins', async () => {
    const T = await ctx.tableEvent();
    const G1 = await ctx.login();
    const hostQr = await appQr(T.host, T.places[0]);
    await sendOne(T.host, T.eventId, T.places[0], G1);
    const guestQr = await appQr(G1, T.places[0]);
    expect((await scan(T.eventId, hostQr)).body.result).toBe('ACCEPTED');
    expect((await scan(T.eventId, guestQr)).body.result).toBe('ALREADY_CHECKED_IN');
  });

  it('take back', async () => {
    const T = await ctx.tableEvent();
    const G1 = await ctx.login();
    const p = T.places[0];
    await sendOne(T.host, T.eventId, p, G1, 'Ko Aung');
    const sent = await ticket(p);
    expect((await act(T.host, T.eventId, p, 'take-back').expect(200)).body).toEqual({ ok: true });
    expect(await ticket(p)).toMatchObject({ holderUserId: T.host.user.id, hostUserId: null, shareName: null, sharedAt: null, openedAt: null, status: 'VALID', qrVersion: sent.qrVersion + 1, transferCount: sent.transferCount });
    const rows = await ctx.prisma.ticketTransfer.findMany({ where: { ticketId: p }, orderBy: { createdAt: 'asc' } });
    expect(rows.map((r) => [r.kind, r.fromUserId, r.toUserId])).toEqual([
      ['SHARE', T.host.user.id, G1.user.id],
      ['TAKE_BACK', G1.user.id, T.host.user.id],
    ]);
    // Taken back, it can be sent again
    await sendOne(T.host, T.eventId, p, G1);
  });

  it('a guest who lost a place is refused at an online door', async () => {
    const T = await ctx.tableEvent();
    const [G1, G2] = [await ctx.login(), await ctx.login()];
    const [p1, p2] = T.places;
    await sendOne(T.host, T.eventId, p1, G1);
    const lost = await appQr(G1, p1);
    await act(T.host, T.eventId, p1, 'take-back').expect(200);
    expect((await scan(T.eventId, lost)).body).toMatchObject({ result: 'INVALID', reason: 'outdated_qr' });

    await sendOne(T.host, T.eventId, p2, G1);
    const lost2 = await appQr(G1, p2);
    const before = await ticket(p2);
    expect((await act(T.host, T.eventId, p2, 'send-to', { phone: G2.phone, name: 'Ma Hla' }).expect(200)).body).toEqual({ ok: true });
    expect(await ticket(p2)).toMatchObject({ holderUserId: G2.user.id, hostUserId: T.host.user.id, shareName: 'Ma Hla', qrVersion: before.qrVersion + 1, transferCount: before.transferCount });
    const rows = await ctx.prisma.ticketTransfer.findMany({ where: { ticketId: p2 }, orderBy: { createdAt: 'asc' } });
    expect(rows.map((r) => r.kind)).toEqual(['SHARE', 'TAKE_BACK', 'SHARE']);
    expect((await scan(T.eventId, lost2)).body).toMatchObject({ result: 'INVALID', reason: 'outdated_qr' });
    expect((await scan(T.eventId, await appQr(G2, p2))).body.result).toBe('ACCEPTED');
  });

  it('take-back is refused after check-in', async () => {
    const T = await ctx.tableEvent();
    const [G1, G2] = [await ctx.login(), await ctx.login()];
    const p = T.places[0];
    await sendOne(T.host, T.eventId, p, G1);
    expect((await scan(T.eventId, await appQr(G1, p))).body.result).toBe('ACCEPTED');
    const before = await ticket(p);
    expect((await act(T.host, T.eventId, p, 'take-back').expect(409)).body.reasonCode).toBe('ALREADY_CHECKED_IN');
    expect((await act(T.host, T.eventId, p, 'send-to', { phone: G2.phone }).expect(409)).body.reasonCode).toBe('ALREADY_CHECKED_IN');
    expect((await act(T.host, T.eventId, p, 'release').expect(409)).body.reasonCode).toBe('ALREADY_CHECKED_IN');
    expect(await ticket(p)).toEqual(before);
  });

  it('take-back racing a scan: exactly one wins', async () => {
    const [T1, T2] = [await ctx.tableEvent(), await ctx.tableEvent()];
    const G1 = await ctx.login();
    const rounds = [...T1.places.map((p) => ({ T: T1, p })), ...T2.places.map((p) => ({ T: T2, p }))];
    expect(rounds).toHaveLength(20);
    for (const { T, p } of rounds) {
      await sendOne(T.host, T.eventId, p, G1);
      const qr = await appQr(G1, p);
      const v = (await ticket(p)).qrVersion;
      const [back, scanned] = await Promise.all([act(T.host, T.eventId, p, 'take-back'), scan(T.eventId, qr)]);
      const t = await ticket(p);
      if (scanned.body.result === 'ACCEPTED') {
        expect(back.status).toBe(409);
        expect(back.body.reasonCode).toBe('ALREADY_CHECKED_IN');
        expect(t).toMatchObject({ status: 'CHECKED_IN', holderUserId: G1.user.id, hostUserId: T.host.user.id, qrVersion: v });
      } else {
        expect(scanned.body).toMatchObject({ result: 'INVALID', reason: 'outdated_qr' });
        expect(back.status).toBe(200);
        expect(t).toMatchObject({ status: 'VALID', holderUserId: T.host.user.id, hostUserId: null, qrVersion: v + 1 });
      }
    }
  });

  it('a release racing a take-back: exactly one wins', async () => {
    const T = await ctx.tableEvent();
    const G1 = await ctx.login();
    for (const p of T.places.slice(0, 6)) {
      await sendOne(T.host, T.eventId, p, G1);
      const sent = await ticket(p);
      const [rel, back] = await Promise.all([act(T.host, T.eventId, p, 'release'), act(T.host, T.eventId, p, 'take-back')]);
      expect([rel.status, back.status].filter((s) => s === 200)).toHaveLength(1);
      const loser = rel.status === 200 ? back : rel;
      expect([404, 409]).toContain(loser.status);
      expect(['PLACE_CHANGED', 'PLACE_NOT_FOUND']).toContain(loser.body.reasonCode);
      const t = await ticket(p);
      if (rel.status === 200) expect(t).toMatchObject({ holderUserId: G1.user.id, hostUserId: null, qrVersion: sent.qrVersion, transferCount: sent.transferCount + 1 });
      else expect(t).toMatchObject({ holderUserId: T.host.user.id, hostUserId: null, qrVersion: sent.qrVersion + 1, transferCount: sent.transferCount });
      expect(await ctx.prisma.ticketTransfer.count({ where: { ticketId: p } })).toBe(2);
    }
  });

  it('only the host acts on a sent place', async () => {
    const T = await ctx.tableEvent();
    const [G1, S] = [await ctx.login(), await ctx.login()];
    const p = T.places[0];
    await sendOne(T.host, T.eventId, p, G1);
    const before = await ticket(p);
    for (const who of [G1, S]) {
      for (const what of ['take-back', 'send-to', 'release'] as const) {
        const r = await act(who, T.eventId, p, what, what === 'send-to' ? { phone: uniquePhone() } : {}).expect(404);
        expect(r.body.reasonCode).toBe('PLACE_NOT_FOUND');
      }
    }
    // The stranger cannot send it either; the place is the same
    expect((await send(S, T.eventId, [{ ticketId: p, phone: uniquePhone() }]).expect(404)).body.reasonCode).toBe('PLACE_NOT_FOUND');
    // Nor can the host act through another event's address
    const other = await ctx.freeEvent();
    expect((await act(T.host, other.eventId, p, 'take-back').expect(404)).body.reasonCode).toBe('PLACE_NOT_FOUND');
    expect(await ticket(p)).toEqual(before);
  });

  it('give away fully', async () => {
    const T = await ctx.tableEvent();
    const G1 = await ctx.login();
    const p = T.places[0];
    await sendOne(T.host, T.eventId, p, G1, 'Ko Aung');
    const qr = await appQr(G1, p);
    const sent = await ticket(p);
    expect((await act(T.host, T.eventId, p, 'release').expect(200)).body).toEqual({ ok: true });
    expect(await ticket(p)).toMatchObject({
      holderUserId: G1.user.id,
      hostUserId: null,
      shareName: null,
      sharedAt: null,
      openedAt: null,
      status: 'VALID',
      qrVersion: sent.qrVersion,
      transferCount: sent.transferCount + 1,
    });
    const rows = await ctx.prisma.ticketTransfer.findMany({ where: { ticketId: p }, orderBy: { createdAt: 'asc' } });
    expect(rows.map((r) => [r.kind, r.fromUserId, r.toUserId])).toEqual([
      ['SHARE', T.host.user.id, G1.user.id],
      ['RELEASE', T.host.user.id, G1.user.id],
    ]);
    expect((await scan(T.eventId, qr)).body.result).toBe('ACCEPTED');
  });

  it('a released place cannot be taken back or sent by its old host', async () => {
    const T = await ctx.tableEvent();
    const [G1, G2] = [await ctx.login(), await ctx.login()];
    const p = T.places[0];
    await sendOne(T.host, T.eventId, p, G1);
    await act(T.host, T.eventId, p, 'release').expect(200);
    const before = await ticket(p);
    for (const what of ['take-back', 'send-to', 'release'] as const) {
      expect((await act(T.host, T.eventId, p, what, what === 'send-to' ? { phone: G2.phone } : {}).expect(404)).body.reasonCode).toBe('PLACE_NOT_FOUND');
    }
    expect((await send(T.host, T.eventId, [{ ticketId: p, phone: G2.phone }]).expect(404)).body.reasonCode).toBe('PLACE_NOT_FOUND');
    expect(await ticket(p)).toEqual(before);
    // The guest now owns it outright: they may send it on themselves
    await sendOne(G1, T.eventId, p, G2);
    expect(await ticket(p)).toMatchObject({ holderUserId: G2.user.id, hostUserId: G1.user.id });
  });

  it("release follows today's passing-on rules", async () => {
    const T = await ctx.tableEvent();
    const G1 = await ctx.login();
    const [p1, p2] = T.places;
    await send(T.host, T.eventId, [p1, p2].map((ticketId) => ({ ticketId, phone: G1.phone }))).expect(200);
    const refused = async (p: string, code: string) => expect((await act(T.host, T.eventId, p, 'release').expect(409)).body.reasonCode).toBe(code);
    const ev = await ctx.prisma.event.findUniqueOrThrow({ where: { id: T.eventId } });
    const restore = () => ctx.prisma.event.update({ where: { id: T.eventId }, data: { transfersEnabled: ev.transfersEnabled, transferCutoffHours: ev.transferCutoffHours, status: ev.status } });

    await ctx.prisma.event.update({ where: { id: T.eventId }, data: { transfersEnabled: false } });
    await refused(p1, 'TRANSFERS_OFF');
    await restore();
    await ctx.prisma.event.update({ where: { id: T.eventId }, data: { transferCutoffHours: 24 * 6 } });
    await refused(p1, 'TRANSFER_CUTOFF');
    await restore();
    await ctx.prisma.ticket.update({ where: { id: p2 }, data: { transferCount: 3 } });
    await refused(p2, 'TRANSFER_LIMIT');
    await ctx.prisma.event.update({ where: { id: T.eventId }, data: { status: 'CANCELLED' } });
    await refused(p1, 'EVENT_ENDED');
    await restore();
    expect(await ticket(p1)).toMatchObject({ holderUserId: G1.user.id, hostUserId: T.host.user.id });
    await act(T.host, T.eventId, p1, 'release').expect(200);
  });

  it('guest tickets can be sent, never released', async () => {
    const Hc = await ctx.login();
    const G1 = await ctx.login();
    const comp = await ctx.compTable(Hc.phone);
    const p = comp.places[0];
    await sendOne(Hc, comp.eventId, p, G1);
    expect(await ticket(p)).toMatchObject({ holderUserId: G1.user.id, hostUserId: Hc.user.id, isComplimentary: true });
    expect((await act(Hc, comp.eventId, p, 'release').expect(409)).body.reasonCode).toBe('GUEST_TICKET');
    await act(Hc, comp.eventId, p, 'take-back').expect(200);
  });

  it('a guest cannot pass on or cancel a hosted place', async () => {
    const ev = await ctx.freeEvent();
    const [B, G1] = [await ctx.login(), await ctx.login()];
    await ctx.http.post(`/v1/events/${ev.eventId}/registrations`).set(B.h).send({ ticketTypeId: ev.ttId, quantity: 2 }).expect(201);
    const [t1, t2] = await ctx.prisma.ticket.findMany({ where: { holderUserId: B.user.id, ticketType: { eventId: ev.eventId } }, orderBy: { id: 'asc' } });
    await sendOne(B, ev.eventId, t1.id, G1);
    const before = await ticket(t1.id);
    const tr = await ctx.http.post(`/v1/me/tickets/${t1.id}/transfer`).set(G1.h).send({ phone: uniquePhone() }).expect(409);
    expect(tr.body.reasonCode).toBe('HOSTED_PLACE');
    expect(tr.body.message).toBe("This place was sent to you by a host. You can't pass it on.");
    const cn = await ctx.http.post(`/v1/me/tickets/${t1.id}/cancel`).set(G1.h).expect(409);
    expect(cn.body.reasonCode).toBe('HOSTED_PLACE');
    expect(cn.body.message).toBe('This place was sent to you by a host. Only they can take it back.');
    expect((await send(G1, ev.eventId, [{ ticketId: t1.id, phone: uniquePhone() }]).expect(409)).body.reasonCode).toBe('PLACE_NOT_SENDABLE');
    // The host does not hold it any more: the ordinary routes do not know it for them
    await ctx.http.post(`/v1/me/tickets/${t1.id}/transfer`).set(B.h).send({ phone: uniquePhone() }).expect(404);
    expect(await ticket(t1.id)).toEqual(before);
    const mine = (await ctx.http.get('/v1/me/tickets').set(G1.h).expect(200)).body as { id: string; canTransfer: boolean; canCancel: boolean }[];
    expect(mine.find((x) => x.id === t1.id)).toMatchObject({ canTransfer: false, canCancel: false });
    const hostSide = (await ctx.http.get('/v1/me/tickets').set(B.h).expect(200)).body as { id: string; canTransfer: boolean; canCancel: boolean }[];
    expect(hostSide.find((x) => x.id === t2.id)).toMatchObject({ canTransfer: true, canCancel: true });
    // Taken back, it is the host's to cancel again
    await act(B, ev.eventId, t1.id, 'take-back').expect(200);
    await ctx.http.post(`/v1/me/tickets/${t1.id}/cancel`).set(B.h).expect(200);
  });

  it('a hosted place cannot be moved by a racing ordinary transfer', async () => {
    const ev = await ctx.freeEvent();
    const [B, G1] = [await ctx.login(), await ctx.login()];
    await ctx.http.post(`/v1/events/${ev.eventId}/registrations`).set(B.h).send({ ticketTypeId: ev.ttId, quantity: 1 }).expect(201);
    const [t1] = await ctx.prisma.ticket.findMany({ where: { holderUserId: B.user.id, ticketType: { eventId: ev.eventId } } });
    // G1 holds the place outright (given away fully), so G1's ordinary transfer passes its checks...
    await sendOne(B, ev.eventId, t1.id, G1);
    await act(B, ev.eventId, t1.id, 'release').expect(200);
    // ...and, before its conditional update runs, the place is someone's guest place again with the same holder
    const gate = await lockGate(ctx.prisma, (tx) => tx.$executeRaw`UPDATE tickets SET host_user_id = ${B.user.id}::uuid, shared_at = now() WHERE id = ${t1.id}::uuid`);
    let tr: Promise<{ status: number; body: any }> | undefined;
    try {
      tr = ctx.http.post(`/v1/me/tickets/${t1.id}/transfer`).set(G1.h).send({ phone: uniquePhone() }).then((r) => r);
      await queued(ctx.prisma, [gate.pid]);
    } finally {
      gate.release();
      await gate.done;
    }
    const r = await tr!;
    expect(r.status).toBe(409);
    const after = await ticket(t1.id);
    expect([after.holderUserId, after.hostUserId, after.status]).toEqual([G1.user.id, B.user.id, 'VALID']);
    expect(await ctx.prisma.ticketTransfer.count({ where: { ticketId: t1.id, kind: 'TRANSFER' } })).toBe(0);
  });

  it('ordinary transfer is unchanged', async () => {
    const T = await ctx.tableEvent();
    const p = T.places[0];
    const before = await ticket(p);
    const to = uniquePhone();
    const r = await ctx.http.post(`/v1/me/tickets/${p}/transfer`).set(T.host.h).send({ phone: to }).expect(200);
    const n = normalizeMyanmarPhone(to)!;
    expect(r.body).toEqual({ ok: true, to: `${n.slice(0, 6)}•••${n.slice(-3)}` });
    const after = await ticket(p);
    expect(after).toMatchObject({ qrVersion: before.qrVersion + 1, transferCount: before.transferCount + 1, hostUserId: null });
    const rows = await ctx.prisma.ticketTransfer.findMany({ where: { ticketId: p } });
    expect(rows).toEqual([expect.objectContaining({ kind: 'TRANSFER', fromUserId: T.host.user.id })]);
    // Same messages as before
    await ctx.prisma.event.update({ where: { id: T.eventId }, data: { transfersEnabled: false } });
    const off = await ctx.http.post(`/v1/me/tickets/${T.places[1]}/transfer`).set(T.host.h).send({ phone: uniquePhone() }).expect(403);
    expect(off.body.message).toBe('The organizer does not allow ticket transfers for this event');
    expect(off.body.reasonCode).toBeUndefined();
    await ctx.prisma.event.update({ where: { id: T.eventId }, data: { transfersEnabled: true } });
    const own = await ctx.http.post(`/v1/me/tickets/${T.places[1]}/transfer`).set(T.host.h).send({ phone: T.host.phone }).expect(400);
    expect(own.body.message).toBe('This ticket is already yours');
  });

  it('sending places of a whole table moves no seat', async () => {
    const T = await ctx.tableEvent();
    const [G1, G2] = [await ctx.login(), await ctx.login()];
    const seats = () => ctx.prisma.eventSeat.findMany({ where: { eventId: T.eventId }, orderBy: { id: 'asc' } });
    const before = await seats();
    await send(T.host, T.eventId, T.places.map((ticketId, i) => ({ ticketId, phone: i % 2 ? G1.phone : G2.phone }))).expect(200);
    expect(await seats()).toEqual(before);
    await act(T.host, T.eventId, T.places[0], 'take-back').expect(200);
    await act(T.host, T.eventId, T.places[1], 'release').expect(200);
    await act(T.host, T.eventId, T.places[2], 'send-to', { phone: G1.phone }).expect(200);
    expect(await seats()).toEqual(before);
  });

  it('a guest gets inbox and push, never a text', async () => {
    const T = await ctx.tableEvent();
    const G1 = await ctx.login();
    await ctx.prisma.user.update({ where: { id: T.host.user.id }, data: { displayName: 'U Kyaw' } });
    const spy = jest.spyOn(ctx.notify, 'toUsers');
    try {
      const [p1, p2, p3] = T.places;
      await send(T.host, T.eventId, [p1, p2, p3].map((ticketId) => ({ ticketId, phone: G1.phone }))).expect(200);
      await act(T.host, T.eventId, p1, 'take-back').expect(200);
      await act(T.host, T.eventId, p2, 'release').expect(200);
      await ctx.notify.idle();
      const rows = await ctx.prisma.notification.findMany({ where: { userId: G1.user.id, eventId: T.eventId }, orderBy: { createdAt: 'asc' } });
      expect(rows.map((r) => r.kind)).toEqual(['place_received', 'place_taken_back', 'ticket_received']);
      for (const r of rows) {
        expect(r).toMatchObject({ link: '/tickets', audience: 'attendee' });
        expect(r.body).toContain('U Kyaw');
        expect(r.titleMy).toBeTruthy();
        expect(r.bodyMy).toBeTruthy();
      }
      expect(rows[2].body).toContain('now yours');
      const ours = spy.mock.calls.filter(([ids]) => ids.includes(G1.user.id));
      expect(ours).toHaveLength(3);
      for (const [, n] of ours) expect(n).not.toHaveProperty('sms');
      // the host is told nothing about their own actions
      expect(await ctx.prisma.notification.count({ where: { userId: T.host.user.id, kind: { in: ['place_received', 'place_taken_back'] } } })).toBe(0);
    } finally {
      spy.mockRestore();
    }
  });

  it('take-backs and send-tos are capped at 100 a day per host', async () => {
    const T = await ctx.tableEvent();
    const [G1, G2] = [await ctx.login(), await ctx.login()];
    const key = `place_changes:all:${T.host.user.id}`;
    const [p1, p2] = T.places;
    await sendOne(T.host, T.eventId, p1, G1);
    await sendOne(T.host, T.eventId, p2, G1);
    expect(await countToday(ctx.prisma, key, 98)).toBe(98);
    await act(T.host, T.eventId, p1, 'take-back').expect(200);
    expect(await counter(key)).toBe(99);
    await act(T.host, T.eventId, p2, 'send-to', { phone: G2.phone }).expect(200);
    expect(await counter(key)).toBe(100);
    const before = [await ticket(p1), await ticket(p2)];
    // a send -> take-back loop cannot go on: the 101st change is refused and changes nothing
    await sendOne(T.host, T.eventId, p1, G1);
    const sent = await ticket(p1);
    const r = await act(T.host, T.eventId, p1, 'take-back').expect(429);
    expect(r.body.reasonCode).toBe('DAILY_PLACES_LIMIT');
    expect((await act(T.host, T.eventId, p2, 'send-to', { phone: G1.phone }).expect(429)).body.reasonCode).toBe('DAILY_PLACES_LIMIT');
    expect(await ticket(p1)).toEqual(sent);
    expect((await ticket(p2)).qrVersion).toBe(before[1].qrVersion);
    expect(await counter(key)).toBe(100);
    // giving away fully is not a take-back
    await act(T.host, T.eventId, p1, 'release').expect(200);
  });

  // Task 5 (named change): a different name for the same guest is now a rename; the same name stays SAME_GUEST
  it('send-to the same guest: the same name is a no-op refusal, a new name renames', async () => {
    const T = await ctx.tableEvent();
    const G1 = await ctx.login();
    const p = T.places[0];
    await sendOne(T.host, T.eventId, p, G1, 'Ko Aung');
    await ctx.notify.idle();
    const before = await ticket(p);
    const rowsBefore = await ctx.prisma.ticketTransfer.count({ where: { ticketId: p } });
    const noticesBefore = await ctx.prisma.notification.count({ where: { userId: G1.user.id } });
    const daily = async () => [await counter(`places_sent:all:${T.host.user.id}`), await counter(`place_changes:all:${T.host.user.id}`)];
    const dailyBefore = await daily();
    // typed another way (Myanmar digits, +95) it is still the same number; the same name, or no name: nothing to do
    for (const phone of [G1.phone, myanmar(G1.phone), G1.user.phone!]) {
      const r = await act(T.host, T.eventId, p, 'send-to', { phone, name: ' Ko Aung ' }).expect(409);
      expect(r.body.reasonCode).toBe('SAME_GUEST');
    }
    expect((await act(T.host, T.eventId, p, 'send-to', { phone: G1.phone }).expect(409)).body.reasonCode).toBe('SAME_GUEST');
    expect(await ticket(p)).toEqual(before);
    // another name: only the typed name changes (no QR change, no history row, no notice, not counted today)
    const r = await act(T.host, T.eventId, p, 'send-to', { phone: myanmar(G1.phone), name: 'Someone', alsoText: true }).expect(200);
    expect(r.body).toEqual({ ok: true });
    await ctx.notify.idle();
    expect(await ticket(p)).toEqual({ ...before, shareName: 'Someone' });
    expect(await ctx.prisma.ticketTransfer.count({ where: { ticketId: p } })).toBe(rowsBefore);
    expect(await ctx.prisma.notification.count({ where: { userId: G1.user.id } })).toBe(noticesBefore);
    expect(await daily()).toEqual(dailyBefore);
    // an empty name clears it
    await act(T.host, T.eventId, p, 'send-to', { phone: G1.phone, name: '' }).expect(200);
    expect(await ticket(p)).toEqual({ ...before, shareName: null });
  });

  it('take-back and send-to are refused once the event has ended', async () => {
    const T = await ctx.tableEvent();
    const [G1, G2] = [await ctx.login(), await ctx.login()];
    const [p1, p2] = T.places;
    await sendOne(T.host, T.eventId, p1, G1);
    await sendOne(T.host, T.eventId, p2, G1);
    const ev = await ctx.prisma.event.findUniqueOrThrow({ where: { id: T.eventId } });
    const before = [await ticket(p1), await ticket(p2)];
    const refused = async () => {
      expect((await act(T.host, T.eventId, p1, 'take-back').expect(409)).body.reasonCode).toBe('EVENT_ENDED');
      expect((await act(T.host, T.eventId, p2, 'send-to', { phone: G2.phone }).expect(409)).body.reasonCode).toBe('EVENT_ENDED');
      expect([await ticket(p1), await ticket(p2)]).toEqual(before);
    };
    await ctx.prisma.event.update({ where: { id: T.eventId }, data: { startsAt: new Date(Date.now() - 3 * 3600e3), endsAt: new Date(Date.now() - 3600e3) } });
    await refused();
    await ctx.prisma.event.update({ where: { id: T.eventId }, data: { startsAt: ev.startsAt, endsAt: ev.endsAt } });
    for (const status of ['CANCELLED', 'COMPLETED'] as const) {
      await ctx.prisma.event.update({ where: { id: T.eventId }, data: { status } });
      await refused();
    }
    // the event running again: the same calls work
    await ctx.prisma.event.update({ where: { id: T.eventId }, data: { status: ev.status } });
    await act(T.host, T.eventId, p1, 'take-back').expect(200);
  });

  it('a place whose check-in was undone stays refused', async () => {
    const T = await ctx.tableEvent();
    const [G1, G2] = [await ctx.login(), await ctx.login()];
    const p = T.places[0];
    await sendOne(T.host, T.eventId, p, G1);
    expect((await scan(T.eventId, await appQr(G1, p))).body.result).toBe('ACCEPTED');
    await ctx.http.post(`/v1/crew/events/${T.eventId}/tickets/${p}/undo`).set(ctx.C).expect(200);
    const before = await ticket(p);
    expect(before.status).toBe('VALID');
    expect(await ctx.prisma.checkin.count({ where: { ticketId: p, isDuplicate: false, undoneAt: { not: null } } })).toBe(1);
    expect((await act(T.host, T.eventId, p, 'take-back').expect(409)).body.reasonCode).toBe('ALREADY_CHECKED_IN');
    expect((await act(T.host, T.eventId, p, 'send-to', { phone: G2.phone }).expect(409)).body.reasonCode).toBe('ALREADY_CHECKED_IN');
    expect(await ticket(p)).toEqual(before);
    // a duplicate row alone (a second scan of a place that was never let in) does not block
    const q = T.places[1];
    await sendOne(T.host, T.eventId, q, G1);
    await ctx.prisma.checkin.create({ data: { ticketId: q, eventId: T.eventId, scannedAt: new Date(), isDuplicate: true } });
    await act(T.host, T.eventId, q, 'take-back').expect(200);
  });

  it('conference overrides are reset on send only', async () => {
    const T = await ctx.tableEvent();
    const G1 = await ctx.login();
    const p = T.places[0];
    await ctx.prisma.event.update({ where: { id: T.eventId }, data: { conferenceGuide: true } });
    const t = await ticket(p);
    const typeGroup = await ctx.prisma.eventGroup.create({ data: { eventId: T.eventId, name: `Type ${ctx.tag}` } });
    const ownGroup = await ctx.prisma.eventGroup.create({ data: { eventId: T.eventId, name: `Own ${ctx.tag}` } });
    await ctx.prisma.ticketTypeGroup.create({ data: { ticketTypeId: t.ticketTypeId, groupId: typeGroup.id } });
    const override = async () => {
      await ctx.prisma.ticket.update({ where: { id: p }, data: { groupsOverridden: true } });
      await ctx.prisma.ticketGroup.create({ data: { ticketId: p, groupId: ownGroup.id } });
    };
    await override();
    await sendOne(T.host, T.eventId, p, G1);
    expect((await ticket(p)).groupsOverridden).toBe(false);
    expect(await ctx.prisma.ticketGroup.count({ where: { ticketId: p } })).toBe(0);
    const mine = (await ctx.http.get('/v1/me/tickets').set(G1.h).expect(200)).body as { id: string; groups: { id: string }[] }[];
    expect(mine.find((x) => x.id === p)!.groups.map((g) => g.id)).toEqual([typeGroup.id]);
    // The organizer sets the guest's groups by hand; taking the place back keeps them
    await override();
    await act(T.host, T.eventId, p, 'take-back').expect(200);
    expect((await ticket(p)).groupsOverridden).toBe(true);
    expect(await ctx.prisma.ticketGroup.count({ where: { ticketId: p } })).toBe(1);
  });
});

run('Sharing: views', () => {
  let ctx: SharingCtx;
  beforeAll(async () => {
    ctx = await bootSharing();
  });
  afterAll(async () => {
    await ctx?.close();
  });

  const places = (eventId: string) => `/v1/me/events/${eventId}/places`;
  const view = (h: H, eventId: string) => ctx.http.get(places(eventId)).set(h.h);
  const send = (h: H, eventId: string, list: { ticketId: string; phone: string; name?: string }[]) => ctx.http.post(`${places(eventId)}/send`).set(h.h).send({ places: list });
  const sendOne = async (h: H, eventId: string, ticketId: string, to: H, name?: string) => {
    await send(h, eventId, [{ ticketId, phone: to.phone, ...(name ? { name } : {}) }]).expect(200);
  };
  const act = (h: H, eventId: string, ticketId: string, what: string, body: object = {}) => ctx.http.post(`${places(eventId)}/${ticketId}/${what}`).set(h.h).send(body);
  const mine = async (h: H) => (await ctx.http.get('/v1/me/tickets').set(h.h).expect(200)).body as any[];
  const opened = (h: H, ticketId: string) => ctx.http.post(`/v1/me/tickets/${ticketId}/opened`).set(h.h);
  const ticket = (id: string) => ctx.prisma.ticket.findUniqueOrThrow({ where: { id } });
  const scan = async (eventId: string, h: H, ticketId: string) => {
    const qr = (await mine(h)).find((x) => x.id === ticketId).qr as string;
    return (await ctx.http.post(`/v1/crew/events/${eventId}/scan`).set(ctx.C).send({ qr }).expect(200)).body;
  };
  const PLACE_KEYS = ['ticketId', 'seatLabel', 'seatLabelMy', 'tableKey', 'place', 'ticketType', 'state', 'name', 'phone', 'canSend', 'canTakeBack', 'canRelease', 'releaseBlock', 'textsLeft', 'isComplimentary'];
  const TICKET_KEYS = ['id', 'status', 'createdAt', 'checkedInAt', 'seatKey', 'seatLabel', 'seatLabelMy', 'isComplimentary', 'compLabel', 'ticketType', 'event', 'qr', 'canCancel', 'canTransfer', 'groups'];

  it('a place given away and held again as someone\'s guest is not listed as given away', async () => {
    const T = await ctx.tableEvent();
    const X = await ctx.login();
    const p = T.places[0];
    // H gives the place away (today's transfer), X sends it back to H as X's guest
    await ctx.http.post(`/v1/me/tickets/${p}/transfer`).set(T.host.h).send({ phone: X.phone }).expect(200);
    await sendOne(X, T.eventId, p, T.host, 'Back again');
    const r = (await view(T.host, T.eventId).expect(200)).body;
    // Not GIVEN_AWAY: H holds it now, as X's guest; that is where it shows (My tickets, with its host)
    expect(r.places.filter((x: any) => x.ticketId === p)).toEqual([]);
    expect(r.places).toHaveLength(9);
    const held = (await mine(T.host)).filter((x) => x.id === p);
    expect(held).toHaveLength(1);
    expect(held[0].host).toEqual({ name: expect.any(String) });
    // X sees it as sent
    const xs = (await view(X, T.eventId).expect(200)).body.places.filter((x: any) => x.ticketId === p);
    expect(xs.map((x: any) => x.state)).toEqual(['SENT']);
    // Given away again (X takes it back, H no longer holds it): GIVEN_AWAY once more for H
    await act(X, T.eventId, p, 'take-back').expect(200);
    const again = (await view(T.host, T.eventId).expect(200)).body.places.filter((x: any) => x.ticketId === p);
    expect(again.map((x: any) => x.state)).toEqual(['GIVEN_AWAY']);
  });

  it('my places shows every state', async () => {
    const T = await ctx.tableEvent();
    const [G1, G2, G3, G4] = [await ctx.login(), await ctx.login(), await ctx.login(), await ctx.login()];
    const [sent, open, arrived, gone, refunded] = [T.places[0], T.places[1], T.places[2], T.places[3], T.places[9]];
    await sendOne(T.host, T.eventId, sent, G2);
    await sendOne(T.host, T.eventId, open, G1);
    await opened(G1, open).expect(204);
    await sendOne(T.host, T.eventId, arrived, G3, 'Ko Zaw');
    expect((await scan(T.eventId, G3, arrived)).result).toBe('ACCEPTED');
    await sendOne(T.host, T.eventId, gone, G4, 'Ma Hla');
    await act(T.host, T.eventId, gone, 'release').expect(200);

    // Task 5 (named change): texts are off here (SMS not configured), so the text fields are 0 by rule, not a stub
    const sms = jest.spyOn(ctx.app.get(SmsService), 'settingsConfig').mockResolvedValue(null);
    const r = (await view(T.host, T.eventId).expect(200)).body;
    sms.mockRestore();
    expect(Object.keys(r).sort()).toEqual(['event', 'places', 'tables', 'textsLeftToday', 'textsPerPlace']);
    expect(r.event).toMatchObject({ id: T.eventId });
    expect(Object.keys(r.event).sort()).toEqual(['endsAt', 'id', 'slug', 'startsAt', 'status', 'title', 'titleMy']);
    expect(r.places).toHaveLength(10);
    const by = Object.fromEntries(r.places.map((p: any) => [p.ticketId, p]));
    const states = (ids: string[]) => ids.map((id) => by[id].state);
    expect(by[sent].state).toBe('SENT');
    expect(by[open].state).toBe('OPENED');
    expect(by[arrived].state).toBe('ARRIVED');
    expect(by[gone].state).toBe('GIVEN_AWAY');
    expect(states(T.places.filter((id) => ![sent, open, arrived, gone].includes(id)))).toEqual(Array(6).fill('NOT_SENT'));
    // given away: the receiver's masked number, no name
    expect(by[gone]).toMatchObject({ name: null, phone: maskPhone(G4.user.phone), canSend: false, canTakeBack: false, canRelease: false });
    expect(by[sent]).toMatchObject({ name: null, phone: maskPhone(G2.user.phone) });
    expect(by[arrived]).toMatchObject({ name: 'Ko Zaw', phone: maskPhone(G3.user.phone) });
    expect(by[T.places[4]]).toMatchObject({ name: null, phone: null, state: 'NOT_SENT', canSend: true, canTakeBack: false, canRelease: false, releaseBlock: null });
    for (const p of r.places) {
      expect(Object.keys(p).sort()).toEqual([...PLACE_KEYS].sort());
      expect(p.ticketType).toEqual({ id: expect.any(String), name: 'Table', nameMy: null });
      expect(p).toMatchObject({ textsLeft: 0, isComplimentary: false });
    }
    expect(r).toMatchObject({ textsPerPlace: 0, textsLeftToday: 0 });
    // seat order, as the map shows it
    expect(r.places.map((p: any) => p.ticketId)).toEqual(T.places);
    // a refunded place is left out
    await ctx.prisma.ticket.update({ where: { id: refunded }, data: { status: 'REFUNDED' } });
    const r2 = (await view(T.host, T.eventId).expect(200)).body;
    expect(r2.places.map((p: any) => p.ticketId)).toEqual(T.places.slice(0, 9));
  });

  it('places show the typed name, never the profile name', async () => {
    const T = await ctx.tableEvent();
    const [G1, G2] = [await ctx.login(), await ctx.login()];
    await ctx.prisma.user.update({ where: { id: G1.user.id }, data: { displayName: 'Real Name' } });
    await sendOne(T.host, T.eventId, T.places[0], G1, 'Ko Aung');
    await sendOne(T.host, T.eventId, T.places[1], G1);
    await sendOne(T.host, T.eventId, T.places[2], G2);
    const res = await view(T.host, T.eventId).expect(200);
    const by = Object.fromEntries(res.body.places.map((p: any) => [p.ticketId, p]));
    expect(by[T.places[0]]).toMatchObject({ name: 'Ko Aung', phone: maskPhone(G1.user.phone) });
    expect(by[T.places[1]]).toMatchObject({ name: null, phone: maskPhone(G1.user.phone) });
    expect(by[T.places[2]]).toMatchObject({ name: null });
    const text = JSON.stringify(res.body);
    expect(text).not.toContain('Real Name');
    for (const h of [G1, G2]) {
      expect(text).not.toContain(h.user.phone!);
      expect(text).not.toContain(h.phone);
    }
    // the same list for the host's app with the list of events
    expect(JSON.stringify((await ctx.http.get('/v1/me/places').set(T.host.h).expect(200)).body)).not.toContain('Real Name');
  });

  it('can and why not', async () => {
    const T = await ctx.tableEvent();
    const [G1, G2, G3] = [await ctx.login(), await ctx.login(), await ctx.login()];
    const [ok, arrived, undone] = T.places;
    await sendOne(T.host, T.eventId, ok, G1);
    await sendOne(T.host, T.eventId, arrived, G2);
    expect((await scan(T.eventId, G2, arrived)).result).toBe('ACCEPTED');
    await sendOne(T.host, T.eventId, undone, G3);
    expect((await scan(T.eventId, G3, undone)).result).toBe('ACCEPTED');
    await ctx.http.post(`/v1/crew/events/${T.eventId}/tickets/${undone}/undo`).set(ctx.C).expect(200);
    const by = async (h: H, eventId: string) => Object.fromEntries((await view(h, eventId).expect(200)).body.places.map((p: any) => [p.ticketId, p]));
    const v = await by(T.host, T.eventId);
    expect(v[ok]).toMatchObject({ state: 'SENT', canSend: false, canTakeBack: true, canRelease: true, releaseBlock: null });
    expect(v[arrived]).toMatchObject({ state: 'ARRIVED', canSend: false, canTakeBack: false, canRelease: false, releaseBlock: 'ALREADY_CHECKED_IN' });
    // check-in undone at the door: the host still may not take it back
    expect(v[undone]).toMatchObject({ state: 'SENT', canTakeBack: false });
    // passing on is closed: the reason is a code
    await ctx.prisma.event.update({ where: { id: T.eventId }, data: { transfersEnabled: false } });
    expect((await by(T.host, T.eventId))[ok]).toMatchObject({ canTakeBack: true, canRelease: false, releaseBlock: 'TRANSFERS_OFF' });
    // a sent guest ticket: cannot be given away fully
    const comp = await ctx.compTable(T.host.phone);
    const c = await by(T.host, comp.eventId);
    expect(Object.values(c)).toHaveLength(4);
    await sendOne(T.host, comp.eventId, comp.places[0], G1, 'Daw Mya');
    expect((await by(T.host, comp.eventId))[comp.places[0]]).toMatchObject({ state: 'SENT', isComplimentary: true, canTakeBack: true, canRelease: false, releaseBlock: 'GUEST_TICKET' });
    // an ended event: nothing can be sent or taken back
    await ctx.prisma.event.update({ where: { id: T.eventId }, data: { status: 'CANCELLED' } });
    const ended = await by(T.host, T.eventId);
    expect(ended[ok]).toMatchObject({ canTakeBack: false });
    expect(Object.values(ended).filter((p: any) => p.state === 'NOT_SENT').every((p: any) => !p.canSend)).toBe(true);
  });

  it('my table outlines', async () => {
    const T = await ctx.tableEvent();
    const layout = JSON.parse(readFileSync(join(__dirname, '../src/modules/seating/__fixtures__/ballroom.json'), 'utf8'));
    const r = (await view(T.host, T.eventId).expect(200)).body;
    expect(r.tables.map((t: any) => t.key)).toEqual(['T:12']);
    expect(r.tables).toEqual(JSON.parse(JSON.stringify(expandTables(layout).filter((t) => t.key === 'T:12'))));
    const seats = await ctx.prisma.ticket.findMany({ where: { id: { in: T.places } }, select: { id: true, seatKey: true } });
    const third = seats.find((s) => s.seatKey === 'T:12:3')!;
    const p = r.places.find((x: any) => x.ticketId === third.id);
    expect(p).toMatchObject({ tableKey: 'T:12', place: 3 });
    for (const x of r.places) expect(x.tableKey).toBe('T:12');
    // the caller's own tables only: a second table of the event is not in it
    const other = await ctx.prisma.ticket.findMany({ where: { id: { in: T.places } } });
    expect(other).toHaveLength(10);
  });

  it('events with places', async () => {
    const T = await ctx.tableEvent();
    const G1 = await ctx.login();
    await send(T.host, T.eventId, T.places.map((ticketId) => ({ ticketId, phone: G1.phone }))).expect(200);
    const list = async (h: H) => (await ctx.http.get('/v1/me/places').set(h.h).expect(200)).body as any[];
    const mineList = await list(T.host);
    const row = mineList.find((x) => x.eventId === T.eventId)!;
    expect(row).toMatchObject({ eventId: T.eventId, places: 10, sent: 10, status: 'PUBLISHED', coverImageUrl: null });
    expect(Object.keys(row).sort()).toEqual(['coverImageUrl', 'endsAt', 'eventId', 'places', 'sent', 'slug', 'startsAt', 'status', 'title', 'titleMy']);
    // a buyer of one ticket is not listed
    const free = await ctx.freeEvent();
    const B = await ctx.login();
    await ctx.http.post(`/v1/events/${free.eventId}/registrations`).set(B.h).send({ ticketTypeId: free.ttId, quantity: 1 }).expect(201);
    expect(await list(B)).toEqual([]);
    // two outright places are listed; the guest is not
    const B2 = await ctx.login();
    await ctx.http.post(`/v1/events/${free.eventId}/registrations`).set(B2.h).send({ ticketTypeId: free.ttId, quantity: 2 }).expect(201);
    expect((await list(B2)).map((x) => [x.eventId, x.places, x.sent])).toEqual([[free.eventId, 2, 0]]);
    expect(await list(G1)).toEqual([]);
    // ended 8 days ago: not listed; ended 6 days ago: listed
    await ctx.prisma.event.update({ where: { id: T.eventId }, data: { startsAt: new Date(Date.now() - 8 * 86400e3 - 3600e3), endsAt: new Date(Date.now() - 8 * 86400e3) } });
    expect((await list(T.host)).find((x) => x.eventId === T.eventId)).toBeUndefined();
    await ctx.prisma.event.update({ where: { id: T.eventId }, data: { startsAt: new Date(Date.now() - 6 * 86400e3 - 3600e3), endsAt: new Date(Date.now() - 6 * 86400e3) } });
    expect((await list(T.host)).find((x) => x.eventId === T.eventId)).toBeDefined();
  });

  it('events are listed soonest first', async () => {
    const A = await ctx.tableEvent();
    const host = A.host;
    const B = await ctx.tableEvent();
    // the same person buys the second table too: move it to the host
    await ctx.prisma.ticket.updateMany({ where: { id: { in: B.places } }, data: { holderUserId: host.user.id } });
    await ctx.prisma.event.update({ where: { id: B.eventId }, data: { startsAt: new Date(Date.now() + 2 * 86400e3), endsAt: new Date(Date.now() + 2 * 86400e3 + 3600e3) } });
    const ids = ((await ctx.http.get('/v1/me/places').set(host.h).expect(200)).body as any[]).map((x) => x.eventId);
    expect(ids).toEqual([B.eventId, A.eventId]);
  });

  it('events: upcoming and live first (soonest first), then recently ended (latest first)', async () => {
    const all = [await ctx.tableEvent(), await ctx.tableEvent(), await ctx.tableEvent(), await ctx.tableEvent(), await ctx.tableEvent()];
    const host = all[0].host;
    await ctx.prisma.ticket.updateMany({ where: { id: { in: all.slice(1).flatMap((e) => e.places) } }, data: { holderUserId: host.user.id } });
    const at = (startH: number, endH: number) => ({ startsAt: new Date(Date.now() + startH * 3600e3), endsAt: new Date(Date.now() + endH * 3600e3) });
    const [endedLongAgo, live, later, endedRecently, soon] = all.map((e) => e.eventId);
    await ctx.prisma.event.update({ where: { id: endedLongAgo }, data: at(-5 * 24, -4 * 24) });
    await ctx.prisma.event.update({ where: { id: live }, data: at(-1, 2) });
    await ctx.prisma.event.update({ where: { id: later }, data: at(48, 51) });
    await ctx.prisma.event.update({ where: { id: endedRecently }, data: at(-6, -3) });
    await ctx.prisma.event.update({ where: { id: soon }, data: at(3, 6) });
    const ids = ((await ctx.http.get('/v1/me/places').set(host.h).expect(200)).body as any[]).map((x) => x.eventId);
    expect(ids).toEqual([live, soon, later, endedRecently, endedLongAgo]);
  });

  it('opened', async () => {
    const T = await ctx.tableEvent();
    const [G1, S] = [await ctx.login(), await ctx.login()];
    const [p, own] = T.places;
    await sendOne(T.host, T.eventId, p, G1);
    expect((await ticket(p)).openedAt).toBeNull();
    await opened(G1, p).expect(204);
    const first = (await ticket(p)).openedAt;
    expect(first).toBeInstanceOf(Date);
    await new Promise((r) => setTimeout(r, 20));
    await opened(G1, p).expect(204);
    expect((await ticket(p)).openedAt).toEqual(first);
    // the host's own ticket: 204, nothing written; the host of a sent place is not its guest
    const before = await ticket(own);
    await opened(T.host, own).expect(204);
    expect(await ticket(own)).toEqual(before);
    await opened(T.host, p).expect(404);
    expect((await ticket(p)).openedAt).toEqual(first);
    // a stranger, and a ticket that does not exist
    await opened(S, p).expect(404);
    await opened(S, '00000000-0000-4000-8000-000000000000').expect(404);
    // taken back and sent again: not opened until the guest opens it again
    await act(T.host, T.eventId, p, 'take-back').expect(200);
    await sendOne(T.host, T.eventId, p, G1);
    expect((await ticket(p)).openedAt).toBeNull();
    // reading writes nothing
    const rows = async () => ctx.prisma.ticket.findMany({ where: { id: { in: T.places } }, orderBy: { id: 'asc' } });
    const snapshot = await rows();
    await mine(G1);
    await mine(T.host);
    await view(T.host, T.eventId).expect(200);
    await ctx.http.get('/v1/me/places').set(T.host.h).expect(200);
    expect(await rows()).toEqual(snapshot);
    expect((await view(T.host, T.eventId).expect(200)).body.places.find((x: any) => x.ticketId === p).state).toBe('SENT');
    await opened(G1, p).expect(204);
    expect((await view(T.host, T.eventId).expect(200)).body.places.find((x: any) => x.ticketId === p).state).toBe('OPENED');
  });

  it("the guest's ticket", async () => {
    const T = await ctx.tableEvent();
    const G1 = await ctx.login();
    // a table sold through the app: the price per table is on the order line
    const orders = await ctx.prisma.order.findMany({ where: { id: (await ticket(T.places[0])).orderId }, include: { items: true } });
    await ctx.prisma.order.update({ where: { id: orders[0].id }, data: { channel: 'APP' } });
    await ctx.prisma.orderItem.updateMany({ where: { orderId: orders[0].id }, data: { unitPriceMmk: 300_000n } });
    const own = (await mine(T.host)).find((x) => x.id === T.places[0]);
    expect(own.wholeTable.priceMmk).toBe(300_000);
    expect(own).not.toHaveProperty('host');
    await ctx.prisma.user.update({ where: { id: T.host.user.id }, data: { displayName: 'U Kyaw' } });
    await sendOne(T.host, T.eventId, T.places[0], G1);
    const t = (await mine(G1)).find((x) => x.id === T.places[0]);
    expect(t.host).toEqual({ name: 'U Kyaw' });
    expect(t.wholeTable).toMatchObject({ key: 'T:12', places: 10, priceMmk: null });
    expect(t.ticketType.priceMmk).toBe(0);
    expect(t.qr).toEqual(expect.any(String));
    expect(t).toMatchObject({ canTransfer: false, canCancel: false });
    expect(JSON.stringify(t)).not.toContain('300000');
    // without a profile name: the masked number
    await ctx.prisma.user.update({ where: { id: T.host.user.id }, data: { displayName: null } });
    expect((await mine(G1)).find((x) => x.id === T.places[0]).host).toEqual({ name: maskPhone(T.host.user.phone) });
    // the single-ticket route says the same
    const one = (await ctx.http.get(`/v1/me/tickets/${T.places[0]}`).set(G1.h).expect(200)).body;
    expect(one.host.name).toBe(maskPhone(T.host.user.phone));
    expect(one.wholeTable.priceMmk).toBeNull();
  });

  it("the table's price is shown only to the person who bought it", async () => {
    const T = await ctx.tableEvent();
    const [G1, G2] = [await ctx.login(), await ctx.login()];
    const orderId = (await ticket(T.places[0])).orderId;
    await ctx.prisma.order.update({ where: { id: orderId }, data: { channel: 'APP' } });
    await ctx.prisma.orderItem.updateMany({ where: { orderId }, data: { unitPriceMmk: 300_000n } });
    const price = async (u: H, id: string) => (await mine(u)).find((x) => x.id === id).wholeTable.priceMmk;
    expect(await price(T.host, T.places[0])).toBe(300_000);
    // a guest holding a hosted place
    await sendOne(T.host, T.eventId, T.places[0], G1);
    expect(await price(G1, T.places[0])).toBeNull();
    // the receiver after giving the place away fully
    await act(T.host, T.eventId, T.places[0], 'release').expect(200);
    expect(await price(G1, T.places[0])).toBeNull();
    // the receiver of an ordinary transfer of a table place
    await ctx.http.post(`/v1/me/tickets/${T.places[1]}/transfer`).set(T.host.h).send({ phone: G2.user.phone }).expect(200);
    expect(await price(G2, T.places[1])).toBeNull();
    // the buyer's own places that were not passed on still show it
    expect(await price(T.host, T.places[2])).toBe(300_000);
  });

  it("responses without sharing keep today's keys", async () => {
    const free = await ctx.freeEvent();
    const B = await ctx.login();
    await ctx.http.post(`/v1/events/${free.eventId}/registrations`).set(B.h).send({ ticketTypeId: free.ttId, quantity: 2 }).expect(201);
    for (const t of (await mine(B)).filter((x) => x.event.id === free.eventId)) expect(Object.keys(t).sort()).toEqual([...TICKET_KEYS].sort());
    // the host's own unsent tickets of a table
    const T = await ctx.tableEvent();
    const tableKeys = [...TICKET_KEYS, 'wholeTable', 'directSale'].sort();
    for (const t of (await mine(T.host)).filter((x) => x.event.id === T.eventId)) {
      expect(Object.keys(t).sort()).toEqual(tableKeys);
      expect(Object.keys(t.wholeTable).sort()).toEqual(['key', 'label', 'labelMy', 'places', 'priceMmk']);
    }
    // still a plain array
    expect(Array.isArray((await ctx.http.get('/v1/me/tickets').set(B.h).expect(200)).body)).toBe(true);
    // a host who sent one place: the guest's ticket gets `host`, the host's others are unchanged
    const G1 = await ctx.login();
    await sendOne(T.host, T.eventId, T.places[0], G1);
    expect(Object.keys((await mine(G1)).find((x) => x.id === T.places[0])).sort()).toEqual([...tableKeys, 'host'].sort());
    for (const t of (await mine(T.host)).filter((x) => x.event.id === T.eventId)) expect(Object.keys(t).sort()).toEqual(tableKeys);
  });

  it('stranger sees nothing', async () => {
    const T = await ctx.tableEvent();
    const [S, G1] = [await ctx.login(), await ctx.login()];
    await sendOne(T.host, T.eventId, T.places[0], G1);
    expect((await view(S, T.eventId).expect(404)).body.reasonCode).toBe('PLACE_NOT_FOUND');
    // a guest has no place of their own to list
    await view(G1, T.eventId).expect(404);
    await ctx.http.get(places('00000000-0000-4000-8000-000000000000')).set(S.h).expect(404);
    await ctx.http.get(places(T.eventId)).expect(401);
    expect(await (await ctx.http.get('/v1/me/places').set(S.h).expect(200)).body).toEqual([]);
  });
});
