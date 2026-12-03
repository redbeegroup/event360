import { ConflictException, ForbiddenException, Injectable, Logger, NotFoundException, UnauthorizedException } from '@nestjs/common';
import { JwtService } from '@nestjs/jwt';
import { Prisma, type CheckinMethod, type Event, type OrgRole, type TicketStatus } from '@prisma/client';
import { createHash, randomInt } from 'crypto';
import type { AuthUser } from '../../common/auth';
import { MicroCache } from '../../common/micro-cache';
import { MediaService } from '../media/media.module';
import { PrismaService } from '../prisma/prisma.service';
import { effectiveGroups, toGroupDto, type GroupDto } from '../events/conference-groups';
import { EventSeatsService } from '../seating/event-seats.service';
import type { TableOutline } from '../seating/layout';
import { tableKeyOf, tableKeyOfSeatKey } from '../seating/tables';
import { normalizeMyanmarPhone, toLatinDigits } from '../auth/phone';
import { CAME_THROUGH_HOST_SQL } from '../tickets/hosting';
import { TicketTokenService } from '../tickets/ticket-token.service';

/** Roles that may scan tickets for their organization's events. */
export const CREW_ROLES: OrgRole[] = ['ORG_OWNER', 'ORG_MANAGER', 'CREW'];

export type ScanResult = 'ACCEPTED' | 'ALREADY_CHECKED_IN' | 'WRONG_EVENT' | 'INVALID' | 'VOID' | 'REFUNDED' | 'TRANSFERRED';

/** Who performed a check-in: an invited user or a volunteer device session. */
export interface Actor {
  userId?: string;
  sessionId?: string;
}

export interface ScanInput {
  gate?: string;
  deviceId?: string;
  scannedAt?: string | Date;
  offline?: boolean;
  method?: CheckinMethod;
}

const CODE_ALPHABET = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789'; // no 0/O, 1/I/L
const CODE_GRACE_MS = 12 * 3600_000; // codes and crew sessions stay valid until 12 h after the event ends
const sha256 = (s: string) => createHash('sha256').update(s).digest('hex');
export const normalizeCode = (c: string) => c.toUpperCase().replace(/[^A-Z0-9]/g, '');

const ticketInclude = {
  holder: { select: { displayName: true, phone: true } },
  ticketType: { select: { id: true, name: true, nameMy: true, eventId: true } },
  checkins: {
    where: { isDuplicate: false, undoneAt: null },
    orderBy: { scannedAt: 'desc' },
    take: 1,
    include: { crewUser: { select: { displayName: true, email: true } }, crewSession: { select: { deviceName: true } } },
  },
} satisfies Prisma.TicketInclude;
type TicketRow = Prisma.TicketGetPayload<{ include: typeof ticketInclude }>;

/** The table of a place at a table, as the door sees it: its live places (VALID or CHECKED_IN) and how many arrived. */
export type DoorTable = { key: string; label: string; labelMy: string; arrived: number; places: number };
/** What a door view adds for a place at a table (`table`) or a sent place (`hostName`). */
type DoorExtras = { table?: DoorTable; hostName?: string };
/** The fields of a ticket the door extras are worked out from. */
type ExtrasSource = { id: string; seatKey: string | null; hostUserId: string | null; isComplimentary: boolean; guestName: string | null };

@Injectable()
export class CheckinService {
  private readonly log = new Logger(CheckinService.name);
  /** An event's table outlines (its map, which does not change under sold tickets): no query on a warm scan. */
  private readonly outlines = new MicroCache<TableOutline[]>(60_000);

  constructor(
    private readonly prisma: PrismaService,
    private readonly tokens: TicketTokenService,
    private readonly jwt: JwtService,
    private readonly media: MediaService,
    private readonly seating: EventSeatsService,
  ) {}

  // ───────────── access ─────────────

  /** The event the caller may scan for, and who they are for the check-in log. */
  async assertEvent(u: AuthUser, eventId: string): Promise<{ event: Event; actor: Actor }> {
    const event = await this.prisma.event.findUnique({ where: { id: eventId } });
    if (!event) throw new NotFoundException('Event not found');
    if (u.typ === 'crew') {
      if (u.eid !== eventId) throw new ForbiddenException('This code is for another event');
      const s = await this.prisma.crewSession.findUnique({ where: { id: u.sub }, include: { accessCode: true } });
      if (!s || s.revokedAt || s.accessCode.revokedAt || s.accessCode.expiresAt < new Date()) {
        throw new UnauthorizedException('This event code is no longer valid');
      }
      return { event, actor: { sessionId: s.id } };
    }
    if (!u.roles?.includes('PLATFORM_ADMIN')) {
      const m = await this.prisma.organizationMember.findUnique({
        where: { organizationId_userId: { organizationId: event.organizationId, userId: u.sub } },
      });
      if (!m || !CREW_ROLES.includes(m.role)) throw new ForbiddenException('You are not crew for this event');
    }
    return { event, actor: { userId: u.sub } };
  }

  private eventSummary(e: Event & { venue?: { name: string; city: string } | null }) {
    return {
      id: e.id,
      title: e.title,
      titleMy: e.titleMy,
      startsAt: e.startsAt,
      endsAt: e.endsAt,
      status: e.status,
      coverImageUrl: this.media.url(e.coverImageUrl),
      venue: e.venue ? { name: e.venue.name, city: e.venue.city } : null,
    };
  }

  /** Events the caller can scan: published, from a week before start until 12 h after the end. */
  async crewEvents(u: AuthUser) {
    const now = Date.now();
    const window = { status: 'PUBLISHED' as const, endsAt: { gte: new Date(now - CODE_GRACE_MS) }, startsAt: { lte: new Date(now + 7 * 864e5) } };
    let where: Prisma.EventWhereInput;
    if (u.typ === 'crew') where = { id: u.eid };
    else if (u.roles?.includes('PLATFORM_ADMIN')) where = window;
    else {
      const orgs = await this.prisma.organizationMember.findMany({ where: { userId: u.sub, role: { in: CREW_ROLES } }, select: { organizationId: true } });
      where = { ...window, organizationId: { in: orgs.map((o) => o.organizationId) } };
    }
    const events = await this.prisma.event.findMany({ where, include: { venue: true }, orderBy: { startsAt: 'asc' }, take: 50 });
    return events.map((e) => this.eventSummary(e));
  }

  // ───────────── event codes (organizer) ─────────────

  private async orgEvent(organizationId: string, eventId: string) {
    const e = await this.prisma.event.findFirst({ where: { id: eventId, organizationId } });
    if (!e) throw new NotFoundException('Event not found');
    return e;
  }

  async createCode(organizationId: string, eventId: string, createdById: string, label: string, gate?: string) {
    const e = await this.orgEvent(organizationId, eventId);
    const raw = Array.from({ length: 8 }, () => CODE_ALPHABET[randomInt(CODE_ALPHABET.length)]).join('');
    const code = `${raw.slice(0, 4)}-${raw.slice(4)}`;
    const row = await this.prisma.eventAccessCode.create({
      data: { eventId, codeHash: sha256(raw), label, gate: gate || null, createdById, expiresAt: new Date(e.endsAt.getTime() + CODE_GRACE_MS) },
    });
    // The code is only ever shown once; the database keeps a hash.
    return { id: row.id, label: row.label, gate: row.gate, expiresAt: row.expiresAt, code, redeemUri: `event360crew://redeem?code=${code}` };
  }

  async listCodes(organizationId: string, eventId: string) {
    await this.orgEvent(organizationId, eventId);
    const rows = await this.prisma.eventAccessCode.findMany({
      where: { eventId },
      orderBy: { createdAt: 'desc' },
      include: { _count: { select: { sessions: true } } },
    });
    return rows.map((r) => ({
      id: r.id,
      label: r.label,
      gate: r.gate,
      expiresAt: r.expiresAt,
      revokedAt: r.revokedAt,
      createdAt: r.createdAt,
      devices: r._count.sessions,
      active: !r.revokedAt && r.expiresAt > new Date(),
    }));
  }

  async revokeCode(organizationId: string, eventId: string, codeId: string) {
    await this.orgEvent(organizationId, eventId);
    const now = new Date();
    const r = await this.prisma.eventAccessCode.updateMany({ where: { id: codeId, eventId, revokedAt: null }, data: { revokedAt: now } });
    if (!r.count) throw new NotFoundException('Code not found or already revoked');
    await this.prisma.crewSession.updateMany({ where: { accessCodeId: codeId, revokedAt: null }, data: { revokedAt: now } });
    return { revoked: true };
  }

  /** Volunteer device: event code → crew session token scoped to that one event. */
  async redeem(code: string, deviceName: string) {
    const ac = await this.prisma.eventAccessCode.findUnique({ where: { codeHash: sha256(normalizeCode(code)) }, include: { event: { include: { venue: true } } } });
    if (!ac || ac.revokedAt || ac.expiresAt < new Date()) throw new UnauthorizedException('Invalid or expired event code');
    if (ac.event.status !== 'PUBLISHED') throw new ConflictException('This event is not open for check-in');
    const s = await this.prisma.crewSession.create({ data: { accessCodeId: ac.id, eventId: ac.eventId, deviceName } });
    const expiresIn = Math.max(60, Math.floor((ac.expiresAt.getTime() - Date.now()) / 1000));
    const accessToken = await this.jwt.signAsync({ sub: s.id, roles: [], typ: 'crew', eid: ac.eventId }, { expiresIn });
    return { accessToken, expiresAt: ac.expiresAt, gate: ac.gate, label: ac.label, event: this.eventSummary(ac.event) };
  }

  // ───────────── scanning ─────────────

  private holderName(h: { displayName: string | null; phone: string | null }) {
    if (h.displayName) return h.displayName;
    if (h.phone) return `•••• ${h.phone.slice(-4)}`;
    return 'Guest';
  }

  private static masked(phone: string | null) {
    return phone ? `•••• ${phone.slice(-4)}` : 'Guest';
  }

  /**
   * The name of a sent place's guest: their profile name, else the name the host typed, else the masked number (for a
   * guest ticket sent on, never the organizer's original guest name).
   */
  private hostedName(t: { shareName: string | null; holder: { displayName: string | null; phone: string | null } }) {
    return t.holder.displayName || t.shareName || CheckinService.masked(t.holder.phone);
  }

  /** Who sent a place: their profile name, else (a guest ticket sent on) the guest the organizer named, else masked. */
  private hostName(t: ExtrasSource, h: { displayName: string | null; phone: string | null }) {
    return h.displayName || (t.isComplimentary && t.guestName) || CheckinService.masked(h.phone);
  }

  /** Holder line shown to door staff; guest tickets read "<guest> · Complimentary · <label>". */
  private holderLine(t: TicketRow) {
    const name = t.hostUserId ? this.hostedName(t) : t.isComplimentary && t.guestName ? t.guestName : this.holderName(t.holder);
    return t.isComplimentary ? [name, 'Complimentary', t.compLabel].filter(Boolean).join(' · ') : name;
  }

  /**
   * The tables of `tickets` that sit at a table of the event's map (whole or by the seat), by key, with their counts.
   * No query for tickets without a seat; otherwise the event's outlines (cached) and, when any ticket is at a table,
   * one grouped count over the tables' seat rows (event_seats (event_id, section_key, row_label) index), however many
   * tickets.
   */
  private async tablesOf(eventId: string, tickets: { id: string; seatKey: string | null }[]): Promise<{ byTicket: Map<string, string>; tables: Map<string, DoorTable> }> {
    const byTicket = new Map<string, string>();
    const tables = new Map<string, DoorTable>();
    const seated = tickets.filter((t) => t.seatKey);
    if (!seated.length) return { byTicket, tables };
    const outlines = await this.outlines.get(eventId, () => this.seating.tableOutlinesOfEvent(eventId));
    if (!outlines.length) return { byTicket, tables };
    const outlineOf = new Map(outlines.map((o) => [o.key, o]));
    const wanted = new Map<string, TableOutline>();
    for (const t of seated) {
      const o = outlineOf.get(tableKeyOfSeatKey(t.seatKey!));
      if (!o) continue;
      byTicket.set(t.id, o.key);
      wanted.set(o.key, o);
    }
    if (!wanted.size) return { byTicket, tables };
    const rows = await this.prisma.$queryRaw<{ section_key: string; row_label: string; places: number; arrived: number }[]>`
      SELECT s.section_key, s.row_label,
        COUNT(*) FILTER (WHERE t.status IN ('VALID', 'CHECKED_IN'))::int AS places,
        COUNT(*) FILTER (WHERE t.status = 'CHECKED_IN')::int AS arrived
      FROM event_seats s JOIN tickets t ON t.id = s.ticket_id
      WHERE s.event_id = ${eventId}::uuid AND (s.section_key, s.row_label) IN (${Prisma.join([...wanted.values()].map((o) => Prisma.sql`(${o.sectionKey}, ${o.label})`))})
      GROUP BY s.section_key, s.row_label`;
    const counts = new Map(rows.map((r) => [tableKeyOf({ sectionKey: r.section_key, rowLabel: r.row_label }), r]));
    for (const [key, o] of wanted) {
      const c = counts.get(key);
      // The map has no Myanmar name for a table: its label (a number or letter) in both languages
      tables.set(key, { key, label: o.label, labelMy: o.label, arrived: c?.arrived ?? 0, places: c?.places ?? 0 });
    }
    return { byTicket, tables };
  }

  /**
   * The door extras of `tickets` (by ticket id): the table and the host's name. Never throws: what the door is shown
   * must never turn a committed check-in into an error, so a failure here only leaves the extras out. Queries: see
   * tablesOf, plus one for the hosts when any ticket is a sent place.
   */
  private async extrasOf(eventId: string, tickets: ExtrasSource[]): Promise<Map<string, DoorExtras>> {
    const out = new Map<string, DoorExtras>();
    const add = (id: string, x: DoorExtras) => out.set(id, { ...out.get(id), ...x });
    const [tables, hosts] = await Promise.all([
      this.tablesOf(eventId, tickets).catch((err) => {
        this.log.warn(`door tables of event ${eventId} left out: ${err}`);
        return null;
      }),
      (async () => {
        const ids = [...new Set(tickets.flatMap((t) => (t.hostUserId ? [t.hostUserId] : [])))];
        if (!ids.length) return new Map<string, { displayName: string | null; phone: string | null }>();
        const users = await this.prisma.user.findMany({ where: { id: { in: ids } }, select: { id: true, displayName: true, phone: true } });
        return new Map(users.map((u) => [u.id, u]));
      })().catch((err) => {
        this.log.warn(`door host names of event ${eventId} left out: ${err}`);
        return null;
      }),
    ]);
    for (const t of tickets) {
      const key = tables?.byTicket.get(t.id);
      if (key) add(t.id, { table: tables!.tables.get(key)! });
      const h = t.hostUserId ? hosts?.get(t.hostUserId) : undefined;
      if (h) add(t.id, { hostName: this.hostName(t, h) });
    }
    return out;
  }

  /**
   * The groups door staff see on each ticket (labels only). Guide off: none, and no query. On: two queries for any
   * number of tickets.
   */
  private async groupsFor(guide: boolean, tickets: TicketRow[], eventId?: string): Promise<Map<string, GroupDto[]>> {
    return guide ? effectiveGroups(this.prisma, tickets, eventId ?? tickets[0]?.ticketType.eventId) : new Map();
  }

  /**
   * `known`: groups already computed for a batch (sync), so a view costs no query. `later`: the door extras are added
   * by the caller for the whole batch (sync), not here.
   */
  private async viewOf(t: TicketRow, guide: boolean, known?: Map<string, GroupDto[]>, later?: boolean) {
    const [groups, extras] = await Promise.all([known ?? this.groupsFor(guide, [t]), later ? undefined : this.extrasOf(t.ticketType.eventId, [t])]);
    return this.ticketView(t, groups.get(t.id) ?? [], extras?.get(t.id));
  }

  /** `table` only for a place at a table, `hostName` only for a sent place: other tickets read exactly as before. */
  private ticketView(t: TicketRow, groups: GroupDto[], extras?: DoorExtras) {
    const last = t.checkins[0];
    return {
      id: t.id,
      code: t.id.slice(0, 8).toUpperCase(),
      status: t.status,
      holderName: this.holderLine(t),
      phoneLast4: t.holder.phone?.slice(-4) ?? null,
      seat: t.seatLabel,
      seatMy: t.seatLabelMy,
      isComplimentary: t.isComplimentary,
      ticketType: { id: t.ticketType.id, name: t.ticketType.name, nameMy: t.ticketType.nameMy },
      checkedIn:
        t.status === 'CHECKED_IN' && last
          ? { at: last.scannedAt, gate: last.gate, by: last.crewUser?.displayName ?? last.crewUser?.email ?? last.crewSession?.deviceName ?? null }
          : null,
      groups,
      ...CheckinService.extrasKeys(extras),
    };
  }

  /** The extras keys in their fixed order (`table`, then `hostName`), each only when present. */
  private static extrasKeys(x?: DoorExtras) {
    return { ...(x?.table ? { table: x.table } : {}), ...(x?.hostName ? { hostName: x.hostName } : {}) };
  }

  private async loadTicket(ticketId: string) {
    return this.prisma.ticket.findUnique({ where: { id: ticketId }, include: ticketInclude });
  }

  private clampTime(t?: string | Date) {
    const now = Date.now();
    const v = t ? new Date(t).getTime() : NaN;
    return Number.isFinite(v) && v <= now + 5 * 60_000 && v >= now - 7 * 864e5 ? new Date(v) : new Date(now);
  }

  /**
   * Checks a ticket in. The VALID → CHECKED_IN transition is a single conditional UPDATE, so two gates scanning
   * the same ticket at once can never both be accepted; the loser gets ALREADY_CHECKED_IN. A QR scan passes the
   * version it read (`qrVersion`) and the UPDATE also requires it, so a place that changed hands since the code was
   * read (taken back, sent to someone else) is not checked in on the old code: INVALID / outdated_qr. Manual
   * check-ins by id pass no version.
   */
  private async checkIn(actor: Actor, ticketId: string, input: ScanInput, guide: boolean, known?: Map<string, GroupDto[]>, qrVersion?: number, later?: boolean) {
    const at = this.clampTime(input.scannedAt);
    const base = {
      ticketId,
      crewUserId: actor.userId ?? null,
      crewSessionId: actor.sessionId ?? null,
      method: input.method ?? 'QR',
      gate: input.gate || null,
      deviceId: input.deviceId || null,
      scannedAt: at,
      offline: !!input.offline,
    } as const;
    const before = await this.loadTicket(ticketId);
    if (!before) return { result: 'INVALID' as ScanResult, ticket: null };
    const eventId = before.ticketType.eventId;
    const won = await this.prisma.$transaction(async (tx) => {
      const r = await tx.ticket.updateMany({ where: { id: ticketId, status: 'VALID', ...(qrVersion === undefined ? {} : { qrVersion }) }, data: { status: 'CHECKED_IN' } });
      if (r.count === 1) await tx.checkin.create({ data: { ...base, eventId } });
      return r.count === 1;
    });
    if (won) return { result: 'ACCEPTED' as ScanResult, ticket: await this.viewOf((await this.loadTicket(ticketId))!, guide, known, later) };
    const now = await this.loadTicket(ticketId);
    if (now!.status === 'CHECKED_IN') {
      await this.prisma.checkin.create({ data: { ...base, eventId, isDuplicate: true } });
      return { result: 'ALREADY_CHECKED_IN' as ScanResult, ticket: await this.viewOf(now!, guide, known, later) };
    }
    if (now!.status === 'VALID' && qrVersion !== undefined && now!.qrVersion !== qrVersion) {
      return { result: 'INVALID' as ScanResult, reason: 'outdated_qr', ticket: await this.viewOf(now!, guide, known, later) };
    }
    return { result: now!.status as Exclude<TicketStatus, 'VALID' | 'CHECKED_IN'> as ScanResult, ticket: await this.viewOf(now!, guide, known, later) };
  }

  /** Online scan of a ticket QR. */
  async scan(actor: Actor, eventId: string, qr: string, input: ScanInput, guide: boolean, known?: Map<string, GroupDto[]>, later?: boolean) {
    const claims = this.tokens.verify(qr.trim());
    if (!claims) return { result: 'INVALID' as ScanResult, reason: 'signature', ticket: null };
    if (claims.eid !== eventId) {
      const other = await this.prisma.event.findUnique({ where: { id: claims.eid }, select: { title: true, titleMy: true, startsAt: true } });
      return { result: 'WRONG_EVENT' as ScanResult, otherEvent: other, ticket: null };
    }
    const t = await this.loadTicket(claims.tid);
    if (!t || t.ticketType.eventId !== eventId) return { result: 'INVALID' as ScanResult, reason: 'unknown_ticket', ticket: null };
    if (t.qrVersion !== claims.v) {
      // A cancelled or revoked ticket bumps the version too: say what became of it, not that the QR is out of date
      if (t.status === 'VOID' || t.status === 'REFUNDED') return { result: t.status as ScanResult, ticket: await this.viewOf(t, guide, known, later) };
      return { result: 'INVALID' as ScanResult, reason: 'outdated_qr', ticket: await this.viewOf(t, guide, known, later) };
    }
    return this.checkIn(actor, t.id, { ...input, method: 'QR' }, guide, known, claims.v, later);
  }

  private async batchGroups(eventId: string, scans: { qr?: string; ticketId?: string }[], guide: boolean) {
    if (!guide || !scans.length) return undefined;
    const ids = new Set<string>();
    for (const s of scans) {
      const id = s.qr ? this.tokens.verify(s.qr.trim())?.tid : s.ticketId;
      if (id && /^[0-9a-f-]{36}$/i.test(id)) ids.add(id);
    }
    if (!ids.size) return new Map<string, GroupDto[]>();
    const tickets = await this.prisma.ticket.findMany({ where: { id: { in: [...ids] }, ticketType: { eventId } }, select: { id: true, ticketTypeId: true, groupsOverridden: true } });
    return effectiveGroups(this.prisma, tickets, eventId);
  }

  /** Scans recorded while the device was offline, applied in the order they happened. */
  async sync(actor: Actor, eventId: string, scans: { clientId: string; qr?: string; ticketId?: string; method?: CheckinMethod; gate?: string; deviceId?: string; scannedAt?: string }[], guide: boolean) {
    const ordered = [...scans].sort((a, b) => String(a.scannedAt ?? '').localeCompare(String(b.scannedAt ?? '')));
    // Groups for every ticket in the batch at once: a constant number of queries however many scans
    const known = await this.batchGroups(eventId, ordered, guide);
    const changed = await this.lastChangeOfHands(ordered.flatMap((s) => (!s.qr && s.ticketId ? [s.ticketId] : [])));
    const results = [];
    for (const s of ordered) {
      const input: ScanInput = { gate: s.gate, deviceId: s.deviceId, scannedAt: s.scannedAt, offline: true };
      let r;
      if (s.qr) r = await this.scan(actor, eventId, s.qr, input, guide, known, true);
      else if (s.ticketId) {
        const t = await this.loadTicket(s.ticketId);
        if (!t || t.ticketType.eventId !== eventId) r = { result: 'INVALID' as ScanResult, ticket: null };
        else if (CheckinService.before(s.scannedAt, changed.get(t.id))) {
          // Checked in by hand on the device before the place changed hands (taken back, sent on, given away): the
          // person the door saw no longer holds it. A QR scan has its own check (the code's version).
          r = { result: 'INVALID' as ScanResult, reason: 'changed_hands', ticket: await this.viewOf(t, guide, known, true) };
        } else r = await this.checkIn(actor, t.id, { ...input, method: s.method ?? 'MANUAL' }, guide, known, undefined, true);
      } else r = { result: 'INVALID' as ScanResult, ticket: null };
      results.push({ clientId: s.clientId, ...r });
    }
    return { results: await this.withExtras(eventId, results) };
  }

  /**
   * When each ticket last changed hands (its newest history row: TAKE_BACK, SHARE, RELEASE or TRANSFER), for the
   * manual entries of a sync batch: one query on the indexed `ticket_id`, none when the batch has no such entry.
   */
  private async lastChangeOfHands(ticketIds: string[]): Promise<Map<string, Date>> {
    const ids = [...new Set(ticketIds.filter((id) => /^[0-9a-f-]{36}$/i.test(id)))];
    if (!ids.length) return new Map();
    const rows = await this.prisma.ticketTransfer.groupBy({
      by: ['ticketId'],
      where: { ticketId: { in: ids }, kind: { in: ['TAKE_BACK', 'SHARE', 'RELEASE', 'TRANSFER'] } },
      _max: { createdAt: true },
    });
    return new Map(rows.flatMap((r) => (r._max.createdAt ? [[r.ticketId, r._max.createdAt] as const] : [])));
  }

  /** The entry was recorded (`scannedAt`, as the device sent it) before `changedAt`. No time or no change: false. */
  private static before(scannedAt: string | undefined, changedAt: Date | undefined): boolean {
    if (!changedAt || !scannedAt) return false;
    const at = new Date(scannedAt).getTime();
    return Number.isFinite(at) && at < changedAt.getTime();
  }

  /**
   * Sync answers with the door extras of the whole batch, counted once after it (so `arrived` is as of the end of the
   * batch): a constant number of queries however many scans. A failure leaves the extras out, never the answers.
   */
  private async withExtras<R extends { ticket: { id: string } | null }>(eventId: string, results: R[]): Promise<R[]> {
    const ids = [...new Set(results.flatMap((r) => (r.ticket ? [r.ticket.id] : [])))];
    if (!ids.length) return results;
    let extras: Map<string, DoorExtras>;
    try {
      const rows = await this.prisma.ticket.findMany({ where: { id: { in: ids } }, select: { id: true, seatKey: true, hostUserId: true, isComplimentary: true, guestName: true } });
      extras = await this.extrasOf(eventId, rows);
    } catch (err) {
      this.log.warn(`door extras of a sync batch left out: ${err}`);
      return results;
    }
    return results.map((r) => (r.ticket && extras.has(r.ticket.id) ? { ...r, ticket: { ...r.ticket, ...CheckinService.extrasKeys(extras.get(r.ticket.id)) } } : r));
  }

  async manualCheckin(actor: Actor, eventId: string, ticketId: string, input: ScanInput, guide: boolean) {
    const t = await this.loadTicket(ticketId);
    if (!t || t.ticketType.eventId !== eventId) throw new NotFoundException('Ticket not found for this event');
    return this.checkIn(actor, ticketId, { ...input, method: 'MANUAL' }, guide);
  }

  async undo(actor: Actor, eventId: string, ticketId: string, guide: boolean) {
    const t = await this.loadTicket(ticketId);
    if (!t || t.ticketType.eventId !== eventId) throw new NotFoundException('Ticket not found for this event');
    const by = actor.userId ? `user:${actor.userId}` : `crew:${actor.sessionId}`;
    const ok = await this.prisma.$transaction(async (tx) => {
      const r = await tx.ticket.updateMany({ where: { id: ticketId, status: 'CHECKED_IN' }, data: { status: 'VALID' } });
      if (r.count) await tx.checkin.updateMany({ where: { ticketId, undoneAt: null }, data: { undoneAt: new Date(), undoneBy: by } });
      return r.count === 1;
    });
    if (!ok) throw new ConflictException({ message: 'This ticket is not checked in', reasonCode: 'NOT_CHECKED_IN' });
    return { ticket: await this.viewOf((await this.loadTicket(ticketId))!, guide) };
  }

  /** Manual lookup by holder name, phone digits or the 8-character ticket code. */
  async search(eventId: string, q: string, guide: boolean) {
    const term = q.trim();
    if (term.length < 2) return [];
    // Stored numbers are "+959…": a query in the local form ("09…") matches without its leading 0. The digits as
    // typed are tried too, so a piece from inside a number that happens to start with 0 ("012") is still found.
    const typed = term.replace(/\D/g, '');
    const digits = typed.startsWith('0') ? typed.slice(1) : typed;
    const code = /^[0-9a-f-]{4,}$/i.test(term) ? term.toLowerCase() : null;
    // A holder who got the place through a host (hosted now, or given away fully to them): the organizer and the
    // door already see the first and the last four digits, so any other piece of digits would let staff rebuild the
    // number a host typed. Such a number is matched only by the whole number (any accepted format) or by exactly
    // its last four digits.
    const full = normalizeMyanmarPhone(toLatinDigits(term));
    const plain = toLatinDigits(term).replace(/\D/g, '');
    const last4 = /^\d{4}$/.test(plain) ? plain : null;
    const rows = await this.prisma.$queryRaw<{ id: string }[]>`
      SELECT t.id FROM tickets t
      JOIN ticket_types tt ON tt.id = t.ticket_type_id
      JOIN users u ON u.id = t.holder_user_id
      WHERE tt.event_id = ${eventId}::uuid AND (
        u.display_name ILIKE ${'%' + term + '%'}
        OR t.guest_name ILIKE ${'%' + term + '%'}
        OR t.share_name ILIKE ${'%' + term + '%'}
        OR (((${digits.length >= 3} AND u.phone LIKE ${'%' + digits + '%'}) OR (${typed.length >= 3} AND u.phone LIKE ${'%' + typed + '%'}))
            AND NOT ${CAME_THROUGH_HOST_SQL(Prisma.raw('t'))})
        OR (${full !== null || last4 !== null} AND ${CAME_THROUGH_HOST_SQL(Prisma.raw('t'))}
            AND (u.phone = ${full ?? ''} OR (${last4 !== null} AND RIGHT(u.phone, 4) = ${last4 ?? ''})))
        OR (${code !== null} AND t.id::text LIKE ${(code ?? '') + '%'})
      )
      ORDER BY t.created_at LIMIT 20`;
    const tickets = await this.prisma.ticket.findMany({ where: { id: { in: rows.map((r) => r.id) } }, include: ticketInclude });
    const [groups, extras] = await Promise.all([this.groupsFor(guide, tickets, eventId), this.extrasOf(eventId, tickets)]);
    return tickets.map((t) => this.ticketView(t, groups.get(t.id) ?? [], extras.get(t.id)));
  }

  /** Everything a device needs to check tickets without the network. */
  async manifest(eventId: string, guide: boolean) {
    const [types, tickets, eventGroups] = await Promise.all([
      this.prisma.ticketType.findMany({ where: { eventId }, select: { id: true, name: true, nameMy: true } }),
      this.prisma.ticket.findMany({ where: { ticketType: { eventId } }, include: ticketInclude }),
      guide ? this.prisma.eventGroup.findMany({ where: { eventId } }) : [],
    ]);
    const noTables = (err: unknown) => {
      this.log.warn(`manifest tables of event ${eventId} left out: ${err}`);
      return { byTicket: new Map<string, string>(), tables: new Map<string, DoorTable>() };
    };
    const [groups, { byTicket, tables }] = await Promise.all([this.groupsFor(guide, tickets, eventId), this.tablesOf(eventId, tickets).catch(noTables)]);
    // Tables only for an event whose tickets sit at tables; an offline device counts arrivals from the tickets
    const tableList = [...tables.values()].sort((a, b) => a.key.localeCompare(b.key, 'en', { numeric: true })).map(({ key, label, labelMy, places }) => ({ key, label, labelMy, places }));
    return {
      eventId,
      generatedAt: new Date(),
      publicKey: this.tokens.publicKeyRaw(),
      ticketTypes: types,
      groups: [...eventGroups].sort((a, b) => a.sortOrder - b.sortOrder || a.name.localeCompare(b.name)).map(toGroupDto),
      tickets: tickets.map((t) => {
        const v = this.ticketView(t, []);
        const tableKey = byTicket.get(t.id);
        return { id: t.id, code: v.code, tt: t.ticketTypeId, v: t.qrVersion, status: t.status, holderName: v.holderName, phoneLast4: v.phoneLast4, seat: v.seat, seatMy: v.seatMy, checkedInAt: v.checkedIn?.at ?? null, groupIds: (groups.get(t.id) ?? []).map((x) => x.id), ...(tableKey ? { tableKey } : {}) };
      }),
      ...(tableList.length ? { tables: tableList } : {}),
    };
  }

  async stats(eventId: string) {
    const [types, byStatus, byGate, recent] = await Promise.all([
      this.prisma.ticketType.findMany({ where: { eventId }, select: { id: true, name: true, nameMy: true }, orderBy: { priceMmk: 'asc' } }),
      this.prisma.ticket.groupBy({ by: ['ticketTypeId', 'status', 'isComplimentary'], where: { ticketType: { eventId } }, _count: { _all: true } }),
      this.prisma.checkin.groupBy({ by: ['gate'], where: { eventId, isDuplicate: false, undoneAt: null }, _count: { _all: true } }),
      this.prisma.checkin.findMany({
        where: { eventId },
        orderBy: { scannedAt: 'desc' },
        take: 20,
        include: {
          ticket: { include: { holder: { select: { displayName: true, phone: true } }, ticketType: { select: { name: true, nameMy: true } } } },
          crewUser: { select: { displayName: true, email: true } },
          crewSession: { select: { deviceName: true } },
        },
      }),
    ]);
    const count = (tt: string | null, statuses: TicketStatus[], comp?: boolean) =>
      byStatus.filter((r) => (tt === null || r.ticketTypeId === tt) && statuses.includes(r.status) && (comp === undefined || r.isComplimentary === comp)).reduce((a, r) => a + r._count._all, 0);
    return {
      registered: count(null, ['VALID', 'CHECKED_IN']),
      checkedIn: count(null, ['CHECKED_IN']),
      byTicketType: types.map((t) => ({ ...t, registered: count(t.id, ['VALID', 'CHECKED_IN']), checkedIn: count(t.id, ['CHECKED_IN']), comp: count(t.id, ['VALID', 'CHECKED_IN'], true) })),
      byGate: byGate.map((g) => ({ gate: g.gate, checkedIn: g._count._all })).sort((a, b) => b.checkedIn - a.checkedIn),
      recent: recent.map((c) => ({
        id: c.id,
        at: c.scannedAt,
        gate: c.gate,
        method: c.method,
        offline: c.offline,
        duplicate: c.isDuplicate,
        undone: !!c.undoneAt,
        by: c.crewUser?.displayName ?? c.crewUser?.email ?? c.crewSession?.deviceName ?? null,
        ticket: {
          id: c.ticketId,
          code: c.ticketId.slice(0, 8).toUpperCase(),
          status: c.ticket.status,
          holderName: c.ticket.hostUserId ? this.hostedName(c.ticket) : this.holderName(c.ticket.holder),
          ticketType: c.ticket.ticketType,
        },
      })),
    };
  }

  async attendanceForOrg(organizationId: string, eventId: string) {
    await this.orgEvent(organizationId, eventId);
    return this.stats(eventId);
  }
}
