/**
 * Tables clean-up over HTTP against a real PostgreSQL. Every assertion is scoped to rows this suite creates.
 * Skipped when DATABASE_URL is not set.
 */
import { countSoFar } from '../src/modules/community/daily-limit';
import { maskPhone } from '../src/common/util';
import { normalizeMyanmarPhone } from '../src/modules/auth/phone';
import { guestOfName } from '../src/modules/tickets/hosting';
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

  it('create carries the cut-off and the passing-on settings', async () => {
    const cats = await ctx.http.get('/v1/categories').expect(200);
    const start = new Date(Date.now() + 9 * 86400e3);
    const body = (n: string, extra: object = {}) => ({
      categoryId: cats.body[0].children[0].id,
      title: `Create cutoff ${n} ${ctx.tag}`,
      format: 'IN_PERSON',
      startsAt: start.toISOString(),
      endsAt: new Date(start.getTime() + 3 * HOUR).toISOString(),
      ...extra,
    });
    const create = (n: string, extra: object = {}, h: Record<string, string> = ctx.O) =>
      ctx.http.post(`/v1/organizations/${ctx.orgId}/events`).set(h).send(body(n, extra));

    const a = (await create('a', { placeChangesCloseHours: 24 }).expect(201)).body;
    expect(a.placeChangesCloseHours).toBe(24);
    expect((await ctx.http.get(staffUrl(ctx.orgId, a.id)).set(ctx.O).expect(200)).body.placeChangesCloseHours).toBe(24);
    expect((await event(a.id)).placeChangesCloseHours).toBe(24);

    const b = (await create('b').expect(201)).body;
    expect(Object.keys(b)).not.toContain('placeChangesCloseHours');
    expect(Object.keys((await ctx.http.get(staffUrl(ctx.orgId, b.id)).set(ctx.O).expect(200)).body)).not.toContain('placeChangesCloseHours');
    expect(await event(b.id)).toMatchObject({ placeChangesCloseHours: null, transfersEnabled: true, transferCutoffHours: 2 });

    const c = (await create('c', { transfersEnabled: false, transferCutoffHours: 7 }).expect(201)).body;
    expect(await event(c.id)).toMatchObject({ transfersEnabled: false, transferCutoffHours: 7, placeChangesCloseHours: null });

    const d = (await create('d', { placeChangesCloseHours: null }).expect(201)).body;
    expect((await event(d.id)).placeChangesCloseHours).toBeNull();

    for (const bad of [169, -1, 1.5, '12']) await create('bad', { placeChangesCloseHours: bad }).expect(400);
    await create('bad', { transferCutoffHours: 169 }).expect(400);
    await create('bad', { placeChangesCloseHours: 5 }, ctx.C).expect(403);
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

run('Clean-up: payments received', () => {
  let ctx: SharingCtx;
  let F: Record<string, string>, M: Record<string, string>, C2: Record<string, string>, O2: Record<string, string>;
  let orgId: string;
  let outsider: H;
  const bearer = (t: string) => ({ Authorization: `Bearer ${t}` });
  const url = (id = orgId) => `/v1/organizations/${id}/payouts/summary`;
  const at = [new Date(Date.UTC(2026, 10, 20, 5)), new Date(Date.UTC(2026, 10, 21, 5))];

  const accept = async (inviteUrl: string) => {
    const r = await ctx.http.post(`/v1/auth/invitations/${inviteUrl.split('/invite/')[1]}/accept`).send({ password: 'password-12345', displayName: 'Person' }).expect(200);
    return bearer(r.body.accessToken as string);
  };
  const newOrg = async (slug: string) => {
    const org = await ctx.http.post('/v1/admin/organizations').set(ctx.A).send({ name: `Received Org ${slug} ${ctx.tag}`, slug: `${slug}-${ctx.tag}`, ownerEmail: `own-${slug}-${ctx.tag}@e2e.test` }).expect(201);
    return { id: org.body.organization.id as string, owner: await accept(org.body.inviteUrl) };
  };

  beforeAll(async () => {
    ctx = await bootSharing();
    const o = await newOrg('rc');
    orgId = o.id;
    O2 = o.owner;
    const member = async (role: string, n: string) => {
      const inv = await ctx.http.post(`/v1/organizations/${orgId}/invitations`).set(O2).send({ email: `${n}-rc-${ctx.tag}@e2e.test`, role }).expect(201);
      return accept(inv.body.inviteUrl);
    };
    F = await member('ORG_FINANCE', 'fin');
    M = await member('ORG_MANAGER', 'mgr');
    C2 = await member('CREW', 'crew');
    outsider = await ctx.login();
    // The admin route only takes a payment when the organization owes money; the list reads the table, so write rows
    await ctx.prisma.orgPaymentReceived.create({ data: { organizationId: orgId, amountMmk: 50_000n, receivedAt: at[0], reference: 'BANK-OLD', note: 'internal old', createdById: ctx.adminId } });
    await ctx.prisma.orgPaymentReceived.create({ data: { organizationId: orgId, amountMmk: 125_000n, receivedAt: at[1], reference: 'BANK-NEW', note: 'internal new', createdById: ctx.adminId } });
  });
  afterAll(async () => {
    await ctx?.close();
  });

  it('payments received are listed newest first', async () => {
    const r = await ctx.http.get(url()).set(O2).expect(200);
    expect(r.body.received).toHaveLength(2);
    expect(r.body.received.map((x: any) => [x.amountMmk, x.reference])).toEqual([[125_000, 'BANK-NEW'], [50_000, 'BANK-OLD']]);
    expect(r.body.received.map((x: any) => x.receivedAt)).toEqual([at[1].toISOString(), at[0].toISOString()]);
    for (const x of r.body.received) expect(Object.keys(x).sort()).toEqual(['amountMmk', 'id', 'receivedAt', 'reference']);
    expect(JSON.stringify(r.body)).not.toContain('internal');
    expect(JSON.stringify(r.body)).not.toContain(ctx.adminId);
    // the summary's existing keys stay
    for (const k of ['earnedMmk', 'eventsNetMmk', 'reconciled', 'directSaleFeesMmk', 'receivedMmk', 'paidOutMmk', 'owedMmk', 'events', 'payouts']) expect(r.body).toHaveProperty(k);
    const empty = await ctx.http.get(url(ctx.orgId)).set(ctx.O).expect(200);
    expect(empty.body.received).toEqual([]);
  });

  it('received[] sums to receivedMmk after payments recorded through the admin route', async () => {
    const o = await newOrg('rt');
    // The route only takes money an organizer owes: give this organization a direct-sale fee to pay (the fee journal as the app writes it)
    const { randomUUID } = await import('crypto');
    const journalId = randomUUID();
    await ctx.prisma.ledgerEntry.createMany({
      data: [
        { journalId, account: `organizer_payable:${o.id}`, debitMmk: 30_000n, creditMmk: 0n, refType: 'direct_sale_fee', refId: journalId },
        { journalId, account: 'platform_commission', debitMmk: 0n, creditMmk: 30_000n, refType: 'direct_sale_fee', refId: journalId },
      ],
    });
    const post = (amountMmk: number, reference: string) =>
      ctx.http.post(`/v1/admin/finance/organizations/${o.id}/payments-received`).set(ctx.A).send({ amountMmk, receivedAt: new Date().toISOString(), reference });
    const r1 = (await post(12_000, 'BANK-T1').expect(201)).body;
    await post(8_000, 'BANK-T2').expect(201);
    await post(30_000, 'BANK-TOO-MUCH').expect(409);

    const s = (await ctx.http.get(url(o.id)).set(o.owner).expect(200)).body;
    expect(s.received).toHaveLength(2);
    expect(s.received.map((x: any) => x.id)).toContain(r1.id);
    expect(s.received.reduce((n: number, x: any) => n + x.amountMmk, 0)).toBe(s.receivedMmk);
    expect(s.receivedMmk).toBe(20_000);
    expect(s.owedMmk).toBe(-10_000);
    // the row and its org_payment journal agree
    const j = await ctx.prisma.ledgerEntry.findMany({ where: { refType: 'org_payment', refId: r1.id } });
    expect(j.map((l) => [l.account, l.debitMmk, l.creditMmk]).sort()).toEqual(
      [['payouts_cash', 12_000n, 0n], [`organizer_payable:${o.id}`, 0n, 12_000n]].sort(),
    );
  });

  it('payments received: owners and finance only', async () => {
    const same = (await ctx.http.get(url()).set(O2).expect(200)).body.received;
    expect((await ctx.http.get(url()).set(F).expect(200)).body.received).toEqual(same);
    expect((await ctx.http.get(`${url()}`.replace('summary', 'summary.csv')).set(F).expect(200)).text).toContain('received_at,amount_mmk,reference');
    for (const who of [M, C2, outsider.h, ctx.O]) {
      await ctx.http.get(url()).set(who).expect(403);
      await ctx.http.get(url().replace('summary', 'summary.csv')).set(who).expect(403);
    }
  });

  it('the download lists each payment', async () => {
    const csv = (await ctx.http.get(url().replace('summary', 'summary.csv')).set(O2).expect(200)).text as string;
    const lines = csv.split('\n');
    const i = lines.indexOf('received_at,amount_mmk,reference');
    expect(i).toBeGreaterThan(0);
    expect(lines[i - 1]).toBe('');
    expect(lines.slice(i + 1)).toEqual([`"${at[1].toISOString()}","125000","BANK-NEW"`, `"${at[0].toISOString()}","50000","BANK-OLD"`]);
    expect(csv).not.toContain('internal');
    const plain = (await ctx.http.get(url(ctx.orgId).replace('summary', 'summary.csv')).set(ctx.O).expect(200)).text as string;
    expect(plain).not.toContain('received_at,amount_mmk,reference');
  });
});

run('Clean-up: Guest of', () => {
  let ctx: SharingCtx;
  beforeAll(async () => {
    ctx = await bootSharing();
  });
  afterAll(async () => {
    await ctx?.close();
  });

  const org = (eventId: string) => `/v1/organizations/${ctx.orgId}/events/${eventId}`;
  const send = (h: H, eventId: string, ticketId: string, to: H, name?: string) =>
    ctx.http.post(`/v1/me/events/${eventId}/places/send`).set(h.h).send({ places: [{ ticketId, phone: to.phone, ...(name ? { name } : {}) }] }).expect(200);
  const attendeeRow = async (eventId: string, ticketId: string) => ((await ctx.http.get(`${org(eventId)}/attendees`).set(ctx.O).expect(200)).body as any[]).find((r) => r.id === ticketId);
  /** The guest_of cell of a ticket's line in the download. */
  const csvCell = async (eventId: string, ticketId: string) => {
    const text = (await ctx.http.get(`${org(eventId)}/attendees.csv`).set(ctx.O).expect(200)).text as string;
    const lines = text.replace(/^﻿/, '').split('\r\n');
    const head = lines[0].split(',');
    const line = lines.find((l) => l.startsWith(`"${ticketId.slice(0, 8).toUpperCase()}"`))!;
    const cells = line.slice(1, -1).split('","');
    return cells[head.indexOf('guest_of')];
  };
  const guestRow = async (eventId: string, ticketId: string) => ((await ctx.http.get(`${org(eventId)}/seating/guests`).set(ctx.O).expect(200)).body as any[]).find((r) => r.id === ticketId);
  const named = (h: H, displayName: string | null) => ctx.prisma.user.update({ where: { id: h.user.id }, data: { displayName } });

  it('all three lists name the host by one rule', async () => {
    // A complimentary table: the organizer's name for the guest wins over the guest's profile name
    const guest = await ctx.login();
    await named(guest, 'Real Host');
    const comp = await ctx.compTable(guest.phone);
    const receiver = await ctx.login();
    await send(guest, comp.eventId, comp.places[0], receiver, 'Typed Name');
    expect((await attendeeRow(comp.eventId, comp.places[0])).guestOf).toBe('Daw Mya');
    expect(await csvCell(comp.eventId, comp.places[0])).toBe('Daw Mya');
    expect((await guestRow(comp.eventId, comp.places[0])).hostName).toBe('Daw Mya');
    // the door keeps its own rule: the profile name first
    const qr = ((await ctx.http.get('/v1/me/tickets').set(receiver.h).expect(200)).body as any[]).find((x) => x.id === comp.places[0]).qr as string;
    const door = (await ctx.http.post(`/v1/crew/events/${comp.eventId}/scan`).set(ctx.C).send({ qr }).expect(200)).body;
    expect(door.ticket.hostName).toBe('Real Host');

    // A direct-sale table (a bought ticket has no organizer guest name): the host's profile name
    const T = await ctx.tableEvent();
    await named(T.host, 'Profile Host');
    const g2 = await ctx.login();
    await send(T.host, T.eventId, T.places[0], g2);
    expect((await attendeeRow(T.eventId, T.places[0])).guestOf).toBe('Profile Host');
    expect(await csvCell(T.eventId, T.places[0])).toBe('Profile Host');

    // A host with no name at all: the masked number, in every list
    await named(T.host, null);
    const masked = maskPhone(T.host.user.phone);
    expect(masked).toBeTruthy();
    expect((await attendeeRow(T.eventId, T.places[0])).guestOf).toBe(masked);
    expect(await csvCell(T.eventId, T.places[0])).toBe(masked);
    await ctx.prisma.ticket.update({ where: { id: comp.places[0] }, data: { guestName: null } });
    await named(guest, null);
    const maskedGuest = maskPhone(guest.user.phone);
    expect((await attendeeRow(comp.eventId, comp.places[0])).guestOf).toBe(maskedGuest);
    expect(await csvCell(comp.eventId, comp.places[0])).toBe(maskedGuest);
    expect((await guestRow(comp.eventId, comp.places[0])).hostName).toBe(maskedGuest);
  });

  it('guestOfName is one rule', () => {
    const host = { displayName: 'Profile', phone: '+959123456789' };
    expect(guestOfName({ isComplimentary: true, guestName: 'Typed' }, host)).toBe('Typed');
    expect(guestOfName({ isComplimentary: false, guestName: 'Typed' }, host)).toBe('Profile');
    expect(guestOfName({ isComplimentary: true, guestName: null }, host)).toBe('Profile');
    expect(guestOfName({ isComplimentary: true, guestName: null }, { displayName: null, phone: host.phone })).toBe(maskPhone(host.phone));
    expect(guestOfName({ isComplimentary: false, guestName: null }, { displayName: null, phone: null })).toBe('');
  });
});
