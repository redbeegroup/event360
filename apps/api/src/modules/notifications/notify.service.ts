import { Injectable, Logger, OnModuleDestroy, OnModuleInit } from '@nestjs/common';
import { Prisma } from '@prisma/client';
import { maskPhone } from '../../common/util';
import { linePlaces, NOT_REVENUE } from '../payments/revenue';
import { PrismaService } from '../prisma/prisma.service';
import { placeTotals } from '../seating/place-totals';
import { countToday } from '../community/daily-limit';
import { LIVE_SQL, PLATFORM_DAILY_PLACE_TEXTS, PLATFORM_TEXTS_KEY, type PlaceTextAsk } from '../tickets/hosting';
import { appUrl, placeText } from '../tickets/place-texts';
import { FcmClient } from './fcm';
import { PushSettingsService } from './settings.service';
import { SmsService } from './sms.service';

export type NotificationKind =
  | 'ticket_confirmed'
  | 'event_reminder'
  | 'event_changed'
  | 'event_cancelled'
  | 'live_now'
  | 'order_refunded'
  | 'order_paid_sold_out'
  | 'announcement'
  | 'ticket_received'
  | 'ticket_cancelled'
  | 'place_received'
  | 'place_taken_back'
  | 'waitlist_offer'
  | 'waitlist_offer_expired'
  | 'waitlist_offer_reopened'
  | 'waitlist_closed'
  | 'test'
  | 'org_event_approved'
  | 'org_event_rejected'
  | 'org_first_sale'
  | 'org_half_sold'
  | 'org_sold_out'
  | 'org_daily'
  | 'org_post_reported';

export interface NoticeText {
  kind: NotificationKind;
  title: string;
  titleMy?: string | null;
  body: string;
  bodyMy?: string | null;
  link?: string | null;
  eventId?: string | null;
  /** English-only SMS (one part where possible); only sent when SMS is enabled. */
  sms?: string;
  /** attendee → user app (default); organizer → organizer app. */
  audience?: 'attendee' | 'organizer';
}

const ORG_STAFF = ['ORG_OWNER', 'ORG_MANAGER', 'ORG_FINANCE'] as const;
const MMT_MS = 6.5 * 3600e3;
const mmtDay = (d = new Date()) => new Date(d.getTime() + MMT_MS).toISOString().slice(0, 10);

const TZ = 'Asia/Yangon';
export const when = (d: Date, lang: 'en' | 'my' = 'en') =>
  new Intl.DateTimeFormat(lang === 'my' ? 'my-MM' : 'en-GB', { timeZone: TZ, weekday: 'short', day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit' }).format(d);
const short = (s: string, n: number) => (s.length > n ? `${s.slice(0, n - 1)}…` : s);

/**
 * Delivers notifications: every one is stored in the user's in-app inbox, then pushed to their devices (Firebase),
 * and — only for event changes/cancellations — sent by SMS. Delivery runs in the background so the request that
 * caused it (cancel an event, a payment callback, …) is not slowed down; `idle()` waits for it (tests, shutdown).
 */
/** Said before checkout on listed-by-default events, and again in the ticket confirmation. */
export const LISTED_NOTICE = {
  en: 'This event lists attendees by name to other attendees. You can hide yourself at any time.',
  my: 'ဤပွဲတွင် တက်ရောက်သူများ၏ အမည်ကို အခြားတက်ရောက်သူများအား ပြသပါသည်။ မိမိကိုယ်ကို အချိန်မရွေး ဖျောက်ထားနိုင်ပါသည်။',
};

@Injectable()
export class NotifyService implements OnModuleInit, OnModuleDestroy {
  private readonly logger = new Logger(NotifyService.name);
  private timer?: NodeJS.Timeout;
  private readonly inflight = new Set<Promise<unknown>>();
  fcm = new FcmClient();
  /** The platform-wide daily count of place texts and its ceiling; a test points them at its own key and value (a ceiling set here wins; unset, the admin's setting stands). */
  placeTextsKey = PLATFORM_TEXTS_KEY;
  placeTextsCeiling: number | undefined = undefined;

  constructor(
    private readonly prisma: PrismaService,
    private readonly push: PushSettingsService,
    private readonly sms: SmsService,
  ) {}

  onModuleInit() {
    if ((process.env.APP_ROLE ?? 'api') === 'api' && process.env.NODE_ENV !== 'test') {
      this.timer = setInterval(() => {
        this.sendReminders().catch((e) => this.logger.warn(`reminders: ${e.message}`));
        this.sendDailySummaries().catch((e) => this.logger.warn(`daily summary: ${e.message}`));
      }, 5 * 60_000);
    }
  }
  onModuleDestroy() {
    if (this.timer) clearInterval(this.timer);
  }

  idle() {
    return Promise.allSettled([...this.inflight]);
  }

  private background<T>(p: Promise<T>) {
    const tracked = p.catch((e) => this.logger.warn(`notify: ${(e as Error).message}`)).finally(() => this.inflight.delete(tracked));
    this.inflight.add(tracked);
    return tracked;
  }

  /**
   * The ticket holders of an event: everyone holding or hosting (a place they sent) a ticket that still counts
   * (VALID or CHECKED_IN), each once.
   */
  async holders(eventId: string): Promise<string[]> {
    const rows = await this.prisma.$queryRaw<{ id: string }[]>`
      SELECT DISTINCT p.id::text AS id
      FROM tickets t JOIN ticket_types tt ON tt.id = t.ticket_type_id
      CROSS JOIN LATERAL (VALUES (t.holder_user_id), (t.host_user_id)) AS p(id)
      WHERE tt.event_id = ${eventId}::uuid AND ${LIVE_SQL(Prisma.raw('t'))} AND p.id IS NOT NULL
      ORDER BY 1`;
    return rows.map((r) => r.id);
  }

  /**
   * `holders`, and which of them may get an event text (decision 13). Not texted: someone who never signed in (no
   * refresh token) and whose every live ticket of the event reached them from a host — held from a host now, or a
   * place a host sent and then gave away fully (a RELEASE row to them): an account that exists only because a host
   * typed the number. Holders outright (also after an ordinary transfer, signed in or not) and hosts are texted as
   * before. Only for notices with a text; `holders` skips this part.
   */
  async holderAudience(eventId: string): Promise<{ ids: string[]; textIds: string[] }> {
    const rows = await this.prisma.$queryRaw<{ id: string; text: boolean }[]>`
      SELECT p.id::text AS id, (bool_or(p.own) OR EXISTS (SELECT 1 FROM refresh_tokens r WHERE r.user_id = p.id)) AS text
      FROM (
        SELECT t.holder_user_id AS id,
               (t.host_user_id IS NULL AND NOT EXISTS (SELECT 1 FROM ticket_transfers x
                                                       WHERE x.ticket_id = t.id AND x.to_user_id = t.holder_user_id AND x.kind = 'RELEASE')) AS own
          FROM tickets t JOIN ticket_types tt ON tt.id = t.ticket_type_id
          WHERE tt.event_id = ${eventId}::uuid AND ${LIVE_SQL(Prisma.raw('t'))}
        UNION ALL
        SELECT t.host_user_id, true
          FROM tickets t JOIN ticket_types tt ON tt.id = t.ticket_type_id
          WHERE tt.event_id = ${eventId}::uuid AND ${LIVE_SQL(Prisma.raw('t'))} AND t.host_user_id IS NOT NULL
      ) p
      GROUP BY p.id
      ORDER BY p.id`;
    return { ids: rows.map((r) => r.id), textIds: rows.filter((r) => r.text).map((r) => r.id) };
  }

  toUsers(userIds: string[], n: NoticeText) {
    return this.background(this.deliver([...new Set(userIds)], n));
  }

  /** Every holder and host once; a notice with a text goes by SMS only to `holderAudience`'s `textIds` (no text: `holders`, no refresh-token lookup). */
  toEventHolders(eventId: string, n: NoticeText) {
    if (!n.sms) return this.background(this.holders(eventId).then((ids) => this.deliver(ids, n)));
    return this.background(this.holderAudience(eventId).then((a) => this.deliver(a.ids, n, { smsUserIds: a.textIds })));
  }

  /** The inbox row for one user; also used by callers that store the notice inside their own transaction. */
  inboxRow(userId: string, n: NoticeText) {
    return {
      userId,
      kind: n.kind,
      title: n.title.slice(0, 200),
      titleMy: n.titleMy?.slice(0, 200) ?? null,
      body: n.body.slice(0, 1000),
      bodyMy: n.bodyMy?.slice(0, 1000) ?? null,
      link: n.link ?? null,
      eventId: n.eventId ?? null,
      audience: n.audience ?? 'attendee',
    };
  }

  /**
   * Returns how many users got the notice. `smsUserIds`: when the notice has a text, only these of `userIds` get
   * it (default: all of them).
   */
  async deliver(userIds: string[], n: NoticeText, opts?: { smsUserIds?: string[] }): Promise<number> {
    if (!userIds.length) return 0;
    for (let i = 0; i < userIds.length; i += 1000) {
      await this.prisma.notification.createMany({ data: userIds.slice(i, i + 1000).map((userId) => this.inboxRow(userId, n)) });
    }
    await this.pushAndSms(userIds, n, opts?.smsUserIds);
    return userIds.length;
  }

  /** Push (and SMS, when the notice has a text) without an inbox row: for notices whose row is already stored. Never throws. */
  async pushAndSms(userIds: string[], n: NoticeText, smsUserIds?: string[]) {
    await this.pushTo(userIds, n).catch((e) => this.logger.warn(`push: ${(e as Error).message}`));
    if (!n.sms) return;
    const allowed = smsUserIds ? new Set(smsUserIds) : null;
    const to = allowed ? userIds.filter((id) => allowed.has(id)) : userIds;
    if (to.length) await this.smsTo(to, n.sms).catch((e) => this.logger.warn(`sms: ${(e as Error).message}`));
  }

  private async pushTo(userIds: string[], n: NoticeText) {
    const cfg = await this.push.config();
    if (!cfg?.enabled) return;
    const devices = await this.prisma.device.findMany({
      where: { userId: { in: userIds }, pushToken: { not: null }, appId: n.audience === 'organizer' ? 'organizer_app' : 'user_app' },
      select: { id: true, pushToken: true, user: { select: { locale: true } } },
    });
    let ok = 0;
    let removed = 0;
    for (let i = 0; i < devices.length; i += 10) {
      await Promise.all(
        devices.slice(i, i + 10).map(async (d) => {
          const my = d.user.locale === 'my';
          const r = await this.fcm
            .send(cfg, d.pushToken!, {
              title: (my && n.titleMy) || n.title,
              body: (my && n.bodyMy) || n.body,
              data: { kind: n.kind, ...(n.link ? { link: n.link } : {}), ...(n.eventId ? { eventId: n.eventId } : {}) },
            })
            .catch(() => 'error' as const);
          if (r === 'ok') ok++;
          if (r === 'invalid_token') {
            removed++;
            await this.prisma.device.delete({ where: { id: d.id } }).catch(() => undefined);
          }
        }),
      );
    }
    if (devices.length) this.logger.log(`push ${n.kind}: ${ok}/${devices.length} delivered, ${removed} stale tokens removed`);
  }

  private async smsTo(userIds: string[], text: string) {
    const cfg = await this.sms.settingsConfig();
    if (!cfg?.enabled) return;
    const users = await this.prisma.user.findMany({ where: { id: { in: userIds }, phone: { not: null } }, select: { phone: true } });
    for (let i = 0; i < users.length; i += 4) {
      await Promise.all(users.slice(i, i + 4).map((u) => this.sms.send(u.phone!, text, 'notify', cfg).catch(() => undefined)));
    }
  }

  // ───────────── messages ─────────────

  /** `listedByDefault`: the issuing transaction just listed the buyer by default (the notice is added only then). */
  ticketConfirmed(orderId: string, listedByDefault = false) {
    return this.background(this.buildTicketConfirmed(orderId, listedByDefault));
  }

  private async buildTicketConfirmed(orderId: string, listed: boolean) {
    const o = await this.prisma.order.findUnique({
      where: { id: orderId },
      include: { event: { select: { id: true, title: true, titleMy: true, startsAt: true } }, _count: { select: { tickets: true } } },
    });
    if (!o || !o._count.tickets) return;
    const n = o._count.tickets;
    // Listed by default with this order: repeat the notice the person saw before checkout (inbox and push only, never SMS)
    return this.toUsers([o.userId], {
      kind: 'ticket_confirmed',
      title: n === 1 ? 'Your ticket is ready' : `Your ${n} tickets are ready`,
      titleMy: `လက်မှတ် ${n} စောင် အသင့်ဖြစ်ပါပြီ`,
      body: `${o.event.title} · ${when(o.event.startsAt)}. Show the QR code at the entrance.${listed ? ` ${LISTED_NOTICE.en}` : ''}`,
      bodyMy: `${o.event.titleMy || o.event.title} · ${when(o.event.startsAt, 'my')}။ ဝင်ပေါက်တွင် QR ကုဒ်ကို ပြပါ။${listed ? ` ${LISTED_NOTICE.my}` : ''}`,
      link: '/tickets',
      eventId: o.event.id,
    });
  }

  // ───────────── table ticket sharing (inbox and push only; a text is the host's separate, opt-in step) ─────────────

  /** The host as the guest sees them (profile name, else the masked number) and the event's title. */
  private async placeContext(hostId: string, eventId: string) {
    const [host, e] = await Promise.all([
      this.prisma.user.findUnique({ where: { id: hostId }, select: { displayName: true, phone: true } }),
      this.prisma.event.findUnique({ where: { id: eventId }, select: { id: true, title: true, titleMy: true } }),
    ]);
    if (!host || !e) return null;
    return { from: host.displayName || maskPhone(host.phone) || 'Someone', e };
  }

  /** Guests who were just sent places: one notice each, whatever the number of places. */
  placeReceived(guestIds: string[], hostId: string, eventId: string) {
    return this.background(
      this.placeContext(hostId, eventId).then((c) =>
        c
          ? this.toUsers(guestIds, {
              kind: 'place_received',
              title: 'You received a place',
              titleMy: 'နေရာ လက်ခံရရှိပါသည်',
              body: `${c.from} sent you a place at ${c.e.title}. Your ticket is in the app.`,
              bodyMy: `${c.from} က ${c.e.titleMy || c.e.title} တွင် နေရာ ပေးပို့ထားပါသည်။ လက်မှတ်သည် App ထဲတွင် ရှိပါသည်။`,
              link: '/tickets',
              eventId: c.e.id,
            })
          : undefined,
      ),
    );
  }

  /** Guests whose place their host took back (or sent to someone else). */
  placeTakenBack(guestIds: string[], hostId: string, eventId: string) {
    return this.background(
      this.placeContext(hostId, eventId).then((c) =>
        c
          ? this.toUsers(guestIds, {
              kind: 'place_taken_back',
              title: 'A place was taken back',
              titleMy: 'နေရာကို ပြန်ယူလိုက်ပါသည်',
              body: `${c.from} took back the place they sent you at ${c.e.title}.`,
              bodyMy: `${c.from} က ${c.e.titleMy || c.e.title} တွင် သင့်ထံ ပေးပို့ထားသော နေရာကို ပြန်ယူလိုက်ပါသည်။`,
              link: '/tickets',
              eventId: c.e.id,
            })
          : undefined,
      ),
    );
  }

  /** The guest whose host gave the place away fully: it is now theirs. */
  placeReleased(guestId: string, hostId: string, eventId: string) {
    return this.background(
      this.placeContext(hostId, eventId).then((c) =>
        c
          ? this.toUsers([guestId], {
              kind: 'ticket_received',
              title: 'The place is now yours',
              titleMy: 'ဤနေရာသည် ယခု သင့်ပိုင် ဖြစ်ပါပြီ',
              body: `The place ${c.from} sent you at ${c.e.title} is now yours.`,
              bodyMy: `${c.from} ပေးပို့ထားသော ${c.e.titleMy || c.e.title} ရှိ နေရာသည် ယခု သင့်ပိုင် ဖြစ်ပါပြီ။`,
              link: '/tickets',
              eventId: c.e.id,
            })
          : undefined,
      ),
    );
  }

  /**
   * The host's opt-in text (plan decision 12), after the send committed: for the (place, guest) pairs a text was
   * asked for (`PlacesService.askTexts`), a guest who still holds that place from a host and has no buyer-app push
   * (no `user_app` device with a token, or the platform's push switched off) gets one text, however many of the
   * places are theirs. A place that moved on meanwhile texts nobody; never the host. Only while SMS is enabled and
   * under the platform's daily ceiling (counted per text about to be sent; past it texts are dropped with one
   * warning line a day). Logged like every notice text (number masked, no body); a provider failure is only logged.
   */
  placeTexts(asked: PlaceTextAsk[]) {
    return this.background(this.sendPlaceTexts(asked));
  }

  private async sendPlaceTexts(asked: PlaceTextAsk[]) {
    if (!asked.length) return;
    const cfg = await this.sms.settingsConfig();
    if (!cfg?.enabled) return;
    const places = await this.prisma.ticket.findMany({
      where: { OR: asked.map((a) => ({ id: a.ticketId, holderUserId: a.guestId })), status: 'VALID', hostUserId: { not: null } },
      select: { holderUserId: true, hostUserId: true, holder: { select: { phone: true } } },
    });
    const guests = new Map(places.filter((t) => t.holderUserId !== t.hostUserId && t.holder.phone).map((t) => [t.holderUserId, t]));
    if (!guests.size) return;
    const push = await this.push.config();
    const withPush = new Set(
      push?.enabled ? (await this.prisma.device.findMany({ where: { userId: { in: [...guests.keys()] }, appId: 'user_app', pushToken: { not: null } }, select: { userId: true } })).map((d) => d.userId) : [],
    );
    const ceiling = this.placeTextsCeiling ?? cfg.platformPlaceTextsDaily ?? PLATFORM_DAILY_PLACE_TEXTS;
    for (const [guestId, t] of guests) {
      if (withPush.has(guestId)) continue;
      const sentToday = await countToday(this.prisma, this.placeTextsKey);
      if (sentToday > ceiling) {
        if (sentToday === ceiling + 1) this.logger.warn(`place texts: the platform ceiling of ${ceiling} a day is reached; no more today`);
        continue;
      }
      await this.sms.send(t.holder.phone!, placeText(appUrl()), 'notify', cfg).catch(() => undefined);
    }
  }

  /** A direct sale's buyer: inbox and push only (never SMS), like guest tickets. */
  directSaleIssued(orderId: string) {
    return this.background(this.buildDirectSaleIssued(orderId));
  }

  private async buildDirectSaleIssued(orderId: string) {
    const o = await this.prisma.order.findUnique({
      where: { id: orderId },
      include: { event: { select: { id: true, title: true, titleMy: true, startsAt: true, organization: { select: { name: true } } } }, tickets: { select: { seatLabel: true }, orderBy: { seatKey: 'asc' } } },
    });
    if (!o || !o.tickets.length) return;
    const n = o.tickets.length;
    const seats = short(o.tickets.map((t) => t.seatLabel).filter(Boolean).join('; '), 300);
    const org = o.event.organization.name;
    return this.toUsers([o.userId], {
      kind: 'ticket_received',
      title: n === 1 ? 'You received a ticket' : `You received ${n} tickets`,
      titleMy: `လက်မှတ် ${n} စောင် လက်ခံရရှိပါသည်`,
      body: `${org} recorded your purchase: ${n === 1 ? '1 ticket' : `${n} tickets`} for ${o.event.title} · ${when(o.event.startsAt)} (${seats}). Show the QR code at the entrance.`,
      bodyMy: `${org} က သင်ဝယ်ယူမှုကို မှတ်တမ်းတင်ပြီးပါပြီ — ${o.event.titleMy || o.event.title} · ${when(o.event.startsAt, 'my')} အတွက် လက်မှတ် ${n} စောင် (${seats})။ ဝင်ပေါက်တွင် QR ကုဒ်ကို ပြပါ။`,
      link: '/tickets',
      eventId: o.event.id,
    });
  }

  /** Everyone who held a ticket of a cancelled direct sale (after transfers too): inbox and push only. */
  directSaleCancelled(orderId: string, holderUserIds: string[]) {
    return this.background(this.buildDirectSaleCancelled(orderId, holderUserIds));
  }

  private async buildDirectSaleCancelled(orderId: string, holderUserIds: string[]) {
    if (!holderUserIds.length) return;
    const o = await this.prisma.order.findUnique({ where: { id: orderId }, include: { event: { select: { id: true, title: true, titleMy: true, organization: { select: { name: true } } } } } });
    if (!o) return;
    const org = o.event.organization.name;
    return this.toUsers(holderUserIds, {
      kind: 'ticket_cancelled',
      title: 'Ticket cancelled',
      titleMy: 'လက်မှတ် ပယ်ဖျက်လိုက်ပါပြီ',
      body: `${org} cancelled the sale of your ticket for ${o.event.title}. It no longer works; contact the organizer with any questions.`,
      bodyMy: `${org} က ${o.event.titleMy || o.event.title} အတွက် သင့်လက်မှတ် ရောင်းချမှုကို ပယ်ဖျက်လိုက်ပါသည်။ ၎င်းကို အသုံးမပြုနိုင်တော့ပါ။ မေးမြန်းလိုပါက စီစဉ်သူကို ဆက်သွယ်ပါ။`,
      link: '/tickets',
      eventId: o.event.id,
    });
  }

  /**
   * Places that stopped working (a refunded order, a removed guest ticket): every holder and host of them except
   * `exceptUserIds` (a refund's buyer, who gets `order_refunded`), once per person and event. Inbox and push only,
   * never SMS. Read after the commit: a REFUNDED or VOID ticket never changes hands again.
   */
  placesStopped(ticketIds: string[], exceptUserIds: string[], cause: 'refund' | 'removed') {
    if (!ticketIds.length) return;
    void this.background(this.buildPlacesStopped(ticketIds, exceptUserIds, cause));
  }

  private async buildPlacesStopped(ticketIds: string[], exceptUserIds: string[], cause: 'refund' | 'removed') {
    const tickets = await this.prisma.ticket.findMany({
      where: { id: { in: ticketIds } },
      select: { holderUserId: true, hostUserId: true, ticketType: { select: { event: { select: { id: true, title: true, titleMy: true, organization: { select: { name: true } } } } } } },
    });
    const skip = new Set(exceptUserIds);
    const byEvent = new Map<string, { e: (typeof tickets)[number]['ticketType']['event']; people: Set<string> }>();
    for (const t of tickets) {
      const e = t.ticketType.event;
      const g = byEvent.get(e.id) ?? { e, people: new Set<string>() };
      byEvent.set(e.id, g);
      for (const id of [t.holderUserId, t.hostUserId]) if (id && !skip.has(id)) g.people.add(id);
    }
    for (const { e, people } of byEvent.values()) {
      if (!people.size) continue;
      const title = e.title;
      const titleMy = e.titleMy || e.title;
      const org = e.organization.name;
      await this.deliver([...people], {
        kind: 'ticket_cancelled',
        title: 'Ticket cancelled',
        titleMy: 'လက်မှတ် ပယ်ဖျက်လိုက်ပါပြီ',
        body:
          cause === 'refund'
            ? `A place at ${title} was cancelled: its order was refunded. It no longer works; contact the organizer with any questions.`
            : `${org} cancelled a guest ticket at ${title}. It no longer works; contact the organizer with any questions.`,
        bodyMy:
          cause === 'refund'
            ? `${titleMy} ရှိ နေရာတစ်ခု၏ အော်ဒါကို ငွေပြန်အမ်းလိုက်သဖြင့် ၎င်းကို ပယ်ဖျက်လိုက်ပါသည်။ ၎င်းကို အသုံးမပြုနိုင်တော့ပါ။ မေးမြန်းလိုပါက စီစဉ်သူကို ဆက်သွယ်ပါ။`
            : `${org} က ${titleMy} ရှိ ဧည့်သည်လက်မှတ်တစ်စောင်ကို ပယ်ဖျက်လိုက်ပါသည်။ ၎င်းကို အသုံးမပြုနိုင်တော့ပါ။ မေးမြန်းလိုပါက စီစဉ်သူကို ဆက်သွယ်ပါ။`,
        link: '/tickets',
        eventId: e.id,
      });
    }
  }

  /** `sentPlaces`: how many of the order's places the buyer had sent on to guests; the notice says they stopped working. */
  orderRefunded(orderId: string, sentPlaces = 0) {
    return this.background(this.buildOrderRefunded(orderId, sentPlaces));
  }

  private async buildOrderRefunded(orderId: string, sentPlaces: number) {
    const o = await this.prisma.order.findUnique({ where: { id: orderId }, include: { event: { select: { id: true, title: true, titleMy: true } } } });
    if (!o) return;
    const amount = Number(o.totalMmk).toLocaleString('en-US');
    return this.toUsers([o.userId], {
      kind: 'order_refunded',
      title: 'Order refunded',
      titleMy: 'ငွေပြန်အမ်းပြီးပါပြီ',
      body: `Your order for ${o.event.title} (${amount} MMK) was refunded. Its tickets no longer work.${sentPlaces > 0 ? ' Places you sent to guests from this order are no longer valid.' : ''}`,
      bodyMy: `${o.event.titleMy || o.event.title} အတွက် အော်ဒါ (${amount} ကျပ်) ကို ငွေပြန်အမ်းပြီးပါပြီ။ ၎င်း၏ လက်မှတ်များ အသုံးမပြုနိုင်တော့ပါ။${sentPlaces > 0 ? ' ဤအော်ဒါမှ ဧည့်သည်များထံ ပေးပို့ထားသော နေရာများလည်း အသုံးမပြုနိုင်တော့ပါ။' : ''}`,
      link: '/tickets',
      eventId: o.event.id,
    });
  }

  /** The money arrived after the tickets were gone: inbox and push (no SMS), the refund follows. */
  orderPaidSoldOut(orderId: string) {
    return this.background(this.buildOrderPaidSoldOut(orderId));
  }

  private async buildOrderPaidSoldOut(orderId: string) {
    const o = await this.prisma.order.findUnique({ where: { id: orderId }, include: { event: { select: { id: true, title: true, titleMy: true } } } });
    if (!o) return;
    return this.toUsers([o.userId], {
      kind: 'order_paid_sold_out',
      title: 'Payment received, tickets sold out',
      titleMy: 'ငွေလက်ခံရရှိပါပြီ၊ လက်မှတ်များ ကုန်သွားပါပြီ',
      body: `We received your payment for ${o.event.title}, but the tickets had sold out. A refund is on its way.`,
      bodyMy: `${o.event.titleMy || o.event.title} အတွက် သင့်ငွေပေးချေမှုကို လက်ခံရရှိခဲ့သော်လည်း လက်မှတ်များ ကုန်သွားခဲ့ပါသည်။ ငွေပြန်အမ်းပေးမည် ဖြစ်ပါသည်။`,
      link: '/tickets',
      eventId: o.event.id,
    });
  }

  eventCancelled(e: { id: string; title: string; titleMy: string | null; startsAt: Date }) {
    return this.toEventHolders(e.id, {
      kind: 'event_cancelled',
      title: 'Event cancelled',
      titleMy: 'ပွဲ ဖျက်သိမ်းလိုက်ပါပြီ',
      body: `${e.title} (${when(e.startsAt)}) has been cancelled by the organizer.`,
      bodyMy: `${e.titleMy || e.title} (${when(e.startsAt, 'my')}) ကို စီစဉ်သူက ဖျက်သိမ်းလိုက်ပါသည်။`,
      link: `/event/${e.id}`,
      eventId: e.id,
      sms: `Event 360: "${short(e.title, 60)}" on ${when(e.startsAt)} has been CANCELLED by the organizer. Details in the app.`,
    });
  }

  eventChanged(e: { id: string; title: string; titleMy: string | null; startsAt: Date; venue: string | null }) {
    const at = e.venue ? ` at ${e.venue}` : '';
    const atMy = e.venue ? ` · ${e.venue}` : '';
    return this.toEventHolders(e.id, {
      kind: 'event_changed',
      title: 'Event details changed',
      titleMy: 'ပွဲအချက်အလက် ပြောင်းလဲသွားပါသည်',
      body: `${e.title} is now ${when(e.startsAt)}${at}.`,
      bodyMy: `${e.titleMy || e.title} — ယခု ${when(e.startsAt, 'my')}${atMy}`,
      link: `/event/${e.id}`,
      eventId: e.id,
      sms: `Event 360: "${short(e.title, 50)}" changed. Now ${when(e.startsAt)}${short(at, 50)}. Details in the app.`,
    });
  }

  liveNow(e: { eventId: string; eventTitle: string; eventTitleMy: string | null; sessionTitle: string; channelId: string }) {
    const q = encodeURIComponent(e.sessionTitle);
    return this.toEventHolders(e.eventId, {
      kind: 'live_now',
      title: 'Live now',
      titleMy: 'ယခု တိုက်ရိုက်ထုတ်လွှင့်နေပါပြီ',
      body: `${e.sessionTitle} — ${e.eventTitle} is streaming now. Tap to watch.`,
      bodyMy: `${e.sessionTitle} — ${e.eventTitleMy || e.eventTitle} ယခု တိုက်ရိုက်ထုတ်လွှင့်နေပါသည်။ ကြည့်ရန် နှိပ်ပါ။`,
      link: `/watch/live/${e.channelId}?title=${q}`,
      eventId: e.eventId,
    });
  }

  /** Day-before reminders, once per event (safe with several API replicas: the claim is a conditional update). */
  async sendReminders(now = new Date()) {
    const due = await this.prisma.event.findMany({
      where: { status: 'PUBLISHED', reminderSentAt: null, startsAt: { gt: now, lte: new Date(now.getTime() + 24 * 3600e3) } },
      include: { venue: { select: { name: true } } },
      orderBy: { startsAt: 'asc' },
      take: 50,
    });
    let sent = 0;
    for (const e of due) {
      const claim = await this.prisma.event.updateMany({ where: { id: e.id, reminderSentAt: null }, data: { reminderSentAt: now } });
      if (claim.count !== 1) continue;
      const at = e.venue?.name ? ` at ${e.venue.name}` : '';
      await this.toEventHolders(e.id, {
        kind: 'event_reminder',
        title: 'Coming up',
        titleMy: 'မကြာမီ စတင်ပါမည်',
        body: `${e.title} starts ${when(e.startsAt)}${at}. Your ticket is in the app.`,
        bodyMy: `${e.titleMy || e.title} — ${when(e.startsAt, 'my')}${e.venue?.name ? ` · ${e.venue.name}` : ''} တွင် စတင်ပါမည်။ လက်မှတ်သည် App ထဲတွင် ရှိပါသည်။`,
        link: '/tickets',
        eventId: e.id,
      });
      sent++;
    }
    return sent;
  }

  // ───────────── organizer notices (organizer app) ─────────────

  async orgStaff(organizationId: string): Promise<string[]> {
    const m = await this.prisma.organizationMember.findMany({ where: { organizationId, role: { in: [...ORG_STAFF] } }, select: { userId: true } });
    return m.map((x) => x.userId);
  }

  private toOrg(organizationId: string, n: Omit<NoticeText, 'audience'>) {
    return this.background(this.orgStaff(organizationId).then((ids) => this.deliver(ids, { ...n, audience: 'organizer' })));
  }

  /**
   * A post at the event was reported for the first time: the event's owners and managers (inbox and organizer app
   * push; never SMS). Says nothing about the post, its author or the reporter.
   */
  postReported(e: { id: string; organizationId: string; title: string; titleMy: string | null }) {
    return this.background(
      this.prisma.organizationMember
        .findMany({ where: { organizationId: e.organizationId, role: { in: ['ORG_OWNER', 'ORG_MANAGER'] } }, select: { userId: true } })
        .then((m) =>
          this.deliver(
            m.map((x) => x.userId),
            {
              kind: 'org_post_reported',
              title: 'A post was reported',
              titleMy: 'ပို့စ်တစ်ခုကို တိုင်ကြားထားပါသည်',
              body: `Someone reported a post in ${e.title}. Open Community to review it.`,
              bodyMy: `${e.titleMy || e.title} တွင် ပို့စ်တစ်ခုကို တိုင်ကြားထားပါသည်။ စစ်ဆေးရန် အသိုင်းအဝိုင်း ကို ဖွင့်ပါ။`,
              link: `/event/${e.id}?org=${e.organizationId}&tab=community&view=posts`,
              eventId: e.id,
              audience: 'organizer',
            },
          ),
        ),
    );
  }

  eventReviewed(e: { id: string; organizationId: string; title: string; titleMy: string | null }, approved: boolean, reason?: string | null) {
    return this.toOrg(e.organizationId, approved
      ? {
          kind: 'org_event_approved',
          title: 'Event approved',
          titleMy: 'ပွဲ အတည်ပြုပြီးပါပြီ',
          body: `${e.title} is now live in the Event 360 app.`,
          bodyMy: `${e.titleMy || e.title} သည် Event 360 App တွင် ယခု ပေါ်နေပါပြီ။`,
          link: `/event/${e.id}`,
          eventId: e.id,
        }
      : {
          kind: 'org_event_rejected',
          title: 'Event needs changes',
          titleMy: 'ပွဲကို ပြင်ဆင်ရန် လိုအပ်ပါသည်',
          body: `${e.title} was not approved${reason ? `: ${reason}` : '.'} Edit it in the portal and submit again.`,
          bodyMy: `${e.titleMy || e.title} ကို အတည်မပြုပါ${reason ? ` — ${reason}` : ''}။ Portal တွင် ပြင်ပြီး ပြန်တင်ပါ။`,
          link: `/event/${e.id}`,
          eventId: e.id,
        });
  }

  /** After tickets are issued: first paid order, half sold, sold out — each once per event. */
  checkSales(eventId: string, paid: boolean) {
    return this.background(this.buildCheckSales(eventId, paid));
  }

  private async buildCheckSales(eventId: string, paid: boolean) {
    const e = await this.prisma.event.findUnique({ where: { id: eventId } });
    if (!e) return;
    // In places across all types (a TABLE type's counters count tables); direct-sale places are sold seats
    const { soldPlaces: sold, capacityPlaces: quota } = await placeTotals(this.prisma, eventId);
    const pct = quota ? (sold / quota) * 100 : 0;
    const target = pct >= 100 ? 100 : pct >= 50 ? 50 : paid ? 1 : 0;
    if (target === 0 || e.salesMilestone >= target) return;
    const claim = await this.prisma.event.updateMany({ where: { id: eventId, salesMilestone: { lt: target } }, data: { salesMilestone: target } });
    if (claim.count !== 1) return;
    const base = { link: `/event/${e.id}`, eventId: e.id };
    if (target === 100) {
      await this.toOrg(e.organizationId, { ...base, kind: 'org_sold_out', title: 'Sold out 🎉', titleMy: 'လက်မှတ် ကုန်ပါပြီ 🎉', body: `All ${quota} tickets for ${e.title} are gone.`, bodyMy: `${e.titleMy || e.title} အတွက် လက်မှတ် ${quota} စောင်လုံး ကုန်ပါပြီ။` });
    } else if (target === 50) {
      await this.toOrg(e.organizationId, { ...base, kind: 'org_half_sold', title: 'Half sold', titleMy: 'ထက်ဝက် ရောင်းပြီး', body: `${sold} of ${quota} tickets for ${e.title} are taken.`, bodyMy: `${e.titleMy || e.title} — လက်မှတ် ${quota} စောင်တွင် ${sold} စောင် ရောင်းပြီး။` });
    } else {
      await this.toOrg(e.organizationId, { ...base, kind: 'org_first_sale', title: 'First paid order', titleMy: 'ပထမဆုံး ငွေပေးအော်ဒါ', body: `${e.title} just made its first sale.`, bodyMy: `${e.titleMy || e.title} — ပထမဆုံး ရောင်းချမှု ရရှိပါပြီ။` });
    }
  }

  /**
   * One Myanmar day's sales per organization, for the daily notice: paid and free orders of the buyers' own
   * checkouts (guest tickets and direct sales left out), tickets in places (a whole table counts its places).
   */
  async dailyFigures(day: string): Promise<Map<string, { orders: number; tickets: number; revenue: bigint }>> {
    const from = new Date(`${day}T00:00:00.000Z`).getTime() - MMT_MS;
    const orders = await this.prisma.order.findMany({
      where: { status: { in: ['PAID', 'CONFIRMED'] }, channel: { notIn: NOT_REVENUE }, createdAt: { gte: new Date(from), lt: new Date(from + 86400e3) } },
      select: { totalMmk: true, event: { select: { organizationId: true } }, items: { select: { quantity: true, seatKeys: true } } },
    });
    const byOrg = new Map<string, { orders: number; tickets: number; revenue: bigint }>();
    for (const o of orders) {
      const a = byOrg.get(o.event.organizationId) ?? { orders: 0, tickets: 0, revenue: 0n };
      a.orders++;
      a.tickets += o.items.reduce((s, i) => s + linePlaces(i), 0);
      a.revenue += o.totalMmk;
      byOrg.set(o.event.organizationId, a);
    }
    return byOrg;
  }

  /** 8 PM Myanmar time: one summary per organization that sold something today (once per day across replicas). */
  async sendDailySummaries(now = new Date(), force = false) {
    const mmt = new Date(now.getTime() + MMT_MS);
    if (!force && mmt.getUTCHours() < 20) return 0;
    const day = mmtDay(now);
    try {
      await this.prisma.platformSetting.create({ data: { key: `org_digest:${day}`, value: { sentAt: now.toISOString() } } });
    } catch {
      return 0; // another replica (or an earlier run) already sent today's
    }
    const byOrg = await this.dailyFigures(day);
    for (const [orgId, a] of byOrg) {
      const rev = Number(a.revenue).toLocaleString('en-US');
      await this.toOrg(orgId, {
        kind: 'org_daily',
        title: 'Today’s sales',
        titleMy: 'ယနေ့ အရောင်း',
        body: `${a.orders} orders · ${a.tickets} tickets · ${rev} MMK`,
        bodyMy: `အော်ဒါ ${a.orders} · လက်မှတ် ${a.tickets} · ${rev} ကျပ်`,
        link: '/',
      });
    }
    return byOrg.size;
  }
}
