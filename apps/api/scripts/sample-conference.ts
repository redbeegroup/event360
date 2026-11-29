/**
 * Sample conference for a LOCAL run-through of the conference guide. Refuses to run unless DATABASE_URL points at
 * localhost. Boots the API in this process (like the e2e bootstrap), builds everything over HTTP, then either exits
 * or, with --serve, keeps the API listening on PORT (default 3911) so the portal and the buyer app can use it.
 *
 *   DATABASE_URL=postgresql://user:pw@localhost:5432/db OTP_DEV_ECHO=true \
 *     npx ts-node --transpile-only scripts/sample-conference.ts --serve --out /path/to/ctx.json
 *
 * Creates (all through the public and organizer endpoints): an unverified organizer; a 2-day conference with the guide
 * on; groupings Stream (Business, Tech) and Route (A, B); two passes (Business + Route A, Tech + Route B); four
 * speakers; eight sessions (one with a live channel); a note per day; five starter cards, an emergency card and an
 * event-team card; then submit and approve. Buyer A holds both passes, buyer B holds the first and is moved by hand,
 * buyer C has no ticket. The phone numbers are fake and no SMS is sent (OTP_DEV_ECHO returns the code).
 */
import 'reflect-metadata';
import { ValidationPipe } from '@nestjs/common';
import { NestFactory } from '@nestjs/core';
import { NestExpressApplication } from '@nestjs/platform-express';
import { randomBytes, randomInt } from 'crypto';
import { writeFileSync } from 'fs';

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
const port = Number(process.env.PORT ?? 3911);

const WIFI_CODE = 'HOLDERWIFI7731';
const TEAM_PHONE = '+95 9 440 000 111';

async function main() {
  // Required after the guard and the env defaults, so nothing connects before the check
  const { AppModule } = await import('../src/app.module');
  const { AuthService } = await import('../src/modules/auth/auth.service');
  const { PrismaService } = await import('../src/modules/prisma/prisma.service');
  const { seedBaseData } = await import('../src/seed');

  const app = await NestFactory.create<NestExpressApplication>(AppModule, { logger: ['error'] });
  app.enableCors({ origin: true, credentials: true });
  app.setGlobalPrefix('v1', { exclude: ['healthz', 'readyz'] });
  app.useGlobalPipes(new ValidationPipe({ whitelist: true, transform: true }));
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
  const consumer = async (phone: string) => {
    const r1 = await call('POST', '/auth/otp/request', undefined, { phone });
    const r2 = await call('POST', '/auth/otp/verify', undefined, { phone, code: r1.devCode });
    return r2.accessToken as string;
  };

  // Admin, unverified organizer
  const adm = await app.get(AuthService).createInvitation({ email: `admin-${tag}@sample.local`, platformRole: 'PLATFORM_ADMIN' });
  const admin = await accept(adm.url, 'Sample admin');
  const ownerEmail = `owner-${tag}@sample.local`;
  const org = await call('POST', '/admin/organizations', admin, { name: `Sample Summit Co ${tag}`, slug: `sample-summit-${tag}`, ownerEmail });
  const orgId = org.organization.id as string;
  const owner = await accept(org.inviteUrl, 'Sample owner');
  if (org.organization.kycStatus === 'APPROVED') throw new Error('organizer is verified; the sample needs an unverified one');

  // Two days in Yangon time (fixed +6:30), a week from now
  const yangonDate = (offsetDays: number) => new Date(Date.now() + 6.5 * 3600e3 + offsetDays * 86400e3).toISOString().slice(0, 10);
  const day1 = yangonDate(7);
  const day2 = yangonDate(8);
  const at = (day: string, hhmm: string) => new Date(`${day}T${hhmm}:00+06:30`).toISOString();

  const cats = await call('GET', '/categories');
  const ev = await call('POST', `/organizations/${orgId}/events`, owner, {
    categoryId: cats[0].children[0].id,
    title: 'Yangon Business and Tech Summit',
    titleMy: 'ရန်ကုန် စီးပွားရေးနှင့် နည်းပညာ ထိပ်သီးညီလာခံ',
    description: 'Two days of talks, workshops and an evening dinner for business and technology leaders.',
    descriptionMy: 'စီးပွားရေးနှင့် နည်းပညာ ခေါင်းဆောင်များအတွက် နှစ်ရက်တာ ဟောပြောပွဲ၊ အလုပ်ရုံဆွေးနွေးပွဲနှင့် ညစာစားပွဲ။',
    format: 'IN_PERSON',
    venue: { name: 'Grand Convention Hall', city: 'Yangon' },
    startsAt: at(day1, '09:00'),
    endsAt: at(day2, '17:00'),
  });
  const eventId = ev.id as string;
  const E = `/organizations/${orgId}/events/${eventId}`;

  const mkTicket = async (name: string, nameMy: string) =>
    (await call('POST', `${E}/ticket-types`, owner, { name, nameMy, priceMmk: 0, quota: 200, maxPerOrder: 4 })).id as string;
  const ttA = await mkTicket('Business and Route A pass', 'စီးပွားရေး နှင့် လမ်းကြောင်း A ပတ်စ်');
  const ttB = await mkTicket('Tech and Route B pass', 'နည်းပညာ နှင့် လမ်းကြောင်း B ပတ်စ်');

  await call('PUT', `${E}/conference-guide`, owner, { enabled: true });
  const g = await call('PUT', `${E}/groups`, owner, {
    items: [
      { name: 'Business', nameMy: 'စီးပွားရေး', color: '#C9A227', ticketTypeIds: [ttA] },
      { name: 'Tech', nameMy: 'နည်းပညာ', color: '#2E7D6B', ticketTypeIds: [ttB] },
      { name: 'Route A', nameMy: 'လမ်းကြောင်း A', color: '#8E5BD6', ticketTypeIds: [ttA] },
      { name: 'Route B', nameMy: 'လမ်းကြောင်း B', color: '#D9534F', ticketTypeIds: [ttB] },
    ],
  });
  const gid = (n: string) => (g.groups as { id: string; name: string }[]).find((x) => x.name === n)!.id;

  const pf = await call('PUT', `${E}/performers`, owner, {
    items: [
      { name: 'Daw Hnin Si', nameMy: 'ဒေါ်နှင်းစီ', role: 'CEO, Delta Bank', roleMy: 'အကြီးအကဲ၊ ဒယ်လ်တာဘဏ်', bio: 'Opens the summit.', bioMy: 'ညီလာခံကို ဖွင့်လှစ်မည်။' },
      { name: 'U Kyaw Zin', nameMy: 'ဦးကျော်ဇင်', role: 'CTO, Mandalay Labs', roleMy: 'နည်းပညာဦးစီး၊ မန္တလေးလက်ဘ်', bio: 'Builds payment systems.', bioMy: 'ငွေပေးချေမှုစနစ်များ တည်ဆောက်သူ။' },
      { name: 'Ma Su Su Hlaing', nameMy: 'မစုစုလှိုင်', role: 'Founder, Shwe Market', roleMy: 'တည်ထောင်သူ၊ ရွှေဈေး', bio: 'Online retail pioneer.', bioMy: 'အွန်လိုင်းလက်လီရောင်းချမှု ရှေ့ဆောင်။' },
      { name: 'Dr. Thura Aung', nameMy: 'ဒေါက်တာသူရအောင်', role: 'Economist', roleMy: 'စီးပွားရေးပညာရှင်', bio: 'Writes on regional trade.', bioMy: 'ဒေသတွင်း ကုန်သွယ်ရေးအကြောင်း ရေးသားသူ။' },
    ],
  });
  const sp = (pf.performers as { id: string; name: string }[]).map((p) => p.id);

  const S = (title: string, titleMy: string, day: string, from: string, to: string, extra: Record<string, unknown>) => ({
    title,
    titleMy,
    location: 'Hall 1',
    startsAt: at(day, from),
    endsAt: at(day, to),
    ...extra,
  });
  const sess = await call('PUT', `${E}/sessions`, owner, {
    items: [
      S('Opening keynote', 'ဖွင့်ပွဲ အဓိကဟောပြောချက်', day1, '09:30', '10:30', { kind: 'Keynote', kindMy: 'အဓိကဟောပြောချက်', doorsAt: at(day1, '08:45'), dressCode: 'Business casual', dressCodeMy: 'ရုံးဝတ်စုံ အပေါ့စား', note: 'Seats are first come, first served.', noteMy: 'ထိုင်ခုံများကို ဦးစွာလာသူအလိုက် ပေးပါမည်။', groupIds: [], performerIds: [sp[0]] }),
      S('Banking in the mobile age', 'မိုဘိုင်းခေတ် ဘဏ်လုပ်ငန်း', day1, '11:00', '12:00', { kind: 'Talk', kindMy: 'ဟောပြောပွဲ', location: 'Hall 2', groupIds: [gid('Business')], performerIds: [sp[0], sp[3]] }),
      S('Payment APIs workshop', 'ငွေပေးချေမှု API အလုပ်ရုံ', day1, '11:00', '12:30', { kind: 'Workshop', kindMy: 'အလုပ်ရုံ', location: 'Lab 3', groupIds: [gid('Tech')], performerIds: [sp[1]], note: 'Bring a laptop.', noteMy: 'လက်တော့ ယူလာပါ။' }),
      S('Lunch and networking', 'နေ့လည်စာနှင့် မိတ်ဆက်ပွဲ', day1, '12:30', '14:00', { kind: 'Break', kindMy: 'အနားယူချိန်', location: 'Garden Terrace', groupIds: [] }),
      S('Gala dinner', 'ညစာစားပွဲ', day1, '19:00', '21:30', { kind: 'Dinner', kindMy: 'ညစာ', location: 'Ballroom', doorsAt: at(day1, '18:30'), dressCode: 'Business formal; traditional dress welcome', dressCodeMy: 'တရားဝင်ရုံးဝတ်စုံ၊ ရိုးရာဝတ်စုံလည်း ရပါသည်', groupIds: [gid('Route A')], performerIds: [sp[2]] }),
      S('Shuttle and city tour', 'ကားဖြင့် မြို့လည်လည်ပတ်ခြင်း', day1, '19:00', '21:00', { kind: 'Tour', kindMy: 'ခရီးစဉ်', location: 'Main entrance', groupIds: [gid('Route B')] }),
      S('Retail in Myanmar', 'မြန်မာနိုင်ငံ လက်လီရောင်းချမှု', day2, '10:00', '11:00', { kind: 'Talk', kindMy: 'ဟောပြောပွဲ', location: 'Hall 2', groupIds: [gid('Business')], performerIds: [sp[2]] }),
      S('Closing panel', 'နိဂုံးချုပ် ဆွေးနွေးပွဲ', day2, '15:30', '17:00', { kind: 'Panel', kindMy: 'ဆွေးနွေးပွဲ', doorsAt: at(day2, '15:15'), groupIds: [], performerIds: [sp[0], sp[1], sp[2], sp[3]], note: 'Questions from the floor.', noteMy: 'ပရိသတ်မှ မေးခွန်းများ မေးနိုင်ပါသည်။' }),
    ],
  });
  const sessions = sess.sessions as { id: string; title: string }[];

  await call('PUT', `${E}/day-notes`, owner, {
    items: [
      { day: day1, title: 'Day 1: business and payments', titleMy: 'နေ့ ၁: စီးပွားရေးနှင့် ငွေပေးချေမှု', body: 'Registration opens at 08:00. Talks start at 09:30 and the gala dinner is in the evening.', bodyMy: 'မှတ်ပုံတင်ခြင်း ၈ နာရီတွင် စတင်မည်။ ဟောပြောပွဲများ ၉ နာရီခွဲတွင် စတင်ပြီး ညနေတွင် ညစာစားပွဲ ရှိမည်။' },
      { day: day2, title: 'Day 2: retail and closing', titleMy: 'နေ့ ၂: လက်လီရောင်းချမှုနှင့် နိဂုံးချုပ်', body: 'A shorter day. The closing panel ends at 17:00.', bodyMy: 'ပိုတိုသောနေ့။ နိဂုံးချုပ်ဆွေးနွေးပွဲ ၅ နာရီတွင် ပြီးဆုံးမည်။' },
    ],
  });

  const cards = await call('PUT', `${E}/info-cards`, owner, {
    items: [
      { kind: 'CARD', icon: 'wifi', title: 'Wi-Fi', titleMy: 'ဝိုင်ဖိုင်', body: `Network: SUMMIT-GUEST\nPassword: ${WIFI_CODE}`, bodyMy: `ကွန်ရက်: SUMMIT-GUEST\nစကားဝှက်: ${WIFI_CODE}`, phones: [], isPublic: false },
      { kind: 'CARD', icon: 'arrival', title: 'Arrival and transfers', titleMy: 'ရောက်ရှိခြင်းနှင့် ပို့ဆောင်ရေး', body: 'Taxis and the airport shuttle stop at Gate 2. Parking is free for ticket holders.', bodyMy: 'တက္ကစီနှင့် လေဆိပ်ကားများ ဂိတ် ၂ တွင် ရပ်ပါသည်။ လက်မှတ်ရှိသူများ ကားရပ်နားခ အခမဲ့။', phones: [], isPublic: true },
      { kind: 'CARD', icon: 'hotel', title: 'Hotel and venues', titleMy: 'ဟိုတယ်နှင့် နေရာများ', body: 'Partner hotel: Lake View Hotel, 5 minutes by shuttle. Quote the summit name for the rate.', bodyMy: 'မိတ်ဖက်ဟိုတယ်: လိပ်ကန်ဟိုတယ်၊ ကားဖြင့် ၅ မိနစ်။ ဈေးနှုန်းအတွက် ညီလာခံအမည်ကို ပြောပါ။', phones: [], isPublic: false },
      { kind: 'CARD', icon: 'dress', title: 'What to wear', titleMy: 'ဝတ်စုံ', body: 'Business casual by day; the dinner is business formal.', bodyMy: 'နေ့လည် ရုံးဝတ်စုံ အပေါ့စား၊ ညစာစားပွဲတွင် တရားဝင်ရုံးဝတ်စုံ။', phones: [], isPublic: true },
      { kind: 'CARD', icon: 'info', title: 'About the event', titleMy: 'ပွဲအကြောင်း', body: 'Two days for business and technology leaders in Myanmar.', bodyMy: 'မြန်မာနိုင်ငံရှိ စီးပွားရေးနှင့် နည်းပညာ ခေါင်းဆောင်များအတွက် နှစ်ရက်တာပွဲ။', phones: [], isPublic: true },
      { kind: 'EMERGENCY', icon: 'emergency', title: 'Emergency', titleMy: 'အရေးပေါ်', body: 'First aid is at the main entrance.', bodyMy: 'ပထမသူနာပြုကို အဓိကဝင်ပေါက်တွင် တွေ့နိုင်ပါသည်။', phones: [{ label: 'Ambulance', labelMy: 'လူနာတင်ကား', number: '192' }, { label: 'Venue security', labelMy: 'နေရာလုံခြုံရေး', number: '+95 9 440 000 999' }], isPublic: true },
      { kind: 'CONTACT', icon: 'team', title: 'Event team', titleMy: 'ပွဲကျင်းပရေးအဖွဲ့', body: 'Ask any team member in a green vest.', bodyMy: 'အစိမ်းရောင်ဝမ်းဆက်ဝတ်ထားသူ မည်သူ့ကိုမဆို မေးနိုင်ပါသည်။', phones: [{ label: 'Operations', labelMy: 'စီမံခန့်ခွဲမှု', number: TEAM_PHONE }, { label: 'Registration desk', labelMy: 'မှတ်ပုံတင်ကောင်တာ', number: '+95 9 440 000 112' }], isPublic: false },
    ],
  });

  // Submit (unverified organizer: goes to review) and approve
  const sub = await call('POST', `${E}/submit`, owner);
  if (sub.status !== 'PUBLISHED') await call('POST', `/admin/events/${eventId}/approve`, admin);
  const status = (await call('GET', E, owner)).status;
  if (status !== 'PUBLISHED') throw new Error(`event is ${status}, expected PUBLISHED`);

  // Live channel on the closing panel (the channel is what a line-up save must not lose)
  const closing = sessions.find((s) => s.title === 'Closing panel')!;
  await call('POST', `${E}/streaming/sessions/${closing.id}/channel`, owner);

  // Buyers
  const rnd = () => `09${randomInt(710_000_000, 719_999_999)}`;
  const phones = { a: rnd(), b: rnd(), c: rnd() };
  const A = await consumer(phones.a);
  const B = await consumer(phones.b);
  const C = await consumer(phones.c);
  await call('POST', `/events/${eventId}/registrations`, A, { ticketTypeId: ttA, quantity: 1 });
  await call('POST', `/events/${eventId}/registrations`, A, { ticketTypeId: ttB, quantity: 1 });
  await call('POST', `/events/${eventId}/registrations`, B, { ticketTypeId: ttA, quantity: 1 });
  const rows = (await call('GET', `${E}/attendees`, owner)) as { id: string; holder?: { phone?: string } | null }[];
  const bPhone = `+95${phones.b.slice(1)}`;
  const bRow = rows.find((r) => (r.holder?.phone ?? '').endsWith(bPhone.slice(3)));
  if (!bRow) throw new Error('could not find buyer B in the attendees list');
  await call('PUT', `${E}/tickets/${bRow.id}/groups`, owner, { groupIds: [gid('Tech'), gid('Route B')] });

  const ctx = {
    api: base.replace('127.0.0.1', 'localhost'),
    orgId,
    eventId,
    slug: ev.slug,
    ownerEmail,
    ownerPassword: 'password-12345',
    ticketTypes: { a: ttA, b: ttB },
    groups: Object.fromEntries((g.groups as { id: string; name: string }[]).map((x) => [x.name, x.id])),
    sessions: Object.fromEntries(sessions.map((s) => [s.title, s.id])),
    cards: (cards.infoCards as { id: string; title: string }[]).map((c) => ({ id: c.id, title: c.title })),
    buyers: { a: phones.a, b: phones.b, c: phones.c },
    bTicketId: bRow.id,
    holderOnly: { wifiCode: WIFI_CODE, teamPhone: TEAM_PHONE, teamPhone2: '+95 9 440 000 112', hotel: 'Lake View Hotel' },
    day1,
    day2,
  };
  if (outFile) writeFileSync(outFile, JSON.stringify(ctx, null, 2));
  console.log(JSON.stringify({ ...ctx, buyers: undefined }, null, 2));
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
