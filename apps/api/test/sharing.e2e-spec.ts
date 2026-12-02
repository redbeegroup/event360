/**
 * Table ticket sharing over HTTP against a real PostgreSQL. Every assertion is scoped to rows this suite creates.
 * Skipped when DATABASE_URL is not set.
 */
import { countToday } from '../src/modules/community/daily-limit';
import { CheckinService } from '../src/modules/checkin/checkin.service';
import { TicketTokenService } from '../src/modules/tickets/ticket-token.service';
import { normalizeMyanmarPhone } from '../src/modules/auth/phone';
import { bootSharing, type H, type SharingCtx } from './sharing-fixture';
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

  it('send is limited per person', async () => {
    const T = await ctx.tableEvent();
    const other = await ctx.tableEvent();
    process.env.THROTTLE_INTERNAL = 'true'; // local calls are limited like visitors (all from one address)
    try {
      for (let i = 0; i < 10; i++) await send(T.host, T.eventId, [{ ticketId: T.places[0], phone: '0912' }]).expect(400);
      await send(T.host, T.eventId, [{ ticketId: T.places[0], phone: '0912' }]).expect(429);
      await send(other.host, other.eventId, [{ ticketId: other.places[0], phone: '0912' }]).expect(400); // same address, own budget
      for (let i = 0; i < 10; i++) await act(T.host, T.eventId, T.places[0], 'take-back').expect(404);
      await act(T.host, T.eventId, T.places[0], 'take-back').expect(429);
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
    expect((await ctx.http.post(`/v1/me/tickets/${t1.id}/cancel`).set(G1.h).expect(409)).body.reasonCode).toBe('HOSTED_PLACE');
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
