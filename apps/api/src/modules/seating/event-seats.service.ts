import { BadRequestException, ConflictException, Injectable, NotFoundException } from '@nestjs/common';
import { Prisma } from '@prisma/client';
import { MicroCache, publicCacheMs } from '../../common/micro-cache';
import { mmk } from '../../common/util';
import { EDITABLE_STATUSES, needsReReview } from '../events/events.service';
import { currentPrice, nextStep } from '../payments/pricing';
import { NotifyService } from '../notifications/notify.service';
import { PrismaService } from '../prisma/prisma.service';
import { reserveAvailableSeats } from '../waitlist/waitlist-stock';
import { aisleKeys, bestAvailable, stageCentre } from './best-available';
import { expandSeats, ExpandedSeat, expandTables, Layout, TableOutline } from './layout';
import { bestTables, TableInfo, tableInfo } from './tables';
import { SeatMapsService } from './seat-maps.service';

export interface AssignmentRule {
  sectionKey: string;
  rowLabel?: string | null;
  ticketTypeId: string;
}

/** Index characters for GET /events/:id/seats `seatTypes`: one per seated ticket type. */
const TYPE_CHARS = '0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ';
export const MAX_SEATED_TYPES = TYPE_CHARS.length;
/** Used when a ticket type has no colour of its own, by price order. */
export const SEAT_PALETTE = ['#f2b632', '#1f8a70', '#3b6fd8', '#c2410c', '#7c3aed', '#0891b2', '#be185d', '#4d7c0f'];
/** A seated type's map colour: its own, or the palette by its place in price order (then id) among the seated types. */
export const seatTypeColor = (t: { color: string | null }, i: number) => t.color ?? SEAT_PALETTE[i % SEAT_PALETTE.length];
// WAITLIST_HOLD seats are taken for the public; an offeree finds theirs in GET /me/waitlist (seatKeys)
const STATUS_CHAR: Record<string, string> = { AVAILABLE: 'A', CHECKOUT_HOLD: 'T', SOLD: 'T', WAITLIST_HOLD: 'T', GUEST_HOLD: 'G', UNSOLD: 'U' };
const VISIBLE = ['PUBLISHED', 'ONGOING', 'COMPLETED', 'CANCELLED'] as const;

type Db = Prisma.TransactionClient;

@Injectable()
export class EventSeatsService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly maps: SeatMapsService,
    private readonly notify: NotifyService,
  ) {}

  /** "<section> · Row <row> · Seat <seat>" in English and Myanmar, built like expandSeats does. */
  labelFor(seat: { sectionKey: string; rowLabel: string; seatLabel: string }, layout: Layout): { label: string; labelMy: string } {
    const sec = layout.sections.find((s) => s.key === seat.sectionKey);
    const name = sec?.name ?? seat.sectionKey;
    if (sec?.kind === 'TABLES') {
      return {
        label: `${name} · Table ${seat.rowLabel} · Seat ${seat.seatLabel}`,
        labelMy: `${sec.nameMy || name} · စားပွဲ ${seat.rowLabel} · ခုံ ${seat.seatLabel}`,
      };
    }
    return {
      label: `${name} · Row ${seat.rowLabel} · Seat ${seat.seatLabel}`,
      labelMy: `${sec?.nameMy || name} · အတန်း ${seat.rowLabel} · ခုံ ${seat.seatLabel}`,
    };
  }

  /**
   * Sets quota, held and sold of the event's seated ticket types from event_seats (same transaction as the
   * seat change). Only types that have at least one seat (plus `alsoTypeIds`, e.g. types that just lost
   * their last seat) are touched; standing and unseated types keep the organizer's quota and counters.
   * quota = AVAILABLE + CHECKOUT_HOLD + WAITLIST_HOLD + SOLD seats; comps (SOLD seats whose ticket is complimentary)
   * are excluded from quota and sold; GUEST_HOLD seats are not for sale. WAITLIST_HOLD seats (reserved for the
   * waitlist) are `offered`, so they are not available to the public (quota - sold - held - offered).
   *
   * `onlyTypeIds` limits the recount to those types (checkout paths pass the order's seated types, so checkouts
   * of other types don't wait on these rows). The rows are locked first, in id order, and counted in a second
   * statement: under READ COMMITTED that statement's snapshot then includes every concurrent seat change whose
   * transaction recounted (and so committed) before us, so parallel checkouts cannot overwrite each other's counts.
   * A TABLE type counts tables, not places: each figure is the number of distinct (section, table) with a place in
   * that state (the unit rule keeps a whole table in one state).
   */
  async recountTicketTypes(tx: Db, eventId: string, alsoTypeIds: string[] = [], onlyTypeIds?: string[]): Promise<void> {
    const only = onlyTypeIds ?? null;
    if (only && !only.length) return;
    await tx.$queryRaw`
      SELECT tt.id FROM ticket_types tt
      WHERE tt.event_id = ${eventId}::uuid
        AND (${only}::uuid[] IS NULL OR tt.id = ANY(${only}::uuid[]))
        AND (tt.id = ANY(${alsoTypeIds}::uuid[]) OR EXISTS (SELECT 1 FROM event_seats x WHERE x.ticket_type_id = tt.id))
      ORDER BY tt.id
      FOR NO KEY UPDATE`;
    await tx.$executeRaw`
      UPDATE ticket_types tt SET quota = c.quota, held = c.held, sold = c.sold, offered = c.offered
      FROM (
        SELECT tt2.id,
          (count(*) FILTER (WHERE tt2.unit = 'SEAT' AND (s.status IN ('AVAILABLE', 'CHECKOUT_HOLD', 'WAITLIST_HOLD') OR (s.status = 'SOLD' AND NOT COALESCE(t.is_complimentary, false)))) + count(DISTINCT (s.section_key, s.row_label)) FILTER (WHERE tt2.unit = 'TABLE' AND (s.status IN ('AVAILABLE', 'CHECKOUT_HOLD', 'WAITLIST_HOLD') OR (s.status = 'SOLD' AND NOT COALESCE(t.is_complimentary, false)))))::int AS quota,
          (count(*) FILTER (WHERE tt2.unit = 'SEAT' AND s.status = 'CHECKOUT_HOLD') + count(DISTINCT (s.section_key, s.row_label)) FILTER (WHERE tt2.unit = 'TABLE' AND s.status = 'CHECKOUT_HOLD'))::int AS held,
          (count(*) FILTER (WHERE tt2.unit = 'SEAT' AND s.status = 'WAITLIST_HOLD') + count(DISTINCT (s.section_key, s.row_label)) FILTER (WHERE tt2.unit = 'TABLE' AND s.status = 'WAITLIST_HOLD'))::int AS offered,
          (count(*) FILTER (WHERE tt2.unit = 'SEAT' AND (s.status = 'SOLD' AND NOT COALESCE(t.is_complimentary, false))) + count(DISTINCT (s.section_key, s.row_label)) FILTER (WHERE tt2.unit = 'TABLE' AND (s.status = 'SOLD' AND NOT COALESCE(t.is_complimentary, false))))::int AS sold
        FROM ticket_types tt2
        LEFT JOIN event_seats s ON s.ticket_type_id = tt2.id
        LEFT JOIN tickets t ON t.id = s.ticket_id
        WHERE tt2.event_id = ${eventId}::uuid
          AND (${only}::uuid[] IS NULL OR tt2.id = ANY(${only}::uuid[]))
          AND (tt2.id = ANY(${alsoTypeIds}::uuid[]) OR EXISTS (SELECT 1 FROM event_seats x WHERE x.ticket_type_id = tt2.id))
        GROUP BY tt2.id, tt2.unit
      ) c
      WHERE tt.id = c.id`;
  }

  // ───────────── Organizer: map ─────────────

  private async lockedEvent(tx: Db, orgId: string, eventId: string) {
    const rows = await tx.$queryRaw<{ id: string }[]>`SELECT id FROM events WHERE id = ${eventId}::uuid AND organization_id = ${orgId}::uuid FOR UPDATE`;
    if (!rows.length) throw new NotFoundException('Event not found');
    const e = await tx.event.findUniqueOrThrow({ where: { id: eventId }, include: { venue: true } });
    if (!EDITABLE_STATUSES.includes(e.status)) throw new ConflictException(`Cannot edit an event that is ${e.status}`);
    return e;
  }

  /** Deletes the event's seats and rules. Refuses (409, rolled back) if any seat is sold or held. */
  private async dropSeats(tx: Db, eventId: string) {
    await tx.eventSection.deleteMany({ where: { eventId } });
    await tx.eventSeat.deleteMany({ where: { eventId, status: { in: ['AVAILABLE', 'UNSOLD'] } } });
    if (await tx.eventSeat.count({ where: { eventId } })) throw new ConflictException('The map cannot change once seats are sold or held');
  }

  async setMap(orgId: string, eventId: string, seatMapVersionId: string, orgVerified: boolean) {
    const { id: versionId, layout, seatMap } = await this.maps.publishedVersion(seatMapVersionId);
    if (!seatMap.isActive) throw new BadRequestException('This venue map is not available');
    const seats = expandSeats(layout);
    const out = await this.prisma.$transaction(async (tx) => {
      const e = await this.lockedEvent(tx, orgId, eventId);
      if (e.seatMapVersionId === versionId) return { event: e, reReview: false, moved: false };
      const touched = await tx.ticketType.findMany({ where: { eventId, eventSeats: { some: {} } }, select: { id: true } });
      await this.dropSeats(tx, eventId);
      const venue = { name: seatMap.venueName, nameMy: seatMap.venueNameMy, address: seatMap.address, city: seatMap.city, latitude: seatMap.latitude, longitude: seatMap.longitude, mapUrl: seatMap.mapUrl };
      const venueId = e.venueId
        ? (await tx.venue.update({ where: { id: e.venueId }, data: venue })).id
        : (await tx.venue.create({ data: venue })).id;
      await tx.eventSeat.createMany({
        data: seats.map((s) => ({ eventId, seatKey: s.seatKey, sectionKey: s.sectionKey, rowLabel: s.rowLabel, seatLabel: s.seatLabel, label: s.label, labelMy: s.labelMy })),
      });
      const reReview = needsReReview(e.status, orgVerified, ['venue']);
      await tx.event.update({ where: { id: eventId }, data: { seatMapVersionId: versionId, venueId, ...(reReview ? { status: 'SUBMITTED', submittedAt: new Date() } : {}) } });
      await this.recountTicketTypes(tx, eventId, touched.map((t) => t.id));
      return { event: e, reReview, moved: this.place(e.venue) !== this.place(venue) };
    });
    await this.afterMapChange(eventId, out.event.publishedAt, out.moved);
    return this.result(eventId, out.reReview);
  }

  async clearMap(orgId: string, eventId: string, orgVerified: boolean) {
    const out = await this.prisma.$transaction(async (tx) => {
      const e = await this.lockedEvent(tx, orgId, eventId);
      if (!e.seatMapVersionId) return { event: e, reReview: false };
      const touched = await tx.ticketType.findMany({ where: { eventId, eventSeats: { some: {} } }, select: { id: true } });
      await this.dropSeats(tx, eventId);
      const reReview = needsReReview(e.status, orgVerified, ['venue']);
      await tx.event.update({ where: { id: eventId }, data: { seatMapVersionId: null, ...(reReview ? { status: 'SUBMITTED', submittedAt: new Date() } : {}) } });
      await this.recountTicketTypes(tx, eventId, touched.map((t) => t.id));
      return { event: e, reReview };
    });
    await this.afterMapChange(eventId, out.event.publishedAt, false);
    return this.result(eventId, out.reReview);
  }

  private place(v: { name?: string | null; address?: string | null; city?: string | null } | null | undefined) {
    return [v?.name, v?.address, v?.city].map((x) => x ?? '').join('|');
  }

  /** Ticket holders of a live listing hear about a new place, as with a venue edit. */
  private async afterMapChange(eventId: string, publishedAt: Date | null, moved: boolean) {
    if (!publishedAt || !moved) return;
    const e = await this.prisma.event.findUniqueOrThrow({ where: { id: eventId }, include: { venue: true } });
    void this.notify.eventChanged({ id: eventId, title: e.title, titleMy: e.titleMy, startsAt: e.startsAt, venue: e.venue?.name ?? null });
  }

  private async result(eventId: string, reReviewRequired: boolean) {
    const e = await this.prisma.event.findUniqueOrThrow({ where: { id: eventId }, include: { venue: true } });
    return {
      id: e.id,
      status: e.status,
      venue: e.venue,
      seating: e.seatMapVersionId ? { seatMapVersionId: e.seatMapVersionId, venueName: e.venue?.name ?? null } : null,
      reReviewRequired,
    };
  }

  // ───────────── Organizer: assignments ─────────────

  async setAssignments(orgId: string, eventId: string, rules: AssignmentRule[]) {
    await this.prisma.$transaction(async (tx) => {
      const e = await this.lockedEvent(tx, orgId, eventId);
      if (!e.seatMapVersionId) throw new ConflictException('This event has no seat map');
      const { layout } = await this.maps.publishedVersion(e.seatMapVersionId);
      const typeRows = await tx.ticketType.findMany({ where: { eventId }, select: { id: true, name: true, sold: true, held: true, unit: true } });
      this.validateRules(rules, layout, new Map(typeRows.map((t) => [t.id, t.unit] as const)));
      await this.assertTablesFree(tx, eventId, layout, rules);
      const before = await tx.ticketType.findMany({ where: { eventId, eventSeats: { some: {} } }, select: { id: true } });
      // A type that sold tickets without seats would have its counters wiped by the recount
      const seated = new Set(before.map((t) => t.id));
      const seatedRule = new Set(rules.filter((r) => layout.sections.find((s) => s.key === r.sectionKey)?.kind !== 'STANDING').map((r) => r.ticketTypeId));
      for (const t of typeRows) {
        if (seatedRule.has(t.id) && !seated.has(t.id) && t.sold + t.held > 0) {
          throw new ConflictException(`${t.name} already has tickets sold without seats; create a new ticket type for seats`);
        }
      }
      await tx.eventSection.deleteMany({ where: { eventId } });
      await tx.eventSection.createMany({ data: rules.map((r) => ({ eventId, sectionKey: r.sectionKey, rowLabel: r.rowLabel ?? null, ticketTypeId: r.ticketTypeId })) });
      // Only seats nobody holds or owns follow the rules; SOLD and CHECKOUT_HOLD keep their type and price.
      await tx.$executeRaw`UPDATE event_seats SET ticket_type_id = NULL WHERE event_id = ${eventId}::uuid AND status IN ('AVAILABLE', 'UNSOLD', 'GUEST_HOLD')`;
      await tx.$executeRaw`
        UPDATE event_seats s SET ticket_type_id = r.ticket_type_id FROM event_sections r
        WHERE s.event_id = ${eventId}::uuid AND r.event_id = s.event_id AND r.section_key = s.section_key AND r.row_label IS NULL
          AND s.status IN ('AVAILABLE', 'UNSOLD', 'GUEST_HOLD')`;
      await tx.$executeRaw`
        UPDATE event_seats s SET ticket_type_id = r.ticket_type_id FROM event_sections r
        WHERE s.event_id = ${eventId}::uuid AND r.event_id = s.event_id AND r.section_key = s.section_key AND r.row_label = s.row_label
          AND s.status IN ('AVAILABLE', 'UNSOLD', 'GUEST_HOLD')`;
      await tx.$executeRaw`
        UPDATE event_seats SET status = CASE WHEN ticket_type_id IS NULL THEN 'UNSOLD'::"SeatStatus" ELSE 'AVAILABLE'::"SeatStatus" END
        WHERE event_id = ${eventId}::uuid AND status IN ('AVAILABLE', 'UNSOLD')`;
      // Seats newly on sale for a type people are waiting for go to the line first (this lock excludes every checkout);
      // never a TABLE type's places (a table is sold whole; reserveAvailableSeats skips them too)
      const waited = await tx.$queryRaw<{ id: string }[]>`
        SELECT DISTINCT w.ticket_type_id::text AS id FROM waitlist_entries w JOIN ticket_types t ON t.id = w.ticket_type_id
        WHERE t.event_id = ${eventId}::uuid AND w.status = 'WAITING' AND t.unit = 'SEAT' ORDER BY 1`;
      for (const w of waited) await reserveAvailableSeats(tx, w.id);
      await this.recountTicketTypes(tx, eventId, before.map((t) => t.id));
    });
    return this.result(eventId, false);
  }

  /** Each table's effective type (its row rule, else its section's rule) by "<section>:<table>"; null when unassigned. */
  private effectiveTableTypes(layout: Layout, rules: { sectionKey: string; rowLabel?: string | null; ticketTypeId: string }[]) {
    const out = new Map<string, string | null>();
    for (const sec of layout.sections) {
      if (sec.kind !== 'TABLES') continue;
      const whole = rules.find((r) => r.sectionKey === sec.key && r.rowLabel == null)?.ticketTypeId ?? null;
      for (const t of sec.tables ?? []) {
        out.set(`${sec.key}:${t.label}`, rules.find((r) => r.sectionKey === sec.key && r.rowLabel === t.label)?.ticketTypeId ?? whole);
      }
    }
    return out;
  }

  /** A table whose effective type changes must have no place held, sold or issued (409 TABLE_IN_USE naming them). */
  private async assertTablesFree(tx: Db, eventId: string, layout: Layout, rules: AssignmentRule[]) {
    if (!layout.sections.some((s) => s.kind === 'TABLES')) return;
    const current = await tx.eventSection.findMany({ where: { eventId }, select: { sectionKey: true, rowLabel: true, ticketTypeId: true } });
    const was = this.effectiveTableTypes(layout, current);
    const will = this.effectiveTableTypes(layout, rules);
    const changed = new Set([...will.keys()].filter((k) => (was.get(k) ?? null) !== (will.get(k) ?? null)));
    if (!changed.size) return;
    const busy = await tx.eventSeat.findMany({
      where: { eventId, sectionKey: { in: layout.sections.filter((s) => s.kind === 'TABLES').map((s) => s.key) }, status: { in: ['CHECKOUT_HOLD', 'GUEST_HOLD', 'WAITLIST_HOLD', 'SOLD'] } },
      select: { sectionKey: true, rowLabel: true },
    });
    const tables = [...new Set(busy.map((b) => `${b.sectionKey}:${b.rowLabel}`).filter((k) => changed.has(k)))].sort();
    if (tables.length) throw new ConflictException({ message: 'A table that is held or sold keeps its ticket type', reasonCode: 'TABLE_IN_USE', tables });
  }

  private validateRules(rules: AssignmentRule[], layout: Layout, eventTypes: Map<string, 'SEAT' | 'TABLE'>) {
    const seen = new Set<string>();
    const used = new Set<string>();
    for (const r of rules) {
      const sec = layout.sections.find((s) => s.key === r.sectionKey);
      if (!sec) throw new BadRequestException(`Unknown section "${r.sectionKey}"`);
      if (r.rowLabel != null) {
        if (sec.kind === 'STANDING') throw new BadRequestException(`Section "${r.sectionKey}" is standing and has no rows`);
        if (sec.kind === 'TABLES') {
          if (!sec.tables?.some((t) => t.label === r.rowLabel)) throw new BadRequestException(`Unknown table "${r.rowLabel}" in section "${r.sectionKey}"`);
        } else if (!sec.rows?.some((row) => row.label === r.rowLabel)) throw new BadRequestException(`Unknown row "${r.rowLabel}" in section "${r.sectionKey}"`);
      }
      const unit = eventTypes.get(r.ticketTypeId);
      if (!unit) throw new BadRequestException('Unknown ticket type for this event');
      if (unit === 'TABLE' && sec.kind !== 'TABLES') {
        throw new BadRequestException({ message: 'A ticket type priced per table can only be assigned to tables', reasonCode: 'TABLE_TYPE_NEEDS_TABLES' });
      }
      const k = JSON.stringify([r.sectionKey, r.rowLabel ?? null]);
      if (seen.has(k)) throw new BadRequestException(`More than one rule for section "${r.sectionKey}"${r.rowLabel != null ? ` row "${r.rowLabel}"` : ''}`);
      seen.add(k);
      if (sec.kind !== 'STANDING') used.add(r.ticketTypeId);
    }
    if (used.size > MAX_SEATED_TYPES) throw new BadRequestException(`At most ${MAX_SEATED_TYPES} seated ticket types per event`);
  }

  /** Organizer view: layout, rules, per-type counts and every seat's state. Unseated events get an empty shape. */
  async overview(orgId: string, eventId: string) {
    const e = await this.prisma.event.findFirst({ where: { id: eventId, organizationId: orgId } });
    if (!e) throw new NotFoundException('Event not found');
    if (!e.seatMapVersionId) return { layout: null, versionId: null, rules: [], counts: {}, colors: {}, seats: [] };
    const { layout } = await this.maps.publishedVersion(e.seatMapVersionId);
    const [rules, seats, counted, types] = await Promise.all([
      this.prisma.eventSection.findMany({ where: { eventId }, select: { sectionKey: true, rowLabel: true, ticketTypeId: true }, orderBy: [{ sectionKey: 'asc' }, { rowLabel: 'asc' }] }),
      this.prisma.eventSeat.findMany({ where: { eventId }, select: { seatKey: true, status: true, ticketTypeId: true, holdLabel: true } }),
      this.prisma.$queryRaw<{ ticket_type_id: string; available: number; held: number; offered: number; guest: number; sold: number; comp: number; t_available: number; t_held: number; t_guest: number; t_sold: number; t_comp: number; t_total: number }[]>`
        SELECT s.ticket_type_id,
          count(*) FILTER (WHERE s.status = 'AVAILABLE')::int AS available,
          count(*) FILTER (WHERE s.status = 'CHECKOUT_HOLD')::int AS held,
          count(*) FILTER (WHERE s.status = 'WAITLIST_HOLD')::int AS offered,
          count(*) FILTER (WHERE s.status = 'GUEST_HOLD')::int AS guest,
          count(*) FILTER (WHERE s.status = 'SOLD' AND NOT COALESCE(t.is_complimentary, false))::int AS sold,
          count(*) FILTER (WHERE s.status = 'SOLD' AND COALESCE(t.is_complimentary, false))::int AS comp,
          count(DISTINCT (s.section_key, s.row_label)) FILTER (WHERE tt.unit = 'TABLE' AND s.status = 'AVAILABLE')::int AS t_available,
          count(DISTINCT (s.section_key, s.row_label)) FILTER (WHERE tt.unit = 'TABLE' AND s.status = 'CHECKOUT_HOLD')::int AS t_held,
          count(DISTINCT (s.section_key, s.row_label)) FILTER (WHERE tt.unit = 'TABLE' AND s.status = 'GUEST_HOLD')::int AS t_guest,
          count(DISTINCT (s.section_key, s.row_label)) FILTER (WHERE tt.unit = 'TABLE' AND s.status = 'SOLD' AND NOT COALESCE(t.is_complimentary, false))::int AS t_sold,
          count(DISTINCT (s.section_key, s.row_label)) FILTER (WHERE tt.unit = 'TABLE' AND s.status = 'SOLD' AND COALESCE(t.is_complimentary, false))::int AS t_comp,
          count(DISTINCT (s.section_key, s.row_label)) FILTER (WHERE tt.unit = 'TABLE')::int AS t_total
        FROM event_seats s JOIN ticket_types tt ON tt.id = s.ticket_type_id LEFT JOIN tickets t ON t.id = s.ticket_id
        WHERE s.event_id = ${eventId}::uuid
        GROUP BY s.ticket_type_id`,
      this.prisma.ticketType.findMany({ where: { eventId }, orderBy: [{ priceMmk: 'asc' }, { id: 'asc' }], select: { id: true, color: true, unit: true, _count: { select: { eventSeats: true } } } }),
    ]);
    // The buyer apps' colours (loadAvailability): types with a row seat, then table-only types, then types without seats yet
    const expanded = expandSeats(layout);
    const tablePlace = new Set(expanded.filter((x) => x.tableKey).map((x) => x.seatKey));
    const hasRow = new Set(seats.filter((x) => x.ticketTypeId && !tablePlace.has(x.seatKey)).map((x) => x.ticketTypeId!));
    const seatedTypes = types.filter((t) => t._count.eventSeats > 0);
    const colors: Record<string, string> = {};
    [...seatedTypes.filter((t) => hasRow.has(t.id)), ...seatedTypes.filter((t) => !hasRow.has(t.id)), ...types.filter((t) => t._count.eventSeats === 0)].forEach((t, i) => (colors[t.id] = seatTypeColor(t, i)));
    const order = new Map(expanded.map((x, i) => [x.seatKey, i]));
    seats.sort((a, b) => (order.get(a.seatKey) ?? 0) - (order.get(b.seatKey) ?? 0));
    const tableTypes = new Set(types.filter((t) => t.unit === 'TABLE').map((t) => t.id));
    const counts: Record<string, { available: number; held: number; offered: number; guest: number; sold: number; comp: number; tables?: { available: number; held: number; guest: number; sold: number; comp: number; total: number } }> = {};
    for (const c of counted) {
      counts[c.ticket_type_id] = { available: c.available, held: c.held, offered: c.offered, guest: c.guest, sold: c.sold, comp: c.comp };
      if (tableTypes.has(c.ticket_type_id)) counts[c.ticket_type_id].tables = { available: c.t_available, held: c.t_held, guest: c.t_guest, sold: c.t_sold, comp: c.t_comp, total: c.t_total };
    }
    return { layout, versionId: e.seatMapVersionId, rules, counts, colors, seats };
  }

  // ───────────── Public availability ─────────────

  /** Layout and seat order never change for a version; kept long. */
  private readonly layouts = new MicroCache<{ layout: Layout; index: Map<string, number>; seats: ExpandedSeat[]; aisles: Set<string>; outlines: TableOutline[]; tables: Map<string, TableInfo> }>(process.env.NODE_ENV === 'test' ? 0 : 600_000, 50);
  /** Types and seat status change with every order; fresh for 2 s per pod, then served stale up to 8 s more while refreshing. */
  private readonly availability = new MicroCache<{ id: string; versionId: string; types: unknown[]; tableTypes?: unknown[]; seatTypes: string; status: string }>(Math.min(publicCacheMs(2000), 2000), 500, {
    // Ordering always re-checks seats in the DB, so a stale map can't oversell.
    staleMs: Math.min(publicCacheMs(2000), 2000) > 0 ? 8000 : 0,
  });

  async publicSeats(idOrSlug: string) {
    const a = await this.availability.get(idOrSlug, () => this.loadAvailability(idOrSlug));
    const { layout } = await this.layouts.get(a.versionId, () => this.loadLayout(a.versionId));
    return { versionId: a.versionId, layout, types: a.types, ...(a.tableTypes ? { tableTypes: a.tableTypes } : {}), seatTypes: a.seatTypes, status: a.status };
  }

  /**
   * Best available seats of a type for a public event. Holds nothing; null when no good block/section exists.
   * WAITLIST_HOLD seats are skipped, except the seats offered to `own` (a live offer of that user; anyone else's
   * entry id is ignored). A TABLE type is offered whole free tables (`quantity` tables, at most its per-order limit);
   * any other type, by-the-seat tables included, gets today's algorithm, to which a table is one row.
   */
  async bestSeats(idOrSlug: string, ticketTypeId: string, quantity: number, own?: { userId: string; waitlistEntryId: string }): Promise<string[] | null> {
    const isUuid = /^[0-9a-f-]{36}$/i.test(idOrSlug);
    const e = await this.prisma.event.findFirst({
      where: { ...(isUuid ? { id: idOrSlug } : { slug: idOrSlug }), status: { in: [...VISIBLE] } },
      select: { id: true, seatMapVersionId: true },
    });
    if (!e || !e.seatMapVersionId) throw new NotFoundException('Seated event not found');
    const versionId = e.seatMapVersionId;
    const [{ layout, seats, aisles, outlines }, type, rows] = await Promise.all([
      this.layouts.get(versionId, () => this.loadLayout(versionId)),
      this.prisma.ticketType.findFirst({ where: { id: ticketTypeId, eventId: e.id, eventSeats: { some: {} } }, select: { id: true, unit: true, maxPerOrder: true } }),
      this.prisma.eventSeat.findMany({ where: { eventId: e.id, ticketTypeId }, select: { seatKey: true, status: true, waitlistEntryId: true } }),
    ]);
    if (!type) throw new NotFoundException('Seated ticket type not found');
    if (type.unit === 'TABLE' && quantity > type.maxPerOrder) throw new BadRequestException(`At most ${type.maxPerOrder} tables per order`);
    const offer = own
      ? await this.prisma.waitlistEntry.findFirst({
          where: { id: own.waitlistEntryId, userId: own.userId, ticketTypeId, status: 'OFFERED', offerExpiresAt: { gt: new Date() } },
          select: { id: true },
        })
      : null;
    const mine = (r: { status: string; waitlistEntryId: string | null }) => !!offer && r.status === 'WAITLIST_HOLD' && r.waitlistEntryId === offer.id;
    const status = new Map(rows.map((r) => [r.seatKey, mine(r) ? 'AVAILABLE' : (r.status as string)]));
    const states = seats.map((s) => ({ ...s, status: status.get(s.seatKey) ?? 'UNSOLD', ticketTypeId: status.has(s.seatKey) ? ticketTypeId : null }));
    if (type.unit === 'TABLE') return bestTables(states, outlines, stageCentre(layout), ticketTypeId, quantity);
    return bestAvailable(states, stageCentre(layout), ticketTypeId, quantity, aisles);
  }

  /** The tables of an event's map by key, with their names and places (empty without a map). */
  async tablesOfEvent(eventId: string): Promise<Map<string, TableInfo>> {
    const e = await this.prisma.event.findUnique({ where: { id: eventId }, select: { seatMapVersionId: true } });
    const versionId = e?.seatMapVersionId;
    if (!versionId) return new Map();
    return (await this.layouts.get(versionId, () => this.loadLayout(versionId))).tables;
  }

  private async loadLayout(versionId: string) {
    const { layout } = await this.maps.publishedVersion(versionId);
    const seats = expandSeats(layout);
    return { layout, index: new Map(seats.map((s, i) => [s.seatKey, i] as const)), seats, aisles: aisleKeys(layout), outlines: expandTables(layout), tables: tableInfo(layout) };
  }

  private async loadAvailability(idOrSlug: string) {
    const isUuid = /^[0-9a-f-]{36}$/i.test(idOrSlug);
    const e = await this.prisma.event.findFirst({
      where: { ...(isUuid ? { id: idOrSlug } : { slug: idOrSlug }), status: { in: [...VISIBLE] } },
      select: { id: true, seatMapVersionId: true },
    });
    if (!e || !e.seatMapVersionId) throw new NotFoundException('Seated event not found');
    const versionId = e.seatMapVersionId;
    const { index, seats: expanded } = await this.layouts.get(versionId, () => this.loadLayout(versionId));
    const [found, seats] = await Promise.all([
      this.prisma.ticketType.findMany({ where: { eventId: e.id, eventSeats: { some: {} } }, orderBy: [{ priceMmk: 'asc' }, { id: 'asc' }], include: { priceSteps: true } }),
      this.prisma.eventSeat.findMany({ where: { eventId: e.id }, select: { seatKey: true, ticketTypeId: true, status: true } }),
    ]);
    // Types with a row seat keep their place (and their index) as before; types whose every seat is a table place
    // are listed apart, indexed after them, so an app that predates tables never reads them (key absent when none)
    const rowTypes = new Set<string>();
    const tableSizes = new Map<string, Map<string, number>>(); // type → table → places
    for (const s of seats) {
      const i = index.get(s.seatKey);
      const tk = i === undefined ? undefined : expanded[i].tableKey;
      if (!s.ticketTypeId || i === undefined) continue;
      if (!tk) rowTypes.add(s.ticketTypeId);
      else {
        const m = tableSizes.get(s.ticketTypeId) ?? new Map<string, number>();
        m.set(tk, (m.get(tk) ?? 0) + 1);
        tableSizes.set(s.ticketTypeId, m);
      }
    }
    // Only a type whose seats are all table places moves; one with no seat in this layout stays in `types` as before
    const types = found.filter((t) => rowTypes.has(t.id) || !tableSizes.has(t.id));
    const tableTypes = found.filter((t) => !rowTypes.has(t.id) && tableSizes.has(t.id));
    const typeIndex = new Map([...types, ...tableTypes].map((t, i) => [t.id, i]));
    const seatTypes = new Array<string>(index.size).fill('-');
    const status = new Array<string>(index.size).fill('U');
    for (const s of seats) {
      const i = index.get(s.seatKey);
      if (i === undefined) continue;
      const ti = s.ticketTypeId ? typeIndex.get(s.ticketTypeId) : undefined;
      if (ti !== undefined && ti < MAX_SEATED_TYPES) seatTypes[i] = TYPE_CHARS[ti];
      status[i] = STATUS_CHAR[s.status] ?? 'U';
    }
    const item = (t: (typeof found)[number], i: number) => {
      const now = new Date();
      const next = nextStep(t.priceSteps, now);
      // Colour and order stay by the base price; only the price shown is the current one
      return {
        id: t.id,
        name: t.name,
        nameMy: t.nameMy,
        priceMmk: mmk(currentPrice(t.priceMmk, t.priceSteps, now)),
        basePriceMmk: mmk(t.priceMmk),
        nextPrice: next ? { priceMmk: mmk(next.priceMmk), startsAt: next.startsAt } : null,
        color: seatTypeColor(t, i),
        ...(t.unit === 'TABLE' ? { unit: 'TABLE' as const, places: Math.max(0, ...(tableSizes.get(t.id)?.values() ?? [])) } : {}),
      };
    };
    return {
      id: e.id,
      versionId,
      types: types.map((t, i) => item(t, i)),
      ...(tableTypes.length ? { tableTypes: tableTypes.map((t, i) => item(t, types.length + i)) } : {}),
      seatTypes: seatTypes.join(''),
      status: status.join(''),
    };
  }
}

/**
 * Places for the event-wide totals: seated types count places from event_seats (comps out, as in the recount),
 * standing and unseated types count their own counters. `capacityPlaces` is what is on offer (available, held,
 * reserved or sold), `soldPlaces` the paid or direct-sold places.
 */
export async function placeTotals(db: Db, eventId: string): Promise<{ soldPlaces: number; capacityPlaces: number }> {
  const [seated] = await db.$queryRaw<{ capacity: number; sold: number }[]>`
    SELECT count(*) FILTER (WHERE s.status IN ('AVAILABLE', 'CHECKOUT_HOLD', 'WAITLIST_HOLD') OR (s.status = 'SOLD' AND NOT COALESCE(t.is_complimentary, false)))::int AS capacity,
      count(*) FILTER (WHERE s.status = 'SOLD' AND NOT COALESCE(t.is_complimentary, false))::int AS sold
    FROM event_seats s JOIN ticket_types tt ON tt.id = s.ticket_type_id LEFT JOIN tickets t ON t.id = s.ticket_id
    WHERE s.event_id = ${eventId}::uuid`;
  const [counted] = await db.$queryRaw<{ capacity: number; sold: number }[]>`
    SELECT COALESCE(sum(tt.quota), 0)::int AS capacity, COALESCE(sum(tt.sold), 0)::int AS sold
    FROM ticket_types tt
    WHERE tt.event_id = ${eventId}::uuid AND NOT EXISTS (SELECT 1 FROM event_seats x WHERE x.ticket_type_id = tt.id)`;
  return { soldPlaces: seated.sold + counted.sold, capacityPlaces: seated.capacity + counted.capacity };
}
