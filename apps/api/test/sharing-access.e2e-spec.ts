/**
 * Table ticket sharing: the rest of the server treats "host or holder" correctly — ticket limits count a sent place
 * for its host, every "has a ticket" check accepts the host, notices to ticket holders reach hosts once, cancel
 * notices reach every holder and host, and event texts skip accounts a host merely typed in. Real PostgreSQL;
 * assertions only on this suite's own rows. Skipped when DATABASE_URL is not set.
 */
import { normalizeMyanmarPhone } from '../src/modules/auth/phone';
import { SmsService } from '../src/modules/notifications/sms.service';
import { bootSharing, type H, type SharingCtx } from './sharing-fixture';
import { uniquePhone } from './unique-phone';

const run = process.env.DATABASE_URL ? describe : describe.skip;
jest.setTimeout(180_000);

run('Sharing: hosts keep their access', () => {
  let ctx: SharingCtx;
  const texts: { phone: string; text: string; purpose: string }[] = [];
  beforeAll(async () => {
    ctx = await bootSharing();
    // SMS "enabled", sends recorded (never a real send)
    const sms = ctx.app.get(SmsService);
    jest.spyOn(sms, 'settingsConfig').mockResolvedValue({ provider: 'smspoh', apiKey: 'k', apiSecret: 's', senderId: 'E360', enabled: true, testMode: true, otpTemplate: '{code}', waitlistSms: true });
    jest.spyOn(sms, 'send').mockImplementation(async (phone: string, text: string, purpose: string) => {
      texts.push({ phone, text, purpose });
      return { messageId: 'm', status: 'Accepted', network: 'MPT' };
    });
  });
  afterAll(async () => {
    await ctx?.notify.idle();
    jest.restoreAllMocks();
    await ctx?.close();
  });

  const places = (eventId: string) => `/v1/me/events/${eventId}/places`;
  const sendTo = (h: H, eventId: string, list: { ticketId: string; phone: string }[]) => ctx.http.post(`${places(eventId)}/send`).set(h.h).send({ places: list }).expect(200);
  const register = (eventId: string, ttId: string, h: H, quantity: number) => ctx.http.post(`/v1/events/${eventId}/registrations`).set(h.h).send({ ticketTypeId: ttId, quantity });
  const held = (eventId: string, userId: string) =>
    ctx.prisma.ticket.findMany({ where: { holderUserId: userId, hostUserId: null, ticketType: { eventId }, status: 'VALID' }, orderBy: { id: 'asc' } });
  const rows = (userId: string, eventId: string, kind?: string) => ctx.prisma.notification.findMany({ where: { userId, eventId, ...(kind ? { kind } : {}) } });
  const textsTo = (phone: string) => texts.filter((t) => t.purpose === 'notify' && t.phone === normalizeMyanmarPhone(phone));
  const named = async (h: H, name: string) => ctx.prisma.user.update({ where: { id: h.user.id }, data: { displayName: name } });

  it('a sent place counts for the host, not the guest', async () => {
    // Free registration
    const free = await ctx.freeEvent(4);
    const [H1, G1] = [await ctx.login(), await ctx.login()];
    await register(free.eventId, free.ttId, H1, 4).expect(201);
    const mine = await held(free.eventId, H1.user.id);
    await sendTo(H1, free.eventId, mine.slice(0, 2).map((t) => ({ ticketId: t.id, phone: G1.phone })));
    await register(free.eventId, free.ttId, H1, 1).expect(409);
    await register(free.eventId, free.ttId, G1, 4).expect(201);

    // Paid checkout (ownedOrPending) and the waiting list
    const paid = await ctx.paidEvent();
    await ctx.prisma.ticketType.update({ where: { id: paid.ttId }, data: { maxPerOrder: 4 } });
    const [H2, G2, G3] = [await ctx.login(), await ctx.login(), await ctx.login()];
    await paid.buy(H2, 4);
    const bought = await held(paid.eventId, H2.user.id);
    await sendTo(H2, paid.eventId, [
      { ticketId: bought[0].id, phone: G2.phone },
      { ticketId: bought[1].id, phone: G3.phone },
    ]);
    const order = (h: H, quantity: number) => ctx.http.post(`/v1/events/${paid.eventId}/orders`).set(h.h).send({ items: [{ ticketTypeId: paid.ttId, quantity }] });
    await order(H2, 1).expect(409);
    await order(G3, 4).expect(201);

    // Sold out: the line counts the places H2 sent for H2 only
    const c = await ctx.prisma.ticketType.findUniqueOrThrow({ where: { id: paid.ttId } });
    await ctx.prisma.ticketType.update({ where: { id: paid.ttId }, data: { quota: c.sold + c.held + c.offered } });
    const join = (h: H) => ctx.http.post(`/v1/ticket-types/${paid.ttId}/waitlist`).set(h.h).send({ quantity: 1 });
    const r = await join(H2).expect(409);
    expect(r.body.reasonCode).toBe('LIMIT');
    await join(G2).expect(201);
  });

  /** A free event with community on and a live channel; H registers 2 and sends both to G. */
  async function everyPlaceSent() {
    const ev = await ctx.freeEvent(4);
    await ctx.prisma.event.update({ where: { id: ev.eventId }, data: { community: true, conferenceGuide: true } });
    const [H, G] = [await ctx.login(), await ctx.login()];
    await register(ev.eventId, ev.ttId, H, 2).expect(201);
    const mine = await held(ev.eventId, H.user.id);
    await sendTo(H, ev.eventId, mine.map((t) => ({ ticketId: t.id, phone: G.phone })));
    expect(await held(ev.eventId, H.user.id)).toHaveLength(0);
    const e = await ctx.prisma.event.findUniqueOrThrow({ where: { id: ev.eventId } });
    const session = await ctx.prisma.eventSession.create({ data: { eventId: ev.eventId, title: 'Main', startsAt: e.startsAt, endsAt: e.endsAt } });
    const ch = await ctx.prisma.liveChannel.create({ data: { sessionId: session.id, eventId: ev.eventId, ingestKey: `sh-${ctx.tag}-${uniquePhone()}`, streamKeyHash: 'x', status: 'LIVE' } });
    return { ...ev, H, G, channelId: ch.id };
  }
  async function expectAccess(h: H, eventId: string, channelId: string) {
    await ctx.http.get(`/v1/me/events/${eventId}/info`).set(h.h).expect(200);
    await ctx.http.get(`/v1/me/events/${eventId}/announcements`).set(h.h).expect(200);
    await ctx.http.get(`/v1/me/events/${eventId}/community`).set(h.h).expect(200);
    const l = await ctx.http.get('/v1/me/listings').set(h.h).expect(200);
    expect((l.body.items as { eventId: string }[]).map((i) => i.eventId)).toContain(eventId);
    await ctx.http.post(`/v1/watch/live/${channelId}/token`).set(h.h).expect(201);
  }

  it('a host with every place sent keeps guide info, announcements, community and live stream', async () => {
    const ev = await everyPlaceSent();
    try {
      await expectAccess(ev.H, ev.eventId, ev.channelId);
      // someone with no place at all still has none
      const X = await ctx.login();
      await ctx.http.get(`/v1/me/events/${ev.eventId}/info`).set(X.h).expect(403);
      await ctx.http.post(`/v1/watch/live/${ev.channelId}/token`).set(X.h).expect(403);
    } finally {
      await ctx.prisma.liveChannel.update({ where: { id: ev.channelId }, data: { status: 'ENDED' } });
    }
  });

  it('the guest has access too', async () => {
    const ev = await everyPlaceSent();
    try {
      await expectAccess(ev.G, ev.eventId, ev.channelId);
    } finally {
      await ctx.prisma.liveChannel.update({ where: { id: ev.channelId }, data: { status: 'ENDED' } });
    }
  });

  it('a host stays listed while hosting', async () => {
    const paid = await ctx.paidEvent();
    await ctx.prisma.event.update({
      where: { id: paid.eventId },
      data: { community: true, needsLeads: true, attendeeListMode: 'DEFAULT_LISTED', attendeeListDefaultSince: new Date(Date.now() - 60_000) },
    });
    const [H, G, V] = [await ctx.login(), await ctx.login(), await ctx.login()];
    await named(H, 'Host Listed');
    await named(G, 'Guest Named');
    await named(V, 'Viewer Person');
    const orderId = await paid.buy(H, 2);
    await paid.buy(V, 1);
    const base = `/v1/me/events/${paid.eventId}`;
    await ctx.http.put(`${base}/listing`).set(H.h).send({ listed: true }).expect(200);
    const post = await ctx.http.post(`${base}/posts`).set(H.h).send({ kind: 'NEED', body: 'Looking for a printer' }).expect(201);
    const people = async () => ((await ctx.http.get(`${base}/attendees`).set(V.h).expect(200)).body.items as { userId: string }[]).map((p) => p.userId);
    const posts = async () => ((await ctx.http.get(`${base}/posts`).set(V.h).expect(200)).body.items as { id: string }[]).map((p) => p.id);
    expect(await people()).toContain(H.user.id);

    const mine = await held(paid.eventId, H.user.id);
    await sendTo(H, paid.eventId, mine.map((t) => ({ ticketId: t.id, phone: G.phone })));
    expect(await people()).toContain(H.user.id);
    expect(await posts()).toContain(post.body.id);
    // Being a guest never lists anyone by itself (no listing row, not on the list), even on a listed-by-default event
    expect(await people()).not.toContain(G.user.id);
    expect(await ctx.prisma.eventAttendeeListing.count({ where: { eventId: paid.eventId, userId: G.user.id } })).toBe(0);

    for (const t of mine) await ctx.http.post(`${places(paid.eventId)}/${t.id}/take-back`).set(H.h).expect(200);
    await ctx.http.post(`/v1/admin/finance/orders/${orderId}/refund`).set(ctx.A).send({ reason: 'Asked for a refund' }).expect(200);
    expect(await people()).not.toContain(H.user.id);
    expect(await posts()).not.toContain(post.body.id);
  });

  it('a leftover listing does not list someone a host sent a place to', async () => {
    const paid = await ctx.paidEvent();
    await ctx.prisma.event.update({ where: { id: paid.eventId }, data: { community: true, needsLeads: true } });
    const [H, G, V] = [await ctx.login(), await ctx.login(), await ctx.login()];
    await named(H, 'Host Person');
    await named(G, 'Earlier Buyer');
    await named(V, 'Viewer Person');
    const base = `/v1/me/events/${paid.eventId}`;
    await paid.buy(H, 2);
    await paid.buy(V, 1);
    // G once had a ticket here and joined the list; the ticket was refunded since (the listing row stays LISTED)
    const gOrder = await paid.buy(G, 1);
    await ctx.http.put(`${base}/listing`).set(G.h).send({ listed: true }).expect(200);
    await ctx.http.put(`${base}/listing`).set(V.h).send({ listed: true }).expect(200);
    await ctx.http.put(`${base}/listing`).set(H.h).send({ listed: true }).expect(200);
    await ctx.http.post(`/v1/admin/finance/orders/${gOrder}/refund`).set(ctx.A).send({ reason: 'Asked for a refund' }).expect(200);
    const people = async () => ((await ctx.http.get(`${base}/attendees`).set(V.h).expect(200)).body.items as { userId: string }[]).map((p) => p.userId);
    expect(await people()).not.toContain(G.user.id);
    expect((await ctx.prisma.eventAttendeeListing.findUniqueOrThrow({ where: { eventId_userId: { eventId: paid.eventId, userId: G.user.id } } })).state).toBe('LISTED');

    // A host sends G's number a place: G's real name does not come back on the list
    const mine = await held(paid.eventId, H.user.id);
    await sendTo(H, paid.eventId, [{ ticketId: mine[0].id, phone: G.phone }]);
    const now = await people();
    expect(now).not.toContain(G.user.id);
    // People with a ticket of their own, and hosts, are listed as before
    expect(now).toEqual(expect.arrayContaining([H.user.id, V.user.id]));
    // Taken back and sent again: still not listed
    await ctx.http.post(`${places(paid.eventId)}/${mine[0].id}/take-back`).set(H.h).expect(200);
    await sendTo(H, paid.eventId, [{ ticketId: mine[0].id, phone: G.phone }]);
    expect(await people()).not.toContain(G.user.id);

    // G joins the list after getting the place: listed
    await ctx.http.put(`${base}/listing`).set(G.h).send({ listed: true }).expect(200);
    expect(await people()).toContain(G.user.id);

    // A person with a ticket of their own whose listing is older than a place sent to them: listed as before
    await sendTo(H, paid.eventId, [{ ticketId: mine[1].id, phone: V.phone }]);
    expect(await people()).toContain(V.user.id);
  });

  it('notices reach hosts once', async () => {
    const ev = await ctx.freeEvent(4);
    const [Ha, Hb, G1, G2] = [await ctx.login(), await ctx.login(), await ctx.login(), await ctx.login()];
    await register(ev.eventId, ev.ttId, Ha, 2).expect(201);
    await register(ev.eventId, ev.ttId, Hb, 2).expect(201);
    const a = await held(ev.eventId, Ha.user.id);
    const b = await held(ev.eventId, Hb.user.id);
    await sendTo(Ha, ev.eventId, a.map((t) => ({ ticketId: t.id, phone: G1.phone }))); // Ha: every place sent
    await sendTo(Hb, ev.eventId, [{ ticketId: b[0].id, phone: G2.phone }]); // Hb: hosts one, holds one
    expect((await ctx.notify.holders(ev.eventId)).sort()).toEqual([Ha, Hb, G1, G2].map((x) => x.user.id).sort());

    const e = await ctx.prisma.event.findUniqueOrThrow({ where: { id: ev.eventId } });
    await ctx.notify.eventChanged({ id: e.id, title: e.title, titleMy: e.titleMy, startsAt: e.startsAt, venue: null });
    await ctx.notify.idle();
    for (const x of [Ha, Hb, G1, G2]) expect(await rows(x.user.id, ev.eventId, 'event_changed')).toHaveLength(1);

    const an = await ctx.http
      .post(`/v1/organizations/${ctx.orgId}/events/${ev.eventId}/announcements`)
      .set(ctx.O)
      .send({ title: 'Doors at six', body: 'Doors open at six.' })
      .expect(201);
    expect(an.body.recipients).toBe(4);
    await ctx.notify.idle();
    for (const x of [Ha, Hb, G1, G2]) expect(await rows(x.user.id, ev.eventId, 'announcement')).toHaveLength(1);
  });

  it('event texts skip typed-in accounts never signed in', async () => {
    const ev = await ctx.freeEvent(4);
    const H = await ctx.login();
    const Gs = await ctx.login(); // signed in
    const freshPhone = uniquePhone(); // an account only because H typed the number
    const transferPhone = uniquePhone(); // an ordinary transfer to someone never signed in
    await register(ev.eventId, ev.ttId, H, 4).expect(201);
    const mine = await held(ev.eventId, H.user.id);
    await sendTo(H, ev.eventId, [
      { ticketId: mine[0].id, phone: freshPhone },
      { ticketId: mine[1].id, phone: Gs.phone },
    ]);
    await ctx.http.post(`/v1/me/tickets/${mine[2].id}/transfer`).set(H.h).send({ phone: transferPhone }).expect(200);
    const fresh = await ctx.prisma.user.findFirstOrThrow({ where: { phone: normalizeMyanmarPhone(freshPhone)! } });
    const moved = await ctx.prisma.user.findFirstOrThrow({ where: { phone: normalizeMyanmarPhone(transferPhone)! } });
    expect(await ctx.prisma.refreshToken.count({ where: { userId: { in: [fresh.id, moved.id] } } })).toBe(0);

    const audience = await ctx.notify.holderAudience(ev.eventId);
    expect([...audience.ids].sort()).toEqual([H.user.id, Gs.user.id, fresh.id, moved.id].sort());
    expect([...audience.textIds].sort()).toEqual([H.user.id, Gs.user.id, moved.id].sort());

    const e = await ctx.prisma.event.findUniqueOrThrow({ where: { id: ev.eventId } });
    await ctx.notify.eventChanged({ id: e.id, title: e.title, titleMy: e.titleMy, startsAt: e.startsAt, venue: null });
    await ctx.notify.idle();
    for (const id of [H.user.id, Gs.user.id, fresh.id, moved.id]) expect(await rows(id, ev.eventId, 'event_changed')).toHaveLength(1);
    expect(textsTo(freshPhone)).toHaveLength(0);
    expect(textsTo(Gs.phone)).toHaveLength(1);
    expect(textsTo(H.phone)).toHaveLength(1);
    expect(textsTo(transferPhone)).toHaveLength(1);
  });

  it('a place sent and then given away fully to a typed-in number gets no event text; a transfer receiver still does', async () => {
    const ev = await ctx.freeEvent(4);
    const H = await ctx.login();
    const releasedPhone = uniquePhone(); // typed in by H, never signed in; the place later given away fully
    const transferPhone = uniquePhone(); // an ordinary transfer to someone never signed in
    await register(ev.eventId, ev.ttId, H, 2).expect(201);
    const mine = await held(ev.eventId, H.user.id);
    await sendTo(H, ev.eventId, [{ ticketId: mine[0].id, phone: releasedPhone }]);
    await ctx.http.post(`${places(ev.eventId)}/${mine[0].id}/release`).set(H.h).expect(200);
    await ctx.http.post(`/v1/me/tickets/${mine[1].id}/transfer`).set(H.h).send({ phone: transferPhone }).expect(200);
    const released = await ctx.prisma.user.findFirstOrThrow({ where: { phone: normalizeMyanmarPhone(releasedPhone)! } });
    const moved = await ctx.prisma.user.findFirstOrThrow({ where: { phone: normalizeMyanmarPhone(transferPhone)! } });
    expect(await ctx.prisma.ticket.findUniqueOrThrow({ where: { id: mine[0].id } })).toMatchObject({ holderUserId: released.id, hostUserId: null });

    const audience = await ctx.notify.holderAudience(ev.eventId);
    expect([...audience.ids].sort()).toEqual([released.id, moved.id].sort());
    expect(audience.textIds).toEqual([moved.id]);
    expect(await ctx.notify.holders(ev.eventId)).toEqual(audience.ids);

    const e = await ctx.prisma.event.findUniqueOrThrow({ where: { id: ev.eventId } });
    await ctx.notify.eventCancelled({ id: e.id, title: e.title, titleMy: e.titleMy, startsAt: e.startsAt });
    await ctx.notify.idle();
    for (const id of [released.id, moved.id]) expect(await rows(id, ev.eventId, 'event_cancelled')).toHaveLength(1);
    expect(textsTo(releasedPhone)).toHaveLength(0);
    expect(textsTo(transferPhone)).toHaveLength(1);
  });

  it('a guest whose place is taken back stops watching; a guest with another place and the host keep watching', async () => {
    const ev = await everyPlaceSent(); // H sent both places to G
    const [A, B] = [await ctx.login(), await ctx.login()];
    try {
      await register(ev.eventId, ev.ttId, ev.H, 2).expect(201);
      const more = await held(ev.eventId, ev.H.user.id);
      await sendTo(ev.H, ev.eventId, [
        { ticketId: more[0].id, phone: A.phone },
        { ticketId: more[1].id, phone: B.phone },
      ]);
      await register(ev.eventId, ev.ttId, B, 1).expect(201); // B also holds a place of their own
      const watch = async (h: H) => (await ctx.http.post(`/v1/watch/live/${ev.channelId}/token`).set(h.h).expect(201)).body as { url: string; sessionId: string };
      const beat = (h: H, sessionId: string) => ctx.http.post(`/v1/watch/sessions/${sessionId}/heartbeat`).set(h.h);
      const [a, b, host] = [await watch(A), await watch(B), await watch(ev.H)];
      await beat(A, a.sessionId).expect(200);

      await ctx.http.post(`${places(ev.eventId)}/${more[0].id}/take-back`).set(ev.H.h).expect(200);
      await ctx.http.post(`${places(ev.eventId)}/${more[1].id}/send-to`).set(ev.H.h).send({ phone: uniquePhone() }).expect(200);

      // A: no place left — the session ends now, as for anyone without a ticket
      expect((await ctx.prisma.playbackSession.findUniqueOrThrow({ where: { id: a.sessionId } })).revokedAt).not.toBeNull();
      await beat(A, a.sessionId).expect(403);
      await ctx.http.get(new URL(a.url).pathname).expect(403);
      await ctx.http.post(`/v1/watch/live/${ev.channelId}/token`).set(A.h).expect(403);
      // B still holds a place of their own; the host still hosts places
      await beat(B, b.sessionId).expect(200);
      await beat(ev.H, host.sessionId).expect(200);
      expect((await ctx.prisma.playbackSession.findUniqueOrThrow({ where: { id: host.sessionId } })).revokedAt).toBeNull();
      // another device taking over still answers 409, not 403
      await watch(B);
      await beat(B, b.sessionId).expect(409);
    } finally {
      await ctx.prisma.liveChannel.update({ where: { id: ev.channelId }, data: { status: 'ENDED' } });
    }
  });

  it('a refund ends the watch sessions of everyone left without a place', async () => {
    const paid = await ctx.paidEvent();
    const e = await ctx.prisma.event.findUniqueOrThrow({ where: { id: paid.eventId } });
    const session = await ctx.prisma.eventSession.create({ data: { eventId: paid.eventId, title: 'Main', startsAt: e.startsAt, endsAt: e.endsAt } });
    const ch = await ctx.prisma.liveChannel.create({ data: { sessionId: session.id, eventId: paid.eventId, ingestKey: `sh-${ctx.tag}-${uniquePhone()}`, streamKeyHash: 'x', status: 'LIVE' } });
    try {
      const [H, G] = [await ctx.login(), await ctx.login()];
      const orderId = await paid.buy(H, 2);
      const mine = await held(paid.eventId, H.user.id);
      await sendTo(H, paid.eventId, [{ ticketId: mine[0].id, phone: G.phone }]);
      const watch = async (h: H) => (await ctx.http.post(`/v1/watch/live/${ch.id}/token`).set(h.h).expect(201)).body.sessionId as string;
      const [g, h] = [await watch(G), await watch(H)];
      await ctx.http.post(`/v1/admin/finance/orders/${orderId}/refund`).set(ctx.A).send({ reason: 'Asked for a refund' }).expect(200);
      await ctx.http.post(`/v1/watch/sessions/${g}/heartbeat`).set(G.h).expect(403);
      await ctx.http.post(`/v1/watch/sessions/${h}/heartbeat`).set(H.h).expect(403);
    } finally {
      await ctx.prisma.liveChannel.update({ where: { id: ch.id }, data: { status: 'ENDED' } });
    }
  });

  it('a refund tells every holder and host', async () => {
    const paid = await ctx.paidEvent();
    const [H, G1, G2, G3] = [await ctx.login(), await ctx.login(), await ctx.login(), await ctx.login()];
    const orderId = await paid.buy(H, 4);
    const mine = await held(paid.eventId, H.user.id);
    await sendTo(H, paid.eventId, [G1, G2, G3].map((g, i) => ({ ticketId: mine[i].id, phone: g.phone })));
    await ctx.http.post(`/v1/admin/finance/orders/${orderId}/refund`).set(ctx.A).send({ reason: 'Asked for a refund' }).expect(200);
    await ctx.notify.idle();
    for (const g of [G1, G2, G3]) {
      const r = await rows(g.user.id, paid.eventId, 'ticket_cancelled');
      expect(r).toHaveLength(1);
      expect(r[0]).toMatchObject({ link: '/tickets', audience: 'attendee' });
      expect(r[0].body).toContain('refunded');
      expect(textsTo(g.phone)).toHaveLength(0);
    }
    expect(await rows(H.user.id, paid.eventId, 'ticket_cancelled')).toHaveLength(0);
    const refunded = await rows(H.user.id, paid.eventId, 'order_refunded');
    expect(refunded).toHaveLength(1);
    // the host is told what happened to the places they sent (they stopped working), in both languages
    expect(refunded[0].body).toContain('Places you sent to guests from this order are no longer valid.');
    expect(refunded[0].bodyMy).toContain('ဧည့်သည်များထံ ပေးပို့ထားသော');
    expect(textsTo(H.phone)).toHaveLength(0);
    // the guest's own notice is unchanged
    expect(await rows(G1.user.id, paid.eventId, 'ticket_cancelled')).toMatchObject([{ body: expect.not.stringContaining('Places you sent') }]);
  });

  it('a refund of an order with no places sent says nothing about sent places', async () => {
    const paid = await ctx.paidEvent();
    const H = await ctx.login();
    const orderId = await paid.buy(H, 2);
    await ctx.http.post(`/v1/admin/finance/orders/${orderId}/refund`).set(ctx.A).send({ reason: 'Asked for a refund' }).expect(200);
    await ctx.notify.idle();
    const r = await rows(H.user.id, paid.eventId, 'order_refunded');
    expect(r).toHaveLength(1);
    expect(r[0].body).not.toContain('sent');
    expect(r[0].bodyMy).not.toContain('ဧည့်သည်များထံ');
  });

  it('a direct-sale cancel tells hosts too', async () => {
    const t = await ctx.tableEvent();
    const [G1, G2] = [await ctx.login(), await ctx.login()];
    // every place sent: the host holds none of the sale's tickets
    await sendTo(t.host, t.eventId, t.places.map((ticketId, i) => ({ ticketId, phone: i % 2 ? G2.phone : G1.phone })));
    const { orderId } = await ctx.prisma.ticket.findUniqueOrThrow({ where: { id: t.places[0] } });
    await ctx.http.post(`/v1/organizations/${ctx.orgId}/events/${t.eventId}/seating/direct-sales/${orderId}/cancel`).set(ctx.O).send({ outcome: 'ON_SALE' }).expect(200);
    await ctx.notify.idle();
    for (const x of [t.host, G1, G2]) {
      expect(await rows(x.user.id, t.eventId, 'ticket_cancelled')).toHaveLength(1);
      expect(textsTo(x.phone)).toHaveLength(0);
    }
  });

  it('removing a guest ticket tells its holder and host', async () => {
    const G0 = await ctx.login();
    const comp = await ctx.compTable(G0.phone);
    const G1 = await ctx.login();
    await sendTo(G0, comp.eventId, [{ ticketId: comp.places[0], phone: G1.phone }]);
    await ctx.http.post(`/v1/organizations/${ctx.orgId}/events/${comp.eventId}/seating/comps/${comp.places[0]}/revoke`).set(ctx.O).send({ wholeTable: true }).expect(200);
    await ctx.notify.idle();
    for (const x of [G0, G1]) {
      const r = await rows(x.user.id, comp.eventId, 'ticket_cancelled');
      expect(r).toHaveLength(1);
      expect(textsTo(x.phone)).toHaveLength(0);
    }
  });
});
