import { BadRequestException, ConflictException, Injectable, NotFoundException } from '@nestjs/common';
import { Prisma } from '@prisma/client';
import type { DirectSaleMethod } from '@prisma/client';
import { randomUUID } from 'crypto';
import { maskPhone, mmk } from '../../common/util';
import { normalizeMyanmarPhone } from '../auth/phone';
import { NotifyService } from '../notifications/notify.service';
import { directSaleFee } from '../payments/fee';
import { ACC, journal } from '../payments/ledger';
import { currentPrice } from '../payments/pricing';
import { PrismaService } from '../prisma/prisma.service';
import { EventSeatsService } from './event-seats.service';
import { CURRENT_RULE_TYPE, returnSeatsToSale, SEATED_TX, sellSeats } from './seat-claims';
import { assertWholeTables } from './table-rule';
import { groupSeatLines, SeatLine } from './tables';

type Tx = Prisma.TransactionClient;

export const DIRECT_SALE_METHODS: DirectSaleMethod[] = ['BANK_TRANSFER', 'CASH', 'OTHER'];
export const DIRECT_SALE_OUTCOMES = ['ON_SALE', 'ON_HOLD'] as const;
export type DirectSaleOutcome = (typeof DIRECT_SALE_OUTCOMES)[number];
/** The hold label of seats a cancelled direct sale keeps for the organizer (decision 16). */
export const DIRECT_SALE_CANCELLED_LABEL = 'Direct sale cancelled';

export interface DirectSaleInput {
  seats: string[];
  phone: string;
  buyerName: string;
  amountMmk: number;
  method: DirectSaleMethod;
  note?: string;
  /** The fee the organizer saw in the dry run; required when the fee is above zero, and must match. */
  expectedFeeMmk?: number;
}

export type DirectSaleView = {
  orderId: string;
  status: 'CONFIRMED' | 'CANCELLED';
  buyer: { name: string; phone: string };
  seats: { seatKey: string; label: string; labelMy: string | null }[];
  places: number;
  tables: number;
  amountMmk: number;
  /** The amount is what the organizer typed: never checked, never in revenue. */
  amountTyped: true;
  method: string;
  note: string | null;
  listedPriceMmk: number;
  feeBp: number;
  feeMmk: number;
  recordedBy: { id: string; name: string | null };
  createdAt: Date;
  cancelledAt: Date | null;
  cancelOutcome: string | null;
};

export type DirectSalePreview = { dryRun: true; reReviewRequired: false; places: number; tables: number; listedPriceMmk: number; feeBp: number; feeMmk: number };

const taken = (message: string, takenSeats: string[], reasonCode: string) => new ConflictException({ message, takenSeats, reasonCode });

const VIEW_INCLUDE = {
  order: { select: { status: true, totalMmk: true, user: { select: { phone: true } }, items: { select: { quantity: true, seatKeys: true, ticketType: { select: { unit: true } } } } } },
  recordedBy: { select: { id: true, displayName: true } },
} satisfies Prisma.DirectSaleInclude;
type SaleRow = Prisma.DirectSaleGetPayload<{ include: typeof VIEW_INCLUDE }>;

/**
 * Direct sales: seats or whole tables an organizer sold outside Event 360 (bank transfer, cash, other). Each is a
 * CONFIRMED order with channel DIRECT whose total is the amount the organizer typed (never revenue: every revenue,
 * payout, dashboard and daily figure leaves DIRECT orders out) and no commission, plus its DirectSale row. Its
 * tickets are ordinary tickets (transferable, not complimentary) of the buyer's account. The only money that moves
 * is the fee: the organization's rate (set by the platform admin) on the listed price of the seats, frozen on the
 * sale and written to the ledger as `direct_sale_fee`; a cancel writes `direct_sale_fee_void`.
 *
 * Like the guest paths these take the event row FOR UPDATE (after the buyer's user row, as checkout takes user →
 * event), so a direct sale and a checkout (FOR SHARE) of the same seats never run together: one commits first and
 * the other finds the seats taken.
 */
@Injectable()
export class DirectSalesService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly seats: EventSeatsService,
    private readonly notify: NotifyService,
  ) {}

  /**
   * The event, this organization's (404), with a seat map. `lock`: FOR UPDATE (the writes); without it a plain read
   * (the checks a request passes before anything is written, and the dry run).
   * `for: 'record'`: refused once CANCELLED or COMPLETED, or once it has ended (EVENT_ENDED; nothing marks an event
   * COMPLETED on its own). `for: 'cancel'` (EVENT_STARTED, people may already be inside on those tickets): the
   * organizer may cancel only before the start, or on an event that was cancelled before its start (so cancelling
   * the event afterwards does not undo a fee); an event cancelled with no recorded time counts as cancelled after.
   * The platform admin (`asAdmin`) may cancel at any time: the way out for a genuine mistake after the event.
   */
  private async eventFor(tx: Tx, orgId: string, eventId: string, use: 'record' | 'cancel', lock: boolean, asAdmin = false) {
    const rows = lock
      ? await tx.$queryRaw<{ id: string }[]>`SELECT id FROM events WHERE id = ${eventId}::uuid AND organization_id = ${orgId}::uuid FOR UPDATE`
      : await tx.$queryRaw<{ id: string }[]>`SELECT id FROM events WHERE id = ${eventId}::uuid AND organization_id = ${orgId}::uuid`;
    if (!rows.length) throw new NotFoundException('Event not found');
    const e = await tx.event.findUniqueOrThrow({ where: { id: eventId } });
    if (!e.seatMapVersionId) throw new ConflictException({ message: 'This event has no seat map', reasonCode: 'NO_SEAT_MAP' });
    const now = new Date();
    if (use === 'record' && ['CANCELLED', 'COMPLETED'].includes(e.status)) throw new ConflictException({ message: `Event is already ${e.status}`, reasonCode: 'EVENT_ENDED' });
    if (use === 'record' && e.endsAt <= now) throw new ConflictException({ message: 'The event has ended', reasonCode: 'EVENT_ENDED' });
    if (use === 'cancel' && !asAdmin && !DirectSalesService.organizerMayCancel(e, now)) {
      throw new ConflictException({ message: 'The event has started; a direct sale can no longer be cancelled', reasonCode: 'EVENT_STARTED' });
    }
    return e;
  }

  /** Before the start (never once COMPLETED), or the event was cancelled before its start (a recorded time; none counts as after). */
  private static organizerMayCancel(e: { status: string; startsAt: Date; cancelledAt: Date | null }, now: Date): boolean {
    if (e.status !== 'COMPLETED' && e.startsAt > now) return true;
    return e.status === 'CANCELLED' && !!e.cancelledAt && e.cancelledAt < e.startsAt;
  }

  /** Event, seats, listed price and fee of a sale; then the previewed-fee check (unless a dry run). Writes nothing. */
  private async evaluate(tx: Tx, orgId: string, eventId: string, keys: string[], now: Date, dto: DirectSaleInput, opts: { lock: boolean; dryRun: boolean }) {
    const e = await this.eventFor(tx, orgId, eventId, 'record', opts.lock);
    const { found, lines, listed } = await this.readSeats(tx, eventId, keys, now);
    const org = await tx.organization.findUniqueOrThrow({ where: { id: orgId }, select: { directSaleFeeBp: true } });
    const feeBp = org.directSaleFeeBp;
    const fee = directSaleFee(listed, feeBp);
    const figures = { ...DirectSalesService.counts(lines), listedPriceMmk: mmk(listed), feeBp, feeMmk: mmk(fee) };
    if (!opts.dryRun) {
      // The organizer must have seen this fee: a save without the previewed fee, or with another one, saves nothing
      if (dto.expectedFeeMmk === undefined && fee > 0n) throw new BadRequestException({ message: 'Check the fee before saving', reasonCode: 'FEE_NOT_PREVIEWED', ...figures });
      if (dto.expectedFeeMmk !== undefined && BigInt(dto.expectedFeeMmk) !== fee) throw new ConflictException({ message: 'The fee has changed; check it again', reasonCode: 'FEE_CHANGED', ...figures });
    }
    return { e, found, lines, listed, feeBp, fee, figures };
  }

  /**
   * The buyer's account by phone, created if new, and its row locked (FOR NO KEY UPDATE, lock order step 1), inside
   * the caller's transaction: a request that fails later rolls the new account back with everything else. INSERT …
   * ON CONFLICT DO NOTHING makes a second request for the same new number wait for the first and then use its row
   * (or insert it, if the first rolled back) instead of failing on the unique phone.
   */
  private async lockBuyer(tx: Tx, phone: string): Promise<string> {
    await tx.$executeRaw`
      WITH u AS (
        INSERT INTO users (id, phone, updated_at) VALUES (gen_random_uuid(), ${phone}, now())
        ON CONFLICT (phone) DO NOTHING
        RETURNING id
      )
      INSERT INTO user_identities (id, user_id, provider, subject)
      SELECT gen_random_uuid(), u.id, 'PHONE', ${phone} FROM u
      ON CONFLICT (provider, subject) DO NOTHING`;
    const [u] = await tx.$queryRaw<{ id: string }[]>`SELECT id::text AS id FROM users WHERE phone = ${phone} FOR NO KEY UPDATE`;
    return u.id;
  }

  /**
   * The seats as a direct sale takes them: every key known and of a ticket type (400), whole tables whole (409
   * WHOLE_TABLE), each AVAILABLE or on the organizer's guest hold (409 SEATS_NOT_AVAILABLE); grouped into lines as
   * checkout groups them, with the listed price (the type's current price, per table for a TABLE type).
   */
  private async readSeats(tx: Tx, eventId: string, keys: string[], now: Date) {
    const rows = await tx.eventSeat.findMany({ where: { eventId, seatKey: { in: keys } }, include: { ticketType: { include: { priceSteps: true } } } });
    const found = new Map(rows.map((r) => [r.seatKey, r]));
    const unknown = keys.find((k) => !found.has(k));
    if (unknown) throw new BadRequestException({ message: `Unknown seat ${unknown}`, reasonCode: 'UNKNOWN_SEAT' });
    const noType = keys.filter((k) => !found.get(k)!.ticketType);
    if (noType.length) throw new BadRequestException({ message: `Seat ${noType[0]} has no ticket type`, reasonCode: 'SEAT_HAS_NO_TYPE', seats: noType });
    await assertWholeTables(tx, eventId, keys);
    const busy = keys.filter((k) => !['AVAILABLE', 'GUEST_HOLD'].includes(found.get(k)!.status));
    if (busy.length) throw taken('Some seats are not available', busy, 'SEATS_NOT_AVAILABLE');
    const lines = groupSeatLines(keys.map((k) => {
      const s = found.get(k)!;
      return { seatKey: k, sectionKey: s.sectionKey, rowLabel: s.rowLabel, ticketTypeId: s.ticketTypeId!, unit: s.ticketType!.unit };
    }));
    const typeOf = new Map(rows.map((r) => [r.ticketTypeId!, r.ticketType!]));
    const listed = lines.reduce((sum, l) => {
      const tt = typeOf.get(l.ticketTypeId)!;
      return sum + currentPrice(tt.priceMmk, tt.priceSteps, now) * BigInt(l.quantity);
    }, 0n);
    return { found, lines, listed };
  }

  private static counts(lines: SeatLine[]) {
    return { places: lines.reduce((n, l) => n + l.seatKeys.length, 0), tables: lines.filter((l) => l.wholeTable).reduce((n, l) => n + l.quantity, 0) };
  }

  async record(orgId: string, eventId: string, dto: DirectSaleInput, actorId: string, dryRun: boolean): Promise<DirectSaleView | DirectSalePreview> {
    const phone = normalizeMyanmarPhone(dto.phone);
    if (!phone) throw new BadRequestException('Enter a valid Myanmar mobile number');
    const keys = [...new Set(dto.seats)];
    const now = new Date();
    // Everything that can be checked is checked first, without locks or writes (the dry run stops here): a request
    // refused here creates no account
    const pre = await this.prisma.$transaction((tx) => this.evaluate(tx, orgId, eventId, keys, now, dto, { lock: false, dryRun }));
    if (dryRun) return { dryRun: true, reReviewRequired: false, ...pre.figures };
    const out = await this.prisma.$transaction(async (tx) => {
      // The buyer's user row before the event row, as in checkout (user → event): the buyer may be checking out at
      // this event right now. Then the same checks again under the event lock (they decide)
      const buyerId = await this.lockBuyer(tx, phone);
      const { e, found, lines, listed, feeBp, fee, figures } = await this.evaluate(tx, orgId, eventId, keys, now, dto, { lock: true, dryRun: false });

      const amount = BigInt(dto.amountMmk);
      const order = await tx.order.create({
        data: {
          userId: buyerId!,
          eventId,
          status: 'CONFIRMED',
          channel: 'DIRECT',
          subtotalMmk: amount,
          totalMmk: amount,
          commissionMmk: 0n,
          items: { create: lines.map((l) => ({ ticketTypeId: l.ticketTypeId, quantity: l.quantity, unitPriceMmk: 0n, seatKeys: l.seatKeys })) },
        },
      });
      // All the seats or none, locked in seat_key order (as every claim); a seat taken meanwhile refuses the sale
      const claimed = await tx.$queryRaw<{ seat_key: string }[]>`
        UPDATE event_seats SET status = 'SOLD', order_id = ${order.id}::uuid, hold_label = NULL, held_until = NULL, waitlist_entry_id = NULL
        WHERE id IN (
          SELECT id FROM event_seats
          WHERE event_id = ${eventId}::uuid AND seat_key = ANY(${keys}::text[]) AND status IN ('AVAILABLE', 'GUEST_HOLD')
          ORDER BY seat_key FOR UPDATE
        ) AND status IN ('AVAILABLE', 'GUEST_HOLD')
        RETURNING seat_key`;
      if (claimed.length !== keys.length) {
        const got = new Set(claimed.map((r) => r.seat_key));
        throw taken('Some seats are not available', keys.filter((k) => !got.has(k)), 'SEATS_NOT_AVAILABLE');
      }
      // One ticket per place, written at once (as checkout's issueTickets), then each seat gets its ticket in one update
      const ticketIds = new Map<string, string>();
      await tx.ticket.createMany({
        data: lines.flatMap((l) =>
          l.seatKeys.map((k) => {
            const s = found.get(k)!;
            const id = randomUUID();
            ticketIds.set(k, id);
            return { id, orderId: order.id, ticketTypeId: l.ticketTypeId, holderUserId: buyerId, seatKey: k, seatLabel: s.label, seatLabelMy: s.labelMy };
          }),
        ),
      });
      await sellSeats(tx, order.id, ticketIds);
      // Direct-sale places count as sold (they are taken), never as revenue
      await this.seats.recountTicketTypes(tx, eventId, [...new Set(lines.map((l) => l.ticketTypeId))]);
      await tx.directSale.create({
        data: { orderId: order.id, eventId, buyerName: dto.buyerName, method: dto.method, note: dto.note || null, listedPriceMmk: listed, feeBp, feeMmk: fee, recordedById: actorId, createdAt: now },
      });
      if (fee > 0n) {
        // Payouts check the balance under this lock (PayoutsService.record): a fee and a payout never cross
        await tx.$queryRaw`SELECT id FROM organizations WHERE id = ${orgId}::uuid FOR SHARE`;
        await journal(tx, 'direct_sale_fee', order.id, [{ account: ACC.payable(orgId), debit: fee }, { account: ACC.commission, credit: fee }]);
      }
      await tx.auditLog.create({
        data: {
          actorId,
          action: 'direct_sale.record',
          entityType: 'order',
          entityId: order.id,
          data: { organizationId: orgId, eventId, buyerName: dto.buyerName, buyerPhone: maskPhone(phone), amountMmk: dto.amountMmk, method: dto.method, note: dto.note ?? null, seats: keys, ...figures },
        },
      });
      return { orderId: order.id, event: e };
    }, SEATED_TX);
    // Inbox and push only (never SMS), and never listed by default: the buyer saw no notice
    void this.notify.directSaleIssued(out.orderId);
    void this.notify.checkSales(eventId, false);
    return this.view(out.orderId);
  }

  /** `asAdmin`: the platform admin, who may cancel at any time (eventFor); the audit row then says so. */
  async cancel(orgId: string, eventId: string, orderId: string, outcome: DirectSaleOutcome, actorId: string, asAdmin = false): Promise<DirectSaleView> {
    const holders = await this.prisma.$transaction(async (tx) => {
      const e = await this.eventFor(tx, orgId, eventId, 'cancel', true, asAdmin);
      const ds = await tx.directSale.findFirst({ where: { orderId, eventId } });
      if (!ds) throw new NotFoundException({ message: 'Direct sale not found', reasonCode: 'DIRECT_SALE_NOT_FOUND' });
      await tx.$queryRaw`SELECT id FROM orders WHERE id = ${orderId}::uuid FOR UPDATE`;
      const o = await tx.order.findUniqueOrThrow({ where: { id: orderId }, include: { items: true, tickets: true } });
      const done = () => new ConflictException({ message: 'This direct sale was already cancelled', reasonCode: 'DIRECT_SALE_CANCELLED' });
      if (ds.cancelledAt || o.status !== 'CONFIRMED') throw done();
      const checkedIn = () => new ConflictException({ message: 'A ticket of this sale has already been used', reasonCode: 'ALREADY_CHECKED_IN' });
      if (o.tickets.some((t) => t.status === 'CHECKED_IN')) throw checkedIn();
      const keys = o.items.flatMap((i) => i.seatKeys);
      await assertWholeTables(tx, eventId, keys); // a whole table goes back (or stays held) as one
      // The holders are the ones this statement voids: a transfer that committed before it is seen here (its new
      // holder is told); one that comes after waits for this row lock and then finds the ticket VOID
      const voided = await tx.$queryRaw<{ holder: string }[]>`
        UPDATE tickets SET status = 'VOID', qr_version = qr_version + 1
        WHERE order_id = ${orderId}::uuid AND status = 'VALID'
        RETURNING holder_user_id::text AS holder`;
      // A gate check-in that committed meanwhile must win (and undoes the whole cancel)
      if (await tx.ticket.count({ where: { orderId, status: { not: 'VOID' } } })) throw checkedIn();
      let typeIds: string[];
      if (outcome === 'ON_SALE') {
        // On a cancelled event the seats are freed but never reserved for the waiting list (its line is closed)
        const back = await returnSeatsToSale(tx, Prisma.sql`seat.order_id = ${orderId}::uuid AND seat.status = 'SOLD'`, { reserve: e.status !== 'CANCELLED' });
        if (back.seatKeys.length !== keys.length) throw new ConflictException({ message: 'The seats of this sale changed, try again', reasonCode: 'DIRECT_SALE_CHANGED' });
        typeIds = back.typeIds;
      } else {
        // Kept for the organizer, as whatever type the current rules give each seat
        const back = await tx.$queryRaw<{ old_type: string | null; new_type: string | null }[]>`
          WITH s AS (
            SELECT seat.id, seat.ticket_type_id AS old_type, ${CURRENT_RULE_TYPE} AS new_type
            FROM event_seats seat WHERE seat.order_id = ${orderId}::uuid AND seat.status = 'SOLD'
            ORDER BY seat.seat_key
            FOR UPDATE OF seat
          )
          UPDATE event_seats e SET status = 'GUEST_HOLD', hold_label = ${DIRECT_SALE_CANCELLED_LABEL}, ticket_type_id = s.new_type, ticket_id = NULL, order_id = NULL, held_until = NULL
          FROM s WHERE e.id = s.id
          RETURNING s.old_type::text AS old_type, s.new_type::text AS new_type`;
        if (back.length !== keys.length) throw new ConflictException({ message: 'The seats of this sale changed, try again', reasonCode: 'DIRECT_SALE_CHANGED' });
        typeIds = back.flatMap((r) => [r.old_type, r.new_type]).filter((x): x is string => !!x);
      }
      await this.seats.recountTicketTypes(tx, eventId, [...new Set([...o.items.map((i) => i.ticketTypeId), ...typeIds])]);
      await tx.order.update({ where: { id: orderId }, data: { status: 'CANCELLED' } });
      const at = new Date();
      await tx.directSale.update({ where: { id: ds.id }, data: { cancelledAt: at, cancelledById: actorId, cancelOutcome: outcome } });
      // The frozen fee comes back, once (the order row lock and the status check above)
      if (ds.feeMmk > 0n) await journal(tx, 'direct_sale_fee_void', orderId, [{ account: ACC.commission, debit: ds.feeMmk }, { account: ACC.payable(orgId), credit: ds.feeMmk }]);
      await tx.auditLog.create({
        data: { actorId, action: 'direct_sale.cancel', entityType: 'order', entityId: orderId, data: { organizationId: orgId, eventId, outcome, feeMmk: mmk(ds.feeMmk), places: keys.length, ...(asAdmin ? { byPlatformAdmin: true } : {}) } },
      });
      return [...new Set(voided.map((t) => t.holder))];
    }, SEATED_TX);
    // Everyone holding one of its tickets now (after transfers too) is told
    void this.notify.directSaleCancelled(orderId, holders);
    void this.notify.checkSales(eventId, false);
    return this.view(orderId);
  }

  async list(orgId: string, eventId: string): Promise<DirectSaleView[]> {
    const e = await this.prisma.event.findFirst({ where: { id: eventId, organizationId: orgId }, select: { id: true } });
    if (!e) throw new NotFoundException('Event not found');
    const rows = await this.prisma.directSale.findMany({ where: { eventId }, orderBy: [{ createdAt: 'desc' }, { id: 'desc' }], include: VIEW_INCLUDE });
    return this.views(eventId, rows);
  }

  /**
   * Admin: every direct sale of an organization, newest first, with its event. `aboveListed: true` (key only then)
   * marks a sale typed above its listed price: the fee is on the listed price, so a listed price lowered before
   * recording (a free type, a temporary price step, a price edit) shows here.
   */
  async listForOrganization(orgId: string) {
    const org = await this.prisma.organization.findUnique({ where: { id: orgId }, select: { id: true } });
    if (!org) throw new NotFoundException('Organization not found');
    const rows = await this.prisma.directSale.findMany({
      where: { event: { organizationId: orgId } },
      orderBy: [{ createdAt: 'desc' }, { id: 'desc' }],
      include: { ...VIEW_INCLUDE, event: { select: { id: true, title: true, titleMy: true } } },
    });
    const byEvent = new Map<string, typeof rows>();
    for (const r of rows) byEvent.set(r.eventId, [...(byEvent.get(r.eventId) ?? []), r]);
    const views = new Map<string, DirectSaleView>();
    for (const [eventId, list] of byEvent) for (const v of await this.views(eventId, list)) views.set(v.orderId, v);
    return rows.map((r) => {
      const v = views.get(r.orderId)!;
      return { ...v, event: r.event, ...(r.order.totalMmk > r.listedPriceMmk ? { aboveListed: true as const } : {}) };
    });
  }

  private async view(orderId: string): Promise<DirectSaleView> {
    const row = await this.prisma.directSale.findUniqueOrThrow({ where: { orderId }, include: VIEW_INCLUDE });
    return (await this.views(row.eventId, [row]))[0];
  }

  private async views(eventId: string, rows: SaleRow[]): Promise<DirectSaleView[]> {
    const keys = rows.flatMap((r) => r.order.items.flatMap((i) => i.seatKeys));
    const labels = new Map(
      (await this.prisma.eventSeat.findMany({ where: { eventId, seatKey: { in: keys } }, select: { seatKey: true, label: true, labelMy: true } })).map((s) => [s.seatKey, s]),
    );
    return rows.map((r) => {
      const seatKeys = r.order.items.flatMap((i) => i.seatKeys);
      return {
        orderId: r.orderId,
        status: r.cancelledAt ? 'CANCELLED' : 'CONFIRMED',
        buyer: { name: r.buyerName, phone: maskPhone(r.order.user.phone) ?? '' },
        seats: seatKeys.map((k) => ({ seatKey: k, label: labels.get(k)?.label ?? k, labelMy: labels.get(k)?.labelMy ?? null })),
        places: seatKeys.length,
        tables: r.order.items.filter((i) => i.ticketType.unit === 'TABLE').reduce((n, i) => n + i.quantity, 0),
        amountMmk: mmk(r.order.totalMmk),
        amountTyped: true,
        method: r.method,
        note: r.note,
        listedPriceMmk: mmk(r.listedPriceMmk),
        feeBp: r.feeBp,
        feeMmk: mmk(r.feeMmk),
        recordedBy: { id: r.recordedBy.id, name: r.recordedBy.displayName },
        createdAt: r.createdAt,
        cancelledAt: r.cancelledAt,
        cancelOutcome: r.cancelOutcome,
      };
    });
  }
}
