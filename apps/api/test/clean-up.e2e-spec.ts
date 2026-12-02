/**
 * Clean-up after the guide rounds, server items 2-7, over HTTP against a real PostgreSQL: approve and publish under
 * the event row lock; FAQ, gallery and line-up saves re-review only on a real change; the dry run of the editors that
 * can send an event to review; what the admin review list carries; the attendees group filter; GET /v1/me/listings.
 * Skipped when DATABASE_URL is not set.
 */
import { INestApplication, ValidationPipe } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import { randomBytes, randomInt } from 'crypto';
import request from 'supertest';
import { AppModule } from '../src/app.module';
import { AuthService } from '../src/modules/auth/auth.service';
import { EventsService } from '../src/modules/events/events.service';
import { NotifyService } from '../src/modules/notifications/notify.service';
import { PrismaService } from '../src/modules/prisma/prisma.service';
import { gated, lockGate, queued } from './lock-gate';

const run = process.env.DATABASE_URL ? describe : describe.skip;
jest.setTimeout(180_000);

const IMG = `${(process.env.S3_PREFIX ?? 'dev').replace(/\/+$/, '')}/images/`;
const LISTING_KEYS = ['eventId', 'title', 'titleMy', 'startsAt', 'endsAt', 'state', 'source'];

run('Clean-up after the guide rounds (API)', () => {
  let app: INestApplication;
  let http: ReturnType<typeof request>;
  let prisma: PrismaService;
  let notify: NotifyService;
  let events: EventsService;
  const tag = randomBytes(4).toString('hex');
  const bearer = (t: string) => ({ Authorization: `Bearer ${t}` });
  type U = { h: Record<string, string>; id: string };

  async function consumer(name: string | null = `Person ${randomBytes(3).toString('hex')}`): Promise<U> {
    const local = `09${randomInt(700_000_000, 799_999_999)}`;
    const r1 = await http.post('/v1/auth/otp/request').send({ phone: local }).expect(200);
    const r2 = await http.post('/v1/auth/otp/verify').send({ phone: local, code: r1.body.devCode }).expect(200);
    const h = bearer(r2.body.accessToken as string);
    if (name) await http.put('/v1/me/profile').set(h).send({ displayName: name }).expect(200);
    const u = await prisma.user.findFirstOrThrow({ where: { phone: `+95${local.slice(1)}` } });
    return { h, id: u.id };
  }
  const acceptInvite = async (url: string) => {
    const r = await http.post(`/v1/auth/invitations/${url.split('/invite/')[1]}/accept`).send({ password: 'password-12345', displayName: 'T' }).expect(200);
    return bearer(r.body.accessToken as string);
  };

  let A: Record<string, string>;
  type Org = { id: string; O: Record<string, string> };
  let UO: Org; // unverified organizer
  let VO: Org; // verified organizer
  type Ev = { org: Org; eventId: string; ttId: string; tt2Id: string; base: string; startsAt: Date };

  async function mkOrg(n: string, verified: boolean): Promise<Org> {
    const org = await http.post('/v1/admin/organizations').set(A).send({ name: `CU ${n} ${tag}`, slug: `cu${n}-${tag}`, ownerEmail: `own${n}-cu-${tag}@e2e.test` }).expect(201);
    const id = org.body.organization.id as string;
    const O = await acceptInvite(org.body.inviteUrl);
    if (verified) await prisma.organization.update({ where: { id }, data: { kycStatus: 'APPROVED' } });
    return { id, O };
  }

  /** An event with two free ticket types: a draft, submitted, or published. */
  async function mkEvent(org: Org, name: string, stage: 'draft' | 'submitted' | 'published' = 'published', startsAt = new Date(Date.now() + 10 * 86400e3)): Promise<Ev> {
    const cats = await http.get('/v1/categories').expect(200);
    const ev = await http
      .post(`/v1/organizations/${org.id}/events`)
      .set(org.O)
      .send({ categoryId: cats.body[0].children[0].id, title: `${name} ${tag}`, titleMy: `${name} မြန်မာ`, format: 'IN_PERSON', venue: { name: 'Hall', city: 'Yangon' }, startsAt: startsAt.toISOString(), endsAt: new Date(startsAt.getTime() + 3 * 3600e3).toISOString() })
      .expect(201);
    const eventId = ev.body.id as string;
    const base = `/v1/organizations/${org.id}/events/${eventId}`;
    const mk = async (n: string) => (await http.post(`${base}/ticket-types`).set(org.O).send({ name: n, priceMmk: 0, quota: 50, maxPerOrder: 4 }).expect(201)).body.id as string;
    const ttId = await mk('Free');
    const tt2Id = await mk('Second');
    if (stage !== 'draft') {
      const sub = await http.post(`${base}/submit`).set(org.O).expect(200);
      if (stage === 'published' && sub.body.status !== 'PUBLISHED') await http.post(`/v1/admin/events/${eventId}/approve`).set(A).expect(200);
    }
    return { org, eventId, ttId, tt2Id, base, startsAt };
  }
  const row = (ev: Ev) => prisma.event.findUniqueOrThrow({ where: { id: ev.eventId } });
  const status = async (ev: Ev) => (await row(ev)).status;
  const setStatus = (ev: Ev, s: 'PUBLISHED' | 'SUBMITTED') => prisma.event.update({ where: { id: ev.eventId }, data: { status: s } });
  const put = (ev: Ev, path: string, body: object, qs = '') => http.put(`${ev.base}/${path}${qs}`).set(ev.org.O).send(body);
  const register = async (u: U, ev: Ev, ttId = ev.ttId) =>
    (await http.post(`/v1/events/${ev.eventId}/registrations`).set(u.h).send({ ticketTypeId: ttId, quantity: 1 }).expect(201)).body as { ticketIds: string[] };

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
    events = app.get(EventsService);
    const adm = await app.get(AuthService).createInvitation({ email: `adm-cu-${tag}@e2e.test`, platformRole: 'PLATFORM_ADMIN' });
    A = await acceptInvite(adm.url);
    UO = await mkOrg('u', false);
    VO = await mkOrg('v', true);
  });
  afterAll(async () => {
    await notify?.idle();
    await app?.close();
  });

  // ───────────── item 2: approve and publish under the event row lock ─────────────

  describe('approve and publish read the community settings under the row lock', () => {
    /** Holds the event row as setSettings does and changes the settings inside that transaction. */
    const settingsGate = (ev: Ev, data: object) =>
      lockGate(prisma, async (tx) => {
        await tx.$queryRaw`SELECT id FROM events WHERE id = ${ev.eventId}::uuid FOR UPDATE`;
        await tx.event.update({ where: { id: ev.eventId }, data });
      });
    const through = async (ev: Ev, data: object, call: () => request.Test) => {
      const gate = await settingsGate(ev, data);
      let p: Promise<request.Response> | undefined;
      try {
        p = call().then((r) => r);
        await queued(prisma, [gate.pid]);
      } finally {
        gate.release();
        await gate.done;
      }
      return p!;
    };

    it('approve waits for a settings save on the same row', async () => {
      const ev = await mkEvent(UO, 'ApproveLock', 'submitted');
      expect(await status(ev)).toBe('SUBMITTED');
      const r = await through(ev, { community: true, attendeeListMode: 'DEFAULT_LISTED' }, () => http.post(`/v1/admin/events/${ev.eventId}/approve`).set(A));
      expect(r.status).toBe(200);
      const e = await row(ev);
      expect([e.status, e.community, e.attendeeListMode]).toEqual(['PUBLISHED', true, 'DEFAULT_LISTED']);
      expect(e.attendeeListDefaultSince).not.toBeNull();
      expect(r.body.attendeeListDefaultSince).not.toBeNull();

      // the other way: listed by default waiting for review, switched to opt-in during the approval
      const ev2 = await mkEvent(UO, 'ApproveLock2', 'submitted');
      await prisma.event.update({ where: { id: ev2.eventId }, data: { community: true, attendeeListMode: 'DEFAULT_LISTED', attendeeListDefaultSince: null } });
      const r2 = await through(ev2, { attendeeListMode: 'OPT_IN' }, () => http.post(`/v1/admin/events/${ev2.eventId}/approve`).set(A));
      expect(r2.status).toBe(200);
      const e2 = await row(ev2);
      expect([e2.status, e2.attendeeListMode, e2.attendeeListDefaultSince]).toEqual(['PUBLISHED', 'OPT_IN', null]);
    });

    it('a verified organizer\'s submit waits for a settings save on the same row', async () => {
      const ev = await mkEvent(VO, 'SubmitLock', 'draft');
      const r = await through(ev, { community: true, attendeeListMode: 'DEFAULT_LISTED' }, () => http.post(`${ev.base}/submit`).set(VO.O));
      expect(r.status).toBe(200);
      const e = await row(ev);
      expect([e.status, e.community, e.attendeeListMode]).toEqual(['PUBLISHED', true, 'DEFAULT_LISTED']);
      expect(e.attendeeListDefaultSince).not.toBeNull();

      const ev2 = await mkEvent(VO, 'SubmitLock2', 'draft');
      await prisma.event.update({ where: { id: ev2.eventId }, data: { community: true, attendeeListMode: 'DEFAULT_LISTED', attendeeListDefaultSince: null } });
      const r2 = await through(ev2, { attendeeListMode: 'OPT_IN' }, () => http.post(`${ev2.base}/submit`).set(VO.O));
      expect(r2.status).toBe(200);
      const e2 = await row(ev2);
      expect([e2.status, e2.attendeeListMode, e2.attendeeListDefaultSince]).toEqual(['PUBLISHED', 'OPT_IN', null]);
    });

    it('approve and submit keep their answers: 404, 409, problems', async () => {
      await http.post(`/v1/admin/events/00000000-0000-4000-8000-000000000001/approve`).set(A).expect(404);
      const pub = await mkEvent(UO, 'ApproveTwice');
      await http.post(`/v1/admin/events/${pub.eventId}/approve`).set(A).expect(409);
      await http.post(`${pub.base}/submit`).set(UO.O).expect(409);
      const cats = await http.get('/v1/categories').expect(200);
      const bare = await http
        .post(`/v1/organizations/${VO.id}/events`)
        .set(VO.O)
        .send({ categoryId: cats.body[0].children[0].id, title: `Bare ${tag}`, format: 'IN_PERSON', startsAt: new Date(Date.now() + 9 * 86400e3).toISOString(), endsAt: new Date(Date.now() + 9 * 86400e3 + 3600e3).toISOString() })
        .expect(201);
      const r = await http.post(`/v1/organizations/${VO.id}/events/${bare.body.id}/submit`).set(VO.O).expect(400);
      expect(r.body.problems).toEqual(['Add at least one ticket type', 'In-person and hybrid events need a venue']);
    });

    it('a list save queued behind an approval sees it publish and sends the event back to review', async () => {
      const ev = await mkEvent(UO, 'SaveVsApprove', 'submitted');
      const [approve, save] = await gated(
        prisma,
        (tx) => tx.$queryRaw`SELECT id FROM events WHERE id = ${ev.eventId}::uuid FOR UPDATE`,
        () => http.post(`/v1/admin/events/${ev.eventId}/approve`).set(A).then((r) => r),
        () => put(ev, 'faqs', { items: [{ question: 'Added late?', answer: 'Yes' }] }).then((r) => r),
      );
      expect([approve.status, save.status, save.body.reReviewRequired]).toEqual([200, 200, true]);
      const e = await row(ev);
      expect(e.status).toBe('SUBMITTED'); // never "published with content nobody reviewed"
      expect(await prisma.eventFaq.count({ where: { eventId: ev.eventId } })).toBe(1);
    });

    it('a list save writes its content and the status change together, under the row lock', async () => {
      const ev = await mkEvent(UO, 'SaveAtomic');
      await put(ev, 'faqs', { items: [{ question: 'Old?', answer: 'Old' }] }).expect(200);
      await setStatus(ev, 'PUBLISHED');
      // NO KEY UPDATE: blocks the row lock and any status update, but not the child rows' inserts (their foreign key
      // only key-shares the event row), so content written outside the status change's transaction would show here
      const gate = await lockGate(prisma, (tx) => tx.$queryRaw`SELECT id FROM events WHERE id = ${ev.eventId}::uuid FOR NO KEY UPDATE`);
      let p: Promise<request.Response> | undefined;
      try {
        p = put(ev, 'faqs', { items: [{ question: 'New?', answer: 'New' }] }).then((r) => r);
        await queued(prisma, [gate.pid]);
        // waiting for the lock: nothing of the save is visible yet
        expect((await prisma.eventFaq.findMany({ where: { eventId: ev.eventId } })).map((f) => f.question)).toEqual(['Old?']);
        expect(await status(ev)).toBe('PUBLISHED');
      } finally {
        gate.release();
        await gate.done;
      }
      const r = await p!;
      expect([r.status, r.body.reReviewRequired, r.body.status]).toEqual([200, true, 'SUBMITTED']);
      expect((await prisma.eventFaq.findMany({ where: { eventId: ev.eventId } })).map((f) => f.question)).toEqual(['New?']);
    });
  });

  // ───────────── item 3: FAQ, gallery and line-up re-review only on a real change ─────────────

  describe('FAQ, gallery and line-up', () => {
    const faqs = [
      { question: 'Food?', questionMy: 'အစားအစာ', answer: 'Yes', answerMy: 'ရှိ' },
      { question: 'Parking?', answer: 'No' },
    ];
    const media = [
      { key: `${IMG}a.png`, caption: 'A', captionMy: 'က' },
      { key: `${IMG}b.png` },
    ];
    /** An unverified organizer's published event with an FAQ, a gallery and a line-up (guide off unless `guide`). */
    async function stocked(name: string, org = UO, guide = false) {
      const ev = await mkEvent(org, name);
      if (guide) await prisma.event.update({ where: { id: ev.eventId }, data: { conferenceGuide: true } });
      await put(ev, 'faqs', { items: faqs }).expect(200);
      await put(ev, 'media', { items: media }).expect(200);
      const ps = (await put(ev, 'performers', { items: [{ name: 'P1', role: 'Host' }, { name: 'P2' }] }).expect(200)).body.performers as { id: string }[];
      await setStatus(ev, 'PUBLISHED');
      const send = async (path: string, items: object[]) => {
        await setStatus(ev, 'PUBLISHED');
        const r = await put(ev, path, { items }).expect(200);
        return [path, r.body.reReviewRequired, await status(ev)];
      };
      const P1 = (x: object = {}) => ({ id: ps[0].id, name: 'P1', role: 'Host', ...x });
      const P2 = (x: object = {}) => ({ id: ps[1].id, name: 'P2', ...x });
      const reset = async () => {
        await prisma.eventFaq.deleteMany({ where: { eventId: ev.eventId } });
        await prisma.eventFaq.createMany({ data: faqs.map((x, i) => ({ ...x, eventId: ev.eventId, sortOrder: i })) });
        await prisma.eventMedia.deleteMany({ where: { eventId: ev.eventId } });
        await prisma.eventMedia.createMany({ data: media.map((x, i) => ({ ...x, eventId: ev.eventId, sortOrder: i })) });
        await prisma.eventPerformer.deleteMany({ where: { eventId: ev.eventId } });
        await prisma.eventPerformer.createMany({ data: [{ id: ps[0].id, eventId: ev.eventId, name: 'P1', role: 'Host', sortOrder: 0 }, { id: ps[1].id, eventId: ev.eventId, name: 'P2', sortOrder: 1 }] });
      };
      return { ev, send, P1, P2, reset };
    }

    it('a no-op FAQ, gallery or line-up save keeps the event on sale', async () => {
      for (const guide of [false, true]) {
        const { ev, send, P1, P2 } = await stocked(`NoOp${guide}`, UO, guide);
        const H = await consumer();
        await register(H, ev);
        await notify.idle();
        const notes = await prisma.notification.count({ where: { eventId: ev.eventId } });
        const since = (await row(ev)).submittedAt;
        const quiet: [string, object[]][] = [
          ['faqs', faqs],
          ['faqs', [{ ...faqs[0] }, { ...faqs[1], questionMy: '', answerMy: '' }]], // "" is nothing entered
          ['media', media],
          ['media', [media[0], { ...media[1], caption: '', captionMy: '' }]],
          ['performers', [P1(), P2()]],
          ['performers', [P1({ nameMy: '', roleMy: '', bio: '', bioMy: '' }), P2({ role: '' })]],
        ];
        for (const [path, items] of quiet) expect(await send(path, items)).toEqual([path, false, 'PUBLISHED']);
        await notify.idle();
        expect(await prisma.notification.count({ where: { eventId: ev.eventId } })).toBe(notes);
        expect((await row(ev)).submittedAt).toEqual(since);
      }
    });

    it('a real change still re-reviews', async () => {
      const { ev, send, P1, P2, reset } = await stocked('Real');
      const changes: [string, object[]][] = [
        ['faqs', [{ ...faqs[0], answer: 'Yes, food trucks' }, faqs[1]]],
        ['faqs', [{ ...faqs[0], questionMy: 'အစား' }, faqs[1]]],
        ['faqs', [faqs[0], { ...faqs[1], answerMy: 'မရှိ' }]],
        ['faqs', [faqs[1], faqs[0]]], // reorder
        ['faqs', [...faqs, { question: 'Wi-Fi?', answer: 'Yes' }]], // add
        ['faqs', [faqs[0]]], // remove
        ['faqs', []],
        ['media', [{ ...media[0], caption: 'New caption' }, media[1]]],
        ['media', [{ ...media[0], captionMy: 'ခ' }, media[1]]],
        ['media', [{ ...media[0], key: `${IMG}c.png` }, media[1]]], // new image
        ['media', [media[1], media[0]]],
        ['media', [...media, { key: `${IMG}d.png` }]],
        ['media', [media[0]]],
        ['performers', [P1({ name: 'P1 renamed' }), P2()]],
        ['performers', [P1({ bioMy: 'အတ္ထုပ္ပတ္တိ' }), P2()]],
        ['performers', [P1({ photoKey: `${IMG}p.png` }), P2()]],
        ['performers', [P2(), P1()]],
        ['performers', [P1()]],
        ['performers', [P1(), P2(), { name: 'P3' }]],
        ['performers', [P1(), { name: 'P2' }]], // same name, but a new row (its session links would go)
      ];
      for (const [path, items] of changes) {
        expect(await send(path, items)).toEqual([path, true, 'SUBMITTED']);
        await reset();
      }
      // a verified organizer is never sent back
      const v = await stocked('RealVerified', VO);
      for (const [path, items] of [['faqs', [faqs[1]]], ['media', []], ['performers', [{ name: 'New' }]]] as [string, object[]][]) {
        expect(await v.send(path, items)).toEqual([path, false, 'PUBLISHED']);
      }
    });
  });

  // ───────────── item 4: dry run ─────────────

  describe('dry run', () => {
    /** Everything a save could write, for "nothing written". */
    const snapshot = async (eventId: string) => {
      const [e, sessions, sessionGroups, sessionPerformers, performers, media, faqs, groups, typeGroups, notes, cards, companies, venue, audits] = await Promise.all([
        prisma.event.findUniqueOrThrow({ where: { id: eventId } }),
        prisma.eventSession.findMany({ where: { eventId }, orderBy: { id: 'asc' } }),
        prisma.sessionGroup.findMany({ where: { session: { eventId } }, orderBy: [{ sessionId: 'asc' }, { groupId: 'asc' }] }),
        prisma.sessionPerformer.findMany({ where: { session: { eventId } }, orderBy: [{ sessionId: 'asc' }, { performerId: 'asc' }] }),
        prisma.eventPerformer.findMany({ where: { eventId }, orderBy: { id: 'asc' } }),
        prisma.eventMedia.findMany({ where: { eventId }, orderBy: { id: 'asc' } }),
        prisma.eventFaq.findMany({ where: { eventId }, orderBy: { id: 'asc' } }),
        prisma.eventGroup.findMany({ where: { eventId }, orderBy: { id: 'asc' } }),
        prisma.ticketTypeGroup.findMany({ where: { group: { eventId } }, orderBy: [{ ticketTypeId: 'asc' }, { groupId: 'asc' }] }),
        prisma.eventDayNote.findMany({ where: { eventId }, orderBy: { id: 'asc' } }),
        prisma.eventInfoCard.findMany({ where: { eventId }, orderBy: { id: 'asc' } }),
        prisma.eventCompany.findMany({ where: { eventId }, orderBy: { id: 'asc' } }),
        prisma.venue.findMany({ where: { events: { some: { id: eventId } } } }),
        prisma.auditLog.count({ where: { entityId: eventId } }),
      ]);
      return { e, sessions, sessionGroups, sessionPerformers, performers, media, faqs, groups, typeGroups, notes, cards, companies, venue, audits };
    };

    it('dry run writes nothing and drops no cache; its answer is the real save\'s', async () => {
      const ev = await mkEvent(UO, 'Dry');
      await prisma.event.update({ where: { id: ev.eventId }, data: { conferenceGuide: true, community: true, companiesPublic: true } });
      // Content written while unpublished, then back on sale
      const sessions = (await put(ev, 'sessions', { items: [{ title: 'S1', startsAt: ev.startsAt.toISOString(), endsAt: new Date(ev.startsAt.getTime() + 3600e3).toISOString() }] }).expect(200)).body.sessions;
      const performers = (await put(ev, 'performers', { items: [{ name: 'P1' }] }).expect(200)).body.performers;
      await put(ev, 'media', { items: [{ key: `${IMG}a.png` }] }).expect(200);
      await put(ev, 'faqs', { items: [{ question: 'Q1?', answer: 'A1' }] }).expect(200);
      const groups = (await put(ev, 'groups', { items: [{ name: 'G', ticketTypeIds: [ev.ttId] }] }).expect(200)).body.groups;
      const day = new Date(ev.startsAt.getTime() + 6.5 * 3600e3).toISOString().slice(0, 10);
      await put(ev, 'day-notes', { items: [{ day, body: 'Hello' }] }).expect(200);
      const cards = (await put(ev, 'info-cards', { items: [{ kind: 'CARD', icon: 'info', title: 'T', phones: [], isPublic: true }] }).expect(200)).body.infoCards;
      const companies = (await put(ev, 'companies', { items: [{ name: 'Co' }] }).expect(200)).body.companies;
      await prisma.event.update({ where: { id: ev.eventId }, data: { status: 'PUBLISHED', submittedAt: new Date('2026-01-01T00:00:00Z') } });
      const H = await consumer();
      await register(H, ev);
      await notify.idle();

      const s1 = { id: sessions[0].id, title: 'S1', startsAt: sessions[0].startsAt, endsAt: sessions[0].endsAt };
      const later = new Date(ev.startsAt.getTime() + 86400e3);
      // [method, path, body, would re-review]
      const cases: ['put' | 'patch', string, object, boolean][] = [
        ['patch', '', { summary: 'New summary' }, true],
        ['patch', '', { startsAt: later.toISOString(), endsAt: new Date(later.getTime() + 3600e3).toISOString() }, true], // would also tell ticket holders
        ['patch', '', { transfersEnabled: false }, false],
        ['put', 'sessions', { items: [s1] }, false],
        ['put', 'sessions', { items: [{ ...s1, title: 'S1 renamed' }] }, true],
        ['put', 'performers', { items: [{ id: performers[0].id, name: 'P1' }] }, false],
        ['put', 'performers', { items: [{ id: performers[0].id, name: 'P1 renamed' }] }, true],
        ['put', 'media', { items: [{ key: `${IMG}a.png`, caption: '' }] }, false],
        ['put', 'media', { items: [{ key: `${IMG}b.png` }] }, true],
        ['put', 'faqs', { items: [{ question: 'Q1?', answer: 'A1' }] }, false],
        ['put', 'faqs', { items: [] }, true],
        ['put', 'groups', { items: [{ id: groups[0].id, name: 'G', ticketTypeIds: [] }] }, false],
        ['put', 'groups', { items: [{ id: groups[0].id, name: 'G2', ticketTypeIds: [ev.ttId] }] }, true],
        ['put', 'day-notes', { items: [] }, false],
        ['put', 'info-cards', { items: [{ id: cards[0].id, kind: 'CARD', icon: 'info', title: 'T', phones: [], isPublic: true }] }, false],
        ['put', 'info-cards', { items: [] }, true],
        ['put', 'companies', { items: [{ id: companies[0].id, name: 'Co' }] }, false],
        ['put', 'companies', { items: [{ id: companies[0].id, name: 'Co renamed' }] }, true],
      ];
      const forget = jest.spyOn(events, 'forgetPublic');
      const changed = jest.spyOn(notify, 'eventChanged');
      try {
        for (const [method, path, body, expected] of cases) {
          const url = path ? `${ev.base}/${path}` : ev.base;
          for (const qs of ['?dryRun=1', '?dryRun=true']) {
            const before = await snapshot(ev.eventId);
            forget.mockClear();
            changed.mockClear();
            const r = await http[method](`${url}${qs}`).set(UO.O).send(body);
            expect([method, path, r.status, r.body]).toEqual([method, path, 200, { dryRun: true, reReviewRequired: expected }]);
            await notify.idle();
            expect(await snapshot(ev.eventId)).toEqual(before);
            expect([path, forget.mock.calls.length, changed.mock.calls.length]).toEqual([path, 0, 0]);
          }
          // the real save gives the same answer
          const real = await http[method](url).set(UO.O).send(body).expect(200);
          expect([method, path, real.body.reReviewRequired]).toEqual([method, path, expected]);
          await notify.idle();
          await prisma.event.update({ where: { id: ev.eventId }, data: { status: 'PUBLISHED' } });
        }
        // dryRun=0 / false is a real save
        const r = await put(ev, 'faqs', { items: [{ question: 'Q2?', answer: 'A2' }] }, '?dryRun=false').expect(200);
        expect(r.body).toMatchObject({ reReviewRequired: true, status: 'SUBMITTED' });
      } finally {
        forget.mockRestore();
        changed.mockRestore();
      }
    });

    it('dry run validates as the save does: 400, 404, 409', async () => {
      const ev = await mkEvent(UO, 'DryVal');
      const before = await snapshot(ev.eventId);
      await http.patch(`${ev.base}?dryRun=1`).set(UO.O).send({ endsAt: new Date(ev.startsAt.getTime() - 3600e3).toISOString() }).expect(400);
      await http.patch(`${ev.base}?dryRun=yes`).set(UO.O).send({ summary: 'x' }).expect(400);
      await put(ev, 'faqs', { items: [{ question: '?', answer: '' }] }, '?dryRun=1').expect(400);
      await put(ev, 'media', { items: [{ key: 'prod/images/other.png' }] }, '?dryRun=1').expect(400);
      await put(ev, 'performers', { items: [{ name: 'P', photoKey: 'prod/images/other.png' }] }, '?dryRun=1').expect(400);
      await put(ev, 'sessions', { items: [{ title: 'S', startsAt: ev.startsAt.toISOString(), endsAt: ev.startsAt.toISOString() }] }, '?dryRun=1').expect(400);
      await put(ev, 'groups', { items: [] }, '?dryRun=1').expect(409); // guide off
      await put(ev, 'day-notes', { items: [] }, '?dryRun=1').expect(409);
      await put(ev, 'info-cards', { items: [] }, '?dryRun=1').expect(409);
      const coOff = await put(ev, 'companies', { items: [] }, '?dryRun=1').expect(409); // community off
      expect(coOff.body.reasonCode).toBe('COMMUNITY_OFF');
      const other = `/v1/organizations/${UO.id}/events/${(await mkEvent(VO, 'DryOther')).eventId}`;
      await http.put(`${other}/faqs?dryRun=1`).set(UO.O).send({ items: [] }).expect(404);
      await http.put(`${other}/companies?dryRun=1`).set(UO.O).send({ items: [] }).expect(404);
      await http.patch(`${other}?dryRun=1`).set(UO.O).send({ summary: 'x' }).expect(404);
      expect(await snapshot(ev.eventId)).toEqual(before);
      await prisma.event.update({ where: { id: ev.eventId }, data: { status: 'CANCELLED' } });
      await put(ev, 'faqs', { items: [] }, '?dryRun=1').expect(409);
      await http.patch(`${ev.base}?dryRun=1`).set(UO.O).send({ summary: 'x' }).expect(409);
    });

    it('a verified organizer\'s or a draft\'s dry run is always false', async () => {
      const v = await mkEvent(VO, 'DryVerified');
      expect((await http.patch(`${v.base}?dryRun=1`).set(VO.O).send({ title: 'Renamed' }).expect(200)).body).toEqual({ dryRun: true, reReviewRequired: false });
      const d = await mkEvent(UO, 'DryDraft', 'draft');
      expect((await put(d, 'faqs', { items: [{ question: 'Q?', answer: 'A' }] }, '?dryRun=1').expect(200)).body).toEqual({ dryRun: true, reReviewRequired: false });
      expect(await prisma.eventFaq.count({ where: { eventId: d.eventId } })).toBe(0);
    });

    it('a dry-run parameter on a route without a dry run is 400 NO_DRY_RUN and changes nothing', async () => {
      const ev = await mkEvent(UO, 'NoDry');
      await prisma.event.update({ where: { id: ev.eventId }, data: { conferenceGuide: true, community: true } });
      const H = await consumer();
      const t = (await register(H, ev)).ticketIds[0];
      const g = await prisma.eventGroup.create({ data: { eventId: ev.eventId, name: 'G' } });
      await prisma.eventAttendeeListing.create({ data: { eventId: ev.eventId, userId: H.id, state: 'LISTED', source: 'JOINED' } });
      const before = await snapshot(ev.eventId);
      const tt = () => prisma.ticketType.findUniqueOrThrow({ where: { id: ev.ttId } });
      const ttBefore = await tt();
      const ticket = () => prisma.ticket.findUniqueOrThrow({ where: { id: t } });
      const ticketBefore = await ticket();
      const listingBefore = await prisma.eventAttendeeListing.findMany({ where: { eventId: ev.eventId } });
      const calls: [string, () => request.Test][] = [
        ['community settings', () => http.put(`${ev.base}/community?dryRun=1`).set(UO.O).send({ attendeeListMode: 'DEFAULT_LISTED' })],
        ['guide switch', () => http.put(`${ev.base}/conference-guide?dryRun=true`).set(UO.O).send({ enabled: false })],
        ['ticket groups', () => http.put(`${ev.base}/tickets/${t}/groups?dryRun=1`).set(UO.O).send({ groupIds: [g.id] })],
        ['ticket groups reset', () => http.delete(`${ev.base}/tickets/${t}/groups?dryRun=1`).set(UO.O)],
        ['remove person', () => http.post(`${ev.base}/community/attendees/${H.id}/remove?dryRun=1`).set(UO.O)],
        ['ticket type', () => http.patch(`${ev.base}/ticket-types/${ev.ttId}?dryRun=1`).set(UO.O).send({ name: 'Renamed' })],
        ['cancel', () => http.post(`${ev.base}/cancel?dryRun=1`).set(UO.O)],
        ['reject', () => http.post(`/v1/admin/events/${ev.eventId}/reject?dryRun=1`).set(A).send({ reason: 'Not this time' })],
        ['odd value', () => http.put(`${ev.base}/community?dryRun=yes`).set(UO.O).send({ needsLeads: true })],
      ];
      for (const [name, call] of calls) {
        const r = await call();
        expect([name, r.status, r.body.reasonCode]).toEqual([name, 400, 'NO_DRY_RUN']);
      }
      expect(await snapshot(ev.eventId)).toEqual(before);
      expect(await tt()).toEqual(ttBefore);
      expect(await ticket()).toEqual(ticketBefore);
      expect(await prisma.eventAttendeeListing.findMany({ where: { eventId: ev.eventId } })).toEqual(listingBefore);
      // reads and dryRun=0 are as before
      await http.get(`${ev.base}?dryRun=1`).set(UO.O).expect(200);
      await http.put(`${ev.base}/community?dryRun=0`).set(UO.O).send({ needsLeads: true }).expect(200);
      expect((await row(ev)).needsLeads).toBe(true);
    });
  });

  // ───────────── item 5: admin review carries the guide and the community ─────────────

  it('admin review carries guide and community', async () => {
    const ev = await mkEvent(UO, 'AdminReview', 'submitted');
    await prisma.event.update({ where: { id: ev.eventId }, data: { conferenceGuide: true, community: true, attendeeListMode: 'DEFAULT_LISTED', needsLeads: true, companiesPublic: false } });
    const g = await prisma.eventGroup.create({ data: { eventId: ev.eventId, name: 'Day 1', nameMy: 'ပထမနေ့', color: '#112233' } });
    await prisma.ticketTypeGroup.create({ data: { ticketTypeId: ev.ttId, groupId: g.id } });
    const p = await prisma.eventPerformer.create({ data: { eventId: ev.eventId, name: 'Speaker' } });
    const s = await prisma.eventSession.create({
      data: { eventId: ev.eventId, title: 'Keynote', startsAt: ev.startsAt, endsAt: new Date(ev.startsAt.getTime() + 3600e3), kind: 'Talk', kindMy: 'ဟောပြော', dressCode: 'Smart', dressCodeMy: 'သပ်ရပ်', note: 'n', noteMy: 'မှတ်', doorsAt: ev.startsAt },
    });
    await prisma.sessionGroup.create({ data: { sessionId: s.id, groupId: g.id } });
    await prisma.sessionPerformer.create({ data: { sessionId: s.id, performerId: p.id } });
    const day = new Date(ev.startsAt.getTime() + 6.5 * 3600e3).toISOString().slice(0, 10);
    await prisma.eventDayNote.create({ data: { eventId: ev.eventId, day: new Date(`${day}T00:00:00Z`), title: 'Day', body: 'Welcome' } });
    await prisma.eventInfoCard.create({ data: { eventId: ev.eventId, icon: 'info', title: 'Public', isPublic: true, sortOrder: 0 } });
    await prisma.eventInfoCard.create({ data: { eventId: ev.eventId, icon: 'wifi', title: 'Wi-Fi', body: 'code', isPublic: false, sortOrder: 1 } });
    await prisma.eventCompany.create({ data: { eventId: ev.eventId, name: 'Sponsor', groupIds: [g.id] } });

    const list = (await http.get('/v1/admin/events?status=SUBMITTED').set(A).expect(200)).body as any[];
    const e = list.find((x) => x.id === ev.eventId);
    expect(e).toBeDefined();
    expect(e).toMatchObject({ conferenceGuide: true, community: true, attendeeListMode: 'DEFAULT_LISTED', needsLeads: true, companiesPublic: false, attendeeListDefaultSince: null });
    expect(Object.keys(e.sessions[0]).sort()).toEqual(
      ['id', 'title', 'titleMy', 'description', 'descriptionMy', 'location', 'startsAt', 'endsAt', 'kind', 'kindMy', 'dressCode', 'dressCodeMy', 'doorsAt', 'note', 'noteMy', 'groupIds', 'performerIds'].sort(),
    );
    expect(e.sessions[0]).toMatchObject({ kind: 'Talk', kindMy: 'ဟောပြော', dressCode: 'Smart', dressCodeMy: 'သပ်ရပ်', note: 'n', noteMy: 'မှတ်', groupIds: [g.id], performerIds: [p.id] });
    expect(new Date(e.sessions[0].doorsAt).getTime()).toBe(ev.startsAt.getTime());
    expect(e.groups).toEqual([{ id: g.id, name: 'Day 1', nameMy: 'ပထမနေ့', color: '#112233', ticketTypeIds: [ev.ttId] }]);
    expect(e.dayNotes).toEqual([{ day, title: 'Day', titleMy: null, body: 'Welcome', bodyMy: null }]);
    expect(e.infoCards.map((c: any) => [c.title, c.isPublic])).toEqual([['Public', true], ['Wi-Fi', false]]); // every card, each with isPublic
    expect(e.companies.map((c: any) => [c.name, c.groupIds])).toEqual([['Sponsor', [g.id]]]); // staff see them while not public
    // the same keys in the organizer's detail
    const own = (await http.get(ev.base).set(UO.O).expect(200)).body;
    for (const k of ['sessions', 'groups', 'dayNotes', 'infoCards', 'community', 'attendeeListMode', 'needsLeads', 'companiesPublic', 'companies']) expect([k, e[k]]).toEqual([k, own[k]]);
    // once published, the public detail leaves out the holders-only card and the companies that are not public
    await http.post(`/v1/admin/events/${ev.eventId}/approve`).set(A).expect(200);
    const pub = (await http.get(`/v1/events/${ev.eventId}`).expect(200)).body;
    expect(pub.infoCards.map((c: any) => c.title)).toEqual(['Public']);
    expect(pub).not.toHaveProperty('companies');
    expect(pub).not.toHaveProperty('attendeeListDefaultSince');
    expect(pub.groups[0]).not.toHaveProperty('ticketTypeIds');
    const adminAfter = ((await http.get('/v1/admin/events?status=PUBLISHED').set(A).expect(200)).body as any[]).find((x) => x.id === ev.eventId);
    expect(adminAfter.infoCards.map((c: any) => c.title)).toEqual(['Public', 'Wi-Fi']);
    expect(adminAfter.companies.map((c: any) => c.name)).toEqual(['Sponsor']);
  });

  // ───────────── item 6: attendees by group ─────────────

  it('group filter', async () => {
    const ev = await mkEvent(VO, 'GroupFilter');
    const url = `${ev.base}/attendees`;
    const H1 = await consumer();
    const H2 = await consumer();
    const H3 = await consumer();
    const H4 = await consumer();
    const t1 = (await register(H1, ev, ev.ttId)).ticketIds[0]; // by type
    const t2 = (await register(H2, ev, ev.tt2Id)).ticketIds[0]; // by hand
    const t3 = (await register(H3, ev, ev.ttId)).ticketIds[0]; // type has it, override without it
    const t4 = (await register(H4, ev, ev.tt2Id)).ticketIds[0]; // none

    // guide off: no parameter is today's response; with one, 409
    const offPlain = await http.get(url).set(VO.O).expect(200);
    expect(offPlain.body.map((r: any) => r.id)).toEqual([t1, t2, t3, t4]);
    for (const r of offPlain.body) expect(Object.keys(r).sort()).toEqual(['createdAt', 'guestName', 'holder', 'id', 'isComplimentary', 'seatLabel', 'seatLabelMy', 'status', 'ticketType'].sort());
    const fake = '00000000-0000-4000-8000-000000000001';
    await http.get(`${url}?group=${fake}`).set(VO.O).expect(409);

    await put(ev, 'conference-guide', { enabled: true }).expect(200);
    const groups = (await put(ev, 'groups', { items: [{ name: 'G1', ticketTypeIds: [ev.ttId] }, { name: 'G2', ticketTypeIds: [] }] }).expect(200)).body.groups;
    const [g1, g2] = groups.map((g: any) => g.id);
    await put(ev, `tickets/${t2}/groups`, { groupIds: [g1] }).expect(200);
    await put(ev, `tickets/${t3}/groups`, { groupIds: [g2] }).expect(200);

    const csvBefore = (await http.get(`${ev.base}/attendees.csv`).set(VO.O).expect(200)).text;
    const all = await http.get(url).set(VO.O).expect(200);
    expect(all.body.map((r: any) => r.id)).toEqual([t1, t2, t3, t4]);
    for (const r of all.body) expect(Object.keys(r).sort()).toEqual(['createdAt', 'guestName', 'groups', 'groupsOverridden', 'holder', 'id', 'isComplimentary', 'seatLabel', 'seatLabelMy', 'status', 'ticketType'].sort());
    const byG1 = await http.get(`${url}?group=${g1}`).set(VO.O).expect(200);
    expect(byG1.body).toEqual(all.body.filter((r: any) => [t1, t2].includes(r.id))); // same rows, same order
    const byG2 = await http.get(`${url}?group=${g2}`).set(VO.O).expect(200);
    expect(byG2.body.map((r: any) => r.id)).toEqual([t3]);
    // without the parameter nothing changes, the CSV neither
    expect((await http.get(url).set(VO.O).expect(200)).text).toBe(all.text);
    expect((await http.get(`${ev.base}/attendees.csv`).set(VO.O).expect(200)).text).toBe(csvBefore);

    // a group of another event, an unknown one, or not an id: 400
    const other = await mkEvent(VO, 'GroupFilterOther');
    await prisma.event.update({ where: { id: other.eventId }, data: { conferenceGuide: true } });
    const og = (await put(other, 'groups', { items: [{ name: 'X', ticketTypeIds: [other.ttId] }] }).expect(200)).body.groups[0].id;
    await http.get(`${url}?group=${og}`).set(VO.O).expect(400);
    await http.get(`${url}?group=${fake}`).set(VO.O).expect(400);
    await http.get(`${url}?group=nope`).set(VO.O).expect(400);
    // another organization's event: 404 with the parameter; no change without it
    await http.get(`/v1/organizations/${UO.id}/events/${ev.eventId}/attendees?group=${g1}`).set(UO.O).expect(404);
    expect((await http.get(`/v1/organizations/${UO.id}/events/${ev.eventId}/attendees`).set(UO.O).expect(200)).body).toEqual([]);
    // switched off again: 409
    await put(ev, 'conference-guide', { enabled: false }).expect(200);
    await http.get(`${url}?group=${g1}`).set(VO.O).expect(409);
  });

  // ───────────── item 7: where I am listed ─────────────

  describe('GET /v1/me/listings', () => {
    it('my listings: own state only, usable tickets only', async () => {
      const H = await consumer();
      const X = await consumer(); // someone else at the same events
      const day = 86400e3;
      const on = (ev: Ev, data: object = {}) => prisma.event.update({ where: { id: ev.eventId }, data: { community: true, ...data } });
      const listed = (ev: Ev, u: U, state: 'LISTED' | 'HIDDEN' | 'REMOVED', source: 'JOINED' | 'DEFAULT' = 'JOINED') =>
        prisma.eventAttendeeListing.create({ data: { eventId: ev.eventId, userId: u.id, state, source } });
      const ticketOf = async (u: U, ev: Ev) => (await register(u, ev)).ticketIds[0];
      const move = (ev: Ev, startsInDays: number) => {
        const s = new Date(Date.now() + startsInDays * day);
        return prisma.event.update({ where: { id: ev.eventId }, data: { startsAt: s, endsAt: new Date(s.getTime() + 3 * 3600e3) } });
      };

      const later = await mkEvent(VO, 'LaterUp', 'published', new Date(Date.now() + 20 * day));
      const soon = await mkEvent(VO, 'SoonUp', 'published', new Date(Date.now() + 5 * day));
      const ongoing = await mkEvent(VO, 'Ongoing');
      const endedRecent = await mkEvent(VO, 'EndedRecent');
      const endedOlder = await mkEvent(VO, 'EndedOlder');
      const endedLong = await mkEvent(VO, 'EndedLong');
      const cancelled = await mkEvent(VO, 'Cancelled');
      const off = await mkEvent(VO, 'Off');
      const refunded = await mkEvent(VO, 'Refunded');
      const transferred = await mkEvent(VO, 'Transferred');
      const checkedIn = await mkEvent(VO, 'CheckedIn', 'published', new Date(Date.now() + 15 * day));
      const notMine = await mkEvent(VO, 'NotMine');
      for (const ev of [later, soon, ongoing, endedRecent, endedOlder, endedLong, cancelled, off, refunded, transferred, checkedIn]) await ticketOf(H, ev);
      for (const ev of [later, notMine, transferred]) await ticketOf(X, ev);
      for (const ev of [later, soon, ongoing, endedRecent, endedOlder, endedLong, cancelled, refunded, transferred, checkedIn, notMine]) await on(ev);

      await listed(later, H, 'LISTED', 'DEFAULT');
      await listed(later, X, 'REMOVED');
      await listed(endedRecent, H, 'HIDDEN');
      await listed(endedOlder, H, 'REMOVED');
      await listed(notMine, X, 'LISTED');
      await listed(off, H, 'LISTED');
      await listed(checkedIn, H, 'LISTED');
      await prisma.user.update({ where: { id: H.id }, data: { displayName: '09 123 456 789' } }); // not a real name: one's own row still shows
      await prisma.event.update({ where: { id: ongoing.eventId }, data: { startsAt: new Date(Date.now() - 3600e3), endsAt: new Date(Date.now() + 2 * 3600e3), status: 'ONGOING' } });
      await move(endedRecent, -2);
      await move(endedOlder, -5);
      await move(endedLong, -8); // ended more than 7 days ago
      await prisma.event.update({ where: { id: endedRecent.eventId }, data: { status: 'COMPLETED' } });
      await prisma.event.update({ where: { id: cancelled.eventId }, data: { status: 'CANCELLED' } });
      await prisma.ticket.updateMany({ where: { holderUserId: H.id, ticketType: { eventId: refunded.eventId } }, data: { status: 'REFUNDED' } });
      await prisma.ticket.updateMany({ where: { holderUserId: H.id, ticketType: { eventId: transferred.eventId } }, data: { status: 'TRANSFERRED' } });
      await prisma.ticket.updateMany({ where: { holderUserId: H.id, ticketType: { eventId: checkedIn.eventId } }, data: { status: 'CHECKED_IN' } });

      const r = await http.get('/v1/me/listings').set(H.h).expect(200);
      expect(r.headers['cache-control']).toBe('private, no-store');
      expect(Object.keys(r.body)).toEqual(['items']);
      for (const x of r.body.items) expect(Object.keys(x)).toEqual(LISTING_KEYS);
      const e = async (ev: Ev) => {
        const d = await row(ev);
        return { eventId: ev.eventId, title: d.title, titleMy: d.titleMy, startsAt: d.startsAt.toISOString(), endsAt: d.endsAt.toISOString() };
      };
      expect(r.body.items).toEqual([
        // not ended, soonest start first
        { ...(await e(ongoing)), state: 'NONE', source: null },
        { ...(await e(soon)), state: 'NONE', source: null },
        { ...(await e(checkedIn)), state: 'LISTED', source: 'JOINED' },
        { ...(await e(later)), state: 'LISTED', source: 'DEFAULT' },
        // then ended, latest end first
        { ...(await e(endedRecent)), state: 'HIDDEN', source: 'JOINED' },
        { ...(await e(endedOlder)), state: 'REMOVED', source: 'JOINED' },
      ]);

      // the other person sees only their own rows
      const rx = await http.get('/v1/me/listings').set(X.h).expect(200);
      expect(rx.body.items.map((x: any) => [x.eventId, x.state, x.source])).toEqual([
        [transferred.eventId, 'NONE', null], // created before notMine: starts a moment earlier
        [notMine.eventId, 'LISTED', 'JOINED'],
        [later.eventId, 'REMOVED', 'JOINED'],
      ]);
      // nobody's tickets: an empty list
      const N = await consumer(null);
      expect((await http.get('/v1/me/listings').set(N.h).expect(200)).body).toEqual({ items: [] });
    });

    it('401 without a token; 60 a minute per person (429)', async () => {
      await http.get('/v1/me/listings').expect(401);
      const H = await consumer();
      const K = await consumer();
      process.env.THROTTLE_INTERNAL = 'true'; // local calls are limited like visitors (all from one address)
      try {
        for (let i = 0; i < 60; i++) await http.get('/v1/me/listings').set(H.h).expect(200);
        await http.get('/v1/me/listings').set(H.h).expect(429);
        await http.get('/v1/me/listings').set(K.h).expect(200); // per person, not per address
      } finally {
        delete process.env.THROTTLE_INTERNAL;
      }
    });
  });
});
