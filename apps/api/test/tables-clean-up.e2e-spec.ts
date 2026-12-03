/**
 * Tables clean-up over HTTP against a real PostgreSQL. Every assertion is scoped to rows this suite creates.
 * Skipped when DATABASE_URL is not set.
 */
import { countSoFar } from '../src/modules/community/daily-limit';
import { normalizeMyanmarPhone } from '../src/modules/auth/phone';
import { bootSharing, type H, type SharingCtx } from './sharing-fixture';
import { uniquePhone } from './unique-phone';

const run = process.env.DATABASE_URL ? describe : describe.skip;
jest.setTimeout(120_000);

const HOUR = 3600e3;

run('Clean-up: changes close before the start', () => {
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
  const act = (h: H, eventId: string, ticketId: string, what: 'take-back' | 'send-to' | 'release', body: object = {}) =>
    ctx.http.post(`${places(eventId)}/${ticketId}/${what}`).set(h.h).send(body);
  const ticket = (id: string) => ctx.prisma.ticket.findUniqueOrThrow({ where: { id } });
  const event = (id: string) => ctx.prisma.event.findUniqueOrThrow({ where: { id } });
  const setEvent = (id: string, data: object) => ctx.prisma.event.update({ where: { id }, data });
  const staffUrl = (orgId: string, eventId: string) => `/v1/organizations/${orgId}/events/${eventId}`;
  const mine = async (h: H) => (await ctx.http.get('/v1/me/tickets').set(h.h).expect(200)).body as any[];
  const scan = async (eventId: string, h: H, ticketId: string) => {
    const qr = (await mine(h)).find((x) => x.id === ticketId).qr as string;
    return (await ctx.http.post(`/v1/crew/events/${eventId}/scan`).set(ctx.C).send({ qr }).expect(200)).body;
  };
  const byId = async (h: H, eventId: string) => Object.fromEntries((await view(h, eventId).expect(200)).body.places.map((p: any) => [p.ticketId, p]));
  const PLACE_KEYS = ['ticketId', 'seatLabel', 'seatLabelMy', 'tableKey', 'place', 'ticketType', 'state', 'name', 'phone', 'canSend', 'canTakeBack', 'canRelease', 'releaseBlock', 'textsLeft', 'isComplimentary'];
  const CLOSED = { message: expect.any(String), reasonCode: 'PLACE_CHANGES_CLOSED' };

  /** An event whose cut-off is `h` hours and which starts `startsInMs` from now. */
  const closing = async (h: number, startsInMs: number) => {
    const T = await ctx.tableEvent();
    await setEvent(T.eventId, { placeChangesCloseHours: h, startsAt: new Date(Date.now() + startsInMs) });
    return T;
  };

  it('the cut-off is off by default and changes nothing', async () => {
    const T = await ctx.tableEvent();
    expect((await event(T.eventId)).placeChangesCloseHours).toBeNull();
    const staff = (await ctx.http.get(staffUrl(T.orgId, T.eventId)).set(ctx.O).expect(200)).body;
    expect(Object.keys(staff)).not.toContain('placeChangesCloseHours');
    const pub = (await ctx.http.get(`/v1/events/${T.eventId}`).expect(200)).body;
    expect(Object.keys(pub)).not.toContain('placeChangesCloseHours');

    // Starting in a minute: nothing is closed
    await setEvent(T.eventId, { startsAt: new Date(Date.now() + 60e3) });
    const [G1, G2] = [await ctx.login(), await ctx.login()];
    await sendOne(T.host, T.eventId, T.places[0], G1);
    await sendOne(T.host, T.eventId, T.places[1], G1);
    await act(T.host, T.eventId, T.places[0], 'take-back').expect(200);
    await act(T.host, T.eventId, T.places[1], 'send-to', { phone: G2.phone }).expect(200);

    const r = (await view(T.host, T.eventId).expect(200)).body;
    expect(Object.keys(r).sort()).toEqual(['event', 'places', 'tables', 'textsLeftToday', 'textsPerPlace']);
    expect(r.places).toHaveLength(10);
    for (const p of r.places) expect(Object.keys(p).sort()).toEqual([...PLACE_KEYS].sort());
  });

  it('owners and managers set it; 0-168 or null', async () => {
    const T = await ctx.tableEvent();
    const url = staffUrl(T.orgId, T.eventId);
    const patch = (h: Record<string, string>, body: object) => ctx.http.patch(url).set(h).send(body);
    const audits = () => ctx.prisma.auditLog.count({ where: { entityId: T.eventId } });
    const before = await audits();
    expect((await event(T.eventId)).status).toBe('PUBLISHED');

    const r = (await patch(ctx.O, { placeChangesCloseHours: 24 }).expect(200)).body;
    expect(r).toMatchObject({ placeChangesCloseHours: 24, reReviewRequired: false, status: 'PUBLISHED' });
    expect((await ctx.http.get(url).set(ctx.O).expect(200)).body.placeChangesCloseHours).toBe(24);
    expect((await event(T.eventId)).placeChangesCloseHours).toBe(24);
    expect((await ctx.http.get(`/v1/events/${T.eventId}`).expect(200)).body).not.toHaveProperty('placeChangesCloseHours');
    for (const ok of [0, 168]) {
      expect((await patch(ctx.O, { placeChangesCloseHours: ok }).expect(200)).body.placeChangesCloseHours).toBe(ok);
      expect((await event(T.eventId)).placeChangesCloseHours).toBe(ok);
    }
    await patch(ctx.O, { placeChangesCloseHours: 24 }).expect(200);
    for (const bad of [169, -1, 1.5, '12']) {
      await patch(ctx.O, { placeChangesCloseHours: bad }).expect(400);
      expect((await event(T.eventId)).placeChangesCloseHours).toBe(24);
    }
    // A body without the key leaves it alone
    await patch(ctx.O, { transferCutoffHours: 3 }).expect(200);
    expect((await event(T.eventId)).placeChangesCloseHours).toBe(24);

    // A manager may; finance and crew may not
    const member = async (role: string, n: string) => {
      const inv = await ctx.http.post(`/v1/organizations/${ctx.orgId}/invitations`).set(ctx.O).send({ email: `${n}-pcc-${ctx.tag}@e2e.test`, role }).expect(201);
      const a = await ctx.http.post(`/v1/auth/invitations/${(inv.body.inviteUrl as string).split('/invite/')[1]}/accept`).send({ password: 'password-12345', displayName: `${n} Person` }).expect(200);
      return { Authorization: `Bearer ${a.body.accessToken}` };
    };
    const M = await member('ORG_MANAGER', 'mgr');
    const F = await member('ORG_FINANCE', 'fin');
    expect((await patch(M, { placeChangesCloseHours: 12 }).expect(200)).body.placeChangesCloseHours).toBe(12);
    await patch(F, { placeChangesCloseHours: 6 }).expect(403);
    await patch(ctx.C, { placeChangesCloseHours: 6 }).expect(403);
    expect((await event(T.eventId)).placeChangesCloseHours).toBe(12);

    // null switches it off: the column is empty and the key is gone
    const off = (await patch(ctx.O, { placeChangesCloseHours: null }).expect(200)).body;
    expect(Object.keys(off)).not.toContain('placeChangesCloseHours');
    expect((await event(T.eventId)).placeChangesCloseHours).toBeNull();
    expect(Object.keys((await ctx.http.get(url).set(ctx.O).expect(200)).body)).not.toContain('placeChangesCloseHours');

    // Not a reviewed field, no audit row: as the passing-on settings next to it
    expect((await event(T.eventId)).status).toBe('PUBLISHED');
    expect(await audits()).toBe(before);
  });

  it('take-back and send-to close at the cut-off', async () => {
    const T = await closing(2, 2 * HOUR + 5 * 60e3);
    const [P1, P2, P3] = T.places;
    const [G1, G2, G3] = [await ctx.login(), await ctx.login(), await ctx.login()];
    for (const [p, g] of [[P1, G1], [P2, G2], [P3, G3]] as const) await sendOne(T.host, T.eventId, p, g, 'Ko Guest');
    // Still open
    await act(T.host, T.eventId, P1, 'take-back').expect(200);
    expect((await ticket(P1)).hostUserId).toBeNull();

    await setEvent(T.eventId, { startsAt: new Date(Date.now() + 2 * HOUR - 5 * 60e3) });
    const [r2, r3] = [await ticket(P2), await ticket(P3)];
    const transfers = () => ctx.prisma.ticketTransfer.count({ where: { ticketId: { in: [P2, P3] } } });
    const [t0, c0] = [await transfers(), await countSoFar(ctx.prisma, `place_changes:all:${T.host.user.id}`)];
    const newNumber = uniquePhone();
    const a = await act(T.host, T.eventId, P2, 'take-back').expect(409);
    expect(a.body).toMatchObject(CLOSED);
    const b = await act(T.host, T.eventId, P3, 'send-to', { phone: newNumber, name: 'Someone New' }).expect(409);
    expect(b.body).toMatchObject(CLOSED);
    for (const [before, id] of [[r2, P2], [r3, P3]] as const) {
      const now = await ticket(id);
      expect(now).toMatchObject({ holderUserId: before.holderUserId, hostUserId: before.hostUserId, qrVersion: before.qrVersion, shareName: before.shareName });
    }
    expect(await transfers()).toBe(t0);
    expect(await ctx.prisma.user.findFirst({ where: { phone: normalizeMyanmarPhone(newNumber)! } })).toBeNull();
    expect(await countSoFar(ctx.prisma, `place_changes:all:${T.host.user.id}`)).toBe(c0);
  });

  it('after the cut-off a host still sends, renames and gives away', async () => {
    const T = await closing(2, 2 * HOUR + 5 * 60e3);
    const [P1, P2, P3] = T.places;
    const [G1, G2, G3] = [await ctx.login(), await ctx.login(), await ctx.login()];
    await sendOne(T.host, T.eventId, P1, G1, 'Ko One');
    await sendOne(T.host, T.eventId, P2, G2, 'Ko Two');
    const startsAt = new Date(Date.now() + 2 * HOUR - 5 * 60e3);
    await setEvent(T.eventId, { startsAt, transferCutoffHours: 0 });

    // Sending a place not yet sent
    await sendOne(T.host, T.eventId, P3, G3, 'Ko Three');
    expect((await ticket(P3)).hostUserId).toBe(T.host.user.id);
    // A rename: the same guest's number with a new name
    const qr = (await ticket(P1)).qrVersion;
    await act(T.host, T.eventId, P1, 'send-to', { phone: G1.phone, name: 'Ko Renamed' }).expect(200);
    expect(await ticket(P1)).toMatchObject({ shareName: 'Ko Renamed', qrVersion: qr, holderUserId: G1.user.id, hostUserId: T.host.user.id });

    // The view
    const v = await view(T.host, T.eventId).expect(200);
    expect(v.body.changesCloseAt).toBe(new Date(startsAt.getTime() - 2 * HOUR).toISOString());
    const by = Object.fromEntries(v.body.places.map((p: any) => [p.ticketId, p]));
    expect(by[P1]).toMatchObject({ state: 'SENT', canTakeBack: false, takeBackBlock: 'PLACE_CHANGES_CLOSED', canRename: true, canRelease: true });
    expect(by[T.places[5]]).toMatchObject({ state: 'NOT_SENT', canSend: true, canRename: false, canTakeBack: false, takeBackBlock: null });

    // Giving away fully
    await act(T.host, T.eventId, P2, 'release').expect(200);
    expect(await ticket(P2)).toMatchObject({ hostUserId: null, holderUserId: G2.user.id });
    const after = await byId(T.host, T.eventId);
    expect(after[P2]).toMatchObject({ state: 'GIVEN_AWAY', canRename: false, canTakeBack: false, takeBackBlock: null });
  });

  it('refusals keep their order', async () => {
    const T = await closing(2, 2 * HOUR - 5 * 60e3);
    const [onlyClosed, arrived, undone, endedP] = T.places;
    const [G1, G2, G3, G4] = [await ctx.login(), await ctx.login(), await ctx.login(), await ctx.login()];
    // Sent before the cut-off, then the cut-off came
    await setEvent(T.eventId, { startsAt: new Date(Date.now() + 5 * 86400e3) });
    await sendOne(T.host, T.eventId, onlyClosed, G1);
    await sendOne(T.host, T.eventId, arrived, G2);
    await sendOne(T.host, T.eventId, undone, G3);
    await sendOne(T.host, T.eventId, endedP, G4);
    expect((await scan(T.eventId, G2, arrived)).result).toBe('ACCEPTED');
    expect((await scan(T.eventId, G3, undone)).result).toBe('ACCEPTED');
    await ctx.http.post(`/v1/crew/events/${T.eventId}/tickets/${undone}/undo`).set(ctx.C).expect(200);
    await setEvent(T.eventId, { startsAt: new Date(Date.now() + 2 * HOUR - 5 * 60e3) });

    const both = async (id: string, status: number, code: string) => {
      for (const [what, body] of [['take-back', {}], ['send-to', { phone: uniquePhone() }]] as const) {
        const r = await act(T.host, T.eventId, id, what, body).expect(status);
        expect(r.body.reasonCode).toBe(code);
      }
    };
    await both(arrived, 409, 'ALREADY_CHECKED_IN');
    await both(undone, 409, 'ALREADY_CHECKED_IN');
    await both(onlyClosed, 409, 'PLACE_CHANGES_CLOSED');
    // A checked-in place: nothing to rename or take back
    const v = await byId(T.host, T.eventId);
    expect(v[arrived]).toMatchObject({ state: 'ARRIVED', canRename: false, canTakeBack: false, takeBackBlock: null });
    expect(v[undone]).toMatchObject({ canRename: false, takeBackBlock: null });
    // Closed and ended: the event is over
    await setEvent(T.eventId, { status: 'CANCELLED' });
    await both(endedP, 409, 'EVENT_ENDED');
  });

  it('the cut-off holds for the whole run', async () => {
    const T = await ctx.tableEvent();
    const [G] = [await ctx.login()];
    await sendOne(T.host, T.eventId, T.places[0], G);
    await setEvent(T.eventId, { placeChangesCloseHours: 0, startsAt: new Date(Date.now() - 86400e3), endsAt: new Date(Date.now() + 86400e3) });
    expect((await act(T.host, T.eventId, T.places[0], 'take-back').expect(409)).body).toMatchObject(CLOSED);
    expect((await act(T.host, T.eventId, T.places[0], 'send-to', { phone: uniquePhone() }).expect(409)).body).toMatchObject(CLOSED);
    expect((await ticket(T.places[0])).holderUserId).toBe(G.user.id);
  });

  it('ordinary passing-on ignores the cut-off', async () => {
    const P = await ctx.paidEvent();
    await setEvent(P.eventId, { placeChangesCloseHours: 168, transferCutoffHours: 0 });
    const B = await ctx.login();
    await P.buy(B, 2);
    const tickets = (await mine(B)).filter((t) => t.event.id === P.eventId);
    expect(tickets).toHaveLength(2);
    expect(tickets.every((t) => t.canTransfer === true)).toBe(true);
    await ctx.http.post(`/v1/me/tickets/${tickets[0].id}/transfer`).set(B.h).send({ phone: uniquePhone() }).expect(200);
    const left = (await mine(B)).filter((t) => t.event.id === P.eventId);
    expect(left.map((t) => t.canTransfer)).toEqual([true]);

    // Releasing a sent place answers only its own codes
    const T = await ctx.tableEvent();
    await setEvent(T.eventId, { placeChangesCloseHours: 168, transferCutoffHours: 24 * 6 });
    const G = await ctx.login();
    await sendOne(T.host, T.eventId, T.places[0], G);
    expect((await act(T.host, T.eventId, T.places[0], 'release').expect(409)).body.reasonCode).toBe('TRANSFER_CUTOFF');
    await setEvent(T.eventId, { transferCutoffHours: 0 });
    await act(T.host, T.eventId, T.places[0], 'release').expect(200);
  });
});
