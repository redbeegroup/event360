import {
  BadGatewayException,
  BadRequestException,
  ConflictException,
  GoneException,
  Injectable,
  Logger,
  NotFoundException,
  OnModuleDestroy,
  OnModuleInit,
  UnauthorizedException,
} from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { Prisma, type OrderStatus, type PaymentProviderCode } from '@prisma/client';
import { COUNTED_FOR_SQL } from '../tickets/hosting';
import { createHmac, randomUUID } from 'crypto';
import { maskPhone, mmk } from '../../common/util';
import { normalizeMyanmarPhone } from '../auth/phone';
import { NotifyService } from '../notifications/notify.service';
import { PaymentSettingsService } from '../notifications/settings.service';
import { PrismaService } from '../prisma/prisma.service';
import { endPlaybackForPlaces } from '../streaming/entitlement';
import { listByDefaultIfDue } from '../community/listing';
import { EventSeatsService } from '../seating/event-seats.service';
import { claimSeats, SEATED_TX, shareLockEvent, refundSeats, releaseSeats, sellSeats, unclaimSeats } from '../seating/seat-claims';
import { assertWholeTables, wholeTableGaps } from '../seating/table-rule';
import { groupSeatLines, MAX_ORDER_PLACES, MAX_ROW_PLACES, SeatLine, tableKeyOf, tableKeyOfSeatKey, TableInfo } from '../seating/tables';
import { commission, pickRule } from './fee';
import { chooseDiscount, currentPrice, priceView } from './pricing';
import { applyPromo, normalizeCode } from './promo';
import { ACC, journal } from './ledger';
import { directSalesOfEvent, linePlaces, NOT_REVENUE } from './revenue';
import { directSalesView, orgFigures } from './payouts.service';
import { KbzPayProvider } from './providers/kbzpay.provider';
import { MockProvider } from './providers/mock.provider';
import { InvalidSignatureError, PaymentProvider, ProviderStatus } from './providers/provider';
import { WavePayProvider } from './providers/wavepay.provider';
import { WaitlistService } from '../waitlist/waitlist.service';
import { reserveFreed } from '../waitlist/waitlist-stock';

export const HOLD_MINUTES = 10;
const OPEN_ORDER = ['PENDING_PAYMENT'] as const;

export interface OrderItemInput {
  ticketTypeId: string;
  quantity: number;
}

/** 409 for a seated checkout: the app refreshes the map and keeps the buyer's other seats. */
const seatsTaken = (takenSeats: string[]) => new ConflictException({ message: 'Some seats were just taken', takenSeats });
type IssueItem = { ticketTypeId: string; quantity: number; seatKeys?: string[] };
/**
 * Rows sorted by ticket type id: every path that updates several ticket_types rows in one transaction takes them
 * in this order (the same as PostgreSQL's uuid order, which recountTicketTypes uses), so they cannot deadlock.
 */
const byTypeId = <T>(rows: T[], id: (r: T) => string): T[] => [...rows].sort((a, b) => (id(a) < id(b) ? -1 : id(a) > id(b) ? 1 : 0));

/**
 * What one person already has of a type: the live tickets counted for them (held outright, or sent to a guest and
 * hosted; not guest tickets, not from a direct sale: decision 11)
 * plus their unexpired pending checkouts.
 * One statement, so one snapshot: an earlier order settling meanwhile (its hold turning into tickets) is counted
 * exactly once, never zero times as two separate counts could.
 */
async function ownedOrPending(tx: Prisma.TransactionClient, userId: string, ticketTypeId: string, now: Date): Promise<number> {
  const [r] = await tx.$queryRaw<{ n: number }[]>`
    SELECT (
      (SELECT count(*) FROM tickets t JOIN orders d ON d.id = t.order_id
         WHERE ${COUNTED_FOR_SQL(Prisma.raw('t'), userId)} AND t.ticket_type_id = ${ticketTypeId}::uuid
           AND NOT t.is_complimentary AND d.channel <> 'DIRECT')
      + COALESCE((SELECT sum(i.quantity) FROM order_items i JOIN orders o ON o.id = i.order_id
         WHERE i.ticket_type_id = ${ticketTypeId}::uuid AND o.user_id = ${userId}::uuid AND o.status = 'PENDING_PAYMENT'
           AND o.hold_expires_at > ${now}), 0)
    )::int AS n`;
  return r.n;
}

/**
 * Tables of a TABLE type one person has bought online (decision 11): the quantity of their APP / WEB order lines of
 * that type in orders that are paid, confirmed or holding a live checkout. Counted from orders, not tickets, so
 * passing places on changes nothing; guest tickets and direct sales are not APP / WEB orders. A paid order in review
 * with no tickets (a late payment that could not be honoured) does not count.
 */
async function tablesBoughtOrPending(tx: Prisma.TransactionClient, userId: string, ticketTypeId: string, now: Date): Promise<number> {
  const [r] = await tx.$queryRaw<{ n: number }[]>`
    SELECT COALESCE(sum(i.quantity), 0)::int AS n FROM order_items i JOIN orders o ON o.id = i.order_id
    WHERE i.ticket_type_id = ${ticketTypeId}::uuid AND o.user_id = ${userId}::uuid AND o.channel IN ('APP', 'WEB')
      AND (o.status IN ('PAID', 'CONFIRMED') OR (o.status = 'PENDING_PAYMENT' AND o.hold_expires_at > ${now}))
      -- a late payment that got nothing (flagged for review, waiting for its refund) bought no table
      AND NOT (o.status = 'PAID' AND o.needs_review AND NOT EXISTS (SELECT 1 FROM tickets t WHERE t.order_id = o.id))`;
  return r.n;
}

/** Tables are sold whole through the seat map, never by quantity (checkout and the promo preview alike). */
function refuseTableItems(types: readonly { id: string; unit: string }[], itemTypeIds: ReadonlySet<string>) {
  if (types.some((t) => t.unit === 'TABLE' && itemTypeIds.has(t.id))) {
    throw new BadRequestException({ message: 'Tables are bought by choosing them on the seat map', reasonCode: 'TABLE_NEEDS_SEATS' });
  }
}

/**
 * The chosen seats as checkout reads them, shared with the promo preview: at most MAX_ORDER_PLACES keys, every one
 * known and on sale, grouped into one line per type (a TABLE type's line counts tables), at most MAX_ROW_PLACES
 * places not of a TABLE type. `check` runs on the keys before they are grouped (checkout's whole-table rule, so its
 * refusal comes before the limits).
 */
async function readSeatLines(
  db: Prisma.TransactionClient | PrismaService,
  eventId: string,
  seats: string[],
  unitOf: ReadonlyMap<string, 'SEAT' | 'TABLE'>,
  check?: () => Promise<void>,
): Promise<{ seatType: Map<string, string>; seatLines: SeatLine[] }> {
  if (seats.length > MAX_ORDER_PLACES) throw new BadRequestException(`At most ${MAX_ORDER_PLACES} seats per order`);
  const rows = await db.eventSeat.findMany({ where: { eventId, seatKey: { in: seats } }, select: { seatKey: true, ticketTypeId: true, sectionKey: true, rowLabel: true } });
  const found = new Map(rows.map((r) => [r.seatKey, r]));
  const unknown = seats.find((k) => !found.has(k));
  if (unknown) throw new BadRequestException(`Unknown seat ${unknown}`);
  const off = seats.find((k) => !found.get(k)!.ticketTypeId);
  if (off) throw new BadRequestException(`Seat ${off} is not on sale`);
  const seatType = new Map(seats.map((k) => [k, found.get(k)!.ticketTypeId!] as const));
  await check?.();
  const seatLines = groupSeatLines(seats.map((k) => ({ ...found.get(k)!, ticketTypeId: seatType.get(k)!, unit: unitOf.get(seatType.get(k)!) ?? null })));
  const rowPlaces = seatLines.filter((l) => !l.wholeTable).reduce((n, l) => n + l.seatKeys.length, 0);
  if (rowPlaces > MAX_ROW_PLACES) throw new BadRequestException(`At most ${MAX_ROW_PLACES} seats per order, whole tables aside`);
  return { seatType, seatLines };
}

/** Review-note lines of a paid payment the sweeper could not settle, and of its settling later. */
const stuckPaidNote = (ref: string) => `Provider reports paid (ref ${ref}) but settling failed: check`;
const STUCK_PAID = /^Provider reports paid \(ref .+\) but settling failed: check$/;
const SETTLED_LATER = /^settled later \(.+\)$/;

/**
 * A settle that issued the tickets of an order flagged as stuck-paid: says so in the note, and takes the order out
 * of review if being stuck was its only reason.
 */
async function noteSettledLater(tx: Prisma.TransactionClient, orderId: string, note: string | null) {
  const lines = (note ?? '').split('\n').filter(Boolean);
  if (!lines.some((l) => STUCK_PAID.test(l))) return;
  const onlyStuck = lines.every((l) => STUCK_PAID.test(l) || SETTLED_LATER.test(l));
  await tx.order.update({
    where: { id: orderId },
    data: { reviewNote: [...lines, `settled later (${new Date().toISOString()})`].join('\n'), ...(onlyStuck ? { needsReview: false } : {}) },
  });
}

/** How long the sweeper leaves out an expired hold whose release threw. */
const HOLD_SKIP_MS = 10 * 60e3;

/** Flags an order for admin review, keeping any earlier note (one line per reason) so no refund reason is lost. */
async function flagForReview(tx: Prisma.TransactionClient, orderId: string, note: string) {
  await tx.$executeRaw`UPDATE orders SET needs_review = true, review_note = CASE WHEN review_note IS NULL OR review_note = '' THEN ${note} ELSE review_note || E'\n' || ${note} END WHERE id = ${orderId}::uuid`;
}

export type OrgOrderFilter = 'paid' | 'refunded' | 'pending' | 'incomplete';
const ORG_ORDER_STATUSES: Record<OrgOrderFilter, OrderStatus[]> = {
  paid: ['PAID'],
  refunded: ['REFUNDED'],
  pending: ['PENDING_PAYMENT'],
  incomplete: ['FAILED', 'EXPIRED', 'CANCELLED'],
};

export type OrgOrderRow = {
  id: string;
  number: string;
  status: OrderStatus;
  needsReview: boolean;
  createdAt: Date;
  paidAt: Date | null;
  holdExpiresAt: Date | null;
  totalMmk: number;
  discountMmk: number;
  /** Places (a whole table counts its places). */
  quantity: number;
  buyer: { name: string | null; phone: string | null };
};
export type OrgOrderDetail = OrgOrderRow & {
  subtotalMmk: number;
  commissionMmk: number;
  promoCode: string | null;
  groupDiscountBp: number | null;
  /** `unit` and `tables` only on whole-table lines (quantity counts tables, unitPriceMmk is per table). */
  items: {
    ticketTypeId: string;
    name: string;
    nameMy: string | null;
    quantity: number;
    unitPriceMmk: number;
    seats: { label: string; labelMy: string | null }[];
    unit?: 'TABLE';
    tables?: TableInfo[];
  }[];
  payments: { provider: string; status: string; createdAt: Date }[];
  refunds: { status: 'PENDING' | 'SUCCEEDED' | 'FAILED' | 'MANUAL'; amountMmk: number; createdAt: Date; completedAt: Date | null }[];
  tickets: { total: number; valid: number; checkedIn: number; void: number };
};

/** Explicit field picks only: nothing from the Prisma row is passed through. */
function orgOrderRow(o: {
  id: string;
  status: OrderStatus;
  needsReview: boolean;
  createdAt: Date;
  paidAt: Date | null;
  holdExpiresAt: Date | null;
  totalMmk: bigint;
  discountMmk: bigint;
  items: { quantity: number; seatKeys: string[] }[];
  user: { phone: string | null; displayName: string | null };
}): OrgOrderRow {
  return {
    id: o.id,
    number: o.id.slice(0, 8).toUpperCase(),
    status: o.status,
    needsReview: o.needsReview,
    createdAt: o.createdAt,
    paidAt: o.paidAt,
    holdExpiresAt: o.status === 'PENDING_PAYMENT' ? o.holdExpiresAt : null,
    totalMmk: mmk(o.totalMmk),
    discountMmk: mmk(o.discountMmk),
    quantity: o.items.reduce((s, i) => s + linePlaces(i), 0),
    buyer: { name: o.user.displayName, phone: maskPhone(o.user.phone) },
  };
}

/** Prisma's `contains` passes % and _ through as wildcards; escape them (and the escape character) for LIKE. */
function likeEscape(t: string): string {
  return t.replace(/[\\%_]/g, '\\$&');
}

function decodeOrderCursor(cursor: string): { createdAt: Date; id: string } {
  const [iso, id, extra] = Buffer.from(cursor, 'base64url').toString('utf8').split('|');
  const createdAt = new Date(iso ?? '');
  if (extra !== undefined || !id || Number.isNaN(createdAt.getTime()) || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id)) {
    throw new BadRequestException('Invalid cursor');
  }
  return { createdAt, id: id.toLowerCase() };
}

@Injectable()
export class PaymentsService implements OnModuleInit, OnModuleDestroy {
  private readonly logger = new Logger(PaymentsService.name);
  private timer?: NodeJS.Timeout;
  /** Expired holds whose release threw twice in a row, and until when (ms) the sweeper leaves them out. In memory, per pod. */
  private readonly skippedHolds = new Map<string, number>();
  /** Expired holds whose last release threw (one failure: retried on the next pass). */
  private readonly failedHolds = new Set<string>();
  readonly mock: MockProvider;
  private readonly providers: Map<PaymentProviderCode, PaymentProvider>;

  constructor(
    private readonly prisma: PrismaService,
    private readonly config: ConfigService,
    settings: PaymentSettingsService,
    private readonly notify: NotifyService,
    private readonly seating: EventSeatsService,
    private readonly waitlist: WaitlistService,
  ) {
    const secret = createHmac('sha256', config.get<string>('JWT_ACCESS_SECRET') ?? 'dev-only').update('mock-pay').digest('hex');
    this.mock = new MockProvider(prisma, config.get('PAYMENTS_MOCK') === 'true', secret, this.apiBase);
    this.providers = new Map<PaymentProviderCode, PaymentProvider>([
      ['KBZPAY', new KbzPayProvider(settings)],
      ['WAVEPAY', new WavePayProvider(settings, `${this.apiBase}/v1/payments/done`)],
      ['MOCK', this.mock],
    ]);
  }

  get apiBase() {
    return (this.config.get<string>('PUBLIC_API_URL') ?? 'http://localhost:3000').replace(/\/+$/, '');
  }

  onModuleInit() {
    if ((process.env.APP_ROLE ?? 'api') === 'api' && process.env.NODE_ENV !== 'test') {
      this.timer = setInterval(() => void this.sweepAll(), 30_000);
    }
  }
  onModuleDestroy() {
    if (this.timer) clearInterval(this.timer);
  }

  provider(code: string): PaymentProvider {
    const p = this.providers.get(code.toUpperCase() as PaymentProviderCode);
    if (!p) throw new NotFoundException('Unknown payment provider');
    return p;
  }

  /** Providers buyers can choose now. */
  async methods() {
    const out: { code: PaymentProviderCode; label: string }[] = [];
    for (const p of this.providers.values()) if (await p.available().catch(() => false)) out.push({ code: p.code, label: p.label });
    return out;
  }

  // ───────────── checkout ─────────────

  /**
   * Quantity lines (`items`) take from ticket_types counters; seats (`seats`, seated events) are claimed in
   * event_seats, all or none, and each seat is one ticket of the type assigned to it. Both may be in one order.
   * `waitlistEntryId`: the buyer's live waitlist offer. Its type's line takes up to the offered quantity from the
   * stock reserved for it (`offered`, or the entry's WAITLIST_HOLD seats) instead of public stock; the entry becomes
   * PURCHASED and whatever the buyer left goes to the next in line. Prices, discounts and promo rules are as usual.
   */
  async createOrder(
    userId: string,
    eventId: string,
    items: OrderItemInput[],
    idempotencyKey?: string,
    channel: 'APP' | 'WEB' = 'APP',
    promoCode?: string,
    seats: string[] = [],
    waitlistEntryId?: string,
    listNoticeShown = false,
  ) {
    if (idempotencyKey) {
      const existing = await this.prisma.order.findUnique({ where: { idempotencyKey } });
      if (existing) {
        if (existing.userId !== userId) throw new ConflictException('Idempotency key already used');
        return this.orderView(userId, existing.id);
      }
    }
    const merged = new Map<string, number>();
    for (const i of items) merged.set(i.ticketTypeId, (merged.get(i.ticketTypeId) ?? 0) + i.quantity);
    if (!merged.size && !seats.length) throw new BadRequestException('Choose at least one ticket');
    if (new Set(seats).size !== seats.length) throw new BadRequestException('The same seat is listed more than once');

    const event = await this.prisma.event.findUnique({
      where: { id: eventId },
      include: { ticketTypes: { include: { priceSteps: true } }, groupDiscounts: true, category: { select: { id: true, parentId: true } } },
    });
    if (!event) throw new NotFoundException('Event not found');
    if (event.status !== 'PUBLISHED') throw new ConflictException('Registration is not open for this event');
    const now = new Date();
    if (event.endsAt <= now) throw new ConflictException('This event has ended');

    let seatType = new Map<string, string>(); // seatKey → ticket type it is sold as
    // The whole-table rule needs a TABLE type; without one on the event it has nothing to check. A type that becomes
    // TABLE-assigned after this read changes the seats' types, which the locked re-check below refuses
    const hasTables = event.ticketTypes.some((t) => t.unit === 'TABLE');
    let seatLines: SeatLine[] = [];
    if (seats.length) {
      if (!event.seatMapVersionId) throw new BadRequestException('This event has no seat map');
      // One line per seated type: a TABLE type's line counts tables (priced per table), any other counts places.
      // Part of a whole table is refused before anything else about the order (limits, prices); checked again
      // under the event lock below, where it counts
      ({ seatType, seatLines } = await readSeatLines(this.prisma, eventId, seats, new Map(event.ticketTypes.map((t) => [t.id, t.unit])), async () => {
        if (hasTables) await assertWholeTables(this.prisma, eventId, seats);
      }));
    }
    refuseTableItems(event.ticketTypes, new Set(merged.keys()));
    if (event.seatMapVersionId && merged.size) {
      const seated = await this.prisma.eventSeat.findFirst({ where: { eventId, ticketTypeId: { in: [...merged.keys()] } }, select: { id: true } });
      if (seated) throw new BadRequestException('Seated tickets are bought by choosing seats');
    }
    const wanted: [string, number, string[], boolean][] = [
      ...[...merged].map(([id, q]): [string, number, string[], boolean] => [id, q, [], false]),
      ...seatLines.map((l): [string, number, string[], boolean] => [l.ticketTypeId, l.quantity, l.seatKeys, l.wholeTable]),
    ];

    // The offer: the buyer's own, live, for a type in this order, and not for more than was offered
    let offer: { id: string; ticketTypeId: string; offeredQty: number } | null = null;
    if (waitlistEntryId) {
      const e = await this.prisma.waitlistEntry.findUnique({ where: { id: waitlistEntryId }, include: { ticketType: { select: { eventId: true } } } });
      if (!e || e.userId !== userId || e.ticketType.eventId !== eventId) throw new NotFoundException('Waitlist offer not found');
      if (e.status !== 'OFFERED' || !e.offerExpiresAt || e.offerExpiresAt <= now) throw new ConflictException({ message: 'This waitlist offer is no longer open', reasonCode: 'OFFER_CLOSED' });
      const line = wanted.find(([id]) => id === e.ticketTypeId);
      if (!line) throw new BadRequestException('The order must include the tickets you were offered');
      if (!line[2].length && line[1] > e.offeredQty) throw new BadRequestException(`Your offer is for at most ${e.offeredQty} ticket(s)`);
      offer = { id: e.id, ticketTypeId: e.ticketTypeId, offeredQty: e.offeredQty };
    }

    let subtotal = 0n;
    const lines = wanted.map(([ticketTypeId, quantity, seatKeys, wholeTable]) => {
      const tt = event.ticketTypes.find((t) => t.id === ticketTypeId);
      if (!tt) throw new NotFoundException('Ticket type not found');
      if (tt.salesStartAt && tt.salesStartAt > now) throw new ConflictException(`Sales for ${tt.name} have not opened yet`);
      if (tt.salesEndAt && tt.salesEndAt < now) throw new ConflictException(`Sales for ${tt.name} have closed`);
      // A whole-table line counts tables, so the limits do too
      if (quantity > tt.maxPerOrder) throw new BadRequestException(`At most ${tt.maxPerOrder} ${tt.name} per person`);
      const unitPrice = currentPrice(tt.priceMmk, tt.priceSteps, now); // per table for a whole-table line; frozen into the order item below
      subtotal += unitPrice * BigInt(quantity);
      return { tt, quantity, seatKeys, unitPrice, wholeTable };
    });
    // Promo code: discount on paid lines; a 100% code makes the order free (tickets issued now).
    // The group discount (paid-type tickets only) competes with it: the larger wins, a tie goes to the group discount.
    let promoRow: { id: string } | null = null;
    let promoMmk: bigint | null = null;
    if (promoCode?.trim()) {
      const p = await this.prisma.promoCode.findUnique({ where: { eventId_code: { eventId, code: normalizeCode(promoCode) } } });
      const r = applyPromo(p, lines.map(({ tt, quantity, unitPrice }) => ({ ticketTypeId: tt.id, unitPriceMmk: unitPrice, quantity })), now);
      // Old clients read `message`; the apps map `reasonCode` to their own (Myanmar) text
      if (!r.ok) throw new BadRequestException({ message: r.reason, reasonCode: r.reasonCode });
      promoRow = p;
      promoMmk = r.discountMmk;
    }
    const choice = chooseDiscount(lines.map((l) => ({ unitPriceMmk: l.unitPrice, quantity: l.quantity, wholeTable: l.wholeTable })), event.groupDiscounts, promoMmk);
    const promo = choice.promoApplied ? promoRow : null; // only a winning code takes a use
    const discount = choice.discountMmk;
    const total = subtotal - discount;
    const paid = total > 0n;
    if (paid && !(await this.methods()).length) throw new ConflictException('Paid tickets are not on sale yet');

    const rules = paid ? await this.prisma.feeRule.findMany({ where: { isActive: true } }) : [];
    const fee = commission(
      pickRule(rules, { eventId, organizationId: event.organizationId, categoryId: event.category?.id ?? null, parentCategoryId: event.category?.parentId ?? null }),
      total,
    );

    let listed = false;
    const orderId = await this.prisma.$transaction(async (tx) => {
      // Serialize one buyer's checkouts so the per-person limit can't be raced. NO KEY UPDATE: inserts referencing the
      // user (KEY SHARE through the foreign key, e.g. a settle's tickets) don't wait for it (lock order step 1)
      await tx.$executeRaw`SELECT id FROM users WHERE id = ${userId}::uuid FOR NO KEY UPDATE`;
      if (event.seatMapVersionId) {
        // Shared lock: excludes seat assignment and map changes (not other checkouts) for the rest of the checkout
        await shareLockEvent(tx, eventId);
      }
      if (seats.length) {
        // The seats must still be sold as the types we priced
        const now2 = await tx.eventSeat.findMany({ where: { eventId, seatKey: { in: seats } }, select: { seatKey: true, ticketTypeId: true } });
        const moved = now2.filter((x) => x.ticketTypeId !== seatType.get(x.seatKey)).map((x) => x.seatKey);
        if (moved.length) throw seatsTaken(moved);
        // All places of a whole table or none (the share lock keeps the seats' types as read here until commit)
        if (hasTables) await assertWholeTables(tx, eventId, seats);
      }
      // Standing counter rows in id order (see byTypeId); the order items keep the buyer's order
      for (const { tt, quantity, seatKeys, wholeTable } of byTypeId(lines, (l) => l.tt.id)) {
        // Per person: tables bought for a whole-table line, tickets held otherwise
        const already = wholeTable ? await tablesBoughtOrPending(tx, userId, tt.id, now) : await ownedOrPending(tx, userId, tt.id, now);
        if (already + quantity > tt.maxPerOrder) {
          const message = `You already have ${already} ${tt.name} ${wholeTable ? 'table' : 'ticket'}(s); the limit is ${tt.maxPerOrder} per person`;
          throw new ConflictException(wholeTable ? { message, reasonCode: 'TABLE_LIMIT', limit: tt.maxPerOrder } : message);
        }
        if (seatKeys.length) continue; // seats are claimed below; their counters follow event_seats
        // An offer's line moves its quantity from `offered` (reserved for it) to held/sold; others take public stock
        const fromOffer = offer?.ticketTypeId === tt.id;
        const n = fromOffer
          ? paid
            ? await tx.$executeRaw`UPDATE ticket_types SET held = held + ${quantity}, offered = offered - ${quantity} WHERE id = ${tt.id}::uuid AND offered >= ${quantity}`
            : await tx.$executeRaw`UPDATE ticket_types SET sold = sold + ${quantity}, offered = offered - ${quantity} WHERE id = ${tt.id}::uuid AND offered >= ${quantity}`
          : paid
            ? await tx.$executeRaw`UPDATE ticket_types SET held = held + ${quantity} WHERE id = ${tt.id}::uuid AND sold + held + offered + ${quantity} <= quota`
            : await tx.$executeRaw`UPDATE ticket_types SET sold = sold + ${quantity} WHERE id = ${tt.id}::uuid AND sold + held + offered + ${quantity} <= quota`;
        if (n !== 1) throw new ConflictException(fromOffer ? { message: 'This waitlist offer is no longer open', reasonCode: 'OFFER_CLOSED' } : `Not enough ${tt.name} tickets left`);
      }
      if (merged.size) {
        // Quantity lines never sell a seated type. Checked again here, after the counter rows are locked: on a seated
        // event the share lock keeps assignments out; on an event that was unseated when read, an assignment that
        // commits from now on must wait for (or deadlock with, and be refused against) this checkout.
        const seated = await tx.eventSeat.findFirst({ where: { eventId, ticketTypeId: { in: [...merged.keys()] } }, select: { id: true } });
        if (seated) throw new BadRequestException('Seated tickets are bought by choosing seats');
      }
      // Last-use race: if another buyer takes the final use after we read the code, this order fails with USED_UP rather than falling back to the group discount (accepted).
      if (promo) {
        const used = await tx.$executeRaw`UPDATE promo_codes SET used = used + 1 WHERE id = ${promo.id}::uuid AND (max_uses IS NULL OR used < max_uses)`;
        if (used !== 1) throw new ConflictException({ message: 'This code has been used up', reasonCode: 'USED_UP' }); // the last use went meanwhile
      }
      const order = await tx.order.create({
        data: {
          userId,
          eventId,
          status: paid ? 'PENDING_PAYMENT' : 'CONFIRMED',
          subtotalMmk: subtotal,
          discountMmk: discount,
          promoCodeId: promo?.id ?? null,
          groupDiscountBp: choice.groupBp,
          totalMmk: total, // organizer absorbs the commission: buyer pays the (discounted) ticket price
          commissionMmk: fee,
          idempotencyKey: idempotencyKey ?? null,
          holdExpiresAt: paid ? new Date(now.getTime() + HOLD_MINUTES * 60e3) : null,
          channel,
          listNoticeShown,
          items: { create: lines.map(({ tt, quantity, seatKeys, unitPrice }) => ({ ticketTypeId: tt.id, quantity, unitPriceMmk: unitPrice, seatKeys })) },
        },
      });
      if (seats.length) {
        const c = await claimSeats(tx, eventId, seats, order.id, order.holdExpiresAt, !paid, offer?.id ?? null);
        if (!c.ok) throw seatsTaken(c.taken);
      }
      if (!paid) listed = await this.issueTickets(tx, order.id, userId, lines.map(({ tt, quantity, seatKeys }) => ({ ticketTypeId: tt.id, quantity, seatKeys })));
      if (seats.length) await this.seating.recountTicketTypes(tx, eventId, [], seatLines.map((l) => l.ticketTypeId));
      // The offer's entry row last (lock order): it must still be live now, or everything above rolls back
      if (offer && !(await this.waitlist.markPurchased(tx, offer.id, userId, order.id))) throw new ConflictException({ message: 'This waitlist offer is no longer open', reasonCode: 'OFFER_CLOSED' });
      return order.id;
    }, seats.length ? SEATED_TX : undefined);
    if (!paid) {
      void this.notify.ticketConfirmed(orderId, listed);
      void this.notify.checkSales(eventId, false);
    }
    return this.orderView(userId, orderId);
  }

  /** What a code would take off (checkout preview; nothing is reserved). */
  async previewPromo(eventId: string, code: string, items: OrderItemInput[], seats: string[] = []) {
    if (!items.length && !seats.length) throw new BadRequestException('Choose at least one ticket');
    // Seats are read and grouped exactly as at checkout (same caps, and part of a whole table refused the same way,
    // 409 WHOLE_TABLE): one ticket each of the type assigned to them, a whole table per table; a TABLE type is never
    // priced by quantity
    const types = await this.prisma.ticketType.findMany({ where: { eventId }, include: { priceSteps: true } });
    refuseTableItems(types, new Set(items.map((i) => i.ticketTypeId)));
    const keys = [...new Set(seats)];
    const hasTables = types.some((t) => t.unit === 'TABLE');
    const { seatLines } = keys.length
      ? await readSeatLines(this.prisma, eventId, keys, new Map(types.map((t) => [t.id, t.unit])), async () => {
          if (hasTables) await assertWholeTables(this.prisma, eventId, keys);
        })
      : { seatLines: [] as SeatLine[] };
    const wanted = [...items.map((i) => ({ ...i, wholeTable: false })), ...seatLines];
    const now = new Date();
    const lines = wanted.map((i) => {
      const tt = types.find((t) => t.id === i.ticketTypeId);
      if (!tt) throw new NotFoundException('Ticket type not found');
      return { ticketTypeId: tt.id, unitPriceMmk: currentPrice(tt.priceMmk, tt.priceSteps, now), quantity: i.quantity, wholeTable: i.wholeTable };
    });
    const subtotal = lines.reduce((s, l) => s + l.unitPriceMmk * BigInt(l.quantity), 0n);
    const p = await this.prisma.promoCode.findUnique({ where: { eventId_code: { eventId, code: normalizeCode(code) } } });
    const r = applyPromo(p, lines);
    if (!r.ok) return { valid: false, reason: r.reason, reasonCode: r.reasonCode, subtotalMmk: mmk(subtotal), discountMmk: 0, totalMmk: mmk(subtotal), discountSource: null, promoApplied: false };
    // A valid code can still lose to the group discount: say so, so the app can explain
    const tiers = await this.prisma.groupDiscount.findMany({ where: { eventId }, select: { minQuantity: true, percentBp: true } });
    const c = chooseDiscount(lines, tiers, r.discountMmk);
    return { valid: true, code: p!.code, subtotalMmk: mmk(subtotal), discountMmk: mmk(c.discountMmk), totalMmk: mmk(subtotal - c.discountMmk), discountSource: c.source, promoApplied: c.promoApplied };
  }

  /** One ticket per unit of a quantity line; one per seat of a seated line, with its label, and the seat becomes SOLD with it. */
  /** Returns true when the buyer was just listed by default (the confirmation then says so). */
  private async issueTickets(tx: Prisma.TransactionClient, orderId: string, userId: string, items: IssueItem[]): Promise<boolean> {
    await tx.ticket.createMany({
      data: items
        .filter((i) => !i.seatKeys?.length)
        .flatMap((i) => Array.from({ length: i.quantity }, () => ({ orderId, ticketTypeId: i.ticketTypeId, holderUserId: userId }))),
    });
    // The buyer's own checkout (free, or paid settle): listed when the event lists attendees by default and said so first
    const listed = await listByDefaultIfDue(tx, orderId);
    const keys = items.flatMap((i) => i.seatKeys ?? []);
    if (!keys.length) return listed;
    const seats = new Map((await tx.eventSeat.findMany({ where: { orderId, seatKey: { in: keys } } })).map((s) => [s.seatKey, s]));
    const ticketIds = new Map<string, string>();
    const data = items.flatMap((i) =>
      (i.seatKeys ?? []).map((k) => {
        const s = seats.get(k);
        if (!s) throw new Error(`issueTickets: seat ${k} is not held by order ${orderId}`);
        const id = randomUUID();
        ticketIds.set(k, id);
        return { id, orderId, ticketTypeId: i.ticketTypeId, holderUserId: userId, seatKey: k, seatLabel: s.label, seatLabelMy: s.labelMy };
      }),
    );
    await tx.ticket.createMany({ data });
    await sellSeats(tx, orderId, ticketIds);
    return listed;
  }

  async orderView(userId: string | null, orderId: string) {
    const o = await this.prisma.order.findUnique({
      where: { id: orderId },
      include: {
        event: { select: { id: true, slug: true, title: true, titleMy: true, startsAt: true } },
        items: { include: { ticketType: { select: { name: true, nameMy: true, unit: true } } } },
        payments: { orderBy: { createdAt: 'desc' } },
        tickets: { select: { id: true, status: true } },
      },
    });
    if (!o || (userId && o.userId !== userId)) throw new NotFoundException('Order not found');
    const keys = o.items.flatMap((i) => i.seatKeys);
    const labels = keys.length
      ? new Map(
          (await this.prisma.eventSeat.findMany({ where: { eventId: o.eventId, seatKey: { in: keys } }, select: { seatKey: true, label: true, labelMy: true, sectionKey: true, rowLabel: true } })).map((s) => [
            s.seatKey,
            s,
          ]),
        )
      : new Map<string, { label: string; labelMy: string | null; sectionKey: string; rowLabel: string }>();
    // Whole-table lines (a TABLE type sold with seats) also name their tables; other lines are as before
    const isTableLine = (i: (typeof o.items)[number]) => i.ticketType.unit === 'TABLE' && i.seatKeys.length > 0;
    const tablesOf = await this.tableNamer(o.eventId, o.items.some(isTableLine), labels);
    const live = o.payments.find((p) => p.status === 'PENDING' || p.status === 'INITIATED');
    return {
      id: o.id,
      status: o.status,
      event: o.event,
      items: o.items.map((i) => ({
        ticketTypeId: i.ticketTypeId,
        name: i.ticketType.name,
        nameMy: i.ticketType.nameMy,
        quantity: i.quantity,
        unitPriceMmk: mmk(i.unitPriceMmk),
        seats: i.seatKeys.map((k) => ({ seatKey: k, label: labels.get(k)?.label ?? k, labelMy: labels.get(k)?.labelMy ?? null })),
        ...(isTableLine(i) ? { unit: 'TABLE' as const, tables: tablesOf(i.seatKeys) } : {}),
      })),
      subtotalMmk: mmk(o.subtotalMmk),
      discountMmk: mmk(o.discountMmk),
      discountSource: o.groupDiscountBp != null ? ('GROUP' as const) : o.promoCodeId ? ('PROMO' as const) : null,
      groupDiscountBp: o.groupDiscountBp,
      totalMmk: mmk(o.totalMmk),
      holdExpiresAt: o.holdExpiresAt,
      paidAt: o.paidAt,
      createdAt: o.createdAt,
      payment: live ? { id: live.id, provider: live.provider, status: live.status, action: live.action } : null,
      payments: o.payments.map((p) => ({ id: p.id, provider: p.provider, status: p.status, createdAt: p.createdAt })),
      ticketIds: o.tickets.map((t) => t.id),
      // A direct sale: the amount was paid to the organizer, not to Event 360 (key only on such orders)
      ...(o.channel === 'DIRECT' ? { directSale: true as const } : {}),
    };
  }

  /** The tables a whole-table line's seats make up, named as on the map (a table missing from it: its key). */
  private async tableNamer(eventId: string, needed: boolean, labels: ReadonlyMap<string, { sectionKey: string; rowLabel: string }>) {
    const tables = needed ? await this.seating.tablesOfEvent(eventId) : new Map<string, TableInfo>();
    return (seatKeys: string[]): TableInfo[] => {
      const out = new Map<string, TableInfo>();
      for (const k of seatKeys) {
        const s = labels.get(k);
        const key = s ? tableKeyOf(s) : tableKeyOfSeatKey(k);
        if (!out.has(key)) out.set(key, tables.get(key) ?? { key, label: key, labelMy: key, places: seatKeys.filter((x) => tableKeyOfSeatKey(x) === key).length });
      }
      return [...out.values()];
    };
  }

  /** The buyer's paid-side orders; direct sales are left out (there is no payment to act on; their tickets show in My tickets). */
  async myOrders(userId: string, pendingOnly: boolean) {
    const rows = await this.prisma.order.findMany({
      where: { userId, ...(pendingOnly ? { status: 'PENDING_PAYMENT', holdExpiresAt: { gt: new Date() } } : { totalMmk: { gt: 0n }, channel: { not: 'DIRECT' } }) },
      orderBy: { createdAt: 'desc' },
      take: 50,
      select: { id: true },
    });
    return Promise.all(rows.map((r) => this.orderView(userId, r.id)));
  }

  /** Start (or resume) paying an order with one provider. */
  async pay(userId: string, orderId: string, code: string, returnUrl?: string) {
    const provider = this.provider(code);
    if (!(await provider.available())) throw new ConflictException('This payment method is not available');
    const o = await this.prisma.order.findUnique({ where: { id: orderId }, include: { event: { select: { title: true } } } });
    if (!o || o.userId !== userId) throw new NotFoundException('Order not found');
    if (o.status !== 'PENDING_PAYMENT') throw new ConflictException(o.status === 'PAID' ? 'This order is already paid' : 'This order can no longer be paid');
    if (!o.holdExpiresAt || o.holdExpiresAt <= new Date()) throw new GoneException('Your hold expired. Please start again.');

    const reuse = await this.prisma.payment.findFirst({
      where: { orderId, provider: provider.code, status: 'PENDING', expiresAt: { gt: new Date() } },
      orderBy: { createdAt: 'desc' },
    });
    if (reuse?.action) return this.orderView(userId, orderId);

    const pay = await this.prisma.payment.create({
      data: { orderId, provider: provider.code, amountMmk: o.totalMmk, status: 'INITIATED', expiresAt: o.holdExpiresAt },
    });
    try {
      const r = await provider.create({
        paymentId: pay.id,
        orderId,
        amountMmk: o.totalMmk,
        title: `Event 360 · ${o.event.title}`.slice(0, 120),
        expiresAt: o.holdExpiresAt,
        notifyUrl: `${this.apiBase}/v1/payments/webhook/${provider.code.toLowerCase()}`,
        returnUrl: this.safeReturnUrl(returnUrl),
        channel: o.channel === 'WEB' ? 'WEB' : 'APP',
      });
      await this.prisma.payment.update({ where: { id: pay.id }, data: { providerRef: r.providerRef, action: r.action as object, status: 'PENDING' } });
    } catch (e) {
      const msg = (e as Error).message.slice(0, 500);
      await this.prisma.payment.update({ where: { id: pay.id }, data: { status: 'FAILED', failureReason: msg } });
      this.logger.warn(`${provider.code} create failed for ${pay.id}: ${msg}`);
      throw new BadGatewayException(`Could not start ${provider.label} payment. Please try again or choose another method.`);
    }
    return this.orderView(userId, orderId);
  }

  /** Only our own front-ends may be used as return URLs (no open redirect). */
  safeReturnUrl(url?: string) {
    if (!url) return undefined;
    try {
      const u = new URL(url);
      const allowed = (this.config.get<string>('CORS_ORIGINS') ?? '').split(',').map((s) => s.trim()).filter(Boolean);
      return allowed.includes(u.origin) ? u.toString() : undefined;
    } catch {
      return undefined;
    }
  }

  async cancel(userId: string, orderId: string) {
    const o = await this.prisma.order.findUnique({ where: { id: orderId } });
    if (!o || o.userId !== userId) throw new NotFoundException('Order not found');
    await this.releaseHold(orderId, 'CANCELLED');
    return this.orderView(userId, orderId);
  }

  /** PENDING_PAYMENT → EXPIRED/CANCELLED and give the held seats back (exactly once). */
  private async releaseHold(orderId: string, to: 'EXPIRED' | 'CANCELLED') {
    let reopened: string | null = null;
    const out = await this.prisma.$transaction(async (tx) => {
      reopened = null;
      const seatedIn = await this.seatedEvent(tx, orderId);
      if (seatedIn) await shareLockEvent(tx, seatedIn.eventId);
      const n = await tx.order.updateMany({ where: { id: orderId, status: 'PENDING_PAYMENT' }, data: { status: to } });
      if (n.count !== 1) return false;
      const items = byTypeId(await tx.orderItem.findMany({ where: { orderId } }), (i) => i.ticketTypeId);
      // A checkout made from a waitlist offer, released before the offer's own time ran out: the offer gets back what
      // is released (read without a lock: a PURCHASED entry only changes in a release of its order, and this order's
      // row is ours now)
      const lost = await tx.waitlistEntry.findFirst({
        where: { orderId, status: 'PURCHASED', offerExpiresAt: { gt: new Date() } },
        select: { id: true, ticketTypeId: true, offeredQty: true },
      });
      let backToOffer = 0;
      for (const i of items) {
        if (i.seatKeys.length) continue;
        if (lost?.ticketTypeId === i.ticketTypeId) {
          const q = Math.min(i.quantity, lost.offeredQty);
          await tx.$executeRaw`UPDATE ticket_types SET held = GREATEST(held - ${i.quantity}, 0), offered = offered + ${q} WHERE id = ${i.ticketTypeId}::uuid`;
          backToOffer += q;
          if (i.quantity > q) await reserveFreed(tx, i.ticketTypeId, i.quantity - q);
          continue;
        }
        await tx.$executeRaw`UPDATE ticket_types SET held = GREATEST(held - ${i.quantity}, 0) WHERE id = ${i.ticketTypeId}::uuid`;
        await reserveFreed(tx, i.ticketTypeId, i.quantity); // people waiting get it first (row still locked)
      }
      // Same lock order as createOrder and settle: standing ticket_types rows, then the promo code, then seats
      const o = await tx.order.findUniqueOrThrow({ where: { id: orderId }, select: { promoCodeId: true } });
      if (o.promoCodeId) await tx.$executeRaw`UPDATE promo_codes SET used = GREATEST(used - 1, 0) WHERE id = ${o.promoCodeId}::uuid`;
      const seatedOffer = !!lost && !!seatedIn?.typeIds.includes(lost.ticketTypeId);
      if (seatedIn?.typeIds.length) {
        // An offered seat the buyer didn't take may still point at the entry: it counts towards what the offer gets back
        const still = seatedOffer ? await tx.eventSeat.count({ where: { waitlistEntryId: lost!.id, status: 'WAITLIST_HOLD' } }) : 0;
        const offerTo = seatedOffer && lost!.offeredQty > still ? { entryId: lost!.id, ticketTypeId: lost!.ticketTypeId, max: lost!.offeredQty - still } : undefined;
        // A seat may come back under another type (or none) if the rules changed while it was held
        const back = await releaseSeats(tx, orderId, offerTo);
        backToOffer += back.offered;
        await this.seating.recountTicketTypes(tx, seatedIn.eventId, back.typeIds, [...new Set([...seatedIn.typeIds, ...back.typeIds])]);
      }
      // A seated offer is exactly the WAITLIST_HOLD seats pointing at it
      if (seatedOffer) backToOffer = await tx.eventSeat.count({ where: { waitlistEntryId: lost!.id, status: 'WAITLIST_HOLD' } });
      // The entry row last. If its time ran out meanwhile, what was set aside for it is the pool (the sweeper offers it on)
      if (lost && backToOffer && (await this.waitlist.reopenOffer(tx, lost.id, orderId, backToOffer))) reopened = lost.id;
      return true;
    }, await this.seatedTx(orderId));
    if (reopened) void this.waitlist.notifyReopened(reopened);
    return out;
  }

  /** Transaction options for an order: a seated one waits for the pool and counter rows like seated checkout does. */
  private async seatedTx(orderId: string | null | undefined) {
    if (!orderId) return undefined;
    const o = await this.prisma.order.findUnique({
      where: { id: orderId },
      select: { event: { select: { seatMapVersionId: true } }, items: { where: { seatKeys: { isEmpty: false } }, select: { id: true }, take: 1 } },
    });
    return o && (o.event.seatMapVersionId || o.items.length) ? SEATED_TX : undefined;
  }

  /**
   * For an order on a seated event (or with seats): its event, whose row the caller share-locks so seat
   * assignments can't change under it, and the order's seated ticket types (empty for quantity-only orders).
   * Null for unseated events, which take no event lock, as before.
   */
  private async seatedEvent(tx: Prisma.TransactionClient, orderId: string): Promise<{ eventId: string; typeIds: string[] } | null> {
    const o = await tx.order.findUnique({
      where: { id: orderId },
      select: { eventId: true, event: { select: { seatMapVersionId: true } }, items: { select: { seatKeys: true, ticketTypeId: true } } },
    });
    const seated = o?.items.filter((i) => i.seatKeys.length) ?? [];
    return o && (seated.length || o.event.seatMapVersionId) ? { eventId: o.eventId, typeIds: [...new Set(seated.map((i) => i.ticketTypeId))] } : null;
  }

  // ───────────── provider callbacks ─────────────

  async webhook(code: string, headers: Record<string, string | string[] | undefined>, body: unknown) {
    const provider = this.provider(code);
    let v;
    try {
      v = await provider.verifyCallback(headers, body);
    } catch (e) {
      await this.prisma.paymentEvent.create({ data: { provider: provider.code, verified: false, rawPayload: (body ?? {}) as object } });
      if (e instanceof InvalidSignatureError) throw new UnauthorizedException('Invalid signature');
      throw new BadRequestException((e as Error).message);
    }
    const pay = v.paymentId
      ? await this.prisma.payment.findUnique({ where: { id: v.paymentId } }).catch(() => null)
      : v.providerRef
        ? await this.prisma.payment.findUnique({ where: { provider_providerRef: { provider: provider.code, providerRef: v.providerRef } } })
        : null;
    await this.prisma.paymentEvent.create({ data: { paymentId: pay?.id ?? null, provider: provider.code, verified: true, rawPayload: (body ?? {}) as object } });
    if (!pay || pay.provider !== provider.code) throw new NotFoundException('Unknown payment');
    await this.applyStatus(pay.id, v.status, v.amountMmk);
    return provider.callbackAck();
  }

  private async applyStatus(paymentId: string, status: ProviderStatus, amountMmk?: bigint) {
    if (status === 'SUCCEEDED') return this.settle(paymentId, amountMmk);
    if (status === 'FAILED' || status === 'EXPIRED') {
      await this.prisma.payment.updateMany({ where: { id: paymentId, status: { in: ['INITIATED', 'PENDING'] } }, data: { status } });
    }
  }

  /**
   * Payment confirmed by the provider: issue the tickets and book the sale, exactly once.
   * If the hold already expired, take free seats if there are any; otherwise flag the order for an admin refund.
   */
  async settle(paymentId: string, amountMmk?: bigint) {
    const txOpts = await this.seatedTx((await this.prisma.payment.findUnique({ where: { id: paymentId }, select: { orderId: true } }))?.orderId);
    const settled = await this.prisma.$transaction(async (tx) => {
      const pay = await tx.payment.findUnique({ where: { id: paymentId } });
      if (!pay?.orderId) return;
      const seatedIn = await this.seatedEvent(tx, pay.orderId);
      if (seatedIn) await shareLockEvent(tx, seatedIn.eventId);
      const won = await tx.payment.updateMany({
        where: { id: paymentId, status: { in: ['INITIATED', 'PENDING', 'FAILED', 'EXPIRED'] } },
        data: { status: 'SUCCEEDED' },
      });
      if (won.count !== 1) return; // duplicate callback / already settled
      // Lock the order row before deciding anything: another payment for the same order (another provider, or a
      // second late payment) may be settling right now, and only one of them may issue the tickets. Lock order:
      // event (share) → payment → order → standing ticket_types → promo code → seats → seated ticket_types.
      const [locked] = await tx.$queryRaw<{ status: string }[]>`SELECT status::text AS status FROM orders WHERE id = ${pay.orderId}::uuid FOR UPDATE`;
      const order = await tx.order.findUniqueOrThrow({ where: { id: pay.orderId }, include: { items: true, event: { select: { organizationId: true } } } });
      const status = locked.status;
      const clearing = ACC.clearing(pay.provider);

      if (amountMmk !== undefined && amountMmk !== pay.amountMmk) {
        await journal(tx, 'payment', pay.id, [{ account: clearing, debit: amountMmk }, { account: ACC.unallocated, credit: amountMmk }]);
        await flagForReview(tx, order.id, `Amount mismatch: paid ${amountMmk}, expected ${pay.amountMmk} (payment ${pay.id})`);
        return;
      }
      if (status === 'PAID' || status === 'REFUNDED' || status === 'CONFIRMED') {
        await journal(tx, 'payment', pay.id, [{ account: clearing, debit: pay.amountMmk }, { account: ACC.unallocated, credit: pay.amountMmk }]);
        await flagForReview(tx, order.id, `Paid twice: extra payment ${pay.id} (${pay.provider}) must be refunded`);
        return;
      }

      let issued = false;
      // Released in time, a checkout made from a waitlist offer reopened it (OFFERED with this order): that offer's
      // reserved stock is this buyer's, so a late payment takes it (standing: from `offered`; seated: the entry's
      // WAITLIST_HOLD seats) rather than public stock, and the entry is PURCHASED again (last, below)
      const offer = status === 'PENDING_PAYMENT' ? null : await tx.waitlistEntry.findFirst({ where: { orderId: order.id, status: 'OFFERED' }, select: { id: true, ticketTypeId: true } });
      let offerUsed = false;
      const quantityItems = byTypeId(order.items.filter((i) => !i.seatKeys.length), (i) => i.ticketTypeId);
      if (status === 'PENDING_PAYMENT') {
        await tx.order.update({ where: { id: order.id }, data: { status: 'PAID', paidAt: new Date() } });
        for (const i of quantityItems) await tx.$executeRaw`UPDATE ticket_types SET held = GREATEST(held - ${i.quantity}, 0), sold = sold + ${i.quantity} WHERE id = ${i.ticketTypeId}::uuid`;
        issued = true; // held seats become SOLD as their tickets are issued
      } else {
        // Hold expired or cancelled before the money arrived: try to take the same seats again (all or none)
        // Same lock order as createOrder: quantity lines (ticket_types) first, then seats.
        const taken: { id: string; q: number; fromOffer: number }[] = [];
        // A quantity type that has become seated since the order can only be sold with seats now
        const nowSeated =
          seatedIn && quantityItems.length
            ? await tx.eventSeat.findFirst({ where: { eventId: order.eventId, ticketTypeId: { in: quantityItems.map((i) => i.ticketTypeId) } }, select: { id: true } })
            : null;
        if (!nowSeated) {
          for (const i of quantityItems) {
            let fromOffer = 0;
            if (offer?.ticketTypeId === i.ticketTypeId) {
              // The counter row first, then a fresh look at the offer: the sweeper re-offers or gives back an expired
              // offer's stock only while holding this row, so an offer live now still owns its share of `offered`
              await tx.$queryRaw`SELECT id FROM ticket_types WHERE id = ${i.ticketTypeId}::uuid FOR NO KEY UPDATE`;
              const [live] = await tx.$queryRaw<{ offered_qty: number }[]>`
                SELECT offered_qty FROM waitlist_entries WHERE id = ${offer.id}::uuid AND status = 'OFFERED' AND order_id = ${order.id}::uuid AND offer_expires_at > clock_timestamp()`;
              fromOffer = live ? Math.min(i.quantity, live.offered_qty) : 0;
            }
            // Stock reserved for the waitlist is not for late payments, except this buyer's own reopened offer
            const n = await tx.$executeRaw`
              UPDATE ticket_types SET sold = sold + ${i.quantity}, offered = offered - ${fromOffer}
              WHERE id = ${i.ticketTypeId}::uuid AND offered >= ${fromOffer} AND sold + held + offered - ${fromOffer} + ${i.quantity} <= quota`;
            if (n !== 1) break;
            taken.push({ id: i.ticketTypeId, q: i.quantity, fromOffer });
            if (fromOffer) offerUsed = true;
          }
        }
        // Expiry gave the promo use back; the order is PAID either way (tickets or refund review), so take it again,
        // even past max_uses: the code was valid when the order was made. Same place as createOrder: after the
        // standing ticket_types rows, before the seats.
        if (order.promoCodeId) await tx.$executeRaw`UPDATE promo_codes SET used = used + 1 WHERE id = ${order.promoCodeId}::uuid`;
        let seatsOk = taken.length === quantityItems.length;
        let claimed: string[] = [];
        const seatKeys = order.items.flatMap((i) => i.seatKeys);
        // The reopened offer's seats (its WAITLIST_HOLD seats among the order's): claimable by this order, and put back
        // for the offer if the payment can't be honoured after all
        const offerSeats =
          offer && seatedIn && seatKeys.length
            ? await tx.$queryRaw<{ id: string }[]>`
                SELECT s.id FROM event_seats s JOIN waitlist_entries w ON w.id = s.waitlist_entry_id
                WHERE s.event_id = ${order.eventId}::uuid AND s.seat_key = ANY(${seatKeys}::text[]) AND s.status = 'WAITLIST_HOLD'
                  AND w.id = ${offer.id}::uuid AND w.status = 'OFFERED' AND w.offer_expires_at > clock_timestamp()`
            : [];
        // The order's keys were whole tables when it was made, and claimSeats takes all of them or none; a table whose
        // type changed meanwhile fails the type check below. Asserted anyway: a split table goes to review, unclaimed.
        if (seatsOk && seatKeys.length && (await wholeTableGaps(tx, order.eventId, seatKeys)).length) seatsOk = false;
        if (seatsOk && seatKeys.length) {
          const c = await claimSeats(tx, order.eventId, seatKeys, order.id, null, true, offerSeats.length ? offer!.id : null);
          if (offerSeats.length && c.seats.some((x) => offerSeats.some((o) => o.id === x.id))) offerUsed = true;
          claimed = c.seats.map((s) => s.id);
          for (const s of c.seats) if (s.ticketTypeId && seatedIn && !seatedIn.typeIds.includes(s.ticketTypeId)) seatedIn.typeIds.push(s.ticketTypeId);
          // A seat now sold as another ticket type is not what was paid for
          const typeOf = new Map(order.items.flatMap((i) => i.seatKeys.map((k) => [k, i.ticketTypeId] as const)));
          seatsOk = c.ok && c.seats.every((s) => s.ticketTypeId === typeOf.get(s.seatKey));
        }
        issued = seatsOk;
        if (!issued) {
          // Undo of what this transaction just took from public stock: it goes back to the public, not to the
          // waitlist (it was free a moment ago, and the hold's release already reserved for the line)
          for (const t of taken) await tx.$executeRaw`UPDATE ticket_types SET sold = sold - ${t.q}, offered = offered + ${t.fromOffer} WHERE id = ${t.id}::uuid`;
          await unclaimSeats(tx, claimed);
          // ...and the reopened offer's seats go back to it
          const back = offerSeats.map((o) => o.id).filter((id) => claimed.includes(id));
          if (back.length) {
            await tx.$executeRaw`UPDATE event_seats SET status = 'WAITLIST_HOLD', waitlist_entry_id = ${offer!.id}::uuid, order_id = NULL, held_until = NULL WHERE id = ANY(${back}::uuid[]) AND ticket_id IS NULL`;
          }
          offerUsed = false;
        }
        await tx.order.update({ where: { id: order.id }, data: { status: 'PAID', paidAt: new Date() } });
        if (!issued) await flagForReview(tx, order.id, 'Paid after the hold expired and the tickets sold out: refund the buyer');
      }
      if (issued) await noteSettledLater(tx, order.id, order.reviewNote);
      const listed = issued && (await this.issueTickets(tx, order.id, order.userId, order.items.map((i) => ({ ticketTypeId: i.ticketTypeId, quantity: i.quantity, seatKeys: i.seatKeys }))));
      if (seatedIn) await this.seating.recountTicketTypes(tx, seatedIn.eventId, [], seatedIn.typeIds);
      // The entry row last (lock order): the reopened offer was used by this payment
      if (issued && offerUsed && offer) {
        await tx.$executeRaw`UPDATE waitlist_entries SET status = 'PURCHASED', updated_at = now() WHERE id = ${offer.id}::uuid AND status = 'OFFERED' AND order_id = ${order.id}::uuid`;
      }
      await journal(tx, 'order', order.id, [
        { account: clearing, debit: order.totalMmk },
        { account: ACC.payable(order.event.organizationId), credit: order.totalMmk - order.commissionMmk },
        { account: ACC.commission, credit: order.commissionMmk },
      ]);
      return { orderId: order.id, issued, listed };
    }, txOpts);
    if (settled?.issued) {
      void this.notify.ticketConfirmed(settled.orderId, settled.listed);
      const o = await this.prisma.order.findUnique({ where: { id: settled.orderId }, select: { eventId: true } });
      if (o) void this.notify.checkSales(o.eventId, true);
    } else if (settled) {
      void this.notify.orderPaidSoldOut(settled.orderId); // paid, nothing issued: the refund is flagged
    }
  }

  // ───────────── background: holds + reconciliation ─────────────

  /** The 30 s loop on API pods: holds and payments, then the waitlist (expired offers out, reserved stock offered). */
  async sweepAll(now = new Date()) {
    await this.sweep(now).catch((e) => this.logger.warn(`sweep: ${(e as Error).message}`));
    await this.waitlist.expireOffers(now).catch((e) => this.logger.warn(`waitlist expiry: ${(e as Error).message}`));
    await this.waitlist.assignOffers(now).catch((e) => this.logger.warn(`waitlist offers: ${(e as Error).message}`));
  }

  async sweep(now = new Date()) {
    // Oldest holds first, so none waits forever behind newer ones. An order whose release throws twice in a row is
    // left out for HOLD_SKIP_MS (on this pod) so a few poisoned orders can't fill every batch and starve the rest.
    for (const [id, until] of this.skippedHolds) if (until <= now.getTime()) this.skippedHolds.delete(id);
    const expired = await this.prisma.order.findMany({
      where: { status: 'PENDING_PAYMENT', holdExpiresAt: { lt: now }, ...(this.skippedHolds.size ? { id: { notIn: [...this.skippedHolds.keys()] } } : {}) },
      orderBy: { holdExpiresAt: 'asc' },
      select: { id: true },
      take: 200,
    });
    // One order (or payment) that fails must never stop the rest: every hold and payment is its own step
    for (const o of expired) {
      await this.releaseHold(o.id, 'EXPIRED').then(
        () => this.failedHolds.delete(o.id),
        (e) => {
          const again = this.failedHolds.delete(o.id);
          if (again) this.skippedHolds.set(o.id, now.getTime() + HOLD_SKIP_MS);
          else this.failedHolds.add(o.id);
          this.logger.warn(`hold expiry ${o.id}: ${(e as Error).message}${again ? ` (failed twice: skipped for ${HOLD_SKIP_MS / 60e3} min)` : ''}`);
        },
      );
    }
    // A hold that left the list (released elsewhere, paid) has no failure streak any more
    for (const id of this.failedHolds) if (!expired.some((o) => o.id === id)) this.failedHolds.delete(id);

    const due = await this.prisma.payment.findMany({
      where: {
        status: 'PENDING',
        createdAt: { lt: new Date(now.getTime() - 60e3) },
        OR: [{ lastCheckedAt: null }, { lastCheckedAt: { lt: new Date(now.getTime() - 60e3) } }],
      },
      // Never checked first, then the longest unchecked: payments that stay due (stuck) can't crowd out the others
      orderBy: [{ lastCheckedAt: { sort: 'asc', nulls: 'first' } }, { createdAt: 'asc' }],
      take: 50,
    });
    for (const p of due) {
      const tooOld = p.createdAt < new Date(now.getTime() - 2 * 3600e3);
      let st: ProviderStatus | undefined; // what the provider said; undefined if the query itself failed
      try {
        st = await this.provider(p.provider).query({ paymentId: p.id, providerRef: p.providerRef, createdAt: p.createdAt });
        await this.prisma.payment.update({ where: { id: p.id }, data: { lastCheckedAt: now } });
        if (st !== 'PENDING') await this.applyStatus(p.id, st);
        else if (tooOld) await this.applyStatus(p.id, 'EXPIRED');
      } catch (e) {
        this.logger.warn(`query ${p.provider} ${p.id}: ${(e as Error).message}`);
        try {
          await this.prisma.payment.update({ where: { id: p.id }, data: { lastCheckedAt: now } });
          // Expire only what the provider says is unpaid, or can't be asked about. Paid (or failed) but not applied:
          // retried on later passes; a paid one that is still stuck after 2 h goes to an admin as well.
          if (tooOld && (st === undefined || st === 'PENDING')) await this.applyStatus(p.id, 'EXPIRED');
          else if (tooOld && st === 'SUCCEEDED' && p.orderId) await this.flagStuckPaid(p.orderId, p.id, p.providerRef ?? p.id);
        } catch (e2) {
          this.logger.warn(`reconcile ${p.provider} ${p.id}: ${(e2 as Error).message}`);
        }
      }
    }
    return { expired: expired.length, checked: due.length };
  }

  /**
   * Flags (once) an order whose payment the provider reports as paid but which this side failed to settle. Not when
   * the payment did settle after all (the error came after it): payment SUCCEEDED and order PAID. Only the order row
   * is locked; a settle racing this waits for it, then sees the note and records that it settled (noteSettledLater).
   */
  private async flagStuckPaid(orderId: string, paymentId: string, ref: string) {
    const note = stuckPaidNote(ref);
    await this.prisma.$transaction(async (tx) => {
      const [o] = await tx.$queryRaw<{ note: string | null; status: string }[]>`
        SELECT review_note AS note, status::text AS status FROM orders WHERE id = ${orderId}::uuid FOR UPDATE`;
      if (!o || o.note?.split('\n').includes(note)) return;
      const pay = await tx.payment.findUnique({ where: { id: paymentId }, select: { status: true } });
      if (pay?.status === 'SUCCEEDED' && o.status === 'PAID') return;
      await flagForReview(tx, orderId, note);
    });
  }

  // ───────────── admin: refunds ─────────────

  /** Whole-order refund: tickets stop working now; the money goes back via the provider, or by hand. */
  async refundOrder(orderId: string, reason: string, actorId: string) {
    const { refundIds, stopped, buyerId, sentPlaces } = await this.prisma.$transaction(async (tx) => {
      const seatedIn = await this.seatedEvent(tx, orderId);
      if (seatedIn) await shareLockEvent(tx, seatedIn.eventId);
      const n = await tx.order.updateMany({ where: { id: orderId, status: 'PAID' }, data: { status: 'REFUNDED', needsReview: false } });
      if (n.count !== 1) throw new ConflictException('Only paid orders can be refunded');
      const order = await tx.order.findUniqueOrThrow({
        where: { id: orderId },
        include: { tickets: true, payments: { where: { status: 'SUCCEEDED' } }, event: { select: { organizationId: true } } },
      });
      const live = order.tickets.filter((t) => t.status !== 'REFUNDED' && t.status !== 'VOID');
      await tx.ticket.updateMany({ where: { id: { in: live.map((t) => t.id) } }, data: { status: 'REFUNDED' } });
      const perType = new Map<string, number>();
      for (const t of live) if (!t.seatKey) perType.set(t.ticketTypeId, (perType.get(t.ticketTypeId) ?? 0) + 1);
      for (const [id, q] of byTypeId([...perType], ([k]) => k)) {
        await tx.$executeRaw`UPDATE ticket_types SET sold = GREATEST(sold - ${q}, 0) WHERE id = ${id}::uuid`;
        await reserveFreed(tx, id, q); // people waiting get it first (row still locked)
      }
      if (seatedIn?.typeIds.length) {
        // Refunded seats go back on sale; seated counters follow event_seats
        const back = await refundSeats(tx, orderId);
        await this.seating.recountTicketTypes(tx, seatedIn.eventId, back.typeIds, [...new Set([...seatedIn.typeIds, ...back.typeIds])]);
      }

      // Sale reversed: organizer and platform give back their shares; the buyer is owed the money until it is sent
      await journal(tx, 'refund_order', order.id, [
        { account: ACC.payable(order.event.organizationId), debit: order.totalMmk - order.commissionMmk },
        { account: ACC.commission, debit: order.commissionMmk },
        { account: ACC.refundsPayable, credit: order.totalMmk },
      ]);
      // Extra (duplicate / mismatched) payments were parked as unallocated: return those too
      const extra = order.payments.reduce((s, p) => s + p.amountMmk, 0n) - order.totalMmk;
      if (extra > 0n) await journal(tx, 'refund_extra', order.id, [{ account: ACC.unallocated, debit: extra }, { account: ACC.refundsPayable, credit: extra }]);

      const ids: string[] = [];
      for (const p of order.payments) {
        const r = await tx.refund.create({ data: { orderId, paymentId: p.id, amountMmk: p.amountMmk, reason, createdById: actorId } });
        ids.push(r.id);
      }
      await tx.auditLog.create({ data: { actorId, action: 'order.refund', entityType: 'order', entityId: orderId, data: { reason, tickets: live.length } } });
      // Places the buyer had sent on to guests (hosted, or given away to someone else): they stop working with the rest
      const sentPlaces = live.filter((t) => t.hostUserId || (t.holderUserId && t.holderUserId !== order.userId)).length;
      return { refundIds: ids, stopped: live.map((t) => t.id), buyerId: order.userId, sentPlaces };
    }, await this.seatedTx(orderId));
    for (const id of refundIds) await this.sendRefund(id);
    void this.notify.orderRefunded(orderId, sentPlaces);
    // Everyone else holding or hosting one of its places (a guest, a transfer's receiver) is told the place stopped
    this.notify.placesStopped(stopped, [buyerId], 'refund');
    await endPlaybackForPlaces(this.prisma, stopped);
    return this.adminOrder(orderId);
  }

  /** Ask the provider to return the money (or mark it for a manual transfer). */
  async sendRefund(refundId: string) {
    const r = await this.prisma.refund.findUniqueOrThrow({ where: { id: refundId }, include: { payment: true } });
    if (r.status === 'SUCCEEDED' || !r.payment) return r;
    const provider = this.provider(r.payment.provider);
    if (!provider.refund) return this.prisma.refund.update({ where: { id: r.id }, data: { status: 'MANUAL' } });
    try {
      const out = await provider.refund({ paymentId: r.payment.id, providerRef: r.payment.providerRef, amountMmk: r.amountMmk, refundId: r.id, reason: r.reason });
      return this.completeRefund(r.id, { providerRef: out.providerRef });
    } catch (e) {
      return this.prisma.refund.update({ where: { id: r.id }, data: { status: 'FAILED', error: (e as Error).message.slice(0, 500) } });
    }
  }

  /** Money is back with the buyer (provider confirmed, or admin entered the transfer reference). */
  async completeRefund(refundId: string, p: { providerRef?: string; reference?: string; actorId?: string }) {
    return this.prisma.$transaction(async (tx) => {
      const r = await tx.refund.findUniqueOrThrow({ where: { id: refundId }, include: { payment: true } });
      const n = await tx.refund.updateMany({
        where: { id: refundId, status: { in: ['PENDING', 'FAILED', 'MANUAL'] } },
        data: { status: 'SUCCEEDED', providerRef: p.providerRef ?? null, reference: p.reference ?? null, completedAt: new Date(), error: null },
      });
      if (n.count === 1) {
        await journal(tx, 'refund', r.id, [{ account: ACC.refundsPayable, debit: r.amountMmk }, { account: ACC.clearing(r.payment?.provider ?? 'MANUAL'), credit: r.amountMmk }]);
        if (r.paymentId) await tx.payment.update({ where: { id: r.paymentId }, data: { status: 'REFUNDED' } });
        if (p.actorId) await tx.auditLog.create({ data: { actorId: p.actorId, action: 'refund.complete', entityType: 'refund', entityId: r.id, data: { reference: p.reference ?? null } } });
      }
      return tx.refund.findUniqueOrThrow({ where: { id: refundId } });
    });
  }

  // ───────────── reports ─────────────

  async adminOrders(q: { status?: string; review?: boolean; search?: string; limit?: number }) {
    const s = q.search?.trim();
    const digits = s?.replace(/\D/g, '');
    const or: Prisma.OrderWhereInput[] = !s
      ? []
      : [
          ...(/^[0-9a-f-]{36}$/i.test(s) ? [{ id: s.toLowerCase() }] : []),
          ...(digits && digits.length >= 3 ? [{ user: { phone: { contains: digits } } }] : []),
          { event: { title: { contains: s, mode: 'insensitive' as const } } },
        ];
    const where: Prisma.OrderWhereInput = {
      totalMmk: { gt: 0n },
      channel: { not: 'DIRECT' }, // no payment, nothing to refund: direct sales are reported per organizer instead
      ...(q.status ? { status: q.status as Prisma.EnumOrderStatusFilter['equals'] } : {}),
      ...(q.review ? { needsReview: true } : {}),
      ...(or.length ? { OR: or } : {}),
    };
    const rows = await this.prisma.order.findMany({
      where,
      orderBy: { createdAt: 'desc' },
      take: Math.min(q.limit ?? 50, 200),
      include: {
        user: { select: { phone: true, displayName: true } },
        event: { select: { title: true, organization: { select: { name: true } } } },
        payments: { orderBy: { createdAt: 'desc' }, take: 3 },
        refunds: true,
        _count: { select: { tickets: true } },
      },
    });
    return rows.map((o) => this.adminRow(o));
  }

  private adminRow(o: {
    id: string;
    status: string;
    needsReview: boolean;
    reviewNote: string | null;
    totalMmk: bigint;
    commissionMmk: bigint;
    createdAt: Date;
    paidAt: Date | null;
    user: { phone: string | null; displayName: string | null };
    event: { title: string; organization: { name: string } };
    payments: { id: string; provider: string; status: string; providerRef: string | null; createdAt: Date }[];
    refunds: { id: string; status: string; amountMmk: bigint; reference: string | null; error: string | null; createdAt: Date }[];
    _count: { tickets: number };
  }) {
    return {
      id: o.id,
      status: o.status,
      needsReview: o.needsReview,
      reviewNote: o.reviewNote,
      totalMmk: mmk(o.totalMmk),
      commissionMmk: mmk(o.commissionMmk),
      createdAt: o.createdAt,
      paidAt: o.paidAt,
      buyer: { phone: maskPhone(o.user.phone), name: o.user.displayName },
      event: o.event.title,
      organization: o.event.organization.name,
      tickets: o._count.tickets,
      payments: o.payments.map((p) => ({ id: p.id, provider: p.provider, status: p.status, providerRef: p.providerRef, createdAt: p.createdAt })),
      refunds: o.refunds.map((r) => ({ id: r.id, status: r.status, amountMmk: mmk(r.amountMmk), reference: r.reference, error: r.error, createdAt: r.createdAt })),
    };
  }

  async adminOrder(orderId: string) {
    const o = await this.prisma.order.findUnique({
      where: { id: orderId },
      include: {
        user: { select: { phone: true, displayName: true } },
        event: { select: { title: true, organization: { select: { name: true } } } },
        payments: { orderBy: { createdAt: 'desc' }, take: 3 },
        refunds: true,
        _count: { select: { tickets: true } },
      },
    });
    if (!o) throw new NotFoundException('Order not found');
    return this.adminRow(o);
  }

  /** What each organizer earned, was paid and is owed — the same figures the organizer payouts summary shows. */
  async balances() {
    const figs = await orgFigures(this.prisma);
    const orgs = await this.prisma.organization.findMany({ where: { id: { in: [...figs.keys()] } }, select: { id: true, name: true } });
    return [...figs.values()]
      .map((f) => ({
        organizationId: f.organizationId,
        organization: orgs.find((o) => o.id === f.organizationId)?.name ?? f.organizationId,
        orders: f.orders,
        grossMmk: mmk(f.grossMmk),
        refundedMmk: mmk(f.refundedMmk),
        commissionMmk: mmk(f.commissionMmk),
        paidOutMmk: mmk(f.paidOutMmk),
        owedMmk: mmk(f.owedMmk),
        directSaleFeesMmk: mmk(f.directSaleFeesMmk),
        receivedMmk: mmk(f.receivedMmk),
        // Per organizer, next to online sales: typed amounts, listed price and fees (an organizer who types low shows)
        ...directSalesView(f.directSales),
        // Live sales typed above their listed price: a sign the listed price was lowered before recording (admin only)
        ...(f.directSales.aboveListed ? { directSalesAboveListed: f.directSales.aboveListed } : {}),
      }))
      .sort((a, b) => b.owedMmk - a.owedMmk);
  }

  async globalFee() {
    const r = await this.prisma.feeRule.findFirst({ where: { scope: 'GLOBAL', scopeId: null }, orderBy: { createdAt: 'desc' } });
    return r
      ? { percentBp: r.percentBp, fixedMmk: mmk(r.fixedMmk), minMmk: r.minMmk == null ? null : mmk(r.minMmk), maxMmk: r.maxMmk == null ? null : mmk(r.maxMmk), isActive: r.isActive }
      : { percentBp: 0, fixedMmk: 0, minMmk: null, maxMmk: null, isActive: false };
  }

  async setGlobalFee(f: { percentBp: number; fixedMmk?: number; minMmk?: number | null; maxMmk?: number | null; isActive?: boolean }, actorId: string) {
    const data = {
      percentBp: f.percentBp,
      fixedMmk: BigInt(f.fixedMmk ?? 0),
      minMmk: f.minMmk == null ? null : BigInt(f.minMmk),
      maxMmk: f.maxMmk == null ? null : BigInt(f.maxMmk),
      isActive: f.isActive ?? true,
      buyerPays: false,
    };
    const cur = await this.prisma.feeRule.findFirst({ where: { scope: 'GLOBAL', scopeId: null } });
    await this.prisma.$transaction([
      cur ? this.prisma.feeRule.update({ where: { id: cur.id }, data }) : this.prisma.feeRule.create({ data: { scope: 'GLOBAL', ...data } }),
      this.prisma.auditLog.create({ data: { actorId, action: 'fee.global.update', entityType: 'fee_rule', entityId: cur?.id ?? 'GLOBAL', data: { ...f } } }),
    ]);
    return this.globalFee();
  }

  /** Organizer view of one event's sales. */
  async eventSales(organizationId: string, eventId: string) {
    const e = await this.prisma.event.findFirst({ where: { id: eventId, organizationId }, include: { ticketTypes: { orderBy: { priceMmk: 'asc' }, include: { priceSteps: true } } } });
    if (!e) throw new NotFoundException('Event not found');
    // What each type actually earned: the frozen unit price of paid, non-comp order items
    const earned = new Map<string, bigint>();
    for (const r of await this.prisma.orderItem.findMany({ where: { order: { eventId, status: 'PAID', channel: { notIn: NOT_REVENUE } } }, select: { ticketTypeId: true, quantity: true, unitPriceMmk: true } })) {
      earned.set(r.ticketTypeId, (earned.get(r.ticketTypeId) ?? 0n) + r.unitPriceMmk * BigInt(r.quantity));
    }
    const nowT = new Date();
    const paid = await this.prisma.order.aggregate({ where: { eventId, status: 'PAID', totalMmk: { gt: 0n }, channel: { notIn: NOT_REVENUE } }, _sum: { totalMmk: true, commissionMmk: true }, _count: true });
    const refunded = await this.prisma.order.aggregate({ where: { eventId, status: 'REFUNDED', channel: { notIn: NOT_REVENUE } }, _sum: { totalMmk: true }, _count: true });
    const recent = await this.prisma.order.findMany({
      where: { eventId, status: { in: ['PAID', 'REFUNDED', 'PENDING_PAYMENT'] }, totalMmk: { gt: 0n }, channel: { notIn: NOT_REVENUE } },
      orderBy: { createdAt: 'desc' },
      take: 20,
      include: { user: { select: { phone: true, displayName: true } }, items: true },
    });
    const gross = paid._sum.totalMmk ?? 0n;
    const fee = paid._sum.commissionMmk ?? 0n;
    const direct = await directSalesOfEvent(this.prisma, eventId);
    return {
      // A TABLE type's counters count tables; `unit` says so (only on such types)
      ticketTypes: e.ticketTypes.map((t) => ({
        id: t.id,
        name: t.name,
        nameMy: t.nameMy ?? null,
        ...(t.unit === 'TABLE' ? { unit: 'TABLE' as const } : {}),
        ...priceView(t, nowT),
        quota: t.quota,
        sold: t.sold,
        held: t.held,
        offered: t.offered,
        revenueMmk: mmk(earned.get(t.id) ?? 0n),
      })),
      paidOrders: paid._count,
      grossMmk: mmk(gross),
      commissionMmk: mmk(fee),
      netMmk: mmk(gross - fee),
      refundedOrders: refunded._count,
      refundedMmk: mmk(refunded._sum.totalMmk ?? 0n),
      recent: recent.map((o) => ({
        id: o.id,
        status: o.status,
        createdAt: o.createdAt,
        totalMmk: mmk(o.totalMmk),
        quantity: o.items.reduce((s, i) => s + linePlaces(i), 0),
        buyer: o.user.displayName || maskPhone(o.user.phone),
      })),
      // "Paid outside Event 360": on its own line, only when there are any (typed amounts, never revenue)
      ...(direct ? { directSales: direct } : {}),
    };
  }
  /** Organizer order list: paid-side orders of one event, newest first, keyset paged. Buyer phone is always masked. */
  async orgOrders(
    organizationId: string,
    eventId: string,
    q: { status?: OrgOrderFilter; q?: string; cursor?: string; limit?: number },
  ): Promise<{ orders: OrgOrderRow[]; nextCursor: string | null }> {
    const event = await this.prisma.event.findFirst({ where: { id: eventId, organizationId }, select: { id: true } });
    if (!event) throw new NotFoundException('Event not found');
    const limit = Math.min(Math.max(Math.trunc(q.limit ?? 30), 1), 100);
    const and: Prisma.OrderWhereInput[] = [];
    const term = q.q?.trim().slice(0, 60);
    if (term) {
      const or: Prisma.OrderWhereInput[] = [{ user: { displayName: { contains: likeEscape(term), mode: 'insensitive' } } }];
      // Phone: exact match on the full number only, so a masked number cannot be recovered by guessing digits.
      const phone = normalizeMyanmarPhone(term);
      if (phone) or.push({ user: { phone } });
      if (/^[0-9a-f]{1,8}$/i.test(term)) {
        // order number = uuid prefix: a range on the primary key
        const h = term.toLowerCase();
        const fmt = (x: string) => `${x.slice(0, 8)}-${x.slice(8, 12)}-${x.slice(12, 16)}-${x.slice(16, 20)}-${x.slice(20)}`;
        or.push({ id: { gte: fmt(h.padEnd(32, '0')), lte: fmt(h.padEnd(32, 'f')) } });
      }
      and.push({ OR: or });
    }
    if (q.cursor) {
      const c = decodeOrderCursor(q.cursor);
      and.push({ OR: [{ createdAt: { lt: c.createdAt } }, { createdAt: c.createdAt, id: { lt: c.id } }] });
    }
    const rows = await this.prisma.order.findMany({
      where: {
        eventId,
        event: { organizationId },
        totalMmk: { gt: 0n },
        channel: { notIn: NOT_REVENUE }, // a cancelled direct sale is not an incomplete payment
        status: { in: q.status ? ORG_ORDER_STATUSES[q.status] : Object.values(ORG_ORDER_STATUSES).flat() },
        ...(and.length ? { AND: and } : {}),
      },
      orderBy: [{ createdAt: 'desc' }, { id: 'desc' }],
      take: limit + 1,
      include: { user: { select: { phone: true, displayName: true } }, items: { select: { quantity: true, seatKeys: true } } },
    });
    const page = rows.slice(0, limit);
    const last = page[page.length - 1];
    return {
      orders: page.map((o) => orgOrderRow(o)),
      nextCursor: rows.length > limit && last ? Buffer.from(`${last.createdAt.toISOString()}|${last.id}`).toString('base64url') : null,
    };
  }

  /** Organizer order detail; the order must belong to this event and the event to this organization (else 404). */
  async orgOrder(organizationId: string, eventId: string, orderId: string): Promise<OrgOrderDetail> {
    const o = await this.prisma.order.findFirst({
      where: { id: orderId, eventId, event: { organizationId }, totalMmk: { gt: 0n }, channel: { notIn: NOT_REVENUE } },
      include: {
        user: { select: { phone: true, displayName: true } },
        promoCode: { select: { code: true } },
        items: { include: { ticketType: { select: { name: true, nameMy: true, unit: true } } } },
        payments: { orderBy: { createdAt: 'desc' }, take: 5, select: { provider: true, status: true, createdAt: true } },
        refunds: { orderBy: { createdAt: 'desc' }, select: { status: true, amountMmk: true, createdAt: true, completedAt: true } },
      },
    });
    if (!o) throw new NotFoundException('Order not found');
    const keys = o.items.flatMap((i) => i.seatKeys);
    const labels = keys.length
      ? new Map((await this.prisma.eventSeat.findMany({ where: { eventId, seatKey: { in: keys } }, select: { seatKey: true, label: true, labelMy: true, sectionKey: true, rowLabel: true } })).map((s) => [s.seatKey, s]))
      : new Map<string, { label: string; labelMy: string | null; sectionKey: string; rowLabel: string }>();
    const isTableLine = (i: (typeof o.items)[number]) => i.ticketType.unit === 'TABLE' && i.seatKeys.length > 0;
    const tablesOf = await this.tableNamer(eventId, o.items.some(isTableLine), labels);
    const counts = await this.prisma.ticket.groupBy({ by: ['status'], where: { orderId: o.id }, _count: true });
    const n = (...st: string[]) => counts.filter((c) => st.includes(c.status)).reduce((s, c) => s + c._count, 0);
    return {
      ...orgOrderRow(o),
      subtotalMmk: mmk(o.subtotalMmk),
      commissionMmk: mmk(o.commissionMmk),
      promoCode: o.promoCode?.code ?? null,
      groupDiscountBp: o.groupDiscountBp,
      items: o.items.map((i) => ({
        ticketTypeId: i.ticketTypeId,
        name: i.ticketType.name,
        nameMy: i.ticketType.nameMy,
        quantity: i.quantity,
        unitPriceMmk: mmk(i.unitPriceMmk),
        seats: i.seatKeys.map((k) => ({ label: labels.get(k)?.label ?? k, labelMy: labels.get(k)?.labelMy ?? null })),
        ...(isTableLine(i) ? { unit: 'TABLE' as const, tables: tablesOf(i.seatKeys) } : {}),
      })),
      payments: o.payments.map((p) => ({ provider: p.provider, status: p.status, createdAt: p.createdAt })),
      refunds: o.refunds.map((r) => ({ status: r.status, amountMmk: mmk(r.amountMmk), createdAt: r.createdAt, completedAt: r.completedAt })),
      // void counts tickets that no longer admit anyone (voided or refunded)
      tickets: { total: counts.reduce((s, c) => s + c._count, 0), valid: n('VALID'), checkedIn: n('CHECKED_IN'), void: n('VOID', 'REFUNDED') },
    };
  }
}
