import { BadRequestException, ConflictException, Injectable, NotFoundException } from '@nestjs/common';
import { Prisma } from '@prisma/client';
import type { PayoutMethod } from '@prisma/client';
import { mmk } from '../../common/util';
import { PrismaService } from '../prisma/prisma.service';
import { ACC, journal } from './ledger';
import { NOT_REVENUE } from './revenue';

export const PAYOUT_METHODS: PayoutMethod[] = ['BANK', 'KBZPAY', 'WAVEPAY', 'CASH', 'OTHER'];
const PAYOUT_REFS = ['payout', 'payout_void'];
/** Direct-sale fees (decision 14): taken from the payable on their own line, never part of what the organizer earned. */
const FEE_REFS = ['direct_sale_fee', 'direct_sale_fee_void'];
/** Money the organizer paid Event 360 to settle a negative balance. */
const RECEIVED_REFS = ['org_payment'];

/** Live (not cancelled) direct sales of an organization: the typed amounts, their listed price and their fees. */
export interface DirectSalesFigures {
  count: number;
  amountMmk: bigint;
  listedPriceMmk: bigint;
  feesMmk: bigint;
  /** Sales whose typed amount is above their listed price (admin only; not in directSalesView). */
  aboveListed: number;
}

export interface EventFigures {
  eventId: string;
  title: string;
  titleMy: string | null;
  orders: number;
  grossMmk: bigint;
  discountMmk: bigint;
  commissionMmk: bigint;
  refundsMmk: bigint;
  netMmk: bigint;
}

export interface OrgFigures {
  organizationId: string;
  orders: number;
  grossMmk: bigint;
  refundedMmk: bigint;
  commissionMmk: bigint;
  /** Net of online sales after commission and refunds, from the ledger (payable account; payouts, direct-sale fees and payments received excluded). */
  earnedMmk: bigint;
  /** Direct-sale fees net of their reversals (ledger). */
  directSaleFeesMmk: bigint;
  /** Payments the organizer made to Event 360 (ledger). */
  receivedMmk: bigint;
  paidOutMmk: bigint;
  /** earned − direct-sale fees − paid out + received; negative means the organizer owes Event 360. */
  owedMmk: bigint;
  events: EventFigures[];
  /** Typed amounts never enter any figure above; they are reported here, apart. */
  directSales: DirectSalesFigures;
}

/**
 * The one source of per-organization money figures, used by BOTH the admin balances report and the organizer
 * payouts summary so they can never disagree.
 * - earned / direct-sale fees / received / paid out / owed come from the `organizer_payable:<org>` ledger account
 *   (voids reverse payouts and fees), each by its refType.
 * - the per-event breakdown uses PAID + REFUNDED orders, COMP and DIRECT excluded, refunds as the sale reversal and
 *   commission net of refunds. `discountMmk` is promo + group discount (both live on `orders.discount_mmk`).
 * - `directSales` counts live direct sales (DirectSale rows not cancelled): their typed amounts (never money owed),
 *   listed prices and fees.
 * Pass `orgId` for one organization, omit for every organization with a payable ledger account or a direct sale.
 */
export async function orgFigures(prisma: PrismaService | Prisma.TransactionClient, orgId?: string): Promise<Map<string, OrgFigures>> {
  const ledger = await prisma.ledgerEntry.groupBy({
    by: ['account', 'refType'],
    where: orgId ? { account: ACC.payable(orgId) } : { account: { startsWith: 'organizer_payable:' } },
    _sum: { creditMmk: true, debitMmk: true },
  });
  const out = new Map<string, OrgFigures>();
  const get = (id: string) => {
    let f = out.get(id);
    if (!f) out.set(id, (f = emptyFigures(id)));
    return f;
  };
  for (const l of ledger) {
    const f = get(l.account.split(':')[1]);
    const cr = l._sum.creditMmk ?? 0n;
    const dr = l._sum.debitMmk ?? 0n;
    if (PAYOUT_REFS.includes(l.refType)) f.paidOutMmk += dr - cr;
    else if (FEE_REFS.includes(l.refType)) f.directSaleFeesMmk += dr - cr;
    else if (RECEIVED_REFS.includes(l.refType)) f.receivedMmk += cr - dr;
    else f.earnedMmk += cr - dr;
  }
  for (const f of out.values()) f.owedMmk = f.earnedMmk - f.directSaleFeesMmk - f.paidOutMmk + f.receivedMmk;
  // Direct sales per organization (an organization with direct sales but no fee has no ledger row: listed all the same)
  const direct = await prisma.$queryRaw<{ org: string; n: number; above: number; amount: bigint; listed: bigint; fees: bigint }[]>`
    SELECT e.organization_id::text AS org, count(*)::int AS n, (count(*) FILTER (WHERE o.total_mmk > d.listed_price_mmk))::int AS above,
      COALESCE(sum(o.total_mmk), 0)::bigint AS amount,
      COALESCE(sum(d.listed_price_mmk), 0)::bigint AS listed, COALESCE(sum(d.fee_mmk), 0)::bigint AS fees
    FROM direct_sales d JOIN orders o ON o.id = d.order_id JOIN events e ON e.id = d.event_id
    WHERE d.cancelled_at IS NULL ${orgId ? Prisma.sql`AND e.organization_id = ${orgId}::uuid` : Prisma.empty}
    GROUP BY e.organization_id`;
  for (const d of direct) get(d.org).directSales = { count: d.n, amountMmk: d.amount, listedPriceMmk: d.listed, feesMmk: d.fees, aboveListed: d.above };

  const evWhere: Prisma.EventWhereInput = orgId ? { organizationId: orgId } : { organizationId: { in: [...out.keys()] } };
  const events = await prisma.event.findMany({ where: evWhere, select: { id: true, title: true, titleMy: true, organizationId: true } });
  const eventIds = events.map((e) => e.id);
  const base = { eventId: { in: eventIds }, totalMmk: { gt: 0n }, channel: { notIn: NOT_REVENUE } } satisfies Prisma.OrderWhereInput;
  const sales = await prisma.order.groupBy({
    by: ['eventId'],
    where: { ...base, status: { in: ['PAID', 'REFUNDED'] } },
    _sum: { totalMmk: true, commissionMmk: true, discountMmk: true },
    _count: true,
  });
  const refunded = await prisma.order.groupBy({ by: ['eventId'], where: { ...base, status: 'REFUNDED' }, _sum: { totalMmk: true, commissionMmk: true } });
  const refOf = new Map(refunded.map((r) => [r.eventId, r._sum]));
  const evById = new Map(events.map((e) => [e.id, e]));
  for (const s of sales) {
    const ev = evById.get(s.eventId)!;
    const r = refOf.get(s.eventId);
    const gross = s._sum.totalMmk ?? 0n;
    const refunds = r?.totalMmk ?? 0n;
    const commission = (s._sum.commissionMmk ?? 0n) - (r?.commissionMmk ?? 0n);
    const f = get(ev.organizationId);
    f.orders += s._count;
    f.grossMmk += gross;
    f.refundedMmk += refunds;
    f.commissionMmk += commission;
    f.events.push({ eventId: ev.id, title: ev.title, titleMy: ev.titleMy ?? null, orders: s._count, grossMmk: gross, discountMmk: s._sum.discountMmk ?? 0n, commissionMmk: commission, refundsMmk: refunds, netMmk: gross - refunds - commission });
  }
  for (const f of out.values()) f.events.sort((a, b) => a.title.localeCompare(b.title));
  return out;
}

export function emptyFigures(organizationId: string): OrgFigures {
  return {
    organizationId,
    orders: 0,
    grossMmk: 0n,
    refundedMmk: 0n,
    commissionMmk: 0n,
    earnedMmk: 0n,
    directSaleFeesMmk: 0n,
    receivedMmk: 0n,
    paidOutMmk: 0n,
    owedMmk: 0n,
    events: [],
    directSales: { count: 0, amountMmk: 0n, listedPriceMmk: 0n, feesMmk: 0n, aboveListed: 0 },
  };
}

/** The `directSales` key of a report row: present only for organizations with live direct sales (decision 8). */
export function directSalesView(d: DirectSalesFigures) {
  return d.count ? { directSales: { count: d.count, amountMmk: mmk(d.amountMmk), listedPriceMmk: mmk(d.listedPriceMmk), feesMmk: mmk(d.feesMmk) } } : {};
}

export interface RecordReceivedInput {
  amountMmk: number;
  receivedAt: string;
  reference: string;
  note?: string;
}

export interface RecordPayoutInput {
  amountMmk: number;
  paidAt: string;
  method: PayoutMethod;
  reference?: string;
  note?: string;
}

@Injectable()
export class PayoutsService {
  constructor(private readonly prisma: PrismaService) {}

  private view(p: { id: string; organizationId: string; amountMmk: bigint; paidAt: Date; method: PayoutMethod; reference: string | null; note: string | null; createdById: string; voidedAt: Date | null; voidReason: string | null; createdAt: Date }) {
    return {
      id: p.id,
      organizationId: p.organizationId,
      amountMmk: mmk(p.amountMmk),
      paidAt: p.paidAt,
      method: p.method,
      reference: p.reference,
      note: p.note,
      createdById: p.createdById,
      createdAt: p.createdAt,
      voidedAt: p.voidedAt,
      voidReason: p.voidReason,
    };
  }

  /** Admin sees who recorded it; organizers do not. */
  private organizerView(v: ReturnType<PayoutsService['view']>) {
    const { createdById: _omit, ...rest } = v;
    return rest;
  }

  async list(orgId: string, forOrganizer = false) {
    const org = await this.prisma.organization.findUnique({ where: { id: orgId }, select: { id: true } });
    if (!org) throw new NotFoundException('Organization not found');
    const rows = await this.prisma.payout.findMany({ where: { organizationId: orgId }, orderBy: [{ paidAt: 'desc' }, { createdAt: 'desc' }] });
    return rows.map((p) => (forOrganizer ? this.organizerView(this.view(p)) : this.view(p)));
  }

  async record(orgId: string, input: RecordPayoutInput, actorId: string) {
    const org = await this.prisma.organization.findUnique({ where: { id: orgId }, select: { id: true } });
    if (!org) throw new NotFoundException('Organization not found');
    if (!Number.isSafeInteger(input.amountMmk) || input.amountMmk <= 0) throw new BadRequestException('Amount must be a positive whole number of MMK');
    if (!PAYOUT_METHODS.includes(input.method)) throw new BadRequestException('Unknown payout method');
    const amount = BigInt(input.amountMmk);
    const paidAt = new Date(input.paidAt);
    if (Number.isNaN(paidAt.getTime())) throw new BadRequestException('Invalid paidAt');
    return this.prisma.$transaction(async (tx) => {
      // The organization row serialises this check with direct-sale fees (FOR SHARE) and payments received:
      // no payout while the organizer owes Event 360 (decision 15). Over-paying from zero or above stays allowed
      await tx.$queryRaw`SELECT id FROM organizations WHERE id = ${orgId}::uuid FOR UPDATE`;
      const before = (await orgFigures(tx, orgId)).get(orgId)?.owedMmk ?? 0n;
      if (before < 0n) throw new ConflictException({ message: 'This organizer owes Event 360; no payout until it is settled', reasonCode: 'BALANCE_NEGATIVE', owedMmk: mmk(before) });
      const p = await tx.payout.create({ data: { organizationId: orgId, amountMmk: amount, paidAt, method: input.method, reference: input.reference || null, note: input.note || null, createdById: actorId } });
      await journal(tx, 'payout', p.id, [{ account: ACC.payable(orgId), debit: amount }, { account: ACC.payoutsCash, credit: amount }]);
      await tx.auditLog.create({ data: { actorId, action: 'payout.record', entityType: 'payout', entityId: p.id, data: { organizationId: orgId, amountMmk: input.amountMmk, method: input.method, reference: input.reference ?? null } } });
      const owed = (await orgFigures(tx, orgId)).get(orgId)?.owedMmk ?? 0n;
      // owedMmk after recording: negative means this overpaid the organizer (admin UI warns)
      return { ...this.view(p), owedMmk: mmk(owed) };
    });
  }

  private receivedView(r: { id: string; organizationId: string; amountMmk: bigint; receivedAt: Date; reference: string; note: string | null; createdById: string; createdAt: Date }) {
    return { id: r.id, organizationId: r.organizationId, amountMmk: mmk(r.amountMmk), receivedAt: r.receivedAt, reference: r.reference, note: r.note, createdById: r.createdById, createdAt: r.createdAt };
  }

  /**
   * The admin records money the organizer paid Event 360 (direct-sale fees they owed): ledger `org_payment` (debit
   * payouts_cash, credit the payable), audited. Never more than the organizer owes (409 MORE_THAN_OWED); it cannot be
   * voided in this project.
   */
  async recordReceived(orgId: string, input: RecordReceivedInput, actorId: string) {
    if (!Number.isSafeInteger(input.amountMmk) || input.amountMmk <= 0) throw new BadRequestException('Amount must be a positive whole number of MMK');
    const receivedAt = new Date(input.receivedAt);
    if (Number.isNaN(receivedAt.getTime())) throw new BadRequestException('Invalid receivedAt');
    const amount = BigInt(input.amountMmk);
    return this.prisma.$transaction(async (tx) => {
      const locked = await tx.$queryRaw<{ id: string }[]>`SELECT id FROM organizations WHERE id = ${orgId}::uuid FOR UPDATE`;
      if (!locked.length) throw new NotFoundException('Organization not found');
      const owed = (await orgFigures(tx, orgId)).get(orgId)?.owedMmk ?? 0n;
      if (amount > -owed) {
        // owedMmk keeps its sign (negative: the organizer owes Event 360); the message states the positive amount owed
        throw new ConflictException({ message: `More than the organizer owes: the organizer owes Event 360 ${(owed < 0n ? -owed : 0n).toLocaleString('en-US')} MMK`, reasonCode: 'MORE_THAN_OWED', owedMmk: mmk(owed) });
      }
      const r = await tx.orgPaymentReceived.create({ data: { organizationId: orgId, amountMmk: amount, receivedAt, reference: input.reference, note: input.note || null, createdById: actorId } });
      await journal(tx, 'org_payment', r.id, [{ account: ACC.payoutsCash, debit: amount }, { account: ACC.payable(orgId), credit: amount }]);
      await tx.auditLog.create({ data: { actorId, action: 'org_payment.record', entityType: 'org_payment', entityId: r.id, data: { organizationId: orgId, amountMmk: input.amountMmk, reference: input.reference } } });
      return { ...this.receivedView(r), owedMmk: mmk(owed + amount) };
    });
  }

  async listReceived(orgId: string) {
    const org = await this.prisma.organization.findUnique({ where: { id: orgId }, select: { id: true } });
    if (!org) throw new NotFoundException('Organization not found');
    const rows = await this.prisma.orgPaymentReceived.findMany({ where: { organizationId: orgId }, orderBy: [{ receivedAt: 'desc' }, { createdAt: 'desc' }] });
    return rows.map((r) => this.receivedView(r));
  }

  async void(id: string, reason: string, actorId: string) {
    return this.prisma.$transaction(async (tx) => {
      // Row lock: two concurrent voids serialize, the second sees voidedAt and gets 409 (no double reversal).
      const locked = await tx.$queryRaw<{ id: string }[]>`SELECT id FROM payouts WHERE id = ${id}::uuid FOR UPDATE`;
      if (!locked.length) throw new NotFoundException('Payout not found');
      const p = await tx.payout.findUniqueOrThrow({ where: { id } });
      if (p.voidedAt) throw new ConflictException('Payout already voided');
      const v = await tx.payout.update({ where: { id }, data: { voidedAt: new Date(), voidReason: reason, voidedById: actorId } });
      await journal(tx, 'payout_void', p.id, [{ account: ACC.payoutsCash, debit: p.amountMmk }, { account: ACC.payable(p.organizationId), credit: p.amountMmk }]);
      await tx.auditLog.create({ data: { actorId, action: 'payout.void', entityType: 'payout', entityId: p.id, data: { organizationId: p.organizationId, amountMmk: mmk(p.amountMmk), reason } } });
      return this.view(v);
    });
  }

  /** Organizer-facing summary; same figures as the admin balances report. */
  async summary(orgId: string) {
    const f = (await orgFigures(this.prisma, orgId)).get(orgId) ?? emptyFigures(orgId);
    const eventsNet = f.events.reduce((t, e) => t + e.netMmk, 0n);
    return {
      earnedMmk: mmk(f.earnedMmk),
      eventsNetMmk: mmk(eventsNet),
      // The payable's sales part (earned) against the orders; fees, payouts and payments received are their own lines
      reconciled: eventsNet === f.earnedMmk,
      directSaleFeesMmk: mmk(f.directSaleFeesMmk),
      receivedMmk: mmk(f.receivedMmk),
      paidOutMmk: mmk(f.paidOutMmk),
      owedMmk: mmk(f.owedMmk),
      ...directSalesView(f.directSales),
      events: f.events.map((e) => ({ eventId: e.eventId, title: e.title, titleMy: e.titleMy, grossMmk: mmk(e.grossMmk), discountMmk: mmk(e.discountMmk), commissionMmk: mmk(e.commissionMmk), refundsMmk: mmk(e.refundsMmk), netMmk: mmk(e.netMmk) })),
      payouts: await this.list(orgId, true),
      // One line per payment the organizer made to Event 360: never the admin's note or who recorded it
      received: (await this.prisma.orgPaymentReceived.findMany({ where: { organizationId: orgId }, orderBy: [{ receivedAt: 'desc' }, { createdAt: 'desc' }], select: { id: true, receivedAt: true, amountMmk: true, reference: true } })).map((r) => ({ id: r.id, receivedAt: r.receivedAt, amountMmk: mmk(r.amountMmk), reference: r.reference })),
    };
  }
}
