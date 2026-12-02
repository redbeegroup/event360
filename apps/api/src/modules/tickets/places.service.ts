import { BadRequestException, ConflictException, HttpException, HttpStatus, Injectable, NotFoundException } from '@nestjs/common';
import type { Event, Prisma, Ticket } from '@prisma/client';
import { lockUserByPhone, normalizeMyanmarPhone, toLatinDigits } from '../auth/phone';
import { countToday } from '../community/daily-limit';
import { NotifyService } from '../notifications/notify.service';
import { PrismaService } from '../prisma/prisma.service';
import { SEATED_TX, shareLockEvent } from '../seating/seat-claims';
import { changeHands, DAILY_PLACES_SENT, placeChanged, PlaceRead } from './hosting';
import { SendPlacesDto, SendPlaceToDto } from './places.dto';
import { TicketsService } from './tickets.service';

type Tx = Prisma.TransactionClient;
type EventState = Pick<Event, 'status' | 'startsAt' | 'endsAt' | 'transfersEnabled' | 'transferCutoffHours'>;
type Loaded = Ticket & { ticketType: { eventId: string; event: Event } };

const notFound = () => new NotFoundException({ message: 'Place not found', reasonCode: 'PLACE_NOT_FOUND' });
const notSendable = () => new ConflictException({ message: 'This place cannot be sent', reasonCode: 'PLACE_NOT_SENDABLE' });
const eventEnded = () => new ConflictException({ message: 'This event is no longer running', reasonCode: 'EVENT_ENDED' });
const checkedIn = () => new ConflictException({ message: 'This guest has already checked in', reasonCode: 'ALREADY_CHECKED_IN' });
const ended = (e: Pick<Event, 'status' | 'endsAt'>) => e.status === 'CANCELLED' || e.status === 'COMPLETED' || e.endsAt <= new Date();
const readOf = (t: Loaded): PlaceRead => ({ id: t.id, eventId: t.ticketType.eventId, holderUserId: t.holderUserId, hostUserId: t.hostUserId, qrVersion: t.qrVersion });

/**
 * Sharing a table's tickets: the person who holds places outright (the host) sends them to guests by phone number
 * and stays in charge — takes a place back or sends it to someone else until its guest is checked in, or gives it
 * away fully. Every change of hands is `changeHands` (a conditional update on what was read), inside one
 * transaction per request: a refund, a removal, a door scan or another request that lands first makes the whole
 * request fail with a plain reason code and change nothing.
 *
 * Lock order (as checkout, direct sales and guest tickets: person, then event): every person of the request — the
 * caller and the guests, accounts made for new numbers — in phone order (`lockUserByPhone`, one stable order for
 * every request, so two hosts sending to each other cannot deadlock), then the event row FOR SHARE, then the
 * places' PAID order rows FOR SHARE in id order (a refund takes its order row before its tickets, all in one
 * statement: holding the order first means the two queue instead of deadlocking on the tickets), then the tickets
 * in id order by their conditional updates. The answer never says whether a number had an account.
 */
@Injectable()
export class PlacesService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly notify: NotifyService,
  ) {}

  /** Latin or Myanmar digits, normalised; 400 INVALID_PHONE. */
  private static phone(raw: string): string {
    const p = normalizeMyanmarPhone(toLatinDigits(raw));
    if (!p) throw new BadRequestException({ message: 'Enter a valid Myanmar mobile number', reasonCode: 'INVALID_PHONE' });
    return p;
  }

  private static typedName(raw?: string): string | null {
    return raw?.trim() || null;
  }

  private async callerPhone(userId: string): Promise<string | null> {
    return (await this.prisma.user.findUnique({ where: { id: userId }, select: { phone: true } }))?.phone ?? null;
  }

  private static notOwn(phones: string[], own: string | null) {
    if (own && phones.includes(own)) throw new BadRequestException({ message: "You can't send a place to your own number", reasonCode: 'OWN_NUMBER' });
  }

  /** A place the caller hosts at this event (404 PLACE_NOT_FOUND otherwise). */
  private async hosted(userId: string, eventId: string, ticketId: string): Promise<Loaded> {
    const t = await this.prisma.ticket.findFirst({ where: { id: ticketId, hostUserId: userId, ticketType: { eventId } }, include: { ticketType: { select: { eventId: true, event: true } } } });
    if (!t) throw notFound();
    if (t.status === 'CHECKED_IN') throw checkedIn();
    if (t.status !== 'VALID') throw placeChanged();
    return t;
  }

  /**
   * The lock order up to the tickets: the caller and every number of the request (accounts made inside this
   * transaction, so a refused request leaves none behind), in phone order; the event, read again under its lock;
   * the places' paid orders (only a PAID order can be refunded; a free order's cancel never meets a PAID one).
   * Returns each number's account and the event.
   */
  private async lock(tx: Tx, callerId: string, callerPhone: string | null, phones: string[], eventId: string, orderIds: string[]) {
    // A caller without a number is never anyone's guest, so nobody else locks their row after a guest's
    if (!callerPhone) await tx.$queryRaw`SELECT id FROM users WHERE id = ${callerId}::uuid FOR NO KEY UPDATE`;
    const ids = new Map<string, string>();
    for (const p of [...new Set([...phones, ...(callerPhone ? [callerPhone] : [])])].sort()) ids.set(p, await lockUserByPhone(tx, p));
    await shareLockEvent(tx, eventId);
    const event: EventState = await tx.event.findUniqueOrThrow({
      where: { id: eventId },
      select: { status: true, startsAt: true, endsAt: true, transfersEnabled: true, transferCutoffHours: true },
    });
    const orders = [...new Set(orderIds)].sort();
    await tx.$queryRaw`SELECT id FROM orders WHERE id = ANY(${orders}::uuid[]) AND status = 'PAID' ORDER BY id FOR SHARE`;
    return { ids, event };
  }

  /** Places sent today, across events; refused (and rolled back with the request) past the daily cap. */
  private static async countSent(tx: Tx, userId: string, n: number) {
    if ((await countToday(tx, `places_sent:all:${userId}`, n)) > DAILY_PLACES_SENT) {
      throw new HttpException({ message: `At most ${DAILY_PLACES_SENT} places can be sent in a day`, reasonCode: 'DAILY_PLACES_LIMIT' }, HttpStatus.TOO_MANY_REQUESTS);
    }
  }

  /** The send half: guest holds it, caller hosts it; QR version and passes untouched, organizer's groups reset. */
  private static async sendOne(tx: Tx, callerId: string, read: PlaceRead, guestId: string, name: string | null, now: Date) {
    await changeHands(tx, read, { holderUserId: guestId, hostUserId: callerId, shareName: name, sharedAt: now, openedAt: null, groupsOverridden: false });
    // The guest starts on the ticket type's groups, as with passing on
    await tx.ticketGroup.deleteMany({ where: { ticketId: read.id } });
    await tx.ticketTransfer.create({ data: { ticketId: read.id, fromUserId: callerId, toUserId: guestId, kind: 'SHARE' } });
  }

  /** On a miss for a place the guest holds: a check-in got there first, or something else changed it. */
  private static whyMissed(tx: Tx, ticketId: string) {
    return async () => ((await tx.ticket.findUnique({ where: { id: ticketId }, select: { status: true } }))?.status === 'CHECKED_IN' ? checkedIn() : placeChanged());
  }

  /** The take-back half: back with the host outright, the guest's code stops (QR + 1); groups stay. */
  private static async takeBackOne(tx: Tx, read: PlaceRead): Promise<PlaceRead> {
    const hostId = read.hostUserId!;
    const back = await changeHands(tx, read, { holderUserId: hostId, hostUserId: null, shareName: null, sharedAt: null, openedAt: null, bumpQr: true }, PlacesService.whyMissed(tx, read.id));
    await tx.ticketTransfer.create({ data: { ticketId: read.id, fromUserId: read.holderUserId, toUserId: hostId, kind: 'TAKE_BACK' } });
    return back;
  }

  /**
   * Texts to guests without the app, when the host asks (Task 5). Returns the ticket ids a text was asked for;
   * nothing yet.
   */
  async askTexts(tx: Tx, userId: string, ticketIds: string[], alsoText: boolean): Promise<string[]> {
    void tx;
    void userId;
    void ticketIds;
    void alsoText;
    return [];
  }

  /** Sends up to 24 places, all or nothing. Every check runs before anything is written. */
  async send(userId: string, eventId: string, dto: SendPlacesDto): Promise<{ ok: true; places: number }> {
    const wanted = dto.places.map((p) => ({ ticketId: p.ticketId, phone: PlacesService.phone(p.phone), name: PlacesService.typedName(p.name) }));
    const own = await this.callerPhone(userId);
    PlacesService.notOwn(
      wanted.map((p) => p.phone),
      own,
    );
    if (new Set(wanted.map((p) => p.ticketId)).size !== wanted.length) {
      throw new BadRequestException({ message: 'A place is named twice', reasonCode: 'DUPLICATE_PLACE' });
    }
    const rows: Loaded[] = await this.prisma.ticket.findMany({
      where: { id: { in: wanted.map((p) => p.ticketId) }, ticketType: { eventId }, OR: [{ holderUserId: userId }, { hostUserId: userId }] },
      include: { ticketType: { select: { eventId: true, event: true } } },
    });
    if (rows.length !== wanted.length) throw notFound();
    if (ended(rows[0].ticketType.event)) throw eventEnded();
    if (rows.some((t) => t.status !== 'VALID' || t.holderUserId !== userId || t.hostUserId !== null)) throw notSendable();
    const readById = new Map(rows.map((t) => [t.id, readOf(t)]));

    const guests = await this.prisma.$transaction(async (tx) => {
      const { ids, event } = await this.lock(
        tx,
        userId,
        own,
        wanted.map((p) => p.phone),
        eventId,
        rows.map((t) => t.orderId),
      );
      if (ended(event)) throw eventEnded();
      await PlacesService.countSent(tx, userId, wanted.length);
      const now = new Date();
      for (const p of [...wanted].sort((a, b) => (a.ticketId < b.ticketId ? -1 : 1))) {
        await PlacesService.sendOne(tx, userId, readById.get(p.ticketId)!, ids.get(p.phone)!, p.name, now);
      }
      await this.askTexts(
        tx,
        userId,
        wanted.map((p) => p.ticketId),
        !!dto.alsoText,
      );
      return [...new Set(wanted.map((p) => ids.get(p.phone)!))];
    }, SEATED_TX);
    void this.notify.placeReceived(guests, userId, eventId);
    return { ok: true, places: wanted.length };
  }

  /** Takes a sent place back until its guest is checked in; the guest's code stops working. */
  async takeBack(userId: string, eventId: string, ticketId: string): Promise<{ ok: true }> {
    const t = await this.hosted(userId, eventId, ticketId);
    const own = await this.callerPhone(userId);
    await this.prisma.$transaction(async (tx) => {
      await this.lock(tx, userId, own, [], eventId, [t.orderId]);
      await PlacesService.takeBackOne(tx, readOf(t));
    }, SEATED_TX);
    void this.notify.placeTakenBack([t.holderUserId], userId, eventId);
    return { ok: true };
  }

  /** Take-back and send of one place in one transaction: one place counted today, the QR version moves once. */
  async sendTo(userId: string, eventId: string, ticketId: string, dto: SendPlaceToDto): Promise<{ ok: true }> {
    const phone = PlacesService.phone(dto.phone);
    const own = await this.callerPhone(userId);
    PlacesService.notOwn([phone], own);
    const t = await this.hosted(userId, eventId, ticketId);
    if (ended(t.ticketType.event)) throw eventEnded();
    const newGuest = await this.prisma.$transaction(async (tx) => {
      const { ids, event } = await this.lock(tx, userId, own, [phone], eventId, [t.orderId]);
      if (ended(event)) throw eventEnded();
      await PlacesService.countSent(tx, userId, 1);
      const back = await PlacesService.takeBackOne(tx, readOf(t));
      const guestId = ids.get(phone)!;
      await PlacesService.sendOne(tx, userId, back, guestId, PlacesService.typedName(dto.name), new Date());
      await this.askTexts(tx, userId, [ticketId], !!dto.alsoText);
      return guestId;
    }, SEATED_TX);
    if (newGuest !== t.holderUserId) void this.notify.placeTakenBack([t.holderUserId], userId, eventId);
    void this.notify.placeReceived([newGuest], userId, eventId);
    return { ok: true };
  }

  /** Gives a sent place away fully, under today's passing-on rules: it becomes the guest's outright, same code. */
  async release(userId: string, eventId: string, ticketId: string): Promise<{ ok: true }> {
    const refuse = (b: { reasonCode: string; message: string } | null) => {
      if (b) throw new ConflictException({ message: b.message, reasonCode: b.reasonCode });
    };
    const t = await this.hosted(userId, eventId, ticketId);
    refuse(TicketsService.transferBlock(t, t.ticketType.event));
    const own = await this.callerPhone(userId);
    await this.prisma.$transaction(async (tx) => {
      const { event } = await this.lock(tx, userId, own, [], eventId, [t.orderId]);
      refuse(TicketsService.transferBlock(t, event));
      await changeHands(tx, readOf(t), { hostUserId: null, shareName: null, sharedAt: null, openedAt: null, countPass: true }, PlacesService.whyMissed(tx, t.id));
      await tx.ticketTransfer.create({ data: { ticketId: t.id, fromUserId: userId, toUserId: t.holderUserId, kind: 'RELEASE' } });
    }, SEATED_TX);
    void this.notify.placeReleased(t.holderUserId, userId, eventId);
    return { ok: true };
  }
}
