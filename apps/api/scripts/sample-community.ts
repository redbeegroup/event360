/**
 * Sample events for a LOCAL run-through of the event community. Refuses to run unless DATABASE_URL points at
 * localhost. Boots the API in this process (like the e2e bootstrap), builds everything over HTTP, then either exits or,
 * with --serve, keeps the API listening on PORT (default 3931) so the portal and the buyer app can use it.
 *
 *   DATABASE_URL=postgresql://user:pw@localhost:5432/db OTP_DEV_ECHO=true \
 *     npx ts-node --transpile-only scripts/sample-community.ts --serve --out /path/to/ctx.json --photos /path/to/photos
 *
 * Profile photos are kept in a local folder (--photos, default a temp folder) instead of S3: the script swaps the
 * running photo store's three methods for file-system ones, the source is untouched. No SMS: OTP_DEV_ECHO returns the
 * code, PAYMENTS_MOCK=true gives a test wallet. All names, phones and companies are made up.
 *
 * Creates an unverified organizer and two published events:
 *   A  opt-in; companies holders-only; needs and leads on.
 *   B  listed by default (switched on after P1 had a ticket); companies public; needs and leads on.
 * People on B: P1 bought before the switch; P2 name only (every profile field hidden); P3 full profile, paid ticket;
 * P4 has no name; P5 got a ticket by transfer; P6 a guest ticket (the one direct DB write, there is no seat map);
 * P7 has no ticket. P8 has a name and no ticket yet: the run-through buys for P8 in the app. P1..P3 also hold A.
 */
import 'reflect-metadata';
import { ValidationPipe } from '@nestjs/common';
import { NestFactory } from '@nestjs/core';
import { NestExpressApplication } from '@nestjs/platform-express';
import { randomBytes, randomInt, randomUUID } from 'crypto';
import { mkdirSync, readFileSync, writeFileSync, existsSync, unlinkSync } from 'fs';
import { tmpdir } from 'os';
import { join } from 'path';

function assertLocal(): void {
  const url = process.env.DATABASE_URL ?? '';
  let host = '';
  try {
    host = new URL(url).hostname;
  } catch {
    /* handled below */
  }
  if (host !== 'localhost' && host !== '127.0.0.1') {
    console.error(`Refusing to run: DATABASE_URL must point at localhost (got host "${host || 'none'}").`);
    process.exit(2);
  }
}
assertLocal();
process.env.OTP_DEV_ECHO = 'true';
process.env.PAYMENTS_MOCK = 'true';
process.env.JWT_ACCESS_SECRET ??= randomBytes(24).toString('hex');
process.env.JWT_REFRESH_SECRET ??= randomBytes(24).toString('hex');
process.env.SETTINGS_KEY ??= randomBytes(32).toString('base64');
process.env.ENV_NAME ??= 'local';

const arg = (name: string) => {
  const i = process.argv.indexOf(name);
  return i >= 0 ? process.argv[i + 1] : undefined;
};
const serve = process.argv.includes('--serve');
const outFile = arg('--out');
const photoDir = arg('--photos') ?? join(tmpdir(), `event360-community-photos-${randomBytes(3).toString('hex')}`);
const photoFiles = (arg('--photo-files') ?? '').split(',').filter(Boolean); // PNG files to use as profile photos
const port = Number(process.env.PORT ?? 3931);

type Contact = { kind: 'EMAIL' | 'PHONE' | 'LINK'; value: string; label?: string; show: boolean };

async function main() {
  const { AppModule } = await import('../src/app.module');
  const { AuthService } = await import('../src/modules/auth/auth.service');
  const { PrismaService } = await import('../src/modules/prisma/prisma.service');
  const { ProfilePhotoStore } = await import('../src/modules/community/photo-store');
  const { seedBaseData } = await import('../src/seed');

  const app = await NestFactory.create<NestExpressApplication>(AppModule, { logger: ['error'] });
  app.enableCors({ origin: true, credentials: true });
  app.setGlobalPrefix('v1', { exclude: ['healthz', 'readyz'] });
  app.useGlobalPipes(new ValidationPipe({ whitelist: true, transform: true }));

  // Photos in a local folder: swap the live store's methods (same contract, no S3)
  mkdirSync(photoDir, { recursive: true });
  const store = app.get(ProfilePhotoStore, { strict: false }) as unknown as Record<string, unknown>;
  const EXT: Record<string, string> = { 'image/jpeg': 'jpg', 'image/png': 'png', 'image/webp': 'webp' };
  const CT: Record<string, string> = { jpg: 'image/jpeg', png: 'image/png', webp: 'image/webp' };
  store.put = async (buf: Buffer, mime: string) => {
    const name = `${randomUUID()}.${EXT[mime] ?? 'bin'}`;
    writeFileSync(join(photoDir, name), buf);
    return `local/private/profile-photos/${name}`;
  };
  store.get = async (key: string) => {
    const name = key.split('/').pop() ?? '';
    if (!/^[0-9a-f-]{36}\.(jpg|png|webp)$/.test(name) || !existsSync(join(photoDir, name))) return null;
    return { body: readFileSync(join(photoDir, name)), contentType: CT[name.split('.')[1]] };
  };
  store.delete = async (key: string) => {
    const name = key.split('/').pop() ?? '';
    if (/^[0-9a-f-]{36}\.(jpg|png|webp)$/.test(name) && existsSync(join(photoDir, name))) unlinkSync(join(photoDir, name));
  };

  await app.listen(serve ? port : 0, '127.0.0.1');
  const base = `http://127.0.0.1:${(app.getHttpServer().address() as { port: number }).port}/v1`;
  const prisma = app.get(PrismaService);
  await seedBaseData(prisma as never);

  const call = async (method: string, path: string, token?: string, body?: unknown) => {
    const r = await fetch(base + path, {
      method,
      headers: { ...(body !== undefined ? { 'content-type': 'application/json' } : {}), ...(token ? { authorization: `Bearer ${token}` } : {}) },
      body: body !== undefined ? JSON.stringify(body) : undefined,
    });
    const t = await r.text();
    if (!r.ok) throw new Error(`${method} ${path} -> ${r.status} ${t}`);
    return t ? JSON.parse(t) : null;
  };
  const tag = randomBytes(3).toString('hex');
  const accept = async (url: string, name: string) =>
    (await call('POST', `/auth/invitations/${url.split('/invite/')[1]}/accept`, undefined, { password: 'password-12345', displayName: name })).accessToken as string;

  // Admin and an UNVERIFIED organizer
  const adminEmail = `admin-${tag}@sample.local`;
  const adm = await app.get(AuthService).createInvitation({ email: adminEmail, platformRole: 'PLATFORM_ADMIN' });
  const admin = await accept(adm.url, 'Sample admin');
  const ownerEmail = `owner-${tag}@sample.local`;
  const org = await call('POST', '/admin/organizations', admin, { name: `Sample Trade Fair Co ${tag}`, slug: `sample-trade-${tag}`, ownerEmail });
  const orgId = org.organization.id as string;
  const owner = await accept(org.inviteUrl, 'Sample owner');
  if (org.organization.kycStatus === 'APPROVED') throw new Error('organizer is verified; the sample needs an unverified one');

  const yangonDate = (offsetDays: number) => new Date(Date.now() + 6.5 * 3600e3 + offsetDays * 86400e3).toISOString().slice(0, 10);
  const at = (day: string, hhmm: string) => new Date(`${day}T${hhmm}:00+06:30`).toISOString();
  const cats = await call('GET', '/categories');

  const mkEvent = async (title: string, titleMy: string, description: string, descriptionMy: string, venue: string, dayOffset: number) => {
    const ev = await call('POST', `/organizations/${orgId}/events`, owner, {
      categoryId: cats[0].children[0].id,
      title,
      titleMy,
      description,
      descriptionMy,
      format: 'IN_PERSON',
      venue: { name: venue, city: 'Yangon' },
      startsAt: at(yangonDate(dayOffset), '09:00'),
      endsAt: at(yangonDate(dayOffset + 1), '17:00'),
    });
    const id = ev.id as string;
    const E = `/organizations/${orgId}/events/${id}`;
    const tt = async (name: string, nameMy: string, priceMmk: number) =>
      (await call('POST', `${E}/ticket-types`, owner, { name, nameMy, priceMmk, quota: 200, maxPerOrder: 4 })).id as string;
    const free = await tt('General entry', 'အထွေထွေ ဝင်ခွင့်', 0);
    const paid = await tt('Supporter pass', 'ထောက်ခံသူ ပတ်စ်', 10000);
    const sub = await call('POST', `${E}/submit`, owner);
    if (sub.status !== 'PUBLISHED') await call('POST', `/admin/events/${id}/approve`, admin);
    const st = (await call('GET', E, owner)).status;
    if (st !== 'PUBLISHED') throw new Error(`event is ${st}, expected PUBLISHED`);
    return { id, slug: ev.slug as string, E, free, paid };
  };
  const A = await mkEvent(
    `Yangon Retail Forum ${tag}`,
    'ရန်ကုန် လက်လီရောင်းချမှု ဖိုရမ်',
    'Two days for retailers and suppliers: talks, a supplier hall and a closing dinner.',
    'လက်လီရောင်းချသူများနှင့် ပေးသွင်းသူများအတွက် နှစ်ရက်တာ ဟောပြောပွဲ၊ ပေးသွင်းသူခန်းမနှင့် နိဂုံးညစာ။',
    'Pearl Convention Hall',
    10,
  );
  const B = await mkEvent(
    `Myanmar Food and Logistics Expo ${tag}`,
    'မြန်မာ စားသောက်ကုန်နှင့် ပို့ဆောင်ရေး ပြပွဲ',
    'A trade expo for food producers, cold-chain carriers and buyers.',
    'စားသောက်ကုန်ထုတ်လုပ်သူများ၊ အအေးခံပို့ဆောင်ရေးလုပ်ငန်းများနှင့် ဝယ်ယူသူများအတွက် ကုန်သွယ်ရေးပြပွဲ။',
    'Lakeside Exhibition Centre',
    12,
  );

  // People. consumer() = phone sign-in with the dev echo; name through My profile
  const usedPhones = new Set<string>();
  const phone = () => {
    let p: string;
    do p = `09${randomInt(710_000_000, 719_999_999)}`;
    while (usedPhones.has(p));
    usedPhones.add(p);
    return p;
  };
  const consumer = async (local: string) => {
    const r1 = await call('POST', '/auth/otp/request', undefined, { phone: local });
    const r2 = await call('POST', '/auth/otp/verify', undefined, { phone: local, code: r1.devCode });
    return r2.accessToken as string;
  };
  const uidOf = async (local: string) => (await prisma.user.findFirstOrThrow({ where: { phone: `+95${local.slice(1)}` } })).id;
  const photoFor = (i: number) => (photoFiles.length ? readFileSync(photoFiles[i % photoFiles.length]) : null);
  const uploadPhoto = async (token: string, bytes: Buffer) => {
    const fd = new FormData();
    fd.append('file', new Blob([bytes], { type: 'image/png' }), 'me.png');
    const r = await fetch(`${base}/me/profile/photo`, { method: 'PUT', headers: { authorization: `Bearer ${token}` }, body: fd });
    if (!r.ok) throw new Error(`photo upload -> ${r.status} ${await r.text()}`);
  };

  type P = { key: string; local: string; token: string; id: string; name: string | null };
  const person = async (key: string, name: string | null, profile?: Record<string, unknown>, photoIdx?: number): Promise<P> => {
    const local = phone();
    const token = await consumer(local);
    const id = await uidOf(local);
    if (name || profile) await call('PUT', '/me/profile', token, { ...(name ? { displayName: name } : {}), ...(profile ?? {}) });
    if (photoIdx !== undefined) {
      const b = photoFor(photoIdx);
      if (b) await uploadPhoto(token, b);
    }
    return { key, local, token, id, name };
  };
  const contacts = (...c: Contact[]) => c;

  // --- Event B: published with community off; P1 buys a ticket now (before the switch)
  const p1 = await person(
    'p1',
    'Ko Zaw Min',
    { company: 'Shwe Pyi Retail', jobTitle: 'Buyer', headline: 'Sourcing packaged foods for 12 shops.', showCompany: true, showJobTitle: true, showHeadline: true, contacts: contacts({ kind: 'EMAIL', value: 'zaw.min@shwepyi.example', show: true }) },
    0,
  );
  await call('POST', `/events/${B.id}/registrations`, p1.token, { ticketTypeId: B.free, quantity: 1 });

  // --- Switch B on, listed by default (unverified organizer: goes to review); companies; approve
  const BE = B.E;
  const sw = await call('PUT', `${BE}/community`, owner, { enabled: true, attendeeListMode: 'DEFAULT_LISTED', needsLeads: true });
  if (!sw.reReviewRequired) throw new Error('expected the switch-on of B to need review');
  const bCompanies = [
    { name: 'Ayeyar Foods', nameMy: 'ဧရာဝတီ စားသောက်ကုန်', label: 'Sponsor', labelMy: 'ပံ့ပိုးသူ', description: 'Rice, pulses and cooking oil from the delta.', descriptionMy: 'ဒယ်လ်တာဒေသမှ ဆန်၊ ပဲနှင့် ချက်ပြုတ်ဆီ။', website: 'https://ayeyar.example' },
    { name: 'Mandalay Cold Chain', nameMy: 'မန္တလေး အအေးခံပို့ဆောင်ရေး', label: 'Exhibitor', labelMy: 'ပြသသူ', description: 'Refrigerated trucks between Yangon and Mandalay.', descriptionMy: 'ရန်ကုန်နှင့် မန္တလေးကြား အအေးခံကားများ။', website: 'https://mandalay-cold.example' },
    { name: 'Inle Honey Co-op', nameMy: 'အင်းလေး ပျားရည်အသင်း', label: 'Exhibitor', labelMy: 'ပြသသူ', description: 'Raw honey from 40 family farms.', descriptionMy: 'မိသားစုလယ်ယာ ၄၀ မှ ပျားရည်စစ်။', website: 'https://inle-honey.example' },
    { name: 'Thanlyin Packaging', nameMy: 'သန်လျင် ထုပ်ပိုးမှု', label: 'Supplier', labelMy: 'ပေးသွင်းသူ', description: 'Cartons, jars and labels.', descriptionMy: 'ကတ်ထူပုံးများ၊ ဖန်ပုလင်းများနှင့် တံဆိပ်များ။', website: 'https://thanlyin-pack.example' },
  ];
  await call('PUT', `${BE}/companies`, owner, { items: bCompanies });
  await call('PUT', `${BE}/community`, owner, { companiesPublic: true });
  await call('POST', `/admin/events/${B.id}/approve`, admin);
  const bAfter = await call('GET', BE, owner);
  if (bAfter.status !== 'PUBLISHED' || !bAfter.attendeeListDefaultSince) throw new Error(`B not live / no since: ${bAfter.status} ${bAfter.attendeeListDefaultSince}`);

  // --- Event A: opt-in, holders-only companies, needs and leads on
  const AE = A.E;
  await call('PUT', `${AE}/community`, owner, { enabled: true, attendeeListMode: 'OPT_IN', needsLeads: true });
  await call('PUT', `${AE}/companies`, owner, {
    items: [
      { name: 'Hlaing Bank', nameMy: 'လှိုင်ဘဏ်', label: 'Sponsor', labelMy: 'ပံ့ပိုးသူ', description: 'Card and QR payments for shops.', descriptionMy: 'ဆိုင်များအတွက် ကတ်နှင့် QR ငွေပေးချေမှု။', website: 'https://hlaing-bank.example' },
      { name: 'Pearl Shelving', nameMy: 'ပုလဲ စင်များ', label: 'Supplier', labelMy: 'ပေးသွင်းသူ', description: 'Shelves and displays.', descriptionMy: 'စင်များနှင့် ပြသရေးပစ္စည်းများ။', website: 'https://pearl-shelving.example' },
      { name: 'Kyaikto Wholesale', nameMy: 'ကျိုက်ထို ကုန်ကြမ်းဈေး', label: 'Supplier', labelMy: 'ပေးသွင်းသူ', description: 'Wholesale groceries.', descriptionMy: 'ကုန်စုံ လက်ကားရောင်းချမှု။', website: 'https://kyaikto.example' },
    ],
  });
  await call('POST', `/admin/events/${A.id}/approve`, admin);
  if ((await call('GET', AE, owner)).status !== 'PUBLISHED') throw new Error('A is not published');

  // --- People who buy on B after the switch (the app sends listNoticeShown: true only for P2, P3, P4: they "saw" it)
  const p2 = await person(
    'p2',
    'မ ခင်ခင်လေး',
    {
      company: 'HIDDENCO P2 Trading',
      jobTitle: 'HIDDENJOB P2 Director',
      headline: 'HIDDENLINE P2 we import spices.',
      showCompany: false,
      showJobTitle: false,
      showHeadline: false,
      showPhoto: false,
      contacts: contacts({ kind: 'EMAIL', value: 'hiddenmail-p2@example.test', label: 'HIDDENLABEL P2', show: false }),
    },
    1,
  );
  const P3_CONTACT_PHONE = '+95 9 421 100 333';
  const p3 = await person(
    'p3',
    'U Thura Win',
    {
      company: 'Delta Cold Chain Ltd',
      jobTitle: 'Head of Operations',
      headline: 'Cold-chain logistics for fresh produce across Yangon and Mandalay.',
      showCompany: true,
      showJobTitle: true,
      showHeadline: true,
      showPhoto: true,
      contacts: contacts(
        { kind: 'EMAIL', value: 'thura@deltacold.example', label: 'Work', show: true },
        { kind: 'PHONE', value: P3_CONTACT_PHONE, label: 'Office', show: true },
        { kind: 'LINK', value: 'https://hiddenlink-p3.example/profile', label: 'HIDDENLABEL P3', show: false },
      ),
    },
    2,
  );
  const p4 = await person('p4', null, { company: 'NONAME P4 Company', showCompany: true });
  const giver = await person('giver', null);
  const p5 = await person('p5', 'Ma Phyu Phyu', { company: 'Transfer P5 Imports', jobTitle: 'Owner', headline: 'Importer of kitchen equipment.', showCompany: true, showJobTitle: true, showHeadline: true, contacts: contacts({ kind: 'EMAIL', value: 'phyu@transferp5.example', show: true }) }, 3);
  const p6 = await person('p6', 'ကိုရဲထွဋ်', { company: 'Guest P6 Catering', headline: 'Event catering.', showCompany: true, showHeadline: true }, 1);
  const p7 = await person('p7', 'Daw Aye Myat', { company: 'NoTicket P7 Studio', jobTitle: 'Designer', headline: 'Packaging design.', showCompany: true, showJobTitle: true, showHeadline: true, contacts: contacts({ kind: 'EMAIL', value: 'aye@noticket-p7.example', show: true }) }, 0);
  const p8 = await person('p8', 'Ko Naing Lin', { company: 'AppBuyer P8 Foods', jobTitle: 'Founder', headline: 'Chilli sauce maker.', showCompany: true, showJobTitle: true, showHeadline: true }, 2);

  const reg = (p: P, ev: { id: string; free: string }, flag: boolean | undefined) =>
    call('POST', `/events/${ev.id}/registrations`, p.token, { ticketTypeId: ev.free, quantity: 1, ...(flag === undefined ? {} : { listNoticeShown: flag }) });
  await reg(p2, B, true);
  // P3: a paid ticket (test wallet), flag sent
  const order3 = await call('POST', `/events/${B.id}/orders`, p3.token, { items: [{ ticketTypeId: B.paid, quantity: 1 }], listNoticeShown: true });
  const pay = await call('POST', `/orders/${order3.id}/pay`, p3.token, { provider: 'MOCK' });
  const url = new URL(pay.payment.action.url as string);
  const payRes = await fetch(`${base.replace('/v1', '')}${url.pathname}/pay`, { method: 'POST', headers: { 'content-type': 'application/x-www-form-urlencoded' }, body: `t=${encodeURIComponent(url.searchParams.get('t')!)}` });
  if (payRes.status !== 201) throw new Error(`mock pay -> ${payRes.status}`);
  if ((await call('GET', `/orders/${order3.id}`, p3.token)).status !== 'PAID') throw new Error('P3 order not paid');
  await reg(p4, B, true);
  // P5: the giver buys (no name, not listed), then transfers the ticket to P5
  const gr = await reg(giver, B, true);
  await call('POST', `/me/tickets/${gr.ticketIds[0]}/transfer`, giver.token, { phone: p5.local });
  // P6: guest ticket (COMP order), the one direct write
  const comp = await prisma.order.create({
    data: { userId: p6.id, eventId: B.id, status: 'CONFIRMED', channel: 'COMP', listNoticeShown: true, subtotalMmk: 0n, totalMmk: 0n, items: { create: { ticketTypeId: B.free, quantity: 1, unitPriceMmk: 0n } } },
  });
  await prisma.ticket.create({ data: { orderId: comp.id, ticketTypeId: B.free, holderUserId: p6.id, isComplimentary: true } });

  // Event A tickets: P1, P2, P3 (opt-in: nobody is listed by default); P1 and P3 join and post on A
  await reg(p1, A, undefined);
  await reg(p2, A, undefined);
  await reg(p3, A, undefined);
  await call('PUT', `/me/events/${A.id}/listing`, p1.token, { listed: true });
  await call('PUT', `/me/events/${A.id}/listing`, p3.token, { listed: true });
  await call('POST', `/me/events/${A.id}/posts`, p1.token, { kind: 'OFFER', body: 'POSTA-P1 We can supply 3,000 reusable shopping bags a month.' });
  await call('POST', `/me/events/${A.id}/posts`, p3.token, { kind: 'NEED', body: 'POSTA-P3 Looking for shelf-space partners in Mandalay.' });

  // Posts on B
  const post = (p: P, kind: string, body: string) => call('POST', `/me/events/${B.id}/posts`, p.token, { kind, body });
  const needP3 = await post(p3, 'NEED', 'POSTB-P3-NEED Looking for a packaging partner for chilled honey and sauces. Can ship from Mandalay twice a week.');
  await post(p3, 'OFFER', 'POSTB-P3-OFFER We have spare cold-room capacity in Yangon from January.');
  await post(p2, 'NEED', 'POSTB-P2-NEED Need a supplier for 500 kg of dried chilli per month.');
  await call('POST', `/me/events/${B.id}/posts/${needP3.id}/report`, p2.token, { reason: 'Looks like an advert' });

  const people = { p1, p2, p3, p4, p5, p6, p7, p8, giver };
  const ctx = {
    api: base.replace('127.0.0.1', 'localhost'),
    orgId,
    ownerEmail,
    adminEmail,
    password: 'password-12345',
    A: { id: A.id, slug: A.slug, free: A.free, paid: A.paid },
    B: { id: B.id, slug: B.slug, free: B.free, paid: B.paid },
    bOrderP3: order3.id as string,
    needP3PostId: needP3.id as string,
    p3ContactPhone: P3_CONTACT_PHONE,
    photoDir,
    people: Object.fromEntries(Object.entries(people).map(([k, p]) => [k, { local: p.local, id: p.id, name: p.name }])),
  };
  if (outFile) writeFileSync(outFile, JSON.stringify(ctx, null, 2));
  console.log(JSON.stringify({ ...ctx, people: Object.keys(people) }, null, 2));
  if (!serve) {
    await app.close();
    process.exit(0);
  }
  console.log(`API serving on :${port}`);
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
