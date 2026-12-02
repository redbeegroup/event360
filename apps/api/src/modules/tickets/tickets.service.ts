import { BadRequestException, ConflictException, ForbiddenException, Injectable, NotFoundException } from '@nestjs/common';
import { ModuleRef } from '@nestjs/core';
import { Prisma } from '@prisma/client';
import { EventSeatsService } from '../seating/event-seats.service';
import { normalizeMyanmarPhone, upsertUserByPhone } from '../auth/phone';
import { maskPhone, mmk } from '../../common/util';
import { MediaService } from '../media/media.module';
import { NotifyService } from '../notifications/notify.service';
import { returnSeatsToSale, SEATED_TX, shareLockEvent } from '../seating/seat-claims';
import { assertWholeTables } from '../seating/table-rule';
import { tableKeyOf, tableKeyOfSeatKey, TableInfo } from '../seating/tables';
import { PrismaService } from '../prisma/prisma.service';
import { listByDefaultIfDue } from '../community/listing';
import { TicketTokenService } from './ticket-token.service';
import { countedFor } from './hosting';
import { reserveFreed } from '../waitlist/waitlist-stock';
import { effectiveGroups } from '../events/conference-groups';

@Injectable()
export class TicketsService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly tokens: TicketTokenService,
    private readonly media: MediaService,
    private readonly notify: NotifyService,
    private readonly moduleRef: ModuleRef,
  ) {}

  /**
   * Free registration (Phase 1). Paid ticket types are rejected until payments land (Phase 2).
   * Inventory is reserved with a single conditional UPDATE so concurrent requests can never oversell.
   */
  async registerFree(userId: string, eventId: string, ticketTypeId: string, quantity: number, listNoticeShown = false) {
    const tt = await this.prisma.ticketType.findFirst({ where: { id: ticketTypeId, eventId }, include: { event: true } });
    if (!tt) throw new NotFoundException('Ticket type not found');
    const e = tt.event;
    if (e.status !== 'PUBLISHED') throw new ConflictException('Registration is not open for this event');
    const now = new Date();
    if (e.endsAt <= now) throw new ConflictException('This event has ended');
    if (tt.salesStartAt && tt.salesStartAt > now) throw new ConflictException('Registration has not opened yet');
    if (tt.salesEndAt && tt.salesEndAt < now) throw new ConflictException('Registration has closed');
    // A table is sold whole, place by place chosen on the map; never by quantity
    if (tt.unit === 'TABLE') throw new BadRequestException({ message: 'Tables are bought by choosing them on the seat map', reasonCode: 'TABLE_NEEDS_SEATS' });
    if (tt.priceMmk > 0n) throw new BadRequestException('Paid tickets are not available yet');
    if (quantity > tt.maxPerOrder) throw new BadRequestException(`At most ${tt.maxPerOrder} per person`);
    // Seated types are sold seat by seat through checkout (their quota is recounted from event_seats)
    if (await this.prisma.eventSeat.findFirst({ where: { eventId, ticketTypeId }, select: { id: true } })) throw new BadRequestException('Seated tickets are bought by choosing seats');

    const result = await this.prisma.$transaction(async (tx) => {
      // Seated event: share-lock the event row so seat assignments can't change during this registration
      if (e.seatMapVersionId) await shareLockEvent(tx, eventId);
      // Guest tickets and direct sales do not count toward the per-person limit (decision 11)
      // A place sent to a guest still counts for its host, never for the guest (counted owner)
      const already = await tx.ticket.count({ where: { ...countedFor(userId), ticketTypeId, isComplimentary: false, order: { channel: { not: 'DIRECT' } } } });
      if (already + quantity > tt.maxPerOrder) {
        throw new ConflictException(`You already hold ${already} ticket(s); the limit is ${tt.maxPerOrder} per person`);
      }
      const reserved = await tx.$executeRaw`
        UPDATE ticket_types SET sold = sold + ${quantity}
        WHERE id = ${ticketTypeId}::uuid AND sold + held + offered + ${quantity} <= quota`;
      if (reserved !== 1) throw new ConflictException('Not enough tickets left');
      // Checked again with the counter row locked (see PaymentsService.createOrder)
      if (await tx.eventSeat.findFirst({ where: { eventId, ticketTypeId }, select: { id: true } })) throw new BadRequestException('Seated tickets are bought by choosing seats');

      const order = await tx.order.create({
        data: {
          userId,
          eventId,
          status: 'CONFIRMED',
          subtotalMmk: 0n,
          totalMmk: 0n,
          listNoticeShown,
          items: { create: { ticketTypeId, quantity, unitPriceMmk: 0n } },
        },
      });
      await tx.ticket.createMany({
        data: Array.from({ length: quantity }, () => ({ orderId: order.id, ticketTypeId, holderUserId: userId })),
      });
      // The person's own registration: listed when the event lists attendees by default and said so first
      const listed = await listByDefaultIfDue(tx, order.id);
      const tickets = await tx.ticket.findMany({ where: { orderId: order.id }, select: { id: true } });
      return { orderId: order.id, ticketIds: tickets.map((t) => t.id), listed };
    });
    void this.notify.ticketConfirmed(result.orderId, result.listed);
    void this.notify.checkSales(eventId, false);
    return { orderId: result.orderId, ticketIds: result.ticketIds };
  }

  async myTickets(userId: string) {
    const rows = await this.prisma.ticket.findMany({
      where: { holderUserId: userId },
      orderBy: { createdAt: 'desc' },
      include: {
        host: { select: { displayName: true, phone: true } },
        order: { select: { userId: true, totalMmk: true, channel: true, items: { select: { ticketTypeId: true, unitPriceMmk: true, seatKeys: true } } } },
        ticketType: {
          include: { event: { include: { venue: true, organization: { select: { name: true } } } } },
        },
      },
    });
    // Latest counted check-in per ticket, one query for all of the user's tickets
    const scans = rows.length
      ? await this.prisma.checkin.findMany({
          where: { ticketId: { in: rows.map((t) => t.id) }, isDuplicate: false, undoneAt: null },
          select: { ticketId: true, scannedAt: true },
        })
      : [];
    const checkedInAt = new Map<string, Date>();
    for (const c of scans) {
      const cur = checkedInAt.get(c.ticketId);
      if (!cur || c.scannedAt > cur) checkedInAt.set(c.ticketId, c.scannedAt);
    }
    // Groups only for events with the conference guide on (two queries for all of the user's tickets)
    const guided = rows.filter((t) => t.ticketType.event.conferenceGuide);
    const groups = await effectiveGroups(this.prisma, guided);
    // Places at a whole table (a TABLE type sold with seats): the table price is the table's, never one place's
    const atTable = rows.filter((t) => t.ticketType.unit === 'TABLE' && t.seatKey && !t.isComplimentary);
    // A direct sale's tickets show no price (what the organizer typed is not the ticket's price)
    const wholeTables = new Map<string, { key: string; label: string; labelMy: string; places: number; priceMmk: number | null }>();
    if (atTable.length) {
      const seats = await this.prisma.eventSeat.findMany({ where: { ticketId: { in: atTable.map((t) => t.id) } }, select: { ticketId: true, sectionKey: true, rowLabel: true } });
      const seatOf = new Map(seats.map((x) => [x.ticketId, x]));
      const seating = this.moduleRef.get(EventSeatsService, { strict: false });
      const byEvent = new Map<string, Map<string, TableInfo>>();
      for (const t of atTable) {
        const eventId = t.ticketType.eventId;
        if (!byEvent.has(eventId)) byEvent.set(eventId, await seating.tablesOfEvent(eventId));
        const s = seatOf.get(t.id);
        const key = s ? tableKeyOf(s) : tableKeyOfSeatKey(t.seatKey!);
        const line = t.order.items.find((i) => i.ticketTypeId === t.ticketTypeId && i.seatKeys.includes(t.seatKey!)) ?? t.order.items.find((i) => i.ticketTypeId === t.ticketTypeId);
        // Without the table in the layout: its places on the order line, as the order view counts them
        const info = byEvent.get(eventId)!.get(key) ?? { key, label: key, labelMy: key, places: (line?.seatKeys ?? []).filter((k) => tableKeyOfSeatKey(k) === key).length || 1 };
        wholeTables.set(t.id, { ...info, // The table's price is the buyer's: nobody who received the place (hosted, given away, passed on) sees it
        priceMmk: t.order.channel === 'DIRECT' || t.holderUserId !== t.order.userId ? null : mmk(line?.unitPriceMmk ?? 0n) });
      }
    }
    return rows.map((t) => {
      const e = t.ticketType.event;
      const wholeTable = wholeTables.get(t.id);
      const direct = t.order.channel === 'DIRECT';
      // A place sent by a host: what the host paid is theirs, never shown to the guest
      const hosted = t.hostUserId !== null;
      return {
        id: t.id,
        status: t.status,
        createdAt: t.createdAt,
        checkedInAt: checkedInAt.get(t.id) ?? null,
        seatKey: t.seatKey,
        seatLabel: t.seatLabel,
        seatLabelMy: t.seatLabelMy,
        isComplimentary: t.isComplimentary,
        compLabel: t.compLabel,
        ticketType: {
          id: t.ticketTypeId,
          name: t.ticketType.name,
          nameMy: t.ticketType.nameMy,
          // Older apps read this as the place's own price: 0 for a place at a whole table (its price is the table's)
          priceMmk: t.isComplimentary || wholeTable || direct || hosted ? 0 : mmk(t.order.items.find((i) => i.ticketTypeId === t.ticketTypeId)?.unitPriceMmk ?? 0n),
        },
        ...(wholeTable ? { wholeTable } : {}),
        ...(direct ? { directSale: true as const } : {}),
        event: {
          id: e.id,
          slug: e.slug,
          title: e.title,
          titleMy: e.titleMy,
          status: e.status,
          startsAt: e.startsAt,
          endsAt: e.endsAt,
          coverImageUrl: this.media.url(e.coverImageUrl),
          venue: e.venue,
          organization: e.organization.name,
        },
        qr: t.status === 'VALID' ? this.tokens.sign({ tid: t.id, eid: e.id, tt: t.ticketTypeId, v: t.qrVersion }) : null,
        canCancel: TicketsService.cancelBlock(t, t.order, e, t.ticketType.unit) === null,
        // A place held from a host is the host's to pass on (take back, send on, give away), never its guest's
        canTransfer: t.status === 'VALID' && t.hostUserId === null && TicketsService.transferBlock(t, e) === null,
        groups: groups.get(t.id) ?? [],
        // Only a place sent by a host has this key; the guest sees the host's name (else the masked number)
        ...(t.host ? { host: { name: t.host.displayName || maskPhone(t.host.phone) || '' } } : {}),
      };
    });
  }

  /**
   * The guest's app showed the ticket screen of a place sent to them: mark it opened, once (a conditional update, so
   * a second call keeps the first time). 204 for any ticket the caller holds, also when nothing changed; 404 for
   * anyone else's (a host does not mark their guest's ticket opened).
   */
  async opened(userId: string, ticketId: string): Promise<void> {
    const t = await this.prisma.ticket.findFirst({ where: { id: ticketId, holderUserId: userId }, select: { id: true } });
    if (!t) throw new NotFoundException('Ticket not found');
    await this.prisma.ticket.updateMany({ where: { id: ticketId, holderUserId: userId, hostUserId: { not: null }, status: 'VALID', openedAt: null }, data: { openedAt: new Date() } });
  }

  static readonly MAX_TRANSFERS = 3;

  /** The refusal of a ticket held from a host, on the ordinary transfer and cancel routes. */
  private static hostedPlace(route: 'transfer' | 'cancel') {
    const message = route === 'cancel' ? 'This place was sent to you by a host. Only they can take it back.' : "This place was sent to you by a host. You can't pass it on.";
    return new ConflictException({ message, reasonCode: 'HOSTED_PLACE' });
  }

  /**
   * Why a VALID ticket cannot be passed on today (null = it can), in `transfer`'s order: a guest ticket, the
   * organizer's switch, the event's state, the cut-off before the start, three passes used. Shared by `myTickets`
   * (canTransfer) and giving a sent place away fully; `transfer` keeps its own messages.
   */
  static transferBlock(
    t: { isComplimentary: boolean; transferCount: number },
    e: { transfersEnabled: boolean; status: string; startsAt: Date; transferCutoffHours: number },
  ): { reasonCode: 'GUEST_TICKET' | 'TRANSFERS_OFF' | 'EVENT_ENDED' | 'TRANSFER_CUTOFF' | 'TRANSFER_LIMIT'; message: string } | null {
    if (t.isComplimentary) return { reasonCode: 'GUEST_TICKET', message: "Guest tickets can't be passed on" };
    if (!e.transfersEnabled) return { reasonCode: 'TRANSFERS_OFF', message: 'The organizer does not allow ticket transfers for this event' };
    if (['CANCELLED', 'COMPLETED'].includes(e.status)) return { reasonCode: 'EVENT_ENDED', message: 'This event is no longer running' };
    if (Date.now() >= e.startsAt.getTime() - e.transferCutoffHours * 3600e3) return { reasonCode: 'TRANSFER_CUTOFF', message: 'Passing on is closed for this event' };
    if (t.transferCount >= TicketsService.MAX_TRANSFERS) return { reasonCode: 'TRANSFER_LIMIT', message: `A ticket can be passed on at most ${TicketsService.MAX_TRANSFERS} times` };
    return null;
  }

  /**
   * Why an attendee cannot cancel this ticket (null = allowed): not held from a host, free, own, valid, not a guest ticket, not from a direct
   * sale (whatever its amount, 0 Ks included), not a place at a whole table (`unit`: its type, which a sold seat keeps),
   * before the event starts.
   */
  private static cancelBlock(
    t: { status: string; isComplimentary: boolean; hostUserId: string | null },
    o: { totalMmk: bigint; channel: string },
    e: { startsAt: Date },
    unit: 'SEAT' | 'TABLE',
  ): string | null {
    if (t.hostUserId) return 'This place was sent to you by its host; only the host can pass it on';
    if (t.isComplimentary || o.channel === 'COMP') return "Guest tickets can't be cancelled by the holder";
    if (o.channel === 'DIRECT') return "Tickets bought from the organizer can't be cancelled here; contact the organizer";
    if (unit === 'TABLE') return "A place at a whole table can't be cancelled on its own";
    if (o.totalMmk !== 0n) return 'Paid tickets cannot be cancelled here; contact the organizer for a refund';
    if (t.status !== 'VALID') return t.status === 'CHECKED_IN' ? 'This ticket has already been used' : 'This ticket is no longer valid';
    if (Date.now() >= e.startsAt.getTime()) return 'The event has already started';
    return null;
  }

  /**
   * Attendee gives back a free ticket before the event starts. A checkout-like path: shares the event row lock
   * with other checkouts and uses conditional updates, so a concurrent check-in, transfer or second cancel can't
   * double-release. Seated: the seat goes back on sale and the type is recounted; unseated: sold -= 1.
   */
  async cancel(userId: string, ticketId: string) {
    const t = await this.prisma.ticket.findUnique({ where: { id: ticketId }, include: { order: { select: { id: true, totalMmk: true, channel: true, promoCodeId: true } }, ticketType: { include: { event: true } } } });
    if (!t || t.holderUserId !== userId) throw new NotFoundException('Ticket not found');
    if (t.hostUserId) throw TicketsService.hostedPlace('cancel');
    const e = t.ticketType.event;
    const why = TicketsService.cancelBlock(t, t.order, e, t.ticketType.unit);
    if (why) throw new ConflictException(why);
    await this.prisma.$transaction(async (tx) => {
      await shareLockEvent(tx, e.id);
      const n = await tx.ticket.updateMany({
        where: { id: ticketId, holderUserId: userId, hostUserId: null, status: 'VALID', isComplimentary: false },
        data: { status: 'VOID', qrVersion: { increment: 1 } },
      });
      if (n.count !== 1) throw new ConflictException('This ticket changed meanwhile; please refresh');
      // One place never leaves a whole table on its own (the type check above already refuses it; this is the rule)
      if (t.seatKey) await assertWholeTables(tx, e.id, [t.seatKey]);
      // Lock order as in checkout: standing ticket_types row, then the promo code (its use may be given back
      // below), then seats and the seated counter rows
      if (!t.seatKey) {
        await tx.$executeRaw`UPDATE ticket_types SET sold = GREATEST(sold - 1, 0) WHERE id = ${t.ticketTypeId}::uuid`;
        await reserveFreed(tx, t.ticketTypeId, 1); // people waiting get it first (row still locked)
      }
      if (t.order.promoCodeId) await tx.$queryRaw`SELECT id FROM promo_codes WHERE id = ${t.order.promoCodeId}::uuid FOR UPDATE`;
      if (t.seatKey) {
        // Back on sale under the current rules (another type, or UNSOLD, if they changed since the sale)
        const back = await returnSeatsToSale(tx, Prisma.sql`ticket_id = ${ticketId}::uuid AND status = 'SOLD'`);
        await this.moduleRef.get(EventSeatsService, { strict: false }).recountTicketTypes(tx, e.id, back.typeIds, [...new Set([t.ticketTypeId, ...back.typeIds])]);
      }
      // Serialise cancels within one order so the last one to commit sees every VOID and cancels the order
      await tx.$queryRaw`SELECT id FROM orders WHERE id = ${t.orderId}::uuid FOR UPDATE`;
      if ((await tx.ticket.count({ where: { orderId: t.orderId, status: { not: 'VOID' } } })) === 0) {
        const closed = await tx.order.updateMany({ where: { id: t.orderId, status: { in: ['PAID', 'CONFIRMED'] } }, data: { status: 'CANCELLED' } });
        // A fully cancelled free order gives its promo use back (once: only the call that flipped the status)
        if (closed.count === 1 && t.order.promoCodeId) {
          await tx.$executeRaw`UPDATE promo_codes SET used = GREATEST(used - 1, 0) WHERE id = ${t.order.promoCodeId}::uuid`;
        }
      }
    }, t.seatKey || e.seatMapVersionId ? SEATED_TX : undefined);
    return { ok: true };
  }

  /**
   * Gives a ticket to another phone number. The old QR stops working (qrVersion bump); the recipient sees the ticket
   * after signing in with that number (an account is created for it if needed) and gets a notification.
   */
  async transfer(userId: string, ticketId: string, rawPhone: string) {
    const phone = normalizeMyanmarPhone(rawPhone);
    if (!phone) throw new BadRequestException('Enter a valid Myanmar mobile number');
    const t = await this.prisma.ticket.findUnique({
      where: { id: ticketId },
      include: { ticketType: { include: { event: true } }, holder: { select: { phone: true, displayName: true } } },
    });
    if (!t || t.holderUserId !== userId) throw new NotFoundException('Ticket not found');
    if (t.hostUserId) throw TicketsService.hostedPlace('transfer');
    const e = t.ticketType.event;
    if (t.isComplimentary) throw new ConflictException("Guest tickets can't be transferred");
    if (t.status !== 'VALID') throw new ConflictException(t.status === 'CHECKED_IN' ? 'This ticket has already been used' : 'This ticket can no longer be transferred');
    if (!e.transfersEnabled) throw new ForbiddenException('The organizer does not allow ticket transfers for this event');
    if (['CANCELLED', 'COMPLETED'].includes(e.status)) throw new ConflictException('This event is no longer running');
    if (Date.now() > e.startsAt.getTime() - e.transferCutoffHours * 3600e3) {
      throw new ConflictException(e.transferCutoffHours ? `Transfers close ${e.transferCutoffHours} hour(s) before the event starts` : 'Transfers are closed for this event');
    }
    if (t.transferCount >= TicketsService.MAX_TRANSFERS) throw new ConflictException(`A ticket can be transferred at most ${TicketsService.MAX_TRANSFERS} times`);
    if (t.holder.phone === phone) throw new BadRequestException('This ticket is already yours');

    const to = await upsertUserByPhone(this.prisma, phone);
    await this.prisma.$transaction(async (tx) => {
      // Conditional update: a concurrent check-in or second transfer can't slip through
      const n = await tx.ticket.updateMany({
        where: { id: ticketId, holderUserId: userId, hostUserId: null, status: 'VALID', transferCount: { lt: TicketsService.MAX_TRANSFERS } },
        data: { holderUserId: to.id, qrVersion: { increment: 1 }, transferCount: { increment: 1 }, groupsOverridden: false },
      });
      if (n.count !== 1) throw new ConflictException('This ticket changed meanwhile; please refresh');
      // The new holder starts on the ticket type's groups
      await tx.ticketGroup.deleteMany({ where: { ticketId } });
      await tx.ticketTransfer.create({ data: { ticketId, fromUserId: userId, toUserId: to.id } });
    });
    const from = t.holder.displayName || `${t.holder.phone?.slice(0, 6)}•••`;
    void this.notify.toUsers([to.id], {
      kind: 'ticket_received',
      title: 'You received a ticket',
      titleMy: 'လက်မှတ် လက်ခံရရှိပါသည်',
      body: `${from} sent you a ${t.ticketType.name} ticket for ${e.title}.`,
      bodyMy: `${from} က ${e.titleMy || e.title} အတွက် ${t.ticketType.nameMy || t.ticketType.name} လက်မှတ် ပေးပို့ထားပါသည်။`,
      link: '/tickets',
      eventId: e.id,
    });
    return { ok: true, to: `${phone.slice(0, 6)}•••${phone.slice(-3)}` };
  }

  async myTicket(userId: string, ticketId: string) {
    const all = await this.myTickets(userId);
    const t = all.find((x) => x.id === ticketId);
    if (!t) throw new NotFoundException('Ticket not found');
    return t;
  }
}
