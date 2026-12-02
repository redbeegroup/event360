/**
 * Table ticket sharing over HTTP against a real PostgreSQL. Every assertion is scoped to rows this suite creates.
 * Skipped when DATABASE_URL is not set.
 */
import { countToday } from '../src/modules/community/daily-limit';
import { CheckinService } from '../src/modules/checkin/checkin.service';
import { TicketTokenService } from '../src/modules/tickets/ticket-token.service';
import { bootSharing, type SharingCtx } from './sharing-fixture';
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
