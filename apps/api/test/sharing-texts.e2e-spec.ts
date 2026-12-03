/**
 * Table ticket sharing: the one optional text to a guest, only when the host asks (`alsoText`), within the admin's
 * "texts per place" and 30 a day per host, never to a guest who gets the push, never on take-back or release; and
 * the admin setting. Real PostgreSQL; SMS and push are faked (no real text, no real push); assertions only on this
 * suite's own rows. Skipped when DATABASE_URL is not set.
 */
import { generateKeyPairSync } from 'crypto';
import { normalizeMyanmarPhone } from '../src/modules/auth/phone';
import { countToday } from '../src/modules/community/daily-limit';
import { FcmClient } from '../src/modules/notifications/fcm';
import { PushSettingsService, SettingsService, type SmsConfig } from '../src/modules/notifications/settings.service';
import { loggedSmsNumber, SmsService } from '../src/modules/notifications/sms.service';
import { DAILY_TEXTS_PER_NUMBER, PLATFORM_DAILY_PLACE_TEXTS, PLATFORM_TEXTS_KEY } from '../src/modules/tickets/hosting';
import { appUrl } from '../src/modules/tickets/place-texts';
import { bootSharing, type H, type SharingCtx } from './sharing-fixture';
import { uniquePhone } from './unique-phone';

const run = process.env.DATABASE_URL ? describe : describe.skip;
jest.setTimeout(180_000);

const { privateKey } = generateKeyPairSync('rsa', { modulusLength: 2048, privateKeyEncoding: { type: 'pkcs8', format: 'pem' }, publicKeyEncoding: { type: 'spki', format: 'pem' } });

run('Sharing: texts', () => {
  let ctx: SharingCtx;
  let sms: SmsService;
  const texts: { phone: string; text: string; purpose: string }[] = [];
  const pushed: string[] = [];
  const BASE: SmsConfig = { provider: 'smspoh', apiKey: 'k', apiSecret: 's', senderId: 'E360', enabled: true, testMode: true, otpTemplate: '{code}', waitlistSms: true, sharePlaceTexts: 2 };
  /** What `SmsService.settingsConfig` answers (null: SMS not configured). */
  let smsCfg: SmsConfig | null = { ...BASE };
  let pushOn = true;
  /** Let `send` run for real (against a faked SMSPoh) instead of only recording. */
  let realSend = false;
  let providerFails = false;
  const realFetch = global.fetch;

  beforeAll(async () => {
    ctx = await bootSharing();
    sms = ctx.app.get(SmsService);
    const original = sms.send.bind(sms);
    jest.spyOn(sms, 'settingsConfig').mockImplementation(async () => (smsCfg ? { ...smsCfg } : null));
    jest.spyOn(sms, 'balance').mockResolvedValue(null);
    jest.spyOn(sms, 'send').mockImplementation(async (phone: string, text: string, purpose: 'otp' | 'test' | 'notify', c?: SmsConfig) => {
      texts.push({ phone, text, purpose });
      if (realSend) return original(phone, text, purpose, c);
      return { messageId: 'm', status: 'Accepted', network: 'MPT' };
    });
    jest.spyOn(global, 'fetch').mockImplementation(async (input: any, init?: any) => {
      const url = String(input);
      if (!url.startsWith('https://v3.smspoh.com/')) return realFetch(input, init);
      if (providerFails) return new Response(JSON.stringify({ message: 'Provider is down' }), { status: 500 });
      return new Response(JSON.stringify({ messages: [{ messageId: 'MSG-T', status: 'Accepted', network: 'MPT' }] }), { status: 201 });
    });
    // Push "configured" (switched on or off per test) without touching shared settings rows; Firebase faked
    jest.spyOn(ctx.app.get(PushSettingsService), 'config').mockImplementation(async () => ({ projectId: 'p', clientEmail: 'x@p.iam.gserviceaccount.com', privateKey, enabled: pushOn }));
    ctx.notify.fcm = new FcmClient(async (url: string, init: any) => {
      if (url.includes('oauth2')) return { status: 200, text: async () => '{"access_token":"at","expires_in":3600}' };
      pushed.push(JSON.parse(init.body).message.token);
      return { status: 200, text: async () => '{}' };
    });
  });
  /**
   * The platform-wide count of these texts: this suite counts under a key of its own (`NotifyService.placeTextsKey`),
   * so the real counter row is never read, changed or deleted here.
   */
  let platformKey = '';
  const setPlatformCount = async (n: number) => {
    await ctx.prisma.$executeRaw`DELETE FROM community_daily_counters WHERE key = ${platformKey}`;
    if (n > 0) await countToday(ctx.prisma, platformKey, n);
  };
  beforeAll(async () => {
    platformKey = `${PLATFORM_TEXTS_KEY}:test:${ctx.tag}`;
    ctx.notify.placeTextsKey = platformKey;
  });
  afterEach(() => {
    smsCfg = { ...BASE };
    pushOn = true;
    realSend = false;
    providerFails = false;
  });
  afterAll(async () => {
    await ctx?.notify.idle();
    // only this suite's own counter row; the real platform counter is never touched
    if (ctx) await ctx.prisma.$executeRaw`DELETE FROM community_daily_counters WHERE key = ${platformKey}`;
    jest.restoreAllMocks();
    await ctx?.close();
  });

  const places = (eventId: string) => `/v1/me/events/${eventId}/places`;
  type Place = { ticketId: string; phone: string; name?: string };
  const send = async (h: H, eventId: string, list: Place[], alsoText?: boolean) => {
    const r = await ctx.http.post(`${places(eventId)}/send`).set(h.h).send({ places: list, ...(alsoText === undefined ? {} : { alsoText }) });
    await ctx.notify.idle();
    return r;
  };
  const act = async (h: H, eventId: string, ticketId: string, what: 'take-back' | 'send-to' | 'release', body: object = {}) => {
    const r = await ctx.http.post(`${places(eventId)}/${ticketId}/${what}`).set(h.h).send(body);
    await ctx.notify.idle();
    return r;
  };
  const view = async (h: H, eventId: string) => (await ctx.http.get(places(eventId)).set(h.h).expect(200)).body;
  /** Notice texts to this number since `from` (an index into `texts`). */
  const textsTo = (phone: string, from = 0) => texts.slice(from).filter((t) => t.purpose === 'notify' && t.phone === normalizeMyanmarPhone(phone));
  const notifyTexts = (from: number) => texts.slice(from).filter((t) => t.purpose === 'notify');
  const counts = async (ids: string[]) => {
    const rows = await ctx.prisma.ticket.findMany({ where: { id: { in: ids } }, select: { id: true, shareSmsCount: true } });
    return ids.map((id) => rows.find((r) => r.id === id)!.shareSmsCount);
  };
  const todayKey = (h: H) => `place_texts:all:${h.user.id}`;
  const counter = async (key: string) => (await ctx.prisma.$queryRaw<{ count: number }[]>`SELECT count FROM community_daily_counters WHERE key = ${key}`)[0]?.count ?? 0;
  /** A signed-in guest with the buyer app's push (a device with a token), and one without. */
  const withPush = async () => {
    const g = await ctx.login();
    const token = `tok-${ctx.tag}-${uniquePhone()}`;
    await ctx.prisma.device.create({ data: { userId: g.user.id, platform: 'android', appId: 'user_app', pushToken: token } });
    return { ...g, token };
  };
  const named = (h: H, displayName: string) => ctx.prisma.user.update({ where: { id: h.user.id }, data: { displayName } });

  it('no text unless asked', async () => {
    const T = await ctx.tableEvent();
    const GN = await ctx.login();
    const from = texts.length;
    expect((await send(T.host, T.eventId, [{ ticketId: T.places[0], phone: GN.phone }])).status).toBe(200);
    expect((await send(T.host, T.eventId, [{ ticketId: T.places[1], phone: GN.phone }], false)).status).toBe(200);
    expect(notifyTexts(from)).toHaveLength(0);
    expect(await counts(T.places.slice(0, 2))).toEqual([0, 0]);
    expect(await counter(todayKey(T.host))).toBe(0);
    // never to the host's own number: that send is refused before anything happens
    const r = await send(T.host, T.eventId, [{ ticketId: T.places[2], phone: T.host.phone }], true);
    expect(r.status).toBe(400);
    expect(r.body.reasonCode).toBe('OWN_NUMBER');
    // a refused request texts nobody and counts nothing
    const r2 = await send(T.host, T.eventId, [{ ticketId: T.places[0], phone: GN.phone }], true);
    expect(r2.body.reasonCode).toBe('PLACE_NOT_SENDABLE');
    expect(notifyTexts(from)).toHaveLength(0);
    expect(await counts(T.places.slice(0, 3))).toEqual([0, 0, 0]);
    expect(await counter(todayKey(T.host))).toBe(0);
  });

  it('a guest with push gets no text', async () => {
    const T = await ctx.tableEvent();
    // a profile name is free text: it never goes into the text
    await named(T.host, 'claim-prize.xyz Call-09450001234');
    const [GP, GN] = [await withPush(), await ctx.login()];
    const from = texts.length;
    const r = await send(
      T.host,
      T.eventId,
      [
        { ticketId: T.places[0], phone: GP.phone },
        { ticketId: T.places[1], phone: GN.phone },
      ],
      true,
    );
    expect(r.status).toBe(200);
    // the answer says nothing about texts
    expect(r.body).toEqual({ ok: true, places: 2 });
    expect(textsTo(GP.phone, from)).toHaveLength(0);
    expect(pushed).toContain(GP.token);
    const got = textsTo(GN.phone, from);
    expect(got).toHaveLength(1);
    // one generic sentence: never the event's title (a draft's title has not been reviewed)
    const title = (await ctx.prisma.event.findUniqueOrThrow({ where: { id: T.eventId } })).title;
    expect(got[0].text).toBe(`Event 360: You were sent a place. Open: ${appUrl()}/#/tickets`);
    expect(got[0].text).not.toContain(title);
    expect(got[0].text).not.toMatch(/claim|0945/);
    expect(got[0].text).toContain('/#/tickets');
    expect(notifyTexts(from)).toHaveLength(1);
    // both places count as asked
    expect(await counts(T.places.slice(0, 2))).toEqual([1, 1]);
    expect(await counter(todayKey(T.host))).toBe(2);
  });

  it('one text per guest per request, every place counted', async () => {
    const T = await ctx.tableEvent();
    const [GN, typed] = [await ctx.login(), uniquePhone()];
    const from = texts.length;
    await send(
      T.host,
      T.eventId,
      [
        { ticketId: T.places[0], phone: GN.phone },
        { ticketId: T.places[1], phone: GN.phone },
        { ticketId: T.places[2], phone: typed },
        { ticketId: T.places[3], phone: typed },
      ],
      true,
    );
    expect(textsTo(GN.phone, from)).toHaveLength(1);
    // a number nobody has signed in with has no push: texted too
    expect(textsTo(typed, from)).toHaveLength(1);
    expect(textsTo(typed, from)[0].text).toBe(`Event 360: You were sent a place. Open: ${appUrl()}/#/tickets`);
    // whatever the title says (a draft's title has not been reviewed): the same sentence
    await ctx.prisma.event.update({ where: { id: T.eventId }, data: { title: 'Win at claim-prize.xyz', status: 'DRAFT' } });
    const G2 = await ctx.login();
    const mark = texts.length;
    await send(T.host, T.eventId, [{ ticketId: T.places[4], phone: G2.phone }], true);
    expect(textsTo(G2.phone, mark).map((t) => t.text)).toEqual([`Event 360: You were sent a place. Open: ${appUrl()}/#/tickets`]);
    expect(await counts(T.places.slice(0, 4))).toEqual([1, 1, 1, 1]);
    expect(await counter(todayKey(T.host))).toBe(5);
  });

  it('push off: every asked place is texted', async () => {
    pushOn = false;
    const T = await ctx.tableEvent();
    const [GP, GN] = [await withPush(), await ctx.login()];
    const from = texts.length;
    await send(
      T.host,
      T.eventId,
      [
        { ticketId: T.places[0], phone: GP.phone },
        { ticketId: T.places[1], phone: GN.phone },
      ],
      true,
    );
    expect(textsTo(GP.phone, from)).toHaveLength(1);
    expect(textsTo(GN.phone, from)).toHaveLength(1);
    expect(await counts(T.places.slice(0, 2))).toEqual([1, 1]);
  });

  it('texts left is the same whoever has the app', async () => {
    const T = await ctx.tableEvent();
    const [GP, GN] = [await withPush(), await ctx.login()];
    await send(
      T.host,
      T.eventId,
      [
        { ticketId: T.places[0], phone: GP.phone },
        { ticketId: T.places[1], phone: GN.phone },
      ],
      true,
    );
    const v = await view(T.host, T.eventId);
    expect(v.textsPerPlace).toBe(2);
    expect(v.textsLeftToday).toBe(28);
    const by = Object.fromEntries(v.places.map((p: any) => [p.ticketId, p]));
    // texted or not, the two places read the same
    expect(by[T.places[0]]).toMatchObject({ state: 'SENT', textsLeft: 1 });
    expect(by[T.places[1]]).toMatchObject({ state: 'SENT', textsLeft: 1 });
    expect(by[T.places[2]]).toMatchObject({ state: 'NOT_SENT', textsLeft: 2 });
  });

  it('texts stop at the place limit and at 30 a day', async () => {
    const T = await ctx.tableEvent();
    const [G1, G2, G3] = [await ctx.login(), await ctx.login(), await ctx.login()];
    const p = T.places[0];
    const from = texts.length;
    await send(T.host, T.eventId, [{ ticketId: p, phone: G1.phone }], true);
    expect((await act(T.host, T.eventId, p, 'send-to', { phone: G2.phone, alsoText: true })).status).toBe(200);
    expect(textsTo(G1.phone, from)).toHaveLength(1);
    expect(textsTo(G2.phone, from)).toHaveLength(1);
    expect(await counts([p])).toEqual([2]);
    // the third ask for the same place: still 200, no text, the count stays at the limit and today's is not used
    const r = await act(T.host, T.eventId, p, 'send-to', { phone: G3.phone, alsoText: true });
    expect(r.status).toBe(200);
    expect(r.body).toEqual({ ok: true });
    expect(textsTo(G3.phone, from)).toHaveLength(0);
    expect(await counts([p])).toEqual([2]);
    expect(await counter(todayKey(T.host))).toBe(2);
    expect((await view(T.host, T.eventId)).places.find((x: any) => x.ticketId === p).textsLeft).toBe(0);

    // 29 asked today: two more are refused, nothing is sent, changed or made
    const U = await ctx.tableEvent();
    await countToday(ctx.prisma, todayKey(U.host), 29);
    const fresh = uniquePhone();
    const before = await ctx.prisma.ticket.findMany({ where: { id: { in: U.places.slice(0, 2) } }, orderBy: { id: 'asc' } });
    const mark = texts.length;
    const refused = await send(
      U.host,
      U.eventId,
      [
        { ticketId: U.places[0], phone: fresh },
        { ticketId: U.places[1], phone: G1.phone },
      ],
      true,
    );
    expect(refused.status).toBe(429);
    expect(refused.body.reasonCode).toBe('DAILY_TEXTS_LIMIT');
    expect(notifyTexts(mark)).toHaveLength(0);
    expect(await ctx.prisma.user.findFirst({ where: { phone: normalizeMyanmarPhone(fresh)! } })).toBeNull();
    expect(await ctx.prisma.ticket.findMany({ where: { id: { in: U.places.slice(0, 2) } }, orderBy: { id: 'asc' } })).toEqual(before);
    expect(await counter(todayKey(U.host))).toBe(29);
    expect(await counter(`places_sent:all:${U.host.user.id}`)).toBe(0);
    expect((await view(U.host, U.eventId)).textsLeftToday).toBe(1);
    // one more fits; then the day's texts are used up
    await send(U.host, U.eventId, [{ ticketId: U.places[0], phone: fresh }], true).then((x) => expect(x.status).toBe(200));
    expect(textsTo(fresh, mark)).toHaveLength(1);
    expect(await counter(todayKey(U.host))).toBe(30);
    expect((await view(U.host, U.eventId)).textsLeftToday).toBe(0);
    // without a text the host can still send
    await send(U.host, U.eventId, [{ ticketId: U.places[1], phone: G1.phone }]).then((x) => expect(x.status).toBe(200));
  });

  it("a take-back keeps the place's count", async () => {
    const T = await ctx.tableEvent();
    const [G1, G2] = [await ctx.login(), await ctx.login()];
    const p = T.places[0];
    const from = texts.length;
    await send(T.host, T.eventId, [{ ticketId: p, phone: G1.phone }], true);
    expect((await act(T.host, T.eventId, p, 'take-back')).status).toBe(200);
    expect(await counts([p])).toEqual([1]);
    expect((await view(T.host, T.eventId)).places.find((x: any) => x.ticketId === p)).toMatchObject({ state: 'NOT_SENT', textsLeft: 1 });
    // sent again, then on to someone else: the old count goes on (1 -> 2), then the limit holds
    await send(T.host, T.eventId, [{ ticketId: p, phone: G1.phone }], true);
    expect(await counts([p])).toEqual([2]);
    expect(textsTo(G1.phone, from)).toHaveLength(2);
    await act(T.host, T.eventId, p, 'send-to', { phone: G2.phone, alsoText: true });
    expect(textsTo(G2.phone, from)).toHaveLength(0);
    expect(await counts([p])).toEqual([2]);
  });

  it('no text on take-back or release', async () => {
    const T = await ctx.tableEvent();
    const GN = await ctx.login();
    const [p1, p2] = T.places;
    await send(
      T.host,
      T.eventId,
      [
        { ticketId: p1, phone: GN.phone },
        { ticketId: p2, phone: GN.phone },
      ],
      true,
    );
    const from = texts.length;
    expect((await act(T.host, T.eventId, p1, 'take-back')).status).toBe(200);
    expect((await act(T.host, T.eventId, p2, 'release')).status).toBe(200);
    expect(texts.slice(from)).toHaveLength(0);
    expect(await counts([p1, p2])).toEqual([1, 1]);
    expect(await counter(todayKey(T.host))).toBe(2);
  });

  it('setting 0 or SMS off: no text and no count', async () => {
    const offs: [string, () => void][] = [
      ['setting 0', () => (smsCfg = { ...BASE, sharePlaceTexts: 0 })],
      ['not enabled', () => (smsCfg = { ...BASE, enabled: false })],
      ['not configured', () => (smsCfg = null)],
    ];
    for (const [why, off] of offs) {
      off();
      const T = await ctx.tableEvent();
      const GN = await ctx.login();
      const v = await view(T.host, T.eventId);
      expect([why, v.textsPerPlace, v.textsLeftToday]).toEqual([why, 0, 0]);
      expect(v.places.every((x: any) => x.textsLeft === 0)).toBe(true);
      const from = texts.length;
      expect((await send(T.host, T.eventId, [{ ticketId: T.places[0], phone: GN.phone }], true)).status).toBe(200);
      expect(texts.slice(from)).toHaveLength(0);
      expect(await counts([T.places[0]])).toEqual([0]);
      expect(await counter(todayKey(T.host))).toBe(0);
    }
    // a setting saved before this key existed: the default of 2
    smsCfg = { ...BASE };
    delete smsCfg.sharePlaceTexts;
    const T = await ctx.tableEvent();
    expect((await view(T.host, T.eventId)).textsPerPlace).toBe(2);
  });

  it('the admin sets texts per place', async () => {
    const found = await ctx.prisma.platformSetting.findUnique({ where: { key: 'sms' } });
    const url = '/v1/admin/settings/sms';
    try {
      const put = await ctx.http.put(url).set(ctx.A).send({ sharePlaceTexts: 3, apiKey: 'KEY-sharing-test', apiSecret: 'SECRET-sharing', senderId: 'E360', enabled: false }).expect(200);
      expect(put.body.sharePlaceTexts).toBe(3);
      expect((await ctx.http.get(url).set(ctx.A).expect(200)).body.sharePlaceTexts).toBe(3);
      expect((await ctx.app.get(SettingsService).smsConfig())!.sharePlaceTexts).toBe(3);
      const audit = await ctx.prisma.auditLog.findFirst({ where: { actorId: ctx.adminId, action: 'settings.sms.update' }, orderBy: { createdAt: 'desc' } });
      expect(audit!.data).toMatchObject({ sharePlaceTexts: 3 });
      expect((audit!.data as { changed: string[] }).changed).toContain('sharePlaceTexts');
      for (const bad of [4, -1, 1.5, '2', true]) await ctx.http.put(url).set(ctx.A).send({ sharePlaceTexts: bad }).expect(400);
      expect((await ctx.http.get(url).set(ctx.A).expect(200)).body.sharePlaceTexts).toBe(3);
      // a body without the key keeps the value; 0 is allowed
      await ctx.http.put(url).set(ctx.A).send({ waitlistSms: true }).expect(200);
      expect((await ctx.http.get(url).set(ctx.A).expect(200)).body.sharePlaceTexts).toBe(3);
      await ctx.http.put(url).set(ctx.A).send({ sharePlaceTexts: 0 }).expect(200);
      expect((await ctx.http.get(url).set(ctx.A).expect(200)).body.sharePlaceTexts).toBe(0);
      // a stored setting without the key (saved before it existed): 2
      const row = await ctx.prisma.platformSetting.findUniqueOrThrow({ where: { key: 'sms' } });
      const { sharePlaceTexts: _drop, ...rest } = row.value as Record<string, unknown>;
      void _drop;
      await ctx.prisma.platformSetting.update({ where: { key: 'sms' }, data: { value: rest as object } });
      expect((await ctx.http.get(url).set(ctx.A).expect(200)).body.sharePlaceTexts).toBe(2);
      expect((await ctx.app.get(SettingsService).smsConfig())!.sharePlaceTexts).toBe(2);
      // not an admin
      const X = await ctx.login();
      await ctx.http.get(url).set(X.h).expect(403);
      await ctx.http.put(url).set(X.h).send({ sharePlaceTexts: 1 }).expect(403);
      await ctx.http.put(url).set(ctx.O).send({ sharePlaceTexts: 1 }).expect(403);
      expect((await ctx.http.get(url).set(ctx.A).expect(200)).body.sharePlaceTexts).toBe(2);
    } finally {
      if (found) await ctx.prisma.platformSetting.update({ where: { key: 'sms' }, data: { value: found.value as object, updatedById: found.updatedById } });
      else await ctx.prisma.platformSetting.deleteMany({ where: { key: 'sms' } });
    }
  });

  it('texts are logged masked', async () => {
    realSend = true;
    const T = await ctx.tableEvent();
    const [G1, G2] = [await ctx.login(), await ctx.login()];
    const since = new Date(Date.now() - 1000);
    await send(T.host, T.eventId, [{ ticketId: T.places[0], phone: G1.phone }], true).then((r) => expect(r.status).toBe(200));
    const logs = await ctx.prisma.smsLog.findMany({ where: { to: loggedSmsNumber(G1.user.phone!), createdAt: { gte: since } } });
    expect(logs).toHaveLength(1);
    expect(logs[0]).toMatchObject({ purpose: 'notify', status: 'accepted', to: loggedSmsNumber(G1.user.phone!) });
    expect(Object.keys(logs[0]).sort()).toEqual(['createdAt', 'error', 'id', 'provider', 'providerMessageId', 'purpose', 'status', 'testMode', 'to']);
    expect(JSON.stringify(logs[0])).not.toContain(G1.user.phone!.slice(-7));
    // the provider failing does not fail the send; the failure is logged the same way
    providerFails = true;
    const r = await send(T.host, T.eventId, [{ ticketId: T.places[1], phone: G2.phone }], true);
    expect(r.status).toBe(200);
    expect(r.body).toEqual({ ok: true, places: 1 });
    const failed = await ctx.prisma.smsLog.findMany({ where: { to: loggedSmsNumber(G2.user.phone!), createdAt: { gte: since } } });
    expect(failed).toHaveLength(1);
    expect(failed[0]).toMatchObject({ purpose: 'notify', status: 'failed' });
    expect(failed[0].error).not.toContain('Event 360:');
    expect(await counts(T.places.slice(0, 2))).toEqual([1, 1]);
  });

  it('at most 2 texts a day to one number, across hosts; the host cannot tell', async () => {
    const [A, B, C] = [await ctx.tableEvent(), await ctx.tableEvent(), await ctx.tableEvent()];
    const G = await ctx.login();
    const from = texts.length;
    await send(A.host, A.eventId, [{ ticketId: A.places[0], phone: G.phone }], true);
    await send(B.host, B.eventId, [{ ticketId: B.places[0], phone: G.phone }], true);
    expect(textsTo(G.phone, from)).toHaveLength(DAILY_TEXTS_PER_NUMBER);
    // a third host asks: the same answer, the same counts and texts left as any ask; no text goes out
    const r = await send(
      C.host,
      C.eventId,
      [
        { ticketId: C.places[0], phone: G.phone },
        { ticketId: C.places[1], phone: G.phone },
      ],
      true,
    );
    expect(r.status).toBe(200);
    expect(r.body).toEqual({ ok: true, places: 2 });
    expect(textsTo(G.phone, from)).toHaveLength(2);
    expect(await counts(C.places.slice(0, 2))).toEqual([1, 1]);
    expect(await counter(todayKey(C.host))).toBe(2);
    const v = await view(C.host, C.eventId);
    expect(v.places.filter((p: any) => p.state === 'SENT').map((p: any) => p.textsLeft)).toEqual([1, 1]);
    expect(v.textsLeftToday).toBe(28);
    // counted per request asked, whether or not it was sent
    expect(await counter(`place_texts_to:all:${G.user.id}`)).toBe(3);
  });

  it('the text goes only to the guest it was asked for', async () => {
    const T = await ctx.tableEvent();
    const [G1, G2] = [await ctx.login(), await ctx.login()];
    const p = T.places[0];
    // hold the background step until the place has moved on
    const held: Parameters<typeof ctx.notify.placeTexts>[0][] = [];
    const spy = jest.spyOn(ctx.notify, 'placeTexts').mockImplementationOnce((asked) => {
      held.push(asked);
      return Promise.resolve();
    });
    const from = texts.length;
    await send(T.host, T.eventId, [{ ticketId: p, phone: G1.phone }], true);
    expect(held).toEqual([[{ ticketId: p, guestId: G1.user.id }]]);
    expect((await act(T.host, T.eventId, p, 'send-to', { phone: G2.phone })).status).toBe(200);
    spy.mockRestore();
    await ctx.notify.placeTexts(held[0]);
    await ctx.notify.idle();
    expect(textsTo(G1.phone, from)).toHaveLength(0);
    expect(textsTo(G2.phone, from)).toHaveLength(0);
    // taken back and sent to the same guest again: that is still the guest it was asked for
    await ctx.notify.placeTexts([{ ticketId: p, guestId: G2.user.id }]);
    await ctx.notify.idle();
    expect(textsTo(G2.phone, from)).toHaveLength(1);
  });

  it('a platform-wide ceiling of texts a day', async () => {
    const T = await ctx.tableEvent();
    const [G1, G2, G3] = [await ctx.login(), await ctx.login(), await ctx.login()];
    const warn = jest.spyOn(ctx.notify['logger'], 'warn');
    try {
      // the real ceiling is the admin's setting; this suite's own (injected) key and ceiling override stand in for it
      expect(ctx.notify.placeTextsCeiling).toBeUndefined();
      ctx.notify.placeTextsCeiling = 5;
      await setPlatformCount(4);
      const from = texts.length;
      await send(T.host, T.eventId, [{ ticketId: T.places[0], phone: G1.phone }], true);
      expect(textsTo(G1.phone, from)).toHaveLength(1);
      // the ceiling is reached: the requests still succeed and count for the host, nothing is sent
      for (const [i, g] of [G2, G3].entries()) {
        const r = await send(T.host, T.eventId, [{ ticketId: T.places[i + 1], phone: g.phone }], true);
        expect(r.body).toEqual({ ok: true, places: 1 });
      }
      expect(notifyTexts(from)).toHaveLength(1);
      expect(await counts(T.places.slice(0, 3))).toEqual([1, 1, 1]);
      expect(await counter(todayKey(T.host))).toBe(3);
      // one warning line for the day
      expect(warn.mock.calls.filter(([m]) => String(m).includes('ceiling'))).toHaveLength(1);
    } finally {
      warn.mockRestore();
      ctx.notify.placeTextsCeiling = undefined;
      await setPlatformCount(0);
    }
  });

  describe('Clean-up: the platform ceiling is a setting', () => {
    beforeEach(async () => {
      expect(ctx.notify.placeTextsCeiling).toBeUndefined();
      expect(ctx.notify.placeTextsKey).toBe(platformKey);
      await setPlatformCount(0);
    });
    afterEach(async () => {
      ctx.notify.placeTextsCeiling = undefined;
      await setPlatformCount(0);
    });

    it('the ceiling comes from the setting', async () => {
      const T = await ctx.tableEvent();
      const [G1, G2] = [await ctx.login(), await ctx.login()];
      smsCfg = { ...BASE, platformPlaceTextsDaily: 3 };
      await setPlatformCount(2);
      const from = texts.length;
      expect((await send(T.host, T.eventId, [{ ticketId: T.places[0], phone: G1.phone }], true)).status).toBe(200);
      expect(textsTo(G1.phone, from)).toHaveLength(1);
      expect((await send(T.host, T.eventId, [{ ticketId: T.places[1], phone: G2.phone }], true)).status).toBe(200);
      expect(textsTo(G2.phone, from)).toHaveLength(0);
      expect(notifyTexts(from)).toHaveLength(1);
      // a setting saved before this key existed: 500, so one more text at 499 and none past it
      delete smsCfg!.platformPlaceTextsDaily;
      await setPlatformCount(PLATFORM_DAILY_PLACE_TEXTS - 1);
      const G3 = await ctx.login();
      await send(T.host, T.eventId, [{ ticketId: T.places[2], phone: G3.phone }], true);
      expect(textsTo(G3.phone, from)).toHaveLength(1);
      const G4 = await ctx.login();
      await send(T.host, T.eventId, [{ ticketId: T.places[3], phone: G4.phone }], true);
      expect(textsTo(G4.phone, from)).toHaveLength(0);
      // a test's own ceiling wins over the setting
      smsCfg = { ...BASE, platformPlaceTextsDaily: 0 };
      ctx.notify.placeTextsCeiling = 100;
      await setPlatformCount(0);
      const G5 = await ctx.login();
      await send(T.host, T.eventId, [{ ticketId: T.places[4], phone: G5.phone }], true);
      expect(textsTo(G5.phone, from)).toHaveLength(1);
    });

    it('0 stops these texts', async () => {
      const T = await ctx.tableEvent();
      const G = await ctx.login();
      smsCfg = { ...BASE, platformPlaceTextsDaily: 0 };
      const from = texts.length;
      expect((await send(T.host, T.eventId, [{ ticketId: T.places[0], phone: G.phone }], true)).status).toBe(200);
      expect(notifyTexts(from)).toHaveLength(0);
      // the host's counts still go up as today
      expect(await counts([T.places[0]])).toEqual([1]);
      expect(await counter(todayKey(T.host))).toBe(1);
    });

    it('only the platform admin sets the text ceiling', async () => {
      const found = await ctx.prisma.platformSetting.findUnique({ where: { key: 'sms' } });
      const url = '/v1/admin/settings/sms';
      const get = async () => (await ctx.http.get(url).set(ctx.A).expect(200)).body.platformPlaceTextsDaily;
      try {
        const put = await ctx.http.put(url).set(ctx.A).send({ platformPlaceTextsDaily: 1200, apiKey: 'KEY-ceiling-test', apiSecret: 'SECRET-ceiling', senderId: 'E360', enabled: false }).expect(200);
        expect(put.body.platformPlaceTextsDaily).toBe(1200);
        expect(await get()).toBe(1200);
        expect((await ctx.app.get(SettingsService).smsConfig())!.platformPlaceTextsDaily).toBe(1200);
        const audit = await ctx.prisma.auditLog.findFirst({ where: { actorId: ctx.adminId, action: 'settings.sms.update' }, orderBy: { createdAt: 'desc' } });
        expect(audit!.data).toMatchObject({ platformPlaceTextsDaily: 1200 });
        expect((audit!.data as { changed: string[] }).changed).toContain('platformPlaceTextsDaily');
        for (const bad of [5001, -1, 1.5, '500', true]) await ctx.http.put(url).set(ctx.A).send({ platformPlaceTextsDaily: bad }).expect(400);
        expect(await get()).toBe(1200);
        // a body without the key keeps the value; the ends are allowed
        await ctx.http.put(url).set(ctx.A).send({ waitlistSms: true }).expect(200);
        expect(await get()).toBe(1200);
        await ctx.http.put(url).set(ctx.A).send({ platformPlaceTextsDaily: 0 }).expect(200);
        expect(await get()).toBe(0);
        await ctx.http.put(url).set(ctx.A).send({ platformPlaceTextsDaily: 5000 }).expect(200);
        expect(await get()).toBe(5000);
        await ctx.http.put(url).set(ctx.A).send({ platformPlaceTextsDaily: 1200 }).expect(200);
        // a stored setting without the key (saved before it existed): 500
        const row = await ctx.prisma.platformSetting.findUniqueOrThrow({ where: { key: 'sms' } });
        const { platformPlaceTextsDaily: _drop, ...rest } = row.value as Record<string, unknown>;
        void _drop;
        await ctx.prisma.platformSetting.update({ where: { key: 'sms' }, data: { value: rest as object } });
        expect(await get()).toBe(500);
        expect((await ctx.app.get(SettingsService).smsConfig())!.platformPlaceTextsDaily).toBe(500);
        // not the platform admin
        const X = await ctx.login();
        await ctx.http.get(url).set(X.h).expect(403);
        await ctx.http.put(url).set(X.h).send({ platformPlaceTextsDaily: 1 }).expect(403);
        await ctx.http.get(url).set(ctx.O).expect(403);
        await ctx.http.put(url).set(ctx.O).send({ platformPlaceTextsDaily: 1 }).expect(403);
        await ctx.http.get(url).set(ctx.C).expect(403);
        await ctx.http.put(url).set(ctx.C).send({ platformPlaceTextsDaily: 1 }).expect(403);
        expect(await get()).toBe(500);
      } finally {
        if (found) await ctx.prisma.platformSetting.update({ where: { key: 'sms' }, data: { value: found.value as object, updatedById: found.updatedById } });
        else await ctx.prisma.platformSetting.deleteMany({ where: { key: 'sms' } });
      }
    });
  });
});
