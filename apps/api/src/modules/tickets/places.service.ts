import { BadRequestException, ConflictException, HttpException, HttpStatus, Injectable, NotFoundException } from '@nestjs/common';
import { ModuleRef } from '@nestjs/core';
import type { Event, Prisma, Ticket } from '@prisma/client';
import { lockUserByPhone, normalizeMyanmarPhone, toLatinDigits } from '../auth/phone';
import { countSoFar, countToday } from '../community/daily-limit';
import { assertPlainText, isPhoneLike } from '../community/names';
import { NotifyService } from '../notifications/notify.service';
import { DEFAULT_SHARE_PLACE_TEXTS, MAX_SHARE_PLACE_TEXTS } from '../notifications/settings.service';
import { SmsService } from '../notifications/sms.service';
import { maskPhone } from '../../common/util';
import { MediaService } from '../media/media.module';
import { EventSeatsService } from '../seating/event-seats.service';
import type { TableOutline } from '../seating/layout';
import { tableKeyOfSeatKey } from '../seating/tables';
import { PrismaService } from '../prisma/prisma.service';
import { endPlaybackWithoutTicket } from '../streaming/entitlement';
import { SEATED_TX, shareLockEvent } from '../seating/seat-claims';
import { changeHands, changesCloseAt, changesClosed, changesClosedError, countedFor, DAILY_PLACE_CHANGES, DAILY_PLACE_TEXTS, DAILY_PLACES_SENT, DAILY_TEXTS_PER_NUMBER, placeChanged, PlaceTextAsk, PlaceRead, placeState, PlaceState } from './hosting';
import { SendPlacesDto, SendPlaceToDto } from './places.dto';
import { TicketsService } from './tickets.service';

type Tx = Prisma.TransactionClient;
type EventState = Pick<Event, 'status' | 'startsAt' | 'endsAt' | 'transfersEnabled' | 'transferCutoffHours' | 'placeChangesCloseHours'>;
type Loaded = Ticket & { ticketType: { eventId: string; event: Event } };

const notFound = () => new NotFoundException({ message: 'Place not found', reasonCode: 'PLACE_NOT_FOUND' });
const notSendable = () => new ConflictException({ message: 'This place cannot be sent', reasonCode: 'PLACE_NOT_SENDABLE' });
const eventEnded = () => new ConflictException({ message: 'This event is no longer running', reasonCode: 'EVENT_ENDED' });
const checkedIn = () => new ConflictException({ message: 'This guest has already checked in', reasonCode: 'ALREADY_CHECKED_IN' });
const ended = (e: Pick<Event, 'status' | 'endsAt'>) => e.status === 'CANCELLED' || e.status === 'COMPLETED' || e.endsAt <= new Date();
const naturalCompare = (a: string, b: string) => a.localeCompare(b, 'en', { numeric: true });
const readOf = (t: Loaded): PlaceRead => ({ id: t.id, eventId: t.ticketType.eventId, holderUserId: t.holderUserId, hostUserId: t.hostUserId, qrVersion: t.qrVersion });

export interface PlaceView {
  ticketId: string;
  seatLabel: string | null;
  seatLabelMy: string | null;
  tableKey?: string;
  place?: number;
  ticketType: { id: string; name: string; nameMy: string | null };
  state: PlaceState;
  /** The name the host typed, never the guest's profile name. */
  name: string | null;
  /** The guest's number, masked (`0912•••123`). */
  phone: string | null;
  canSend: boolean;
  canTakeBack: boolean;
  /** Only when the event has a cut-off for changes: a host may still rename a sent place that can no longer be taken back. */
  canRename?: boolean;
  /** Only when the event has a cut-off: why a place that could be taken back cannot be. */
  takeBackBlock?: 'PLACE_CHANGES_CLOSED' | null;
  canRelease: boolean;
  releaseBlock: string | null;
  textsLeft: number;
  isComplimentary: boolean;
}
export interface PlacesView {
  event: { id: string; slug: string; title: string; titleMy: string | null; startsAt: Date; endsAt: Date; status: string };
  /** Only when the organizer set a cut-off: when taking back and sending to someone else close. */
  changesCloseAt?: Date;
  places: PlaceView[];
  tables: TableOutline[];
  textsPerPlace: number;
  textsLeftToday: number;
}
export interface PlacesEvent {
  eventId: string;
  slug: string;
  title: string;
  titleMy: string | null;
  startsAt: Date;
  endsAt: Date;
  status: string;
  coverImageUrl: string | null;
  places: number;
  sent: number;
}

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
    private readonly media: MediaService,
    private readonly moduleRef: ModuleRef,
    private readonly sms: SmsService,
  ) {}

  /** Latin or Myanmar digits, normalised; 400 INVALID_PHONE. */
  private static phone(raw: string): string {
    const p = normalizeMyanmarPhone(toLatinDigits(raw));
    if (!p) throw new BadRequestException({ message: 'Enter a valid Myanmar mobile number', reasonCode: 'INVALID_PHONE' });
    return p;
  }

  /**
   * The name a host types for a guest: trimmed, empty = none. It is shown to door staff and the organizer as typed, so
   * it must be plain text and must not hold a phone number (400 NAME_LOOKS_LIKE_PHONE), as display names.
   */
  private static typedName(raw?: string): string | null {
    const v = raw?.trim() || null;
    if (v === null) return null;
    assertPlainText(v, 'Name');
    if (PlacesService.holdsPhone(v)) throw new BadRequestException({ message: "A guest's name can't be a phone number", reasonCode: 'NAME_LOOKS_LIKE_PHONE' });
    return v;
  }

  /** The whole name, or any part of it between letters, reads as a phone number ("Ko 09 7812 3456", Myanmar digits too). */
  private static holdsPhone(v: string): boolean {
    if (isPhoneLike(v)) return true;
    // Runs of digits with only separators between them, cut at letters (but the Myanmar letter wa, typed as a zero)
    return v.split(/(?:(?!\u101d)\p{L})+/u).some((part) => /\p{Nd}/u.test(part) && isPhoneLike(part));
  }

  private async callerPhone(userId: string): Promise<string | null> {
    return (await this.prisma.user.findUnique({ where: { id: userId }, select: { phone: true } }))?.phone ?? null;
  }

  private static notOwn(phones: string[], own: string | null) {
    if (own && phones.includes(own)) throw new BadRequestException({ message: "You can't send a place to your own number", reasonCode: 'OWN_NUMBER' });
  }

  /** A place the caller hosts at this event (404 PLACE_NOT_FOUND otherwise). */
  private async hosted(userId: string, eventId: string, ticketId: string, strict = false): Promise<Loaded> {
    const t = await this.prisma.ticket.findFirst({ where: { id: ticketId, hostUserId: userId, ticketType: { eventId } }, include: { ticketType: { select: { eventId: true, event: true } } } });
    if (!t) throw notFound();
    if (t.status === 'CHECKED_IN') throw checkedIn();
    if (t.status !== 'VALID') throw placeChanged();
    if (strict && (await PlacesService.everIn(this.prisma, ticketId))) throw checkedIn();
    return t;
  }

  /**
   * The guest was let in at the door at some point: any check-in row that is not a duplicate, an undone one too
   * (the guest was in the venue; the host does not get that place back).
   */
  private static async everIn(db: Pick<Tx, 'checkin'>, ticketId: string): Promise<boolean> {
    return (await db.checkin.count({ where: { ticketId, isDuplicate: false } })) > 0;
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
      select: { status: true, startsAt: true, endsAt: true, transfersEnabled: true, transferCutoffHours: true, placeChangesCloseHours: true },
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

  /** Take-backs and send-tos today, across events; refused (and rolled back with the request) past the daily cap. */
  private static async countChanges(tx: Tx, userId: string) {
    if ((await countToday(tx, `place_changes:all:${userId}`)) > DAILY_PLACE_CHANGES) {
      throw new HttpException({ message: `At most ${DAILY_PLACE_CHANGES} places can be taken back or sent on in a day`, reasonCode: 'DAILY_PLACES_LIMIT' }, HttpStatus.TOO_MANY_REQUESTS);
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
   * The host's "also text guests who don't have the app" (plan decision 12), inside the send / send-to transaction
   * after the places changed hands (so their rows are locked). Only when asked, texts are on (`textsPerPlace` > 0)
   * and the place has texts left: each such place is "asked" — its `shareSmsCount` goes up by one and it counts one
   * against the host's 30 a day — whether or not its guest turns out to need a text (one with the app's push gets
   * none). So the count, the place's texts left and today's texts left never tell the host who has the app; only
   * requested texts are counted, never sent ones. Past 30 a day: 429 DAILY_TEXTS_LIMIT and the whole request rolls
   * back.
   *
   * Each receiving number may be asked at most `DAILY_TEXTS_PER_NUMBER` texts a day across all hosts, counted here
   * once per guest per request (`place_texts_to:all:<guestId>`, also when the guest turns out to have push). A guest
   * past it is left out of the answer, nothing else changes: the host's counts and the place's texts left go up
   * exactly as for any ask, and the request answers the same.
   *
   * Returns the (place, guest) pairs to text after the commit (`NotifyService.placeTexts`), which texts a guest only
   * while they still hold that place.
   */
  async askTexts(tx: Tx, userId: string, wanted: PlaceTextAsk[], alsoText: boolean): Promise<PlaceTextAsk[]> {
    if (!alsoText || !wanted.length) return [];
    const perPlace = await this.textsPerPlace();
    if (!perPlace) return [];
    const open = new Set((await tx.ticket.findMany({ where: { id: { in: wanted.map((w) => w.ticketId) }, shareSmsCount: { lt: perPlace } }, select: { id: true } })).map((t) => t.id));
    const asked = wanted.filter((w) => open.has(w.ticketId)).sort((a, b) => (a.ticketId < b.ticketId ? -1 : 1));
    if (!asked.length) return [];
    if ((await countToday(tx, PlacesService.textsKey(userId), asked.length)) > DAILY_PLACE_TEXTS) {
      throw new HttpException({ message: `At most ${DAILY_PLACE_TEXTS} texts can be sent in a day`, reasonCode: 'DAILY_TEXTS_LIMIT' }, HttpStatus.TOO_MANY_REQUESTS);
    }
    await tx.ticket.updateMany({ where: { id: { in: asked.map((a) => a.ticketId) } }, data: { shareSmsCount: { increment: 1 } } });
    const allowed = new Set<string>();
    for (const g of [...new Set(asked.map((a) => a.guestId))].sort()) {
      if ((await countToday(tx, `place_texts_to:all:${g}`)) <= DAILY_TEXTS_PER_NUMBER) allowed.add(g);
    }
    return asked.filter((a) => allowed.has(a.guestId));
  }

  private static textsKey(userId: string) {
    return `place_texts:all:${userId}`;
  }

  /** Texts a host may ask for per place: the admin's setting (0–3), 0 while SMS is not configured and enabled. */
  async textsPerPlace(): Promise<number> {
    const c = await this.sms.settingsConfig();
    if (!c?.enabled) return 0;
    const n = c.sharePlaceTexts ?? DEFAULT_SHARE_PLACE_TEXTS;
    return Number.isInteger(n) ? Math.min(Math.max(n, 0), MAX_SHARE_PLACE_TEXTS) : DEFAULT_SHARE_PLACE_TEXTS;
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

    const { guests, texts } = await this.prisma.$transaction(async (tx) => {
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
      const texts = await this.askTexts(
        tx,
        userId,
        wanted.map((p) => ({ ticketId: p.ticketId, guestId: ids.get(p.phone)! })),
        !!dto.alsoText,
      );
      return { guests: [...new Set(wanted.map((p) => ids.get(p.phone)!))], texts };
    }, SEATED_TX);
    void this.notify.placeReceived(guests, userId, eventId);
    if (texts.length) void this.notify.placeTexts(texts);
    return { ok: true, places: wanted.length };
  }

  /** Takes a sent place back until its guest is checked in; the guest's code stops working. */
  async takeBack(userId: string, eventId: string, ticketId: string): Promise<{ ok: true }> {
    const t = await this.hosted(userId, eventId, ticketId, true);
    if (ended(t.ticketType.event)) throw eventEnded();
    if (changesClosed(t.ticketType.event)) throw changesClosedError();
    const own = await this.callerPhone(userId);
    await this.prisma.$transaction(async (tx) => {
      const { event } = await this.lock(tx, userId, own, [], eventId, [t.orderId]);
      if (ended(event)) throw eventEnded();
      if (await PlacesService.everIn(tx, ticketId)) throw checkedIn();
      if (changesClosed(event)) throw changesClosedError();
      await PlacesService.countChanges(tx, userId);
      await PlacesService.takeBackOne(tx, readOf(t));
    }, SEATED_TX);
    // The old guest stops watching the event's streams unless they still have a place there
    await endPlaybackWithoutTicket(this.prisma, eventId, [t.holderUserId]);
    void this.notify.placeTakenBack([t.holderUserId], userId, eventId);
    return { ok: true };
  }

  /** Take-back and send of one place in one transaction: one place counted today, the QR version moves once. */
  async sendTo(userId: string, eventId: string, ticketId: string, dto: SendPlaceToDto): Promise<{ ok: true }> {
    const phone = PlacesService.phone(dto.phone);
    const name = PlacesService.typedName(dto.name); // checked before anything is read
    const own = await this.callerPhone(userId);
    PlacesService.notOwn([phone], own);
    const t = await this.hosted(userId, eventId, ticketId, true);
    if (ended(t.ticketType.event)) throw eventEnded();
    const holder = await this.prisma.user.findUnique({ where: { id: t.holderUserId }, select: { phone: true } });
    // A rename is decided before the cut-off: it changes nothing about who holds the place
    if (holder?.phone === phone) return this.rename(t, dto.name);
    if (changesClosed(t.ticketType.event)) throw changesClosedError();
    const { newGuest, texts } = await this.prisma.$transaction(async (tx) => {
      const { ids, event } = await this.lock(tx, userId, own, [phone], eventId, [t.orderId]);
      if (ended(event)) throw eventEnded();
      if (await PlacesService.everIn(tx, ticketId)) throw checkedIn();
      if (changesClosed(event)) throw changesClosedError();
      await PlacesService.countSent(tx, userId, 1);
      await PlacesService.countChanges(tx, userId);
      const back = await PlacesService.takeBackOne(tx, readOf(t));
      const guestId = ids.get(phone)!;
      await PlacesService.sendOne(tx, userId, back, guestId, name, new Date());
      return { newGuest: guestId, texts: await this.askTexts(tx, userId, [{ ticketId, guestId }], !!dto.alsoText) };
    }, SEATED_TX);
    if (newGuest !== t.holderUserId) {
      await endPlaybackWithoutTicket(this.prisma, eventId, [t.holderUserId]);
      void this.notify.placeTakenBack([t.holderUserId], userId, eventId);
    }
    void this.notify.placeReceived([newGuest], userId, eventId);
    if (texts.length) void this.notify.placeTexts(texts);
    return { ok: true };
  }

  /**
   * Send-to the guest who already has the place: with another name (an empty one clears it) only the typed name
   * changes — same holder, same QR code, no history row (nothing changed hands), no notice, no text, not counted
   * today. The same name, or none given: 409 SAME_GUEST, nothing written. The update is conditional on the place
   * being as read (still VALID, same guest, same host, same QR version), else 409 PLACE_CHANGED.
   */
  private async rename(t: Loaded, raw: string | undefined): Promise<{ ok: true }> {
    const name = PlacesService.typedName(raw);
    if (raw === undefined || name === t.shareName) throw new ConflictException({ message: 'This place is already with that guest', reasonCode: 'SAME_GUEST' });
    const r = await this.prisma.ticket.updateMany({
      where: { id: t.id, status: 'VALID', holderUserId: t.holderUserId, hostUserId: t.hostUserId, qrVersion: t.qrVersion },
      data: { shareName: name },
    });
    if (!r.count) throw placeChanged();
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

  /**
   * The caller's places at one event: every live place they hold outright or host, and the places they gave away
   * (from the history), in seat order. 404 when they have none here. Reads only. A host sees the name they typed and
   * the masked number, never the guest's profile name or full number, so a number cannot be used to look a person up.
   */
  async view(userId: string, eventId: string): Promise<PlacesView> {
    const event = await this.prisma.event.findUnique({
      where: { id: eventId },
      select: { id: true, slug: true, title: true, titleMy: true, startsAt: true, endsAt: true, status: true, transfersEnabled: true, transferCutoffHours: true, placeChangesCloseHours: true },
    });
    if (!event) throw notFound();
    const rows = await this.prisma.ticket.findMany({
      where: { ...countedFor(userId), ticketType: { eventId } },
      include: { ticketType: { select: { id: true, name: true, nameMy: true } }, holder: { select: { phone: true } } },
    });
    const own = new Set(rows.map((t) => t.id));
    const history = await this.prisma.ticketTransfer.findMany({
      where: { fromUserId: userId, kind: { in: ['RELEASE', 'TRANSFER'] }, ticket: { ticketType: { eventId }, status: { in: ['VALID', 'CHECKED_IN'] } } },
      orderBy: { createdAt: 'desc' },
      include: { ticket: { include: { ticketType: { select: { id: true, name: true, nameMy: true } } } } },
    });
    // One row per ticket (the latest). A ticket the caller holds again in any way (outright, hosting, or as someone's
    // guest) is not "given away": a guest place they hold shows once, where their tickets are (My tickets, with its
    // host), never also as GIVEN_AWAY
    const gone = new Map<string, (typeof history)[number]>();
    for (const h of history) if (!own.has(h.ticketId) && h.ticket.holderUserId !== userId && !gone.has(h.ticketId)) gone.set(h.ticketId, h);
    if (!rows.length && !gone.size) throw notFound();
    const receivers = new Map((await this.prisma.user.findMany({ where: { id: { in: [...new Set([...gone.values()].map((h) => h.toUserId))] } }, select: { id: true, phone: true } })).map((u) => [u.id, u.phone]));
    // Hosted places that were ever let in at the door (even if undone) cannot be taken back
    const hostedIds = rows.filter((t) => t.hostUserId).map((t) => t.id);
    const everIn = new Set(hostedIds.length ? (await this.prisma.checkin.findMany({ where: { ticketId: { in: hostedIds }, isDuplicate: false }, select: { ticketId: true } })).map((c) => c.ticketId) : []);
    const seating = this.moduleRef.get(EventSeatsService, { strict: false });
    const outlines = new Map((await seating.tableOutlinesOfEvent(eventId)).map((o) => [o.key, o]));
    const isEnded = ended(event);
    const closeAt = changesCloseAt(event);
    const closed = changesClosed(event);
    const perPlace = await this.textsPerPlace();
    const textsLeftToday = perPlace ? Math.max(0, DAILY_PLACE_TEXTS - (await countSoFar(this.prisma, PlacesService.textsKey(userId)))) : 0;

    type Row = { label: string | null; id: string; place: PlaceView; outline: TableOutline | undefined };
    const out: Row[] = [];
    const base = (t: { id: string; seatKey: string | null; seatLabel: string | null; seatLabelMy: string | null; isComplimentary: boolean; ticketType: { id: string; name: string; nameMy: string | null } }) => {
      const key = t.seatKey ? tableKeyOfSeatKey(t.seatKey) : null;
      const outline = key ? outlines.get(key) : undefined;
      const n = t.seatKey ? Number(t.seatKey.slice(t.seatKey.lastIndexOf(':') + 1)) : NaN;
      return {
        outline,
        shared: {
          ticketId: t.id,
          seatLabel: t.seatLabel,
          seatLabelMy: t.seatLabelMy,
          ...(outline ? { tableKey: outline.key, ...(Number.isInteger(n) ? { place: n } : {}) } : {}),
          ticketType: { id: t.ticketType.id, name: t.ticketType.name, nameMy: t.ticketType.nameMy },
        },
      };
    };
    for (const t of rows) {
      const state = placeState(t) as Exclude<PlaceState, 'GIVEN_AWAY'>;
      const { outline, shared } = base(t);
      const hosted = !!t.hostUserId;
      const canRename = hosted && state !== 'ARRIVED' && !isEnded && !everIn.has(t.id);
      const block = hosted ? (state === 'ARRIVED' ? 'ALREADY_CHECKED_IN' : (TicketsService.transferBlock(t, event)?.reasonCode ?? null)) : null;
      out.push({
        label: t.seatLabel,
        id: t.id,
        outline,
        place: {
          ...shared,
          state,
          name: hosted ? t.shareName : null,
          phone: hosted ? maskPhone(t.holder.phone) : null,
          canSend: state === 'NOT_SENT' && !isEnded,
          canTakeBack: canRename && !closed,
          ...(closeAt ? { canRename, takeBackBlock: canRename && closed ? ('PLACE_CHANGES_CLOSED' as const) : null } : {}),
          canRelease: hosted && block === null,
          releaseBlock: block,
          textsLeft: Math.max(0, perPlace - t.shareSmsCount),
          isComplimentary: t.isComplimentary,
        },
      });
    }
    for (const h of gone.values()) {
      const { outline, shared } = base(h.ticket);
      out.push({
        label: h.ticket.seatLabel,
        id: h.ticketId,
        outline,
        place: { ...shared, state: 'GIVEN_AWAY', name: null, phone: maskPhone(receivers.get(h.toUserId)), canSend: false, canTakeBack: false, ...(closeAt ? { canRename: false, takeBackBlock: null } : {}), canRelease: false, releaseBlock: null, textsLeft: 0, isComplimentary: h.ticket.isComplimentary },
      });
    }
    // Seat order (natural: "A2" before "A10"), then the places without a seat by id
    out.sort((a, b) => (a.label && b.label ? naturalCompare(a.label, b.label) || (a.id < b.id ? -1 : 1) : a.label ? -1 : b.label ? 1 : a.id < b.id ? -1 : 1));
    const keys = new Set(out.flatMap((r) => (r.outline ? [r.outline.key] : [])));
    return {
      event: { id: event.id, slug: event.slug, title: event.title, titleMy: event.titleMy, startsAt: event.startsAt, endsAt: event.endsAt, status: event.status },
      ...(closeAt ? { changesCloseAt: closeAt } : {}),
      places: out.map((r) => r.place),
      tables: [...outlines.values()].filter((o) => keys.has(o.key)),
      textsPerPlace: perPlace,
      textsLeftToday,
    };
  }

  /**
   * The events the caller has places to share at: not ended more than 7 days ago, where they host any place or hold
   * two or more outright. Upcoming and live events first (soonest start first), then the ended ones (latest end
   * first; cancelled or completed count as ended). A host who sent every place is still listed (their way back
   * into the event).
   */
  async events(userId: string): Promise<PlacesEvent[]> {
    const rows = await this.prisma.ticket.findMany({
      where: { ...countedFor(userId), ticketType: { event: { endsAt: { gt: new Date(Date.now() - 7 * 86400e3) } } } },
      select: { hostUserId: true, ticketType: { select: { eventId: true } } },
    });
    const by = new Map<string, { places: number; sent: number; outright: number }>();
    for (const t of rows) {
      const c = by.get(t.ticketType.eventId) ?? { places: 0, sent: 0, outright: 0 };
      c.places += 1;
      if (t.hostUserId) c.sent += 1;
      else c.outright += 1;
      by.set(t.ticketType.eventId, c);
    }
    const listed = [...by.entries()].filter(([, c]) => c.sent > 0 || c.outright >= 2);
    if (!listed.length) return [];
    const all = await this.prisma.event.findMany({ where: { id: { in: listed.map(([id]) => id) } }, orderBy: [{ startsAt: 'asc' }, { id: 'asc' }] });
    const past = all.filter((e) => ended(e)).sort((a, b) => b.endsAt.getTime() - a.endsAt.getTime() || (a.id < b.id ? -1 : 1));
    const events = [...all.filter((e) => !ended(e)), ...past];
    return events.map((e) => ({
      eventId: e.id,
      slug: e.slug,
      title: e.title,
      titleMy: e.titleMy,
      startsAt: e.startsAt,
      endsAt: e.endsAt,
      status: e.status,
      coverImageUrl: this.media.url(e.coverImageUrl) ?? null,
      places: by.get(e.id)!.places,
      sent: by.get(e.id)!.sent,
    }));
  }
}
