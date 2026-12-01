/**
 * Conference guide, organizer write side, over HTTP against a real PostgreSQL: the switch, groups, session extras,
 * line-up (id-matched), day notes, info cards, per-ticket groups, attendees, and the re-review rules.
 * Skipped when DATABASE_URL is not set.
 */
import { INestApplication, ValidationPipe } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import { randomBytes, randomInt } from 'crypto';
import request from 'supertest';
import { AppModule } from '../src/app.module';
import { AuthService } from '../src/modules/auth/auth.service';
import { NotifyService } from '../src/modules/notifications/notify.service';
import { PrismaService } from '../src/modules/prisma/prisma.service';

const run = process.env.DATABASE_URL ? describe : describe.skip;
jest.setTimeout(120_000);

run('Conference guide organizer editors', () => {
  let app: INestApplication;
  let http: ReturnType<typeof request>;
  let prisma: PrismaService;
  let notify: NotifyService;
  const tag = randomBytes(4).toString('hex');
  const bearer = (t: string) => ({ Authorization: `Bearer ${t}` });
  type U = { h: Record<string, string>; phone: string };

  async function consumer(): Promise<U> {
    const phone = `09${randomInt(700_000_000, 799_999_999)}`;
    const r1 = await http.post('/v1/auth/otp/request').send({ phone }).expect(200);
    const r2 = await http.post('/v1/auth/otp/verify').send({ phone, code: r1.body.devCode }).expect(200);
    return { h: bearer(r2.body.accessToken as string), phone: `+95${phone.slice(1)}` };
  }
  async function acceptInvite(url: string) {
    const r = await http.post(`/v1/auth/invitations/${url.split('/invite/')[1]}/accept`).send({ password: 'password-12345', displayName: 'T' }).expect(200);
    return bearer(r.body.accessToken as string);
  }

  let A: Record<string, string>;
  type Org = { id: string; O: Record<string, string>; F: Record<string, string>; M: Record<string, string> };
  let U: Org; // unverified organizer
  let V: Org; // verified organizer
  type Ev = { org: Org; eventId: string; ttId: string; tt2Id: string; base: string; startsAt: Date; endsAt: Date };

  async function mkOrg(n: string, verified: boolean): Promise<Org> {
    const org = await http.post('/v1/admin/organizations').set(A).send({ name: `CGO ${n} ${tag}`, slug: `cgo${n}-${tag}`, ownerEmail: `own${n}-cgo-${tag}@e2e.test` }).expect(201);
    const id = org.body.organization.id as string;
    const O = await acceptInvite(org.body.inviteUrl);
    const member = async (role: string, k: string) => {
      const inv = await http.post(`/v1/organizations/${id}/invitations`).set(O).send({ email: `${k}${n}-cgo-${tag}@e2e.test`, role }).expect(201);
      return acceptInvite(inv.body.inviteUrl);
    };
    const F = await member('ORG_FINANCE', 'fin');
    const M = await member('ORG_MANAGER', 'mgr');
    if (verified) await prisma.organization.update({ where: { id }, data: { kycStatus: 'APPROVED' } });
    return { id, O, F, M };
  }

  /** A published event starting in 10 days, ending 3 hours later. */
  async function publishedEvent(org: Org, name: string, opts: { startsAt?: Date; endsAt?: Date } = {}): Promise<Ev> {
    const cats = await http.get('/v1/categories').expect(200);
    const startsAt = opts.startsAt ?? new Date(Date.now() + 10 * 86400e3);
    const endsAt = opts.endsAt ?? new Date(startsAt.getTime() + 3 * 3600e3);
    const ev = await http
      .post(`/v1/organizations/${org.id}/events`)
      .set(org.O)
      .send({ categoryId: cats.body[0].children[0].id, title: `${name} ${tag}`, format: 'IN_PERSON', venue: { name: 'Old Hall', city: 'Yangon' }, startsAt: startsAt.toISOString(), endsAt: endsAt.toISOString() })
      .expect(201);
    const eventId = ev.body.id as string;
    const base = `/v1/organizations/${org.id}/events/${eventId}`;
    const mk = async (n: string) => (await http.post(`${base}/ticket-types`).set(org.O).send({ name: n, priceMmk: 0, quota: 50, maxPerOrder: 4 }).expect(201)).body.id as string;
    const ttId = await mk('Free');
    const tt2Id = await mk('Second');
    const sub = await http.post(`${base}/submit`).set(org.O).expect(200);
    if (sub.body.status !== 'PUBLISHED') await http.post(`/v1/admin/events/${eventId}/approve`).set(A).expect(200); // verified organizers publish at once
    return { org, eventId, ttId, tt2Id, base, startsAt, endsAt };
  }
  const register = async (u: U, ev: Ev, ttId = ev.ttId) => {
    await http.post(`/v1/events/${ev.eventId}/registrations`).set(u.h).send({ ticketTypeId: ttId, quantity: 1 }).expect(201);
  };
  const mine = async (u: U) => (await http.get('/v1/me/tickets').set(u.h).expect(200)).body as any[];
  const detail = async (ev: Ev) => (await http.get(ev.base).set(ev.org.O).expect(200)).body;
  const publicDetail = async (ev: Ev) => (await http.get(`/v1/events/${ev.eventId}`).expect(200)).body;
  const status = async (ev: Ev) => (await prisma.event.findUniqueOrThrow({ where: { id: ev.eventId } })).status;
  const put = (ev: Ev, path: string, body: object, h = ev.org.O) => http.put(`${ev.base}/${path}`).set(h).send(body);
  const on = async (ev: Ev) => {
    await prisma.event.update({ where: { id: ev.eventId }, data: { conferenceGuide: true } });
  };
  const setStatus = (ev: Ev, s: 'PUBLISHED' | 'SUBMITTED') => prisma.event.update({ where: { id: ev.eventId }, data: { status: s } });
  const hours = (ev: Ev, a: number, b: number) => ({ startsAt: new Date(ev.startsAt.getTime() + a * 3600e3).toISOString(), endsAt: new Date(ev.startsAt.getTime() + b * 3600e3).toISOString() });
  const addSessions = async (ev: Ev, n = 2) => {
    const r = await put(ev, 'sessions', { items: Array.from({ length: n }, (_, i) => ({ title: `S${i + 1}`, ...hours(ev, i, i + 1) })) }).expect(200);
    return r.body.sessions as any[];
  };
  const addPerformers = async (ev: Ev, names: string[]) => {
    const r = await put(ev, 'performers', { items: names.map((name) => ({ name })) }).expect(200);
    return r.body.performers as any[];
  };
  /** Sessions as an editor would send them back: ids and required fields only. */
  const sessionItems = (sessions: any[]) => sessions.map((s) => ({ id: s.id, title: s.title, startsAt: s.startsAt, endsAt: s.endsAt }));
  const noteCount = async (ev: Ev) => ({
    n: await prisma.notification.count({ where: { eventId: ev.eventId } }),
  });

  beforeAll(async () => {
    process.env.JWT_ACCESS_SECRET ??= 'e2e-secret';
    process.env.OTP_DEV_ECHO = 'true';
    process.env.SETTINGS_KEY ??= randomBytes(32).toString('base64');
    const mod = await Test.createTestingModule({ imports: [AppModule] }).compile();
    app = mod.createNestApplication();
    app.setGlobalPrefix('v1', { exclude: ['healthz', 'readyz'] });
    app.useGlobalPipes(new ValidationPipe({ whitelist: true, transform: true }));
    await app.init();
    http = new Proxy({} as ReturnType<typeof request>, { get: (_t, m: string) => (request(app.getHttpServer()) as any)[m] });
    prisma = app.get(PrismaService);
    notify = app.get(NotifyService);
    const adm = await app.get(AuthService).createInvitation({ email: `adm-cgo-${tag}@e2e.test`, platformRole: 'PLATFORM_ADMIN' });
    A = await acceptInvite(adm.url);
    U = await mkOrg('u', false);
    V = await mkOrg('v', true);
  });
  afterAll(async () => {
    await notify?.idle();
    await app?.close();
  });

  // ───────────── switch ─────────────

  it('switch: on and off round trip, roles, validation; switch off response keeps only conferenceGuide', async () => {
    const ev = await publishedEvent(V, 'Switch');
    let r = await put(ev, 'conference-guide', { enabled: true }).expect(200);
    expect(r.body).toMatchObject({ conferenceGuide: true, reReviewRequired: false, groups: [], dayNotes: [], infoCards: [] });
    expect((await publicDetail(ev)).conferenceGuide).toBe(true);
    await put(ev, 'conference-guide', { enabled: 'yes' }).expect(400);
    await put(ev, 'conference-guide', {}).expect(400);
    await put(ev, 'conference-guide', { enabled: false }, ev.org.F).expect(403);
    r = await put(ev, 'conference-guide', { enabled: false }).expect(200);
    expect(r.body.conferenceGuide).toBe(false);
    expect(r.body).not.toHaveProperty('groups');
    expect(r.body).not.toHaveProperty('infoCards');
    expect(r.body).not.toHaveProperty('dayNotes');
    await http.put(`/v1/organizations/${U.id}/events/${ev.eventId}/conference-guide`).set(U.O).send({ enabled: true }).expect(404);
  });

  it('guide editors answer 409 with the switch off', async () => {
    const ev = await publishedEvent(V, 'Off409');
    await put(ev, 'groups', { items: [] }).expect(409);
    await put(ev, 'day-notes', { items: [] }).expect(409);
    await put(ev, 'info-cards', { items: [] }).expect(409);
    const fake = '00000000-0000-4000-8000-000000000001';
    await put(ev, `tickets/${fake}/groups`, { groupIds: [] }).expect(409);
    await http.delete(`${ev.base}/tickets/${fake}/groups`).set(ev.org.O).expect(409);
  });

  // ───────────── groups ─────────────

  it('groups: round trip, ids kept by id, rename, removal; ticket-type links; staff view has ticketTypeIds, public does not', async () => {
    const ev = await publishedEvent(V, 'Groups');
    await on(ev);
    let r = await put(ev, 'groups', {
      items: [
        { name: 'Day 1', nameMy: 'ပထမနေ့', color: '#aabbcc', ticketTypeIds: [ev.ttId, ev.tt2Id] },
        { name: 'Day 2', ticketTypeIds: [ev.ttId] },
      ],
    }).expect(200);
    expect(r.body.reReviewRequired).toBe(false); // verified
    expect(r.body.groups).toMatchObject([
      { name: 'Day 1', nameMy: 'ပထမနေ့', color: '#aabbcc' },
      { name: 'Day 2', nameMy: null, color: null },
    ]);
    expect([...r.body.groups[0].ticketTypeIds].sort()).toEqual([ev.ttId, ev.tt2Id].sort());
    expect(r.body.groups[1].ticketTypeIds).toEqual([ev.ttId]);
    const [g1, g2] = r.body.groups;
    const pub = await publicDetail(ev);
    expect(pub.groups).toEqual([
      { id: g1.id, name: 'Day 1', nameMy: 'ပထမနေ့', color: '#aabbcc' },
      { id: g2.id, name: 'Day 2', nameMy: null, color: null },
    ]);
    // rename + reorder + drop one type link + add a third; ids kept
    r = await put(ev, 'groups', {
      items: [
        { id: g2.id, name: 'Day Two', ticketTypeIds: [] },
        { id: g1.id, name: 'Day 1', ticketTypeIds: [ev.ttId] },
        { name: 'Day 3', ticketTypeIds: [ev.tt2Id] },
      ],
    }).expect(200);
    expect(r.body.groups.map((g: any) => g.name)).toEqual(['Day Two', 'Day 1', 'Day 3']);
    expect(r.body.groups[0].id).toBe(g2.id);
    expect(r.body.groups[1].id).toBe(g1.id);
    expect(r.body.groups[0].ticketTypeIds).toEqual([]);
    expect(r.body.groups[1].ticketTypeIds).toEqual([ev.ttId]);
    // removal
    r = await put(ev, 'groups', { items: [{ id: g1.id, name: 'Day 1', ticketTypeIds: [] }] }).expect(200);
    expect(r.body.groups.map((g: any) => g.id)).toEqual([g1.id]);
    expect(await prisma.eventGroup.count({ where: { eventId: ev.eventId } })).toBe(1);
    expect(await prisma.ticketTypeGroup.count({ where: { group: { eventId: ev.eventId } } })).toBe(0);
    // organizer detail agrees
    expect((await detail(ev)).groups[0]).toMatchObject({ id: g1.id, ticketTypeIds: [] });
  });

  it('groups: validation (name, color, 20 max, foreign ids) is 400 and saves nothing; finance 403', async () => {
    const ev = await publishedEvent(V, 'GroupsBad');
    const other = await publishedEvent(V, 'GroupsOther');
    await on(ev);
    await on(other);
    const keep = (await put(ev, 'groups', { items: [{ name: 'Keep', ticketTypeIds: [ev.ttId] }] }).expect(200)).body.groups[0];
    const otherGroup = (await put(other, 'groups', { items: [{ name: 'Theirs', ticketTypeIds: [] }] }).expect(200)).body.groups[0];
    const bad = [
      [{ name: '', ticketTypeIds: [] }],
      [{ name: 'x'.repeat(61), ticketTypeIds: [] }],
      [{ name: 'A', color: 'red', ticketTypeIds: [] }],
      [{ name: 'A', color: '#12345', ticketTypeIds: [] }],
      [{ name: 'A', ticketTypeIds: ['not-a-uuid'] }],
      [{ name: 'A' }],
      [{ name: 'A', ticketTypeIds: [other.ttId] }], // another event's ticket type
      [{ id: otherGroup.id, name: 'Stolen', ticketTypeIds: [] }], // another event's group
      Array.from({ length: 21 }, (_, i) => ({ name: `G${i}`, ticketTypeIds: [] })),
    ];
    for (const items of bad) await put(ev, 'groups', { items }).expect(400);
    // 20 is fine
    await put(ev, 'groups', { items: Array.from({ length: 20 }, (_, i) => ({ name: `G${i}`, ticketTypeIds: [] })) }).expect(200);
    const kept = (await put(ev, 'groups', { items: [{ name: 'Keep', ticketTypeIds: [ev.ttId] }] }).expect(200)).body.groups[0];
    // nothing leaked into the other event
    expect(await prisma.eventGroup.findUniqueOrThrow({ where: { id: otherGroup.id } })).toMatchObject({ name: 'Theirs', eventId: other.eventId });
    await put(ev, 'groups', { items: [] }, ev.org.F).expect(403);
    // a bad save leaves the old state
    await put(ev, 'groups', { items: [{ name: '', ticketTypeIds: [] }] }).expect(400);
    expect((await detail(ev)).groups.map((g: any) => g.id)).toEqual([kept.id]);
  });

  it('a deleted group leaves its session links and ticket-type links gone; a session with no group reads as for everyone; a hand-set ticket keeps none', async () => {
    const ev = await publishedEvent(V, 'GroupDelete');
    await on(ev);
    const [g1, g2] = (await put(ev, 'groups', { items: [{ name: 'One', ticketTypeIds: [ev.ttId] }, { name: 'Two', ticketTypeIds: [ev.ttId] }] }).expect(200)).body.groups;
    const sessions = await addSessions(ev, 2);
    await put(ev, 'sessions', {
      items: [
        { ...sessionItems(sessions)[0], groupIds: [g1.id] },
        { ...sessionItems(sessions)[1], groupIds: [g1.id, g2.id] },
      ],
    }).expect(200);
    const H = await consumer();
    await register(H, ev);
    const t = (await mine(H))[0];
    await put(ev, `tickets/${t.id}/groups`, { groupIds: [g1.id] }).expect(200);
    // drop group One
    const r = await put(ev, 'groups', { items: [{ id: g2.id, name: 'Two', ticketTypeIds: [ev.ttId] }] }).expect(200);
    expect(r.body.sessions.map((s: any) => s.groupIds)).toEqual([[], [g2.id]]); // first session lost its last group: for everyone
    expect(await prisma.sessionGroup.count({ where: { groupId: g1.id } })).toBe(0);
    expect(await prisma.ticketTypeGroup.count({ where: { groupId: g1.id } })).toBe(0);
    expect(await prisma.ticketGroup.count({ where: { groupId: g1.id } })).toBe(0);
    // the hand-set ticket stays hand-set, with none
    const after = (await mine(H))[0];
    expect(after.groups).toEqual([]);
    expect((await prisma.ticket.findUniqueOrThrow({ where: { id: t.id } })).groupsOverridden).toBe(true);
    expect((await publicDetail(ev)).sessions[0].groupIds).toEqual([]);
  });

  // ───────────── sessions ─────────────

  it('sessions: extras round trip; null clears an extra, a missing key keeps it', async () => {
    const ev = await publishedEvent(V, 'Extras');
    await on(ev);
    const [s1] = await addSessions(ev, 1);
    const doors = new Date(new Date(s1.startsAt).getTime() - 1800e3).toISOString();
    let r = await put(ev, 'sessions', {
      items: [{ ...sessionItems([s1])[0], kind: 'Keynote', kindMy: 'ဟောပြော', dressCode: 'Formal', dressCodeMy: 'ဖော်မယ်', doorsAt: doors, note: 'Bring ID', noteMy: 'မှတ်ပုံတင်' }],
    }).expect(200);
    expect(r.body.sessions[0]).toMatchObject({ id: s1.id, kind: 'Keynote', kindMy: 'ဟောပြော', dressCode: 'Formal', dressCodeMy: 'ဖော်မယ်', doorsAt: doors, note: 'Bring ID', noteMy: 'မှတ်ပုံတင်', groupIds: [], performerIds: [] });
    // missing keeps
    r = await put(ev, 'sessions', { items: sessionItems([s1]) }).expect(200);
    expect(r.body.sessions[0]).toMatchObject({ kind: 'Keynote', dressCode: 'Formal', doorsAt: doors, note: 'Bring ID' });
    // null clears (only the named ones)
    r = await put(ev, 'sessions', { items: [{ ...sessionItems([s1])[0], note: null, doorsAt: null, kindMy: null }] }).expect(200);
    expect(r.body.sessions[0]).toMatchObject({ kind: 'Keynote', kindMy: null, dressCode: 'Formal', doorsAt: null, note: null, noteMy: 'မှတ်ပုံတင်' });
    expect((await publicDetail(ev)).sessions[0]).toMatchObject({ note: null, dressCode: 'Formal' });
  });

  it('sessions: limits are 400 and save nothing (kind 40, dress 200, note 1000, doors after start)', async () => {
    const ev = await publishedEvent(V, 'ExtraLimits');
    await on(ev);
    const [s1] = await addSessions(ev, 1);
    const base = sessionItems([s1])[0];
    await put(ev, 'sessions', { items: [{ ...base, kind: 'k'.repeat(40), kindMy: 'k'.repeat(40), dressCode: 'd'.repeat(200), dressCodeMy: 'd'.repeat(200), note: 'n'.repeat(1000), noteMy: 'n'.repeat(1000) }] }).expect(200);
    for (const bad of [
      { kind: 'k'.repeat(41) },
      { kindMy: 'k'.repeat(41) },
      { dressCode: 'd'.repeat(201) },
      { dressCodeMy: 'd'.repeat(201) },
      { note: 'n'.repeat(1001) },
      { noteMy: 'n'.repeat(1001) },
      { doorsAt: new Date(new Date(s1.startsAt).getTime() + 60e3).toISOString() },
      { doorsAt: 'tomorrow' },
      { groupIds: ['nope'] },
    ]) {
      await put(ev, 'sessions', { items: [{ ...base, title: 'Changed', ...bad }] }).expect(400);
    }
    expect((await detail(ev)).sessions[0].title).toBe('S1');
    // doors exactly at start is fine; a start moved before an existing doors time is not
    await put(ev, 'sessions', { items: [{ ...base, doorsAt: s1.startsAt }] }).expect(200);
    await put(ev, 'sessions', { items: [{ ...base, startsAt: new Date(new Date(s1.startsAt).getTime() - 60e3).toISOString() }] }).expect(400);
  });

  it('sessions: groupIds missing keeps, [] clears, foreign id is 400; performerIds the same, in order', async () => {
    const ev = await publishedEvent(V, 'SessionLinks');
    const other = await publishedEvent(V, 'SessionLinksOther');
    await on(ev);
    await on(other);
    const [g1, g2] = (await put(ev, 'groups', { items: [{ name: 'One', ticketTypeIds: [] }, { name: 'Two', ticketTypeIds: [] }] }).expect(200)).body.groups;
    const og = (await put(other, 'groups', { items: [{ name: 'X', ticketTypeIds: [] }] }).expect(200)).body.groups[0];
    const op = (await addPerformers(other, ['Other']))[0];
    const [p1, p2] = await addPerformers(ev, ['P1', 'P2']);
    const sessions = await addSessions(ev, 1);
    const base = sessionItems(sessions)[0];
    let r = await put(ev, 'sessions', { items: [{ ...base, groupIds: [g2.id, g1.id, g1.id], performerIds: [p2.id, p1.id] }] }).expect(200);
    expect(r.body.sessions[0].groupIds).toEqual([g1.id, g2.id]); // by group order
    expect(r.body.sessions[0].performerIds).toEqual([p2.id, p1.id]); // as given
    r = await put(ev, 'sessions', { items: [base] }).expect(200); // missing keeps both
    expect(r.body.sessions[0]).toMatchObject({ groupIds: [g1.id, g2.id], performerIds: [p2.id, p1.id] });
    await put(ev, 'sessions', { items: [{ ...base, groupIds: [og.id] }] }).expect(400);
    await put(ev, 'sessions', { items: [{ ...base, performerIds: [op.id] }] }).expect(400);
    expect((await detail(ev)).sessions[0]).toMatchObject({ groupIds: [g1.id, g2.id], performerIds: [p2.id, p1.id] });
    r = await put(ev, 'sessions', { items: [{ ...base, groupIds: [], performerIds: [p1.id] }] }).expect(200);
    expect(r.body.sessions[0]).toMatchObject({ groupIds: [], performerIds: [p1.id] });
    r = await put(ev, 'sessions', { items: [{ ...base, performerIds: [] }] }).expect(200);
    expect(r.body.sessions[0].performerIds).toEqual([]);
    // a new session with links
    r = await put(ev, 'sessions', { items: [base, { title: 'New', ...hours(ev, 5, 6), groupIds: [g1.id], performerIds: [p1.id], kind: 'Panel' }] }).expect(200);
    expect(r.body.sessions[1]).toMatchObject({ title: 'New', groupIds: [g1.id], performerIds: [p1.id], kind: 'Panel' });
  });

  it('sessions: with the switch off extras and id lists are ignored and the response keys are today\'s', async () => {
    const ev = await publishedEvent(V, 'SessionsOff');
    const [p1] = await addPerformers(ev, ['P1']);
    const g = await prisma.eventGroup.create({ data: { eventId: ev.eventId, name: 'G' } });
    const [s1] = await addSessions(ev, 1);
    const r = await put(ev, 'sessions', { items: [{ ...sessionItems([s1])[0], kind: 'Keynote', note: 'secret note', doorsAt: s1.startsAt, groupIds: [g.id], performerIds: [p1.id] }] }).expect(200);
    // staff always see the link lists (empty here: nothing was saved while off); the extras stay out
    expect(Object.keys(r.body.sessions[0])).toEqual(['id', 'title', 'titleMy', 'description', 'descriptionMy', 'location', 'startsAt', 'endsAt', 'groupIds', 'performerIds']);
    expect(r.body.sessions[0]).toMatchObject({ groupIds: [], performerIds: [] });
    const row = await prisma.eventSession.findUniqueOrThrow({ where: { id: s1.id }, include: { groups: true, performers: true } });
    expect(row).toMatchObject({ kind: null, note: null, doorsAt: null });
    expect(row.groups).toEqual([]);
    expect(row.performers).toEqual([]);
    // even a foreign/unknown id is simply ignored when off
    await put(ev, 'sessions', { items: [{ ...sessionItems([s1])[0], groupIds: ['00000000-0000-4000-8000-000000000001'] }] }).expect(200);
  });

  // ───────────── line-up ─────────────

  it('a line-up save with the same ids keeps session links and the live channel; rename, reorder, add keep ids; removing a speaker removes only their links', async () => {
    const ev = await publishedEvent(V, 'Lineup');
    await on(ev);
    const [p1, p2, p3] = await addPerformers(ev, ['P1', 'P2', 'P3']);
    const sessions = await addSessions(ev, 2);
    const [g] = (await put(ev, 'groups', { items: [{ name: 'G', ticketTypeIds: [] }] }).expect(200)).body.groups;
    await put(ev, 'sessions', {
      items: [
        { ...sessionItems(sessions)[0], performerIds: [p1.id, p2.id], groupIds: [g.id] },
        { ...sessionItems(sessions)[1], performerIds: [p2.id, p3.id] },
      ],
    }).expect(200);
    const ch = await prisma.liveChannel.create({ data: { sessionId: sessions[0].id, eventId: ev.eventId, ingestKey: `ik-${tag}-${randomInt(1e9)}`, streamKeyHash: 'x' } });

    // rename + reorder + add one; ids kept
    let r = await put(ev, 'performers', {
      items: [
        { id: p3.id, name: 'P3 renamed', role: 'Host' },
        { id: p1.id, name: 'P1', bio: 'bio' },
        { id: p2.id, name: 'P2' },
        { name: 'P4' },
      ],
    }).expect(200);
    expect(r.body.performers.map((p: any) => p.name)).toEqual(['P3 renamed', 'P1', 'P2', 'P4']);
    expect(r.body.performers.slice(0, 3).map((p: any) => p.id)).toEqual([p3.id, p1.id, p2.id]);
    expect(r.body.performers[0]).toMatchObject({ role: 'Host' });
    expect(r.body.sessions.map((s: any) => s.performerIds)).toEqual([[p1.id, p2.id], [p2.id, p3.id]]);
    expect(r.body.sessions[0].groupIds).toEqual([g.id]);
    expect(await prisma.liveChannel.findUnique({ where: { id: ch.id } })).not.toBeNull();
    // full replace semantics for fields: the omitted ones are cleared
    r = await put(ev, 'performers', { items: [{ id: p3.id, name: 'P3 renamed' }, { id: p1.id, name: 'P1' }, { id: p2.id, name: 'P2' }, { id: r.body.performers[3].id, name: 'P4' }] }).expect(200);
    expect(r.body.performers[0].role).toBeNull();
    expect(r.body.performers[1].bio).toBeNull();

    // remove P2: only P2's links go
    r = await put(ev, 'performers', { items: [{ id: p3.id, name: 'P3' }, { id: p1.id, name: 'P1' }] }).expect(200);
    expect(r.body.sessions.map((s: any) => s.performerIds)).toEqual([[p1.id], [p3.id]]);
    expect(await prisma.sessionPerformer.count({ where: { performerId: p2.id } })).toBe(0);
    expect(await prisma.sessionPerformer.count({ where: { performerId: { in: [p1.id, p3.id] } } })).toBe(2);
    expect(await prisma.liveChannel.findUnique({ where: { id: ch.id } })).not.toBeNull();
    // an id that is not this event's is just a new performer
    const other = await publishedEvent(V, 'LineupOther');
    const [op] = await addPerformers(other, ['Theirs']);
    r = await put(ev, 'performers', { items: [{ id: op.id, name: 'Mine now' }] }).expect(200);
    expect(r.body.performers).toHaveLength(1);
    expect(r.body.performers[0].id).not.toBe(op.id);
    expect((await detail(other)).performers[0].id).toBe(op.id);
  });

  it('line-up with the switch off: ids still kept', async () => {
    const ev = await publishedEvent(V, 'LineupOff');
    const [p1] = await addPerformers(ev, ['P1']);
    const r = await put(ev, 'performers', { items: [{ id: p1.id, name: 'P1 renamed' }] }).expect(200);
    expect(r.body.performers[0]).toMatchObject({ id: p1.id, name: 'P1 renamed' });
  });

  // ───────────── day notes ─────────────

  it('day notes: round trip, replaced as a list; limits; outside the event dates and duplicates are 400', async () => {
    // 2027-03-10 10:00 Yangon .. 2027-03-11 00:30 Yangon (= 2027-03-10 18:00 .. 18:00 UTC)
    const startsAt = new Date('2027-03-10T03:30:00Z');
    const endsAt = new Date('2027-03-10T18:00:00Z');
    const ev = await publishedEvent(V, 'Notes', { startsAt, endsAt });
    await on(ev);
    let r = await put(ev, 'day-notes', {
      items: [
        { day: '2027-03-11', title: 'Last day', titleMy: 'နောက်ဆုံး', body: 'B2', bodyMy: 'B2 my' },
        { day: '2027-03-10', body: 'B1' },
      ],
    }).expect(200);
    expect(r.body.reReviewRequired).toBe(false);
    expect(r.body.dayNotes).toEqual([
      { day: '2027-03-10', title: null, titleMy: null, body: 'B1', bodyMy: null },
      { day: '2027-03-11', title: 'Last day', titleMy: 'နောက်ဆုံး', body: 'B2', bodyMy: 'B2 my' },
    ]);
    expect((await publicDetail(ev)).dayNotes).toHaveLength(2);
    for (const items of [
      [{ day: '2027-03-12', body: 'too late' }],
      [{ day: '2027-03-09', body: 'too early' }],
      [{ day: '2027-03-10', body: 'a' }, { day: '2027-03-10', body: 'b' }],
      [{ day: '2027-3-10', body: 'x' }],
      [{ day: '2027-02-30', body: 'x' }],
      [{ day: '2027-03-10', body: '' }],
      [{ day: '2027-03-10', body: 'x'.repeat(1001) }],
      [{ day: '2027-03-10', bodyMy: 'x'.repeat(1001), body: 'x' }],
      [{ day: '2027-03-10', title: 'x'.repeat(121), body: 'x' }],
      [{ day: '2027-03-10', titleMy: 'x'.repeat(121), body: 'x' }],
    ]) await put(ev, 'day-notes', { items }).expect(400);
    expect((await detail(ev)).dayNotes).toHaveLength(2); // bad saves changed nothing
    r = await put(ev, 'day-notes', { items: [] }).expect(200);
    expect(r.body.dayNotes).toEqual([]);
    await put(ev, 'day-notes', { items: [] }, ev.org.F).expect(403);
  });

  // ───────────── info cards ─────────────

  it('info cards: round trip, ids kept, organizer sees all cards, public detail never holder-only ones', async () => {
    const ev = await publishedEvent(V, 'Cards');
    await on(ev);
    let r = await put(ev, 'info-cards', {
      items: [
        { kind: 'CARD', icon: 'wifi', title: 'Wi-Fi', titleMy: 'ဝိုင်ဖိုင်', body: 'code-HOLDER-ONLY', bodyMy: 'ကုဒ်', phones: [], isPublic: false },
        { kind: 'CARD', icon: 'parking', title: 'Parking', body: 'Gate 2', phones: [], isPublic: true },
        { kind: 'EMERGENCY', icon: 'emergency', title: 'Medic', phones: [{ label: 'Medic', labelMy: 'ဆရာဝန်', number: '+95 9 111-222 333' }], isPublic: true },
        { kind: 'CONTACT', icon: 'team', title: 'Team', phones: [{ label: 'Lead', number: '(01) 234567' }], isPublic: false },
      ],
    }).expect(200);
    expect(r.body.infoCards.map((c: any) => c.title)).toEqual(['Wi-Fi', 'Parking', 'Medic', 'Team']); // all cards for organizers
    expect(r.body.infoCards[2].phones).toEqual([{ label: 'Medic', labelMy: 'ဆရာဝန်', number: '+95 9 111-222 333' }]);
    expect(r.body.infoCards[3].phones).toEqual([{ label: 'Lead', labelMy: '', number: '(01) 234567' }]);
    const ids = r.body.infoCards.map((c: any) => c.id);
    expect((await detail(ev)).infoCards).toHaveLength(4);
    const pub = await publicDetail(ev);
    expect(pub.infoCards.map((c: any) => c.title)).toEqual(['Parking', 'Medic']);
    expect(JSON.stringify(pub)).not.toContain('code-HOLDER-ONLY');
    expect(JSON.stringify(pub)).not.toContain('Team');
    // edit by id, reorder, drop one
    r = await put(ev, 'info-cards', {
      items: [
        { id: ids[1], kind: 'CARD', icon: 'parking', title: 'Parking', body: 'Gate 3', phones: [], isPublic: true },
        { id: ids[0], kind: 'CARD', icon: 'wifi', title: 'Wi-Fi', body: 'new-code', phones: [], isPublic: false },
      ],
    }).expect(200);
    expect(r.body.infoCards.map((c: any) => c.id)).toEqual([ids[1], ids[0]]);
    expect(r.body.infoCards[1].body).toBe('new-code');
    expect(await prisma.eventInfoCard.count({ where: { eventId: ev.eventId } })).toBe(2);
    await put(ev, 'info-cards', { items: [] }, ev.org.F).expect(403);
  });

  it('info cards: limits and rules are 400 and save nothing', async () => {
    const ev = await publishedEvent(V, 'CardsBad');
    const other = await publishedEvent(V, 'CardsOther');
    await on(ev);
    await on(other);
    const card = (extra: object = {}) => ({ kind: 'CARD', icon: 'info', title: 'T', phones: [], isPublic: false, ...extra });
    const theirs = (await put(other, 'info-cards', { items: [card()] }).expect(200)).body.infoCards[0];
    await put(ev, 'info-cards', { items: [card({ title: 'Keep' })] }).expect(200);
    const phone = (n: number) => Array.from({ length: n }, (_, i) => ({ label: `L${i}`, number: '0912345678' }));
    const bad = [
      [card({ title: '' })],
      [card({ title: 'x'.repeat(81) })],
      [card({ body: 'x'.repeat(2001) })],
      [card({ bodyMy: 'x'.repeat(2001) })],
      [card({ icon: 'rocket' })],
      [card({ kind: 'OTHER' })],
      [card({ phones: phone(7) })],
      [card({ phones: [{ label: '', number: '0912345678' }] })],
      [card({ phones: [{ label: 'x'.repeat(41), number: '0912345678' }] })],
      [card({ phones: [{ label: 'A', number: 'call me' }] })],
      [card({ phones: [{ label: 'A', number: '12' }] })],
      [card({ phones: [{ label: 'A', number: '1'.repeat(31) }] })],
      [card({ kind: 'EMERGENCY' }), card({ kind: 'EMERGENCY' })],
      [card({ kind: 'CONTACT' }), card({ kind: 'CONTACT' })],
      [card({ kind: 'CONTACT', isPublic: true })], // the team card is never public
      [card({ id: theirs.id })], // another event's card
      Array.from({ length: 21 }, () => card()),
    ];
    for (const items of bad) await put(ev, 'info-cards', { items }).expect(400);
    await put(ev, 'info-cards', { items: Array.from({ length: 20 }, () => card({ phones: phone(6) })) }).expect(200);
    for (const icon of ['wifi', 'arrival', 'hotel', 'dress', 'info', 'food', 'map', 'parking', 'schedule', 'star', 'emergency', 'team']) {
      await put(ev, 'info-cards', { items: [card({ icon })] }).expect(200);
    }
    await put(ev, 'info-cards', { items: [card({ kind: 'EMERGENCY', isPublic: true }), card({ kind: 'CONTACT' })] }).expect(200);
    expect(await prisma.eventInfoCard.findUniqueOrThrow({ where: { id: theirs.id } })).toMatchObject({ eventId: other.eventId });
    await put(ev, 'info-cards', { items: [card({ title: 'Last good' })] }).expect(200);
    await put(ev, 'info-cards', { items: [card({ icon: 'rocket' })] }).expect(400);
    expect((await detail(ev)).infoCards.map((c: any) => c.title)).toEqual(['Last good']);
  });

  // ───────────── ticket groups and attendees ─────────────

  it('tickets: set groups by hand, reset to the type, other event 404, foreign group 400, finance 403', async () => {
    const ev = await publishedEvent(V, 'TicketGroups');
    const other = await publishedEvent(V, 'TicketGroupsOther');
    await on(ev);
    await on(other);
    const [g1, g2] = (await put(ev, 'groups', { items: [{ name: 'One', ticketTypeIds: [ev.ttId] }, { name: 'Two', ticketTypeIds: [] }] }).expect(200)).body.groups;
    const og = (await put(other, 'groups', { items: [{ name: 'X', ticketTypeIds: [] }] }).expect(200)).body.groups[0];
    const H = await consumer();
    const O2 = await consumer();
    await register(H, ev);
    await register(O2, other);
    const t = (await mine(H))[0];
    const ot = (await mine(O2))[0];
    expect(t.groups.map((g: any) => g.id)).toEqual([g1.id]);

    let r = await put(ev, `tickets/${t.id}/groups`, { groupIds: [g2.id] }).expect(200);
    expect(r.body).toEqual({ ticketId: t.id, groups: [{ id: g2.id, name: 'Two', nameMy: null, color: null }], groupsOverridden: true });
    expect((await mine(H))[0].groups.map((g: any) => g.id)).toEqual([g2.id]);
    r = await put(ev, `tickets/${t.id}/groups`, { groupIds: [] }).expect(200); // none, by hand
    expect(r.body).toEqual({ ticketId: t.id, groups: [], groupsOverridden: true });
    expect((await mine(H))[0].groups).toEqual([]);
    r = await put(ev, `tickets/${t.id}/groups`, { groupIds: [g2.id, g1.id, g1.id] }).expect(200);
    expect(r.body.groups.map((g: any) => g.id)).toEqual([g1.id, g2.id]);
    r = await http.delete(`${ev.base}/tickets/${t.id}/groups`).set(ev.org.O).expect(200);
    expect(r.body).toEqual({ ticketId: t.id, groups: [{ id: g1.id, name: 'One', nameMy: null, color: null }], groupsOverridden: false });
    expect(await prisma.ticketGroup.count({ where: { ticketId: t.id } })).toBe(0);
    expect((await mine(H))[0].groups.map((g: any) => g.id)).toEqual([g1.id]);

    await put(ev, `tickets/${t.id}/groups`, { groupIds: [og.id] }).expect(400);
    await put(ev, `tickets/${t.id}/groups`, { groupIds: ['x'] }).expect(400);
    await put(ev, `tickets/${t.id}/groups`, {}).expect(400);
    await put(ev, `tickets/${ot.id}/groups`, { groupIds: [g1.id] }).expect(404); // another event's ticket
    await http.delete(`${ev.base}/tickets/${ot.id}/groups`).set(ev.org.O).expect(404);
    await put(ev, `tickets/00000000-0000-4000-8000-000000000001/groups`, { groupIds: [] }).expect(404);
    await put(ev, `tickets/${t.id}/groups`, { groupIds: [g1.id] }, ev.org.F).expect(403);
    await http.delete(`${ev.base}/tickets/${t.id}/groups`).set(ev.org.F).expect(403);
    expect((await prisma.ticket.findUniqueOrThrow({ where: { id: ot.id } })).groupsOverridden).toBe(false);
  });

  it('attendees: switch on adds groups and groupsOverridden; switch off keys are today\'s; finance may read', async () => {
    const ev = await publishedEvent(V, 'Attendees');
    const H = await consumer();
    await register(H, ev);
    const todays = ['id', 'status', 'createdAt', 'seatLabel', 'seatLabelMy', 'isComplimentary', 'guestName', 'ticketType', 'holder'];
    let rows = (await http.get(`${ev.base}/attendees`).set(ev.org.F).expect(200)).body as any[];
    expect(Object.keys(rows[0])).toEqual(todays);
    await on(ev);
    const [g1, g2] = (await put(ev, 'groups', { items: [{ name: 'One', ticketTypeIds: [ev.ttId] }, { name: 'Two', ticketTypeIds: [] }] }).expect(200)).body.groups;
    rows = (await http.get(`${ev.base}/attendees`).set(ev.org.F).expect(200)).body;
    expect(Object.keys(rows[0])).toEqual([...todays, 'groups', 'groupsOverridden']);
    expect(rows[0].groups).toEqual([{ id: g1.id, name: 'One', nameMy: null, color: null }]);
    expect(rows[0].groupsOverridden).toBe(false);
    await put(ev, `tickets/${rows[0].id}/groups`, { groupIds: [g2.id] }).expect(200);
    rows = (await http.get(`${ev.base}/attendees`).set(ev.org.F).expect(200)).body;
    expect(rows[0]).toMatchObject({ groupsOverridden: true });
    expect(rows[0].groups.map((g: any) => g.id)).toEqual([g2.id]);
    await prisma.event.update({ where: { id: ev.eventId }, data: { conferenceGuide: false } });
    rows = (await http.get(`${ev.base}/attendees`).set(ev.org.F).expect(200)).body;
    expect(Object.keys(rows[0])).toEqual(todays);
  });

  it('switch off keeps the speaker and group links; the staff view still lists them, the public view does not', async () => {
    const ev = await publishedEvent(V, 'OffLinks');
    await on(ev);
    const [p1] = await addPerformers(ev, ['P1']);
    const [g] = (await put(ev, 'groups', { items: [{ name: 'G', ticketTypeIds: [] }] }).expect(200)).body.groups;
    const [s1] = await addSessions(ev, 1);
    await put(ev, 'sessions', { items: [{ ...sessionItems([s1])[0], groupIds: [g.id], performerIds: [p1.id] }] }).expect(200);
    await put(ev, 'conference-guide', { enabled: false }).expect(200);
    const staff = (await http.get(ev.base).set(ev.org.O).expect(200)).body;
    expect(staff.sessions[0]).toMatchObject({ groupIds: [g.id], performerIds: [p1.id] });
    const pub = await publicDetail(ev);
    expect(Object.keys(pub.sessions[0])).toEqual(['id', 'title', 'titleMy', 'description', 'descriptionMy', 'location', 'startsAt', 'endsAt']);
    expect(pub).not.toHaveProperty('groups');
  });

  it('attendee CSV: a groups column only with the switch on; the switch-off file is today\'s', async () => {
    const ev = await publishedEvent(V, 'Csv');
    const H = await consumer();
    await register(H, ev);
    const csv = async () => (await http.get(`${ev.base}/attendees.csv`).set(ev.org.O).expect(200)).text as string;
    const off = await csv();
    expect(off.split('\r\n')[0]).toBe('ticket,holder,phone,ticket_type,price_mmk,status,order,order_status,promo_code,discount,purchased_at_mmt,checked_in_at_mmt,gate,transfers,complimentary,seat'.replace(/^/, '\uFEFF'));
    await on(ev);
    await put(ev, 'groups', { items: [{ name: 'Alpha', ticketTypeIds: [ev.ttId] }, { name: 'Beta', ticketTypeIds: [ev.ttId] }] }).expect(200);
    const lines = (await csv()).split('\r\n');
    expect(lines[0].endsWith(',complimentary,seat,groups')).toBe(true);
    expect(lines[1].endsWith(',"Alpha; Beta"')).toBe(true);
    await put(ev, 'conference-guide', { enabled: false }).expect(200);
    expect(await csv()).toBe(off);
  });

  it('day notes outside the event dates after the dates moved: the staff view keeps them, the public view leaves them out', async () => {
    const startsAt = new Date('2027-05-10T03:30:00Z');
    const ev = await publishedEvent(V, 'NotesMoved', { startsAt, endsAt: new Date(startsAt.getTime() + 3 * 3600e3) });
    await on(ev);
    await put(ev, 'day-notes', { items: [{ day: '2027-05-10', body: 'In' }] }).expect(200);
    await prisma.eventDayNote.create({ data: { eventId: ev.eventId, day: new Date('2027-05-20T00:00:00Z'), body: 'Left behind' } });
    const staff = (await http.get(ev.base).set(ev.org.O).expect(200)).body;
    expect(staff.dayNotes.map((n: any) => n.day)).toEqual(['2027-05-10', '2027-05-20']);
    expect((await publicDetail(ev)).dayNotes.map((n: any) => n.day)).toEqual(['2027-05-10']);
  });

  // ───────────── re-review ─────────────

  describe('re-review (unverified organizer, published event)', () => {
    const guideEvent = async (name: string) => {
      const ev = await publishedEvent(U, name);
      await on(ev);
      return ev;
    };
    /** Sets up one of each guide item (written directly: this is the state before the edit under test). */
    const seed = async (ev: Ev) => {
      const sessions = await addSessions(ev, 2); // switch is on, but these edits are the setup: put the event back afterwards
      await setStatus(ev, 'PUBLISHED');
      const g = await prisma.eventGroup.create({ data: { eventId: ev.eventId, name: 'G', nameMy: 'ဂ', color: '#112233', sortOrder: 0 } });
      const g2 = await prisma.eventGroup.create({ data: { eventId: ev.eventId, name: 'G2', sortOrder: 1 } });
      await prisma.ticketTypeGroup.create({ data: { ticketTypeId: ev.ttId, groupId: g.id } });
      const p = await prisma.eventPerformer.create({ data: { eventId: ev.eventId, name: 'P' } });
      const p2 = await prisma.eventPerformer.create({ data: { eventId: ev.eventId, name: 'P2', sortOrder: 1 } });
      const card = async (title: string, isPublic: boolean, sortOrder: number) =>
        prisma.eventInfoCard.create({ data: { eventId: ev.eventId, icon: 'info', title, body: 'b', isPublic, sortOrder } });
      const pub1 = await card('Pub1', true, 0);
      const hold = await card('Hold', false, 1);
      const pub2 = await card('Pub2', true, 2);
      return { sessions, g, g2, p, p2, pub1, hold, pub2 };
    };
    const card = (c: { id: string; title: string; isPublic: boolean }, extra: object = {}) => ({ id: c.id, kind: 'CARD', icon: 'info', title: c.title, body: 'b', phones: [], isPublic: c.isPublic, ...extra });
    const sess = (s: any, extra: object = {}) => ({ id: s.id, title: s.title, startsAt: s.startsAt, endsAt: s.endsAt, ...extra });

    it('switching on: re-review only when there is guide content that was never public', async () => {
      const empty = await publishedEvent(U, 'SwitchEmpty');
      let r = await put(empty, 'conference-guide', { enabled: true }).expect(200);
      expect(r.body.reReviewRequired).toBe(false);
      expect(await status(empty)).toBe('PUBLISHED');
      const cases: [string, (ev: Ev) => Promise<unknown>][] = [
        ['group', (ev) => prisma.eventGroup.create({ data: { eventId: ev.eventId, name: 'G' } })],
        ['day note', (ev) => prisma.eventDayNote.create({ data: { eventId: ev.eventId, day: new Date('2027-01-01'), body: 'b' } })],
        ['public card', (ev) => prisma.eventInfoCard.create({ data: { eventId: ev.eventId, icon: 'info', title: 'T', isPublic: true } })],
        ['session extra', async (ev) => { const [s] = await addSessions0(ev); await prisma.eventSession.update({ where: { id: s.id }, data: { note: 'n' } }); }],
        ['session group link', async (ev) => { const [s] = await addSessions0(ev); const g = await prisma.eventGroup.create({ data: { eventId: ev.eventId, name: 'G' } }); await prisma.sessionGroup.create({ data: { sessionId: s.id, groupId: g.id } }); }],
        ['session speaker link', async (ev) => { const [s] = await addSessions0(ev); const p = await prisma.eventPerformer.create({ data: { eventId: ev.eventId, name: 'P' } }); await prisma.sessionPerformer.create({ data: { sessionId: s.id, performerId: p.id } }); }],
      ];
      const addSessions0 = async (ev: Ev) => [await prisma.eventSession.create({ data: { eventId: ev.eventId, title: 'S', ...{ startsAt: ev.startsAt, endsAt: new Date(ev.startsAt.getTime() + 3600e3) } } })];
      for (const [name, setup] of cases) {
        const ev = await publishedEvent(U, `SwitchOn ${name}`);
        await setup(ev);
        r = await put(ev, 'conference-guide', { enabled: true }).expect(200);
        expect([name, r.body.reReviewRequired, await status(ev)]).toEqual([name, true, 'SUBMITTED']);
      }
      // holder-only card, ticket-type link, tickets: not public content
      const quiet = await publishedEvent(U, 'SwitchQuiet');
      await prisma.eventInfoCard.create({ data: { eventId: quiet.eventId, icon: 'wifi', title: 'W', isPublic: false } });
      r = await put(quiet, 'conference-guide', { enabled: true }).expect(200);
      expect([r.body.reReviewRequired, await status(quiet)]).toEqual([false, 'PUBLISHED']);
      // a verified organizer is never sent back
      const ver = await publishedEvent(V, 'SwitchVerified');
      await prisma.eventGroup.create({ data: { eventId: ver.eventId, name: 'G' } });
      r = await put(ver, 'conference-guide', { enabled: true }).expect(200);
      expect([r.body.reReviewRequired, await status(ver)]).toEqual([false, 'PUBLISHED']);
      // switching off never re-reviews, even with content
      const off = await guideEvent('SwitchOff');
      await prisma.eventGroup.create({ data: { eventId: off.eventId, name: 'G' } });
      r = await put(off, 'conference-guide', { enabled: false }).expect(200);
      expect([r.body.reReviewRequired, await status(off)]).toEqual([false, 'PUBLISHED']);
      // a draft is never "sent back"
      const draftOrg = await http.post(`/v1/organizations/${U.id}/events`).set(U.O).send({ categoryId: (await http.get('/v1/categories').expect(200)).body[0].children[0].id, title: `Draft ${tag}`, format: 'IN_PERSON', venue: { name: 'Hall', city: 'Yangon' }, startsAt: new Date(Date.now() + 9 * 86400e3).toISOString(), endsAt: new Date(Date.now() + 9 * 86400e3 + 3600e3).toISOString() }).expect(201);
      await prisma.eventGroup.create({ data: { eventId: draftOrg.body.id, name: 'G' } });
      r = await http.put(`/v1/organizations/${U.id}/events/${draftOrg.body.id}/conference-guide`).set(U.O).send({ enabled: true }).expect(200);
      expect(r.body.reReviewRequired).toBe(false);
    });

    it('sessions with the switch on: only added/removed, title, titleMy, description, descriptionMy, location, times, speakers re-review', async () => {
      const ev = await guideEvent('ReSessions');
      const s = await seed(ev);
      const [s1, s2] = s.sessions;
      const send = async (items: object[]) => {
        await setStatus(ev, 'PUBLISHED');
        const r = await put(ev, 'sessions', { items }).expect(200);
        return [r.body.reReviewRequired, await status(ev)];
      };
      const both = [sess(s1), sess(s2)];
      // never
      const quiet: object[][] = [
        both,
        [sess(s1, { kind: 'Keynote', kindMy: 'မြန်မာ', dressCode: 'Formal', dressCodeMy: 'x', note: 'n', noteMy: 'm', doorsAt: s1.startsAt }), sess(s2)],
        [sess(s1, { groupIds: [s.g.id, s.g2.id] }), sess(s2, { groupIds: [] })],
        [sess(s1, { title: s1.title, location: null }), sess(s2)], // same values again (location was never set)
        [sess(s1, { performerIds: [] }), sess(s2)], // already none
      ];
      for (const items of quiet) expect(await send(items)).toEqual([false, 'PUBLISHED']);
      // sets speakers: that is a change
      expect(await send([sess(s1, { performerIds: [s.p.id] }), sess(s2)])).toEqual([true, 'SUBMITTED']);
      expect(await send([sess(s1, { performerIds: [s.p.id] }), sess(s2)])).toEqual([false, 'PUBLISHED']); // same again
      expect(await send([sess(s1, { performerIds: [s.p.id, s.p2.id] }), sess(s2)])).toEqual([true, 'SUBMITTED']);
      expect(await send([sess(s1, { performerIds: [s.p2.id, s.p.id] }), sess(s2)])).toEqual([true, 'SUBMITTED']); // order is part of the line-up
      expect(await send([sess(s1, { performerIds: [] }), sess(s2)])).toEqual([true, 'SUBMITTED']);
      const later = (x: any, h: number) => new Date(new Date(x.startsAt).getTime() + h * 3600e3).toISOString();
      const triggers: object[][] = [
        [sess(s1, { title: 'New title' }), sess(s2)],
        [sess(s1, { titleMy: 'ခေါင်းစဉ်' }), sess(s2)],
        [sess(s1, { description: 'd' }), sess(s2)],
        [sess(s1, { descriptionMy: 'd' }), sess(s2)],
        [sess(s1, { location: 'Hall' }), sess(s2)],
        [sess(s1, { startsAt: later(s1, 0.25) }), sess(s2)],
        [sess(s1, { endsAt: later(s1, 2) }), sess(s2)],
        [sess(s1)], // removed
        [sess(s1), sess(s2), { title: 'Added', startsAt: later(s2, 3), endsAt: later(s2, 4) }],
      ];
      for (const items of triggers) {
        expect(await send(items)).toEqual([true, 'SUBMITTED']);
        // put things back for the next case
        await prisma.eventSession.deleteMany({ where: { eventId: ev.eventId } });
        const back = await prisma.eventSession.createMany({ data: [s1, s2].map((x) => ({ id: x.id, eventId: ev.eventId, title: x.title, startsAt: new Date(x.startsAt), endsAt: new Date(x.endsAt) })) });
        expect(back.count).toBe(2);
      }
    });

    it('empty strings are nothing entered: "" against a stored null does not re-review, and empty extras are not content', async () => {
      const ev = await guideEvent('ReBlank');
      const s = await seed(ev);
      const [s1, s2] = s.sessions;
      const send = async (path: string, items: object[]) => {
        await setStatus(ev, 'PUBLISHED');
        const r = await put(ev, path, { items }).expect(200);
        return [r.body.reReviewRequired, await status(ev)];
      };
      expect(await send('sessions', [sess(s1, { titleMy: '', description: '', descriptionMy: '', location: '', kind: '', kindMy: '', dressCode: '', dressCodeMy: '', note: '', noteMy: '' }), sess(s2)])).toEqual([false, 'PUBLISHED']);
      expect(await prisma.eventSession.findUniqueOrThrow({ where: { id: s1.id } })).toMatchObject({ kind: null, note: null, dressCode: null });
      expect(await send('groups', [{ id: s.g.id, name: 'G', nameMy: 'ဂ', color: '#112233', ticketTypeIds: [] }, { id: s.g2.id, name: 'G2', nameMy: '', ticketTypeIds: [] }])).toEqual([false, 'PUBLISHED']);
      expect(await send('info-cards', [card(s.pub1, { titleMy: '', bodyMy: '' }), card(s.hold), card(s.pub2, { bodyMy: '' })])).toEqual([false, 'PUBLISHED']);
      expect(await prisma.eventInfoCard.findUniqueOrThrow({ where: { id: s.pub1.id } })).toMatchObject({ titleMy: null, bodyMy: null });
      // switching on with only empty-string extras is not public content
      const ev2 = await publishedEvent(U, 'BlankSwitch');
      await prisma.eventSession.create({ data: { eventId: ev2.eventId, title: 'S', startsAt: ev2.startsAt, endsAt: new Date(ev2.startsAt.getTime() + 3600e3), kind: '', kindMy: '', dressCode: '', dressCodeMy: '', note: '', noteMy: '' } });
      const r = await put(ev2, 'conference-guide', { enabled: true }).expect(200);
      expect([r.body.reReviewRequired, await status(ev2)]).toEqual([false, 'PUBLISHED']);
    });

    it('an equal time written with an offset (+06:30) is no change', async () => {
      const ev = await guideEvent('ReOffset');
      const s = await seed(ev);
      const [s1, s2] = s.sessions;
      const yangon = (iso: string) => new Date(new Date(iso).getTime() + 6.5 * 3600e3).toISOString().replace('Z', '+06:30');
      await setStatus(ev, 'PUBLISHED');
      const r = await put(ev, 'sessions', { items: [sess(s1, { startsAt: yangon(s1.startsAt), endsAt: yangon(s1.endsAt) }), sess(s2)] }).expect(200);
      expect([r.body.reReviewRequired, await status(ev)]).toEqual([false, 'PUBLISHED']);
    });

    it('sessions with the switch off keep today\'s rule: any save re-reviews', async () => {
      const ev = await publishedEvent(U, 'ReSessionsOff');
      const [s1] = await addSessions(ev, 1);
      await setStatus(ev, 'PUBLISHED');
      const r = await put(ev, 'sessions', { items: [sess(s1)] }).expect(200);
      expect([r.body.reReviewRequired, await status(ev)]).toEqual([true, 'SUBMITTED']);
    });

    it('the line-up re-reviews with the switch off on any save, and with it on on a real change', async () => {
      for (const guide of [false, true]) {
        const ev = await publishedEvent(U, `ReLineup${guide}`);
        if (guide) await on(ev);
        const [p] = await addPerformers(ev, ['P']);
        await setStatus(ev, 'PUBLISHED');
        const r = await put(ev, 'performers', { items: [{ id: p.id, name: guide ? 'P renamed' : 'P' }] }).expect(200);
        expect([r.body.reReviewRequired, await status(ev)]).toEqual([true, 'SUBMITTED']);
      }
    });

    it('line-up with the guide on: only a real change re-reviews; with it off every save does', async () => {
      const ev = await guideEvent('ReLineupReal');
      const ps = (await addPerformers(ev, ['P1', 'P2'])) as any[];
      const [a, b] = ps;
      const send = async (items: object[]) => {
        await setStatus(ev, 'PUBLISHED');
        const r = await put(ev, 'performers', { items }).expect(200);
        return [r.body.reReviewRequired, await status(ev)];
      };
      const A = (x: object = {}) => ({ id: a.id, name: 'P1', ...x });
      const B = (x: object = {}) => ({ id: b.id, name: 'P2', ...x });
      expect(await send([A(), B()])).toEqual([false, 'PUBLISHED']);
      expect(await send([A({ nameMy: '', role: '', bio: '', bioMy: '', roleMy: '' }), B()])).toEqual([false, 'PUBLISHED']); // "" vs null
      for (const items of [[B(), A()], [A({ name: 'P1 renamed' }), B()], [A({ role: 'Host' }), B()], [A({ bio: 'x' }), B()], [A()], [A(), B(), { name: 'P3' }]]) {
        expect(await send(items)).toEqual([true, 'SUBMITTED']);
        await prisma.eventPerformer.deleteMany({ where: { eventId: ev.eventId } });
        await prisma.eventPerformer.createMany({ data: [{ id: a.id, eventId: ev.eventId, name: 'P1', sortOrder: 0 }, { id: b.id, eventId: ev.eventId, name: 'P2', sortOrder: 1 }] });
      }
      await prisma.event.update({ where: { id: ev.eventId }, data: { conferenceGuide: false } });
      expect(await send([A(), B()])).toEqual([true, 'SUBMITTED']); // switch off: today's rule
    });

    it('groups: added, removed, name, nameMy, color re-review; ticket-type links and order do not', async () => {
      const ev = await guideEvent('ReGroups');
      const s = await seed(ev);
      const send = async (items: object[]) => {
        await setStatus(ev, 'PUBLISHED');
        const r = await put(ev, 'groups', { items }).expect(200);
        return [r.body.reReviewRequired, await status(ev)];
      };
      const g1 = (extra: object = {}) => ({ id: s.g.id, name: 'G', nameMy: 'ဂ', color: '#112233', ticketTypeIds: [ev.ttId], ...extra });
      const g2 = (extra: object = {}) => ({ id: s.g2.id, name: 'G2', ticketTypeIds: [], ...extra });
      expect(await send([g1(), g2()])).toEqual([false, 'PUBLISHED']);
      expect(await send([g1({ ticketTypeIds: [ev.ttId, ev.tt2Id] }), g2({ ticketTypeIds: [ev.tt2Id] })])).toEqual([false, 'PUBLISHED']); // type links
      expect(await send([g2(), g1()])).toEqual([false, 'PUBLISHED']); // order
      for (const items of [
        [g1({ name: 'Renamed' }), g2()],
        [g1({ nameMy: 'ဃ' }), g2()],
        [g1({ nameMy: null }), g2()],
        [g1({ color: '#445566' }), g2()],
        [g1({ color: null }), g2()],
        [g1()], // removed
        [g1(), g2(), { name: 'Added', ticketTypeIds: [] }],
      ]) {
        expect(await send(items)).toEqual([true, 'SUBMITTED']);
        await prisma.eventGroup.deleteMany({ where: { eventId: ev.eventId } });
        await prisma.eventGroup.create({ data: { id: s.g.id, eventId: ev.eventId, name: 'G', nameMy: 'ဂ', color: '#112233', sortOrder: 0 } });
        await prisma.eventGroup.create({ data: { id: s.g2.id, eventId: ev.eventId, name: 'G2', sortOrder: 1 } });
      }
    });

    it('info cards: public added, edited (phones too), removed, moved among public, flipped re-review; holder-only never', async () => {
      const ev = await guideEvent('ReCards');
      const s = await seed(ev);
      const send = async (items: object[]) => {
        await setStatus(ev, 'PUBLISHED');
        const r = await put(ev, 'info-cards', { items }).expect(200);
        return [r.body.reReviewRequired, await status(ev)];
      };
      const reset = async () => {
        await prisma.eventInfoCard.deleteMany({ where: { eventId: ev.eventId } });
        for (const [i, c] of [s.pub1, s.hold, s.pub2].entries()) await prisma.eventInfoCard.create({ data: { ...c, sortOrder: i, phones: [] } });
      };
      const p1 = () => card(s.pub1);
      const h = (extra: object = {}) => card(s.hold, extra);
      const p2 = () => card(s.pub2);
      // never: holder-only edited / moved / removed / added / and no change at all
      for (const items of [
        [p1(), h(), p2()],
        [p1(), h({ body: 'new wifi code', phones: [{ label: 'Lead', number: '0912345678' }] }), p2()],
        [h(), p1(), p2()], // holder-only card moved, public order unchanged
        [p1(), p2(), h()],
        [p1(), p2()], // holder-only removed
        [p1(), h(), p2(), { kind: 'CARD', icon: 'wifi', title: 'New holder card', phones: [], isPublic: false }],
      ]) {
        expect(await send(items)).toEqual([false, 'PUBLISHED']);
        await reset();
      }
      for (const items of [
        [p1(), h(), p2(), { kind: 'CARD', icon: 'info', title: 'Added public', phones: [], isPublic: true }],
        [card(s.pub1, { title: 'Edited' }), h(), p2()],
        [card(s.pub1, { body: 'edited body' }), h(), p2()],
        [card(s.pub1, { phones: [{ label: 'A', number: '0912345678' }] }), h(), p2()],
        [p1(), h()], // public removed
        [p2(), h(), p1()], // moved among public
        [card(s.pub1, { isPublic: false }), h(), p2()], // flipped to holder-only
        [p1(), h({ isPublic: true }), p2()], // flipped to public
      ]) {
        expect(await send(items)).toEqual([true, 'SUBMITTED']);
        await reset();
      }
    });

    it('day-of corrections keep a published event on sale: Wi-Fi code, moving a person, extras, day notes, ticket-type links', async () => {
      const ev = await guideEvent('DayOf');
      const s = await seed(ev);
      const H = await consumer();
      await register(H, ev);
      const t = (await mine(H))[0];
      await notify.idle();
      const before = await noteCount(ev);
      const smsBefore = await prisma.smsLog.count();
      const steps: (() => Promise<unknown>)[] = [
        () => put(ev, 'info-cards', { items: [card(s.pub1), card(s.hold, { body: 'wifi-NEW-CODE' }), card(s.pub2)] }).expect(200),
        () => put(ev, `tickets/${t.id}/groups`, { groupIds: [s.g2.id] }).expect(200),
        () => http.delete(`${ev.base}/tickets/${t.id}/groups`).set(U.O).expect(200),
        () => put(ev, 'day-notes', { items: [{ day: new Date(ev.startsAt.getTime() + 6.5 * 3600e3).toISOString().slice(0, 10), body: 'Doors earlier' }] }).expect(200),
        () => put(ev, 'sessions', { items: [{ id: s.sessions[0].id, title: s.sessions[0].title, startsAt: s.sessions[0].startsAt, endsAt: s.sessions[0].endsAt, kind: 'Keynote', dressCode: 'Smart', note: 'Moved to Hall B door', doorsAt: s.sessions[0].startsAt, groupIds: [s.g.id] }, sess(s.sessions[1])] }).expect(200),
      ];
      for (const step of steps) {
        await step();
        expect(await status(ev)).toBe('PUBLISHED');
      }
      // groups: type-link edit only
      await put(ev, 'groups', { items: [{ id: s.g.id, name: 'G', nameMy: 'ဂ', color: '#112233', ticketTypeIds: [] }, { id: s.g2.id, name: 'G2', ticketTypeIds: [ev.ttId] }] }).expect(200);
      expect(await status(ev)).toBe('PUBLISHED');
      // buying, tickets, QR are untouched
      const ticket = (await mine(H))[0];
      expect(ticket).toMatchObject({ id: t.id, status: t.status, qr: t.qr });
      await notify.idle();
      expect(await noteCount(ev)).toEqual(before);
      expect(await prisma.smsLog.count()).toBe(smsBefore);
    });

    it('a verified organizer is never sent back, whatever changes', async () => {
      const ev = await publishedEvent(V, 'ReVerified');
      await on(ev);
      const [s1] = await addSessions(ev, 1);
      const [p] = await addPerformers(ev, ['P']);
      const g = (await put(ev, 'groups', { items: [{ name: 'G', ticketTypeIds: [] }] }).expect(200)).body.groups[0];
      for (const r of [
        await put(ev, 'sessions', { items: [{ ...sess(s1), title: 'Renamed', performerIds: [p.id], groupIds: [g.id] }] }).expect(200),
        await put(ev, 'groups', { items: [{ id: g.id, name: 'Renamed', ticketTypeIds: [] }] }).expect(200),
        await put(ev, 'info-cards', { items: [{ kind: 'CARD', icon: 'info', title: 'T', phones: [], isPublic: true }] }).expect(200),
        await put(ev, 'performers', { items: [{ id: p.id, name: 'Renamed' }] }).expect(200),
      ]) expect(r.body.reReviewRequired).toBe(false);
      expect(await status(ev)).toBe('PUBLISHED');
    });
  });

  it('another organization\'s event and ticket are 404 on the new routes', async () => {
    const mine_ = await publishedEvent(U, 'XOrgMine');
    const theirs = await publishedEvent(V, 'XOrgTheirs');
    await on(mine_);
    await on(theirs);
    const H = await consumer();
    await register(H, theirs);
    const theirTicket = (await mine(H))[0];
    const via = (ev: Ev, path: string) => `/v1/organizations/${U.id}/events/${ev.eventId}/${path}`; // U's token, V's event
    for (const [path, body] of [['conference-guide', { enabled: false }], ['groups', { items: [] }], ['day-notes', { items: [] }], ['info-cards', { items: [] }], ['sessions', { items: [] }], ['performers', { items: [] }]] as const) {
      await http.put(via(theirs, path)).set(U.O).send(body).expect(404);
    }
    await http.put(via(theirs, `tickets/${theirTicket.id}/groups`)).set(U.O).send({ groupIds: [] }).expect(404);
    await http.delete(via(theirs, `tickets/${theirTicket.id}/groups`)).set(U.O).expect(404);
    // U's own event with V's ticket id
    await http.put(via(mine_, `tickets/${theirTicket.id}/groups`)).set(U.O).send({ groupIds: [] }).expect(404);
    await http.delete(via(mine_, `tickets/${theirTicket.id}/groups`)).set(U.O).expect(404);
    expect((await prisma.ticket.findUniqueOrThrow({ where: { id: theirTicket.id } })).groupsOverridden).toBe(false);
  });

  it('guide edits send no SMS, inbox or push notifications', async () => {
    const ev = await publishedEvent(V, 'Quiet');
    await on(ev);
    const H = await consumer();
    await register(H, ev);
    await notify.idle();
    const smsBefore = await prisma.smsLog.count();
    const notesBefore = await prisma.notification.count({ where: { eventId: ev.eventId } });
    const [g] = (await put(ev, 'groups', { items: [{ name: 'G', ticketTypeIds: [ev.ttId] }] }).expect(200)).body.groups;
    await put(ev, 'info-cards', { items: [{ kind: 'CARD', icon: 'wifi', title: 'Wi-Fi', body: 'x', phones: [], isPublic: false }] }).expect(200);
    await put(ev, 'day-notes', { items: [{ day: new Date(ev.startsAt.getTime() + 6.5 * 3600e3).toISOString().slice(0, 10) /* the Yangon day, as the server checks */, body: 'Hello' }] }).expect(200);
    await put(ev, `tickets/${(await mine(H))[0].id}/groups`, { groupIds: [g.id] }).expect(200);
    await addSessions(ev, 1);
    await notify.idle();
    expect(await prisma.smsLog.count()).toBe(smsBefore);
    expect(await prisma.notification.count({ where: { eventId: ev.eventId } })).toBe(notesBefore);
  });
});
