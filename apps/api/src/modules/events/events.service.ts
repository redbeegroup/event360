import { BadRequestException, ConflictException, Injectable, NotFoundException, OnModuleDestroy } from '@nestjs/common';
import type { Event, EventStatus, Prisma } from '@prisma/client';
import { makeSlug, maskPhone, mmk } from '../../common/util';
import { guestOfName } from '../tickets/hosting';
import { MediaService } from '../media/media.module';
import { NotifyService } from '../notifications/notify.service';
import { MicroCache, publicCacheMs } from '../../common/micro-cache';
import { currentPrice, nextStep } from '../payments/pricing';
import { PrismaService } from '../prisma/prisma.service';
import { reserveFreed } from '../waitlist/waitlist-stock';
import { shareLockEvent } from '../seating/seat-claims';
import { randomUUID } from 'crypto';
import { effectiveGroups, toGroupDto, toInfoCardDto } from './conference-groups';
import { COMPANY_ORDER, toCompanyDto } from '../community/companies';
import { dryRunResult } from '../../common/dry-run';
import {
  CreateEventDto,
  FaqItemDto,
  ListEventsQuery,
  MediaItemDto,
  OrgProfileDto,
  PriceStepsDto,
  PerformerItemDto,
  SessionItemDto,
  TicketTypeDto,
  UpdateEventDto,
  UpdateTicketTypeDto,
} from './events.dto';

/** Fields whose change on a published event needs re-review when the organizer is not verified. */
const REVIEWED_FIELDS: (keyof UpdateEventDto)[] = [
  'title', 'titleMy', 'summary', 'summaryMy', 'description', 'descriptionMy', 'coverImageKey', 'startsAt', 'endsAt', 'venue', 'categoryId',
  'dressCode', 'dressCodeMy', 'languages', 'languagesMy', 'parking', 'parkingMy', 'accessibility', 'accessibilityMy',
  'whatToBring', 'whatToBringMy', 'terms', 'termsMy', 'refundPolicy', 'refundPolicyMy', 'ageMin',
];
export const EDITABLE_STATUSES: EventStatus[] = ['DRAFT', 'SUBMITTED', 'REJECTED', 'PUBLISHED'];
const EDITABLE = EDITABLE_STATUSES;

/**
 * Extra data for every transition to PUBLISHED (approve, and submit by a verified organizer). Listed by default
 * starts counting when the setting takes effect: when it waited for review (or the event was never published), that
 * is now. An existing date is kept.
 */
export function onPublish(e: Pick<Event, 'community' | 'attendeeListMode' | 'attendeeListDefaultSince'>): { attendeeListDefaultSince?: Date } {
  return e.community && e.attendeeListMode === 'DEFAULT_LISTED' && !e.attendeeListDefaultSince ? { attendeeListDefaultSince: new Date() } : {};
}

/** True when editing `changed` fields of a PUBLISHED event by an unverified organizer must send it back to review. */
export function needsReReview(status: EventStatus, orgVerified: boolean, changed: readonly string[]): boolean {
  return status === 'PUBLISHED' && !orgVerified && (REVIEWED_FIELDS as readonly string[]).some((f) => changed.includes(f));
}

/** "" and a missing value are nothing entered, the same as a stored null. */
const blank = (v: unknown) => (v === '' || v === undefined ? null : v);

/**
 * True when a replace-all list (matched by position) differs from what is stored: another count, another order, or
 * another value in one of `fields` ("" and null alike). The FAQ and gallery editors re-review only then.
 */
export function listChanged(before: readonly object[], after: readonly object[], fields: readonly string[]): boolean {
  return before.length !== after.length || before.some((b, i) => fields.some((f) => blank((b as Record<string, unknown>)[f]) !== blank((after[i] as Record<string, unknown>)[f])));
}

const cardInclude = {
  category: { select: { id: true, slug: true, nameEn: true, nameMy: true, parent: { select: { slug: true, nameEn: true, nameMy: true } } } },
  venue: true,
  organization: { select: { id: true, name: true, slug: true, kycStatus: true, logoUrl: true } },
  groupDiscounts: { orderBy: { minQuantity: 'asc' as const }, select: { minQuantity: true, percentBp: true } },
  ticketTypes: { orderBy: { priceMmk: 'asc' as const }, include: { _count: { select: { eventSeats: true } }, priceSteps: { orderBy: { startsAt: 'asc' as const } } } },
} satisfies Prisma.EventInclude;
type EventWithRelations = Prisma.EventGetPayload<{ include: typeof cardInclude }>;

/** Single-event views also load schedule, lineup, gallery and FAQ. */
const fullInclude = {
  ...cardInclude,
  sessions: {
    orderBy: { startsAt: 'asc' as const },
    include: {
      groups: { select: { groupId: true, group: { select: { sortOrder: true, name: true } } } },
      performers: { orderBy: { sortOrder: 'asc' as const }, select: { performerId: true } },
    },
  },
  groups: { orderBy: [{ sortOrder: 'asc' as const }, { name: 'asc' as const }] },
  dayNotes: { orderBy: { day: 'asc' as const } },
  infoCards: { where: { isPublic: true }, orderBy: { sortOrder: 'asc' as const } },
  performers: { orderBy: { sortOrder: 'asc' as const } },
  media: { orderBy: { sortOrder: 'asc' as const } },
  faqs: { orderBy: { sortOrder: 'asc' as const } },
  // Organizer content; the public detail shows them only with community on and companiesPublic (see details())
  companies: { orderBy: COMPANY_ORDER },
} satisfies Prisma.EventInclude;
type EventFull = Prisma.EventGetPayload<{ include: typeof fullInclude }>;

/**
 * Organizer and admin views: like fullInclude, but with every info card (holder-only ones too, for editing) and
 * each group's ticket types. The public detail never uses this.
 */
const staffInclude = {
  ...fullInclude,
  groups: { ...fullInclude.groups, include: { ticketTypes: { select: { ticketTypeId: true } } } },
  infoCards: { orderBy: { sortOrder: 'asc' as const } },
} satisfies Prisma.EventInclude;

/** The Yangon calendar date (fixed +6:30) of an instant, as YYYY-MM-DD. */
const yangonDay = (d: Date) => new Date(d.getTime() + 6.5 * 3600_000).toISOString().slice(0, 10);

const pick = <T extends object, K extends keyof T>(o: T, keys: readonly K[]) =>
  Object.fromEntries(keys.map((k) => [k, o[k]])) as Pick<T, K>;
const PRACTICAL = [
  'ageMin', 'dressCode', 'dressCodeMy', 'languages', 'languagesMy', 'parking', 'parkingMy',
  'accessibility', 'accessibilityMy', 'whatToBring', 'whatToBringMy', 'terms', 'termsMy', 'refundPolicy', 'refundPolicyMy',
] as const;

/** A ticket type row as the API shows it: `unit` only when it is TABLE (every other response is as before tables). */
const typeRow = <T extends { unit: string }>({ unit, ...rest }: T) => (unit === 'TABLE' ? { ...rest, unit } : rest);

@Injectable()
export class EventsService implements OnModuleDestroy {
  constructor(
    private readonly prisma: PrismaService,
    private readonly media: MediaService,
    private readonly notify: NotifyService,
  ) {}

  // ───────────── Serialization ─────────────

  toDto(e: EventWithRelations | EventFull, opts: { full?: boolean; staff?: boolean } = {}) {
    const now = new Date();
    const tickets = e.ticketTypes.map((t) => {
      const next = nextStep(t.priceSteps, now);
      return {
      id: t.id,
      name: t.name,
      nameMy: t.nameMy,
      priceMmk: mmk(currentPrice(t.priceMmk, t.priceSteps, now)),
      basePriceMmk: mmk(t.priceMmk),
      nextPrice: next ? { priceMmk: mmk(next.priceMmk), startsAt: next.startsAt } : null,
      quota: t.quota,
      // Stock reserved for the waitlist is not for sale; nor is a TABLE type on no table yet (it is sold only through
      // the seat map, so an older app must not offer it by quantity, and the event can read sold out without it)
      remaining: t.unit === 'TABLE' && t._count.eventSeats === 0 ? 0 : Math.max(0, t.quota - t.sold - t.held - t.offered),
      maxPerOrder: t.maxPerOrder,
      deliveryMode: t.deliveryMode,
      salesStartAt: t.salesStartAt,
      salesEndAt: t.salesEndAt,
      color: t.color,
      seated: t._count.eventSeats > 0,
      ...(t.unit === 'TABLE' ? { unit: 'TABLE' as const } : {}), // quota, remaining and sold then count tables
      ...(opts.full ? { sold: t.sold, priceSteps: t.priceSteps.map((x) => ({ startsAt: x.startsAt, priceMmk: mmk(x.priceMmk) })) } : {}),
      };
    });
    return {
      id: e.id,
      slug: e.slug,
      status: e.status,
      title: e.title,
      titleMy: e.titleMy,
      summary: e.summary,
      summaryMy: e.summaryMy,
      ...(opts.full ? { description: e.description, descriptionMy: e.descriptionMy, rejectionReason: e.rejectionReason } : {}),
      coverImageKey: e.coverImageUrl,
      coverImageUrl: this.media.url(e.coverImageUrl),
      format: e.format,
      visibility: e.visibility,
      isFree: e.isFree,
      minPriceMmk: tickets.length ? Math.min(...tickets.map((t) => t.priceMmk)) : null,
      startsAt: e.startsAt,
      endsAt: e.endsAt,
      publishedAt: e.publishedAt,
      category: e.category,
      venue: e.venue,
      seating: e.seatMapVersionId ? { seatMapVersionId: e.seatMapVersionId, venueName: e.venue?.name ?? null } : null,
      organization: { ...e.organization, logoUrl: this.media.url(e.organization.logoUrl) },
      ...(opts.full ? this.details(e, !!opts.staff) : {}),
      // Staff only, and only once cancelled: decides whether the organizer may still undo direct sales
      ...(opts.staff && e.cancelledAt ? { cancelledAt: e.cancelledAt } : {}),
      // Staff only, and only when the cut-off for changes to shared places is on (the public detail never shows it)
      ...(opts.staff && e.placeChangesCloseHours !== null ? { placeChangesCloseHours: e.placeChangesCloseHours } : {}),
      ticketTypes: tickets,
      groupDiscounts: e.groupDiscounts,
      soldOut: tickets.length > 0 && tickets.every((t) => t.remaining === 0),
      transfersEnabled: e.transfersEnabled,
      transferCutoffHours: e.transferCutoffHours,
    };
  }

  /** Practical info, terms and (when loaded) schedule, lineup, gallery, FAQ. */
  private details(e: EventWithRelations | EventFull, staff: boolean) {
    const full = 'sessions' in e ? e : null;
    const guide = e.conferenceGuide;
    return {
      ...pick(e, PRACTICAL),
      sessions:
        full?.sessions.map((x) => ({
          ...pick(x, ['id', 'title', 'titleMy', 'description', 'descriptionMy', 'location', 'startsAt', 'endsAt'] as const),
          ...(guide ? pick(x, ['kind', 'kindMy', 'dressCode', 'dressCodeMy', 'doorsAt', 'note', 'noteMy'] as const) : {}),
          // Staff always see the links (even with the switch off, so a line-up edit can warn before dropping a speaker); the public detail only with the switch on
          ...(guide || staff
            ? {
                groupIds: [...x.groups].sort((a, b) => a.group.sortOrder - b.group.sortOrder || a.group.name.localeCompare(b.group.name)).map((g) => g.groupId),
                performerIds: x.performers.map((p) => p.performerId),
              }
            : {}),
        })) ?? [],
      performers:
        full?.performers.map((x) => ({
          ...pick(x, ['id', 'name', 'nameMy', 'role', 'roleMy', 'bio', 'bioMy'] as const),
          photoKey: x.photoKey,
          photoUrl: this.media.url(x.photoKey),
        })) ?? [],
      media: full?.media.map((x) => ({ id: x.id, key: x.key, url: this.media.url(x.key), caption: x.caption, captionMy: x.captionMy })) ?? [],
      faqs: full?.faqs.map((x) => pick(x, ['id', 'question', 'questionMy', 'answer', 'answerMy'] as const)) ?? [],
      conferenceGuide: guide,
      ...(guide
        ? {
            groups:
              full?.groups.map((g) => {
                const links = (g as { ticketTypes?: { ticketTypeId: string }[] }).ticketTypes;
                return staff ? { ...toGroupDto(g), ticketTypeIds: links?.map((l) => l.ticketTypeId) ?? [] } : toGroupDto(g);
              }) ?? [],
            dayNotes:
              full?.dayNotes.filter((n) => staff || (n.day.toISOString().slice(0, 10) >= yangonDay(e.startsAt) && n.day.toISOString().slice(0, 10) <= yangonDay(e.endsAt))).map((n) => ({ day: n.day.toISOString().slice(0, 10), title: n.title, titleMy: n.titleMy, body: n.body, bodyMy: n.bodyMy })) ?? [],
            infoCards: full?.infoCards.map(toInfoCardDto) ?? [], // public cards only, unless staffInclude loaded them all
          }
        : {}),
      // Event community: settings only, never any person or post (those are holder-only endpoints)
      community: e.community,
      ...(e.community
        ? {
            attendeeListMode: e.attendeeListMode,
            needsLeads: e.needsLeads,
            companiesPublic: e.companiesPublic,
            ...(e.companiesPublic || staff ? { companies: full?.companies.map((c) => toCompanyDto(c, (k) => this.media.url(k))) ?? [] } : {}),
            ...(staff ? { attendeeListDefaultSince: e.attendeeListDefaultSince } : {}),
          }
        : // Staff see the stored settings while off too, so an editor can show what switching on would mean
          staff
          ? { attendeeListMode: e.attendeeListMode, needsLeads: e.needsLeads, companiesPublic: e.companiesPublic }
          : {}),
    };
  }

  // ───────────── Public ─────────────

  // Public responses are the same for everyone: keep them briefly per pod (see MicroCache)
  private readonly publicLists = new MicroCache<unknown>(publicCacheMs());
  private readonly publicEvents = new MicroCache<{ id: string; dto: unknown }>(publicCacheMs());

  /** Drops an event's public detail from this pod's cache (keyed by id and by slug) after an edit that hides something. */
  forgetPublic(e: { id: string; slug: string }) {
    this.publicEvents.delete(e.id);
    this.publicEvents.delete(e.slug);
  }

  listPublic(q: ListEventsQuery) {
    const key = JSON.stringify(Object.entries(q ?? {}).sort());
    return this.publicLists.get(key, () => this.loadPublicList(q)) as ReturnType<EventsService['loadPublicList']>;
  }

  private async loadPublicList(q: ListEventsQuery) {
    const page = q.page ?? 1;
    const limit = q.limit ?? 20;
    const where: Prisma.EventWhereInput = {
      status: 'PUBLISHED',
      visibility: 'PUBLIC',
      endsAt: { gte: q.from ? new Date(q.from) : new Date() },
      ...(q.to ? { startsAt: { lte: new Date(q.to) } } : {}),
      ...(q.free ? { isFree: q.free === 'true' } : {}),
      ...(q.format ? { format: q.format } : {}),
      ...(q.city ? { venue: { city: { equals: q.city, mode: 'insensitive' } } } : {}),
    };
    if (q.category) {
      const cat = await this.prisma.category.findUnique({ where: { slug: q.category }, include: { children: { select: { id: true } } } });
      if (!cat) return { items: [], page, limit, total: 0 };
      where.categoryId = { in: [cat.id, ...cat.children.map((c) => c.id)] };
    }
    if (q.q?.trim()) {
      const term = q.q.trim();
      where.OR = (['title', 'titleMy', 'summary', 'summaryMy'] as const).map((f) => ({ [f]: { contains: term, mode: 'insensitive' } }));
    }
    const [total, rows] = await Promise.all([
      this.prisma.event.count({ where }),
      this.prisma.event.findMany({ where, include: cardInclude, orderBy: { startsAt: 'asc' }, skip: (page - 1) * limit, take: limit }),
    ]);
    return { items: rows.map((e) => this.toDto(e)), page, limit, total };
  }

  /** Detail by id or slug. Private events are reachable by direct link, never listed. */
  async getPublic(idOrSlug: string) {
    const hit = await this.publicEvents.get(idOrSlug, async () => {
      const isUuid = /^[0-9a-f-]{36}$/i.test(idOrSlug);
      const e = await this.prisma.event.findFirst({
        where: { ...(isUuid ? { id: idOrSlug } : { slug: idOrSlug }), status: { in: ['PUBLISHED', 'ONGOING', 'COMPLETED', 'CANCELLED'] } },
        include: fullInclude,
      });
      if (!e) throw new NotFoundException('Event not found');
      return { id: e.id, dto: this.toDto(e, { full: true }) };
    });
    this.countView(hit.id);
    return hit.dto as ReturnType<EventsService['toDto']>;
  }

  /**
   * Daily page-view counter (Myanmar date) for the organizer dashboard. Views are added up in memory and
   * written every 10 s: one write per event instead of one per page view, so a popular event's
   * counter row doesn't become a queue of locked updates during an on-sale rush.
   */
  private pendingViews = new Map<string, number>();
  private viewTimer?: NodeJS.Timeout;

  private countView(eventId: string) {
    const day = new Date(Date.now() + 6.5 * 3600e3).toISOString().slice(0, 10);
    const key = `${eventId}|${day}`;
    this.pendingViews.set(key, (this.pendingViews.get(key) ?? 0) + 1);
    if (!this.viewTimer) {
      this.viewTimer = setTimeout(() => void this.flushViews(), 10_000);
      this.viewTimer.unref();
    }
  }

  async flushViews() {
    if (this.viewTimer) clearTimeout(this.viewTimer);
    this.viewTimer = undefined;
    const batch = [...this.pendingViews];
    this.pendingViews.clear();
    for (const [key, n] of batch) {
      const [eventId, day] = key.split('|');
      await this.prisma.$executeRaw`
        INSERT INTO event_daily_stats (event_id, day, views) VALUES (${eventId}::uuid, ${day}::date, ${n})
        ON CONFLICT (event_id, day) DO UPDATE SET views = event_daily_stats.views + ${n}`.catch(() => undefined);
    }
  }

  async onModuleDestroy() {
    await this.flushViews();
  }

  // ───────────── Organizer ─────────────

  listForOrg(organizationId: string) {
    return this.prisma.event
      .findMany({ where: { organizationId }, include: cardInclude, orderBy: { startsAt: 'desc' } })
      .then((rows) => rows.map((e) => this.toDto(e, { full: true, staff: true })));
  }

  async getForOrg(organizationId: string, id: string) {
    const e = await this.prisma.event.findFirst({ where: { id, organizationId }, include: staffInclude });
    if (!e) throw new NotFoundException('Event not found');
    return this.toDto(e, { full: true, staff: true });
  }

  private validateDates(startsAt: Date, endsAt: Date) {
    if (endsAt <= startsAt) throw new BadRequestException('endsAt must be after startsAt');
  }

  private async assertCategory(categoryId: string) {
    const c = await this.prisma.category.findUnique({ where: { id: categoryId } });
    if (!c || !c.isActive) throw new BadRequestException('Unknown category');
  }

  async create(organizationId: string, dto: CreateEventDto) {
    await this.assertCategory(dto.categoryId);
    const startsAt = new Date(dto.startsAt);
    const endsAt = new Date(dto.endsAt);
    this.validateDates(startsAt, endsAt);
    if (dto.coverImageKey && !this.media.isOwnKey(dto.coverImageKey)) throw new BadRequestException('Invalid coverImageKey');
    const e = await this.prisma.event.create({
      data: {
        organization: { connect: { id: organizationId } },
        category: { connect: { id: dto.categoryId } },
        title: dto.title,
        titleMy: dto.titleMy,
        slug: makeSlug(dto.title),
        summary: dto.summary,
        summaryMy: dto.summaryMy,
        description: dto.description,
        descriptionMy: dto.descriptionMy,
        coverImageUrl: dto.coverImageKey,
        format: dto.format,
        visibility: dto.visibility ?? 'PUBLIC',
        startsAt,
        endsAt,
        ...pick(dto, PRACTICAL),
        // undefined falls back to the column defaults (Prisma ignores undefined); the cut-off is off (null) unless sent
        transfersEnabled: dto.transfersEnabled,
        transferCutoffHours: dto.transferCutoffHours,
        placeChangesCloseHours: dto.placeChangesCloseHours ?? null,
        ...(dto.venue ? { venue: { create: dto.venue } } : {}),
      },
      include: staffInclude,
    });
    return this.toDto(e, { full: true, staff: true });
  }

  /**
   * Under the event row lock (lockEditable): the status the review rule reads cannot change before this save
   * commits, and the content and the status change commit together.
   */
  async update(organizationId: string, id: string, dto: UpdateEventDto, orgVerified: boolean, dryRun = false) {
    const { venue, coverImageKey, categoryId, startsAt: _s, endsAt: _e, ...rest } = dto;
    const r = await this.prisma.$transaction(async (tx) => {
      const { event: current } = await this.lockEditable(tx, organizationId, id, orgVerified);
      if (categoryId) await this.assertCategory(categoryId);
      if (coverImageKey && !this.media.isOwnKey(coverImageKey)) throw new BadRequestException('Invalid coverImageKey');
      const startsAt = dto.startsAt ? new Date(dto.startsAt) : current.startsAt;
      const endsAt = dto.endsAt ? new Date(dto.endsAt) : current.endsAt;
      this.validateDates(startsAt, endsAt);
      const needsReview = needsReReview(
        current.status,
        orgVerified,
        REVIEWED_FIELDS.filter((f) => (dto as Record<string, unknown>)[f] !== undefined),
      );
      if (dryRun) return { dry: needsReview } as const;
      const data: Prisma.EventUpdateInput = {
        ...rest,
        ...(categoryId ? { category: { connect: { id: categoryId } } } : {}),
        ...(coverImageKey !== undefined ? { coverImageUrl: coverImageKey } : {}),
        startsAt,
        endsAt,
        ...(needsReview ? { status: 'SUBMITTED', submittedAt: new Date() } : {}),
      };
      if (venue) {
        data.venue = current.venueId ? { update: venue } : { create: venue };
      }
      const before = current.venueId ? await tx.venue.findUnique({ where: { id: current.venueId } }) : null;
      const moved = startsAt.getTime() !== current.startsAt.getTime() || endsAt.getTime() !== current.endsAt.getTime();
      // remind again for the new date
      const e = await tx.event.update({ where: { id }, data: current.publishedAt && moved ? { ...data, reminderSentAt: null } : data, include: staffInclude });
      return { current, before, e, moved, needsReview };
    });
    if ('dry' in r) return dryRunResult(!!r.dry);
    const { current, before, e, moved, needsReview } = r;
    // Ticket holders hear about time or place changes of a live listing (push + inbox + SMS)
    const place = (v: { name?: string | null; address?: string | null; city?: string | null } | null | undefined) => [v?.name, v?.address, v?.city].map((x) => x ?? '').join('|');
    const relocated = !!venue && place(before) !== place(e.venue);
    // (also while a published event is back in review: its ticket holders still need to know)
    if (current.publishedAt && (moved || relocated)) {
      void this.notify.eventChanged({ id, title: e.title, titleMy: e.titleMy, startsAt: e.startsAt, venue: e.venue?.name ?? null });
    }
    return { ...this.toDto(e, { full: true, staff: true }), reReviewRequired: needsReview };
  }

  private async recomputeIsFree(eventId: string) {
    const types = await this.prisma.ticketType.findMany({ where: { eventId }, select: { priceMmk: true } });
    await this.prisma.event.update({ where: { id: eventId }, data: { isFree: types.length > 0 && types.every((t) => t.priceMmk === 0n) } });
  }

  private async eventOf(organizationId: string, eventId: string): Promise<Event> {
    const e = await this.prisma.event.findFirst({ where: { id: eventId, organizationId } });
    if (!e) throw new NotFoundException('Event not found');
    if (['CANCELLED', 'COMPLETED'].includes(e.status)) throw new ConflictException(`Event is ${e.status}`);
    return e;
  }

  async addTicketType(organizationId: string, eventId: string, dto: TicketTypeDto) {
    await this.eventOf(organizationId, eventId);
    const t = await this.prisma.ticketType.create({
      data: {
        eventId,
        name: dto.name,
        nameMy: dto.nameMy,
        priceMmk: BigInt(dto.priceMmk),
        quota: dto.quota,
        maxPerOrder: dto.maxPerOrder ?? (dto.unit === 'TABLE' ? 2 : 10),
        unit: dto.unit ?? 'SEAT',
        deliveryMode: dto.deliveryMode ?? 'IN_PERSON',
        salesStartAt: dto.salesStartAt ? new Date(dto.salesStartAt) : null,
        salesEndAt: dto.salesEndAt ? new Date(dto.salesEndAt) : null,
        color: dto.color ?? null,
      },
    });
    await this.recomputeIsFree(eventId);
    return { ...typeRow(t), priceMmk: mmk(t.priceMmk) };
  }

  async updateTicketType(organizationId: string, eventId: string, ticketTypeId: string, dto: UpdateTicketTypeDto) {
    await this.eventOf(organizationId, eventId);
    const t = await this.prisma.ticketType.findFirst({ where: { id: ticketTypeId, eventId } });
    if (!t) throw new NotFoundException('Ticket type not found');
    if (dto.quota !== undefined && (await this.prisma.eventSeat.count({ where: { ticketTypeId } }))) throw new BadRequestException('Quota of a seated ticket type is computed from its seats');
    if (dto.priceMmk !== undefined && t.sold > 0 && BigInt(dto.priceMmk) !== t.priceMmk) throw new ConflictException('Price cannot change after tickets are issued');
    if (dto.priceMmk === 0 && (await this.prisma.ticketPriceStep.count({ where: { ticketTypeId } }))) throw new BadRequestException('Remove the price steps before making this ticket type free');
    const updated = await this.prisma.$transaction(async (tx) => {
      // The counter row first (lock order: standing ticket_types), so the quota check and a raise's reservation for
      // the waitlist see the counters checkouts and releases leave behind
      // A unit change first takes the event row share lock (lock order step 2, as checkouts do): it excludes seat
      // assignment and map changes (FOR UPDATE), so the type cannot gain seats between the check and the write
      if (dto.unit !== undefined && dto.unit !== t.unit) await shareLockEvent(tx, eventId);
      const [c] = await tx.$queryRaw<{ quota: number; sold: number; held: number; offered: number }[]>`
        SELECT quota, sold, held, offered FROM ticket_types WHERE id = ${ticketTypeId}::uuid FOR NO KEY UPDATE`;
      const taken = c.sold + c.held + c.offered;
      if (dto.unit !== undefined && dto.unit !== t.unit) {
        // The unit is what the seats were assigned, sold and queued for: it stays once the type has been used
        const used = taken > 0 || (await tx.eventSection.count({ where: { ticketTypeId } })) > 0 || (await tx.eventSeat.count({ where: { ticketTypeId } })) > 0 || (await tx.waitlistEntry.count({ where: { ticketTypeId, status: { in: ['WAITING', 'OFFERED'] } } })) > 0;
        if (used) throw new ConflictException({ message: 'The unit of a ticket type cannot change once it has seats, sales, holds or a waiting list', reasonCode: 'UNIT_LOCKED' });
      }
      if (dto.quota !== undefined && dto.quota < taken) throw new BadRequestException(`Quota cannot be below the ${taken} tickets already issued or reserved`);
      await tx.ticketType.update({
        where: { id: ticketTypeId },
        data: {
          name: dto.name,
          nameMy: dto.nameMy,
          priceMmk: dto.priceMmk !== undefined ? BigInt(dto.priceMmk) : undefined,
          quota: dto.quota,
          maxPerOrder: dto.maxPerOrder,
          unit: dto.unit,
          deliveryMode: dto.deliveryMode,
          salesStartAt: dto.salesStartAt !== undefined ? new Date(dto.salesStartAt) : undefined,
          salesEndAt: dto.salesEndAt !== undefined ? new Date(dto.salesEndAt) : undefined,
          color: dto.color,
        },
      });
      // A raise frees stock: people waiting for this type get it first
      if (dto.quota !== undefined && dto.quota > c.quota) await reserveFreed(tx, ticketTypeId, dto.quota - c.quota);
      return tx.ticketType.findUniqueOrThrow({ where: { id: ticketTypeId } });
    });
    await this.recomputeIsFree(eventId);
    return { ...typeRow(updated), priceMmk: mmk(updated.priceMmk) };
  }

  /**
   * Replaces a paid ticket type's price steps. `steps` is the whole list: steps already in effect must be sent back
   * unchanged (they are history and can't be removed or changed), the rest must start in the future.
   */
  async setPriceSteps(organizationId: string, eventId: string, ticketTypeId: string, steps: PriceStepsDto['steps']) {
    await this.eventOf(organizationId, eventId);
    const t = await this.prisma.ticketType.findFirst({ where: { id: ticketTypeId, eventId } });
    if (!t) throw new NotFoundException('Ticket type not found');
    if (t.priceMmk === 0n) throw new BadRequestException('Free ticket types cannot have price steps');
    const now = new Date();
    const wanted = steps.map((x) => ({ startsAt: new Date(x.startsAt), priceMmk: BigInt(x.priceMmk) }));
    if (new Set(wanted.map((x) => x.startsAt.getTime())).size !== wanted.length) throw new BadRequestException('Two price steps start at the same time');
    try {
      // Serialise concurrent edits of one type: the in-effect checks and the replacement see the same rows. NO KEY:
      // checkouts inserting order items key-share this row (foreign key) and must not wait for an organizer edit
      await this.prisma.$transaction(async (tx) => {
        await tx.$queryRaw`SELECT id FROM ticket_types WHERE id = ${ticketTypeId}::uuid FOR NO KEY UPDATE`;
        const existing = await tx.ticketPriceStep.findMany({ where: { ticketTypeId } });
        const inEffect = existing.filter((x) => x.startsAt <= now);
        for (const x of wanted) {
          if (x.startsAt > now) continue;
          const same = inEffect.find((e) => e.startsAt.getTime() === x.startsAt.getTime() && e.priceMmk === x.priceMmk);
          if (!same) throw new BadRequestException('Price steps must start in the future');
        }
        if (inEffect.some((e) => !wanted.some((x) => x.startsAt.getTime() === e.startsAt.getTime()))) throw new BadRequestException('A price step already in effect cannot be removed');
        await tx.ticketPriceStep.deleteMany({ where: { ticketTypeId, startsAt: { gt: now } } });
        await tx.ticketPriceStep.createMany({ data: wanted.filter((x) => x.startsAt > now).map((x) => ({ ticketTypeId, ...x })) });
      });
    } catch (err) {
      if ((err as { code?: string }).code === 'P2002') throw new ConflictException('Price steps were changed at the same time; try again');
      throw err;
    }
    const all = await this.prisma.ticketPriceStep.findMany({ where: { ticketTypeId }, orderBy: { startsAt: 'asc' } });
    return { ticketTypeId, steps: all.map((x) => ({ startsAt: x.startsAt, priceMmk: mmk(x.priceMmk) })) };
  }

  async deleteTicketType(organizationId: string, eventId: string, ticketTypeId: string) {
    await this.eventOf(organizationId, eventId);
    const t = await this.prisma.ticketType.findFirst({ where: { id: ticketTypeId, eventId } });
    if (!t) throw new NotFoundException('Ticket type not found');
    if (t.sold + t.held > 0) throw new ConflictException('Tickets were already issued for this type');
    if (await this.prisma.eventSeat.count({ where: { ticketTypeId } })) throw new ConflictException('Seats are assigned to this type; unassign them first');
    await this.prisma.$transaction(async (tx) => {
      // The counter row serialises the delete with joins and with paths that reserve stock for the line
      const [c] = await tx.$queryRaw<{ sold: number; held: number; offered: number }[]>`SELECT sold, held, offered FROM ticket_types WHERE id = ${ticketTypeId}::uuid FOR UPDATE`;
      if (!c) throw new NotFoundException('Ticket type not found');
      if (c.sold + c.held > 0) throw new ConflictException('Tickets were already issued for this type');
      if (c.offered > 0 || (await tx.waitlistEntry.count({ where: { ticketTypeId, status: { in: ['WAITING', 'OFFERED'] } } }))) {
        throw new ConflictException('People are on the waitlist for this type; it cannot be deleted');
      }
      await tx.ticketType.delete({ where: { id: ticketTypeId } });
    });
    await this.recomputeIsFree(eventId);
    return { deleted: true };
  }

  /**
   * Takes the event row lock that the community settings save takes (CommunityStaffService.lockEditable), so the
   * settings onPublish reads cannot change before the status does: a list-mode change during an approval or a
   * publish either lands first (and is seen) or waits until the event is published. The list editors (lockEditable)
   * take the same lock, so a save that started while the event was in review either commits before the approval
   * (which then publishes what it reviewed with that content in place) or waits and then sees PUBLISHED and sends the
   * event back. Lock order: the event row first, before any of its child rows (see seat-claims.ts).
   */
  private async lockEvent(tx: Prisma.TransactionClient, id: string, organizationId?: string) {
    const locked = organizationId
      ? await tx.$queryRaw<{ id: string }[]>`SELECT id FROM events WHERE id = ${id}::uuid AND organization_id = ${organizationId}::uuid FOR UPDATE`
      : await tx.$queryRaw<{ id: string }[]>`SELECT id FROM events WHERE id = ${id}::uuid FOR UPDATE`;
    if (!locked.length) throw new NotFoundException('Event not found');
  }

  /** Verified organizers publish directly; others go to the admin review queue. */
  async submit(organizationId: string, id: string, orgVerified: boolean) {
    const updated = await this.prisma.$transaction(async (tx) => {
      await this.lockEvent(tx, id, organizationId);
      const e = await tx.event.findUniqueOrThrow({ where: { id }, include: { ticketTypes: true, venue: true } });
      if (!['DRAFT', 'REJECTED'].includes(e.status)) throw new ConflictException(`Cannot submit an event that is ${e.status}`);
      const problems: string[] = [];
      if (e.ticketTypes.length === 0) problems.push('Add at least one ticket type');
      if (e.endsAt <= new Date()) problems.push('Event has already ended');
      if (e.format !== 'ONLINE' && !e.venue) problems.push('In-person and hybrid events need a venue');
      if (problems.length) throw new BadRequestException({ message: 'Event is not ready', problems });
      const now = new Date();
      return tx.event.update({
        where: { id },
        data: orgVerified
          ? { status: 'PUBLISHED', publishedAt: now, submittedAt: now, rejectionReason: null, ...onPublish(e) }
          : { status: 'SUBMITTED', submittedAt: now, rejectionReason: null },
        include: staffInclude,
      });
    });
    return this.toDto(updated, { full: true, staff: true });
  }

  async cancel(organizationId: string, id: string) {
    const e = await this.prisma.event.findFirst({ where: { id, organizationId } });
    if (!e) throw new NotFoundException('Event not found');
    if (['CANCELLED', 'COMPLETED'].includes(e.status)) throw new ConflictException(`Event is already ${e.status}`);
    const updated = await this.prisma.event.update({ where: { id }, data: { status: 'CANCELLED', cancelledAt: new Date() }, include: staffInclude });
    if (['PUBLISHED', 'ONGOING'].includes(e.status)) void this.notify.eventCancelled({ id, title: e.title, titleMy: e.titleMy, startsAt: e.startsAt });
    return this.toDto(updated, { full: true, staff: true });
  }

  /**
   * Every ticket of the event, oldest first; with the guide on, each with its groups. `group` (guide on only, else
   * 409; a group of this event, else 400): only the tickets whose groups (their own or their type's) include it.
   */
  async attendees(organizationId: string, eventId: string, group?: string) {
    const ev = await this.prisma.event.findFirst({ where: { id: eventId, organizationId }, select: { conferenceGuide: true } });
    if (group !== undefined) {
      if (!ev) throw new NotFoundException('Event not found');
      if (!ev.conferenceGuide) throw new ConflictException('The conference guide is switched off for this event');
      if (!(await this.prisma.eventGroup.count({ where: { id: group, eventId } }))) throw new BadRequestException('Unknown group');
    }
    const guide = !!ev?.conferenceGuide;
    const all = await this.prisma.ticket.findMany({
      where: { ticketType: { event: { id: eventId, organizationId } } },
      orderBy: { createdAt: 'asc' },
      select: {
        id: true,
        status: true,
        createdAt: true,
        seatLabel: true,
        seatLabelMy: true,
        isComplimentary: true,
        guestName: true,
        ticketType: { select: { id: true, name: true } },
        holder: { select: { id: true, displayName: true, phone: true } },
        ...(guide ? { ticketTypeId: true, groupsOverridden: true } : {}),
        hostUserId: true,
        shareName: true,
        host: { select: { displayName: true, phone: true } },
      },
    });
    // A place its host gave away fully: the guest still got it through a host, whose typed number the organizer never
    // had. One query for the event: the releases to whoever holds each ticket now.
    const releases = await this.prisma.ticketTransfer.findMany({ where: { kind: 'RELEASE', ticket: { ticketType: { eventId } } }, select: { ticketId: true, toUserId: true } });
    const released = new Set(releases.map((x) => `${x.ticketId}:${x.toUserId}`));
    // A place a host sent: the name the host typed, who sent it, and the guest's number masked (the host typed it; the
    // organizer never had it). A released place: the number masked. A masked number goes in `holder.maskedPhone` and
    // `holder.phone` is null, so an older organizer app (which strips non-digits from `phone` to dial it) never dials
    // half a number. Every other row exactly as before.
    const masked = (h: { id: string; displayName: string | null; phone: string | null }) => ({ ...h, phone: null, maskedPhone: maskPhone(h.phone) });
    const rows = all.map(({ hostUserId, shareName, host, ...r }) =>
      !(hostUserId && host) && released.has(`${r.id}:${r.holder.id}`)
        ? { ...r, holder: masked(r.holder) }
        : hostUserId && host
        ? {
            ...r,
            holder: masked(r.holder),
            shareName,
            guestOf: guestOfName(r, host),
          }
        : r,
    );
    if (!guide) return rows;
    const groups = await effectiveGroups(this.prisma, rows as unknown as { id: string; ticketTypeId: string; groupsOverridden: boolean }[]);
    const out = rows.map(({ ticketTypeId: _t, groupsOverridden, ...r }: any) => ({ ...r, groups: groups.get(r.id) ?? [], groupsOverridden }));
    return group === undefined ? out : out.filter((r) => r.groups.some((g: { id: string }) => g.id === group));
  }

  // ───────────── Schedule, lineup, gallery, FAQ (replace-all lists) ─────────────

  /**
   * The event for an edit, without a lock: 404 / 409 as the editors. `needsReview`: a published event of an
   * unverified organizer (a change of public content sends it back to review). Only for checks that write no
   * reviewed content (per-ticket groups); the editors use lockEditable.
   */
  async editableForLists(organizationId: string, id: string, orgVerified: boolean) {
    const e = await this.prisma.event.findFirst({ where: { id, organizationId } });
    if (!e) throw new NotFoundException('Event not found');
    if (!EDITABLE.includes(e.status)) throw new ConflictException(`Cannot edit an event that is ${e.status}`);
    const needsReview = e.status === 'PUBLISHED' && !orgVerified;
    return { needsReview, event: e };
  }

  /** editableForLists under the event row lock (lockEvent), for the rest of the caller's transaction. */
  async lockEditable(tx: Prisma.TransactionClient, organizationId: string, id: string, orgVerified: boolean) {
    await this.lockEvent(tx, id, organizationId);
    const event = await tx.event.findUniqueOrThrow({ where: { id } });
    if (!EDITABLE.includes(event.status)) throw new ConflictException(`Cannot edit an event that is ${event.status}`);
    return { needsReview: event.status === 'PUBLISHED' && !orgVerified, event };
  }

  /**
   * One list edit in one transaction on the locked event row: `run` checks the request (400 / 409), compares it with
   * what is stored and returns whether it re-reviews plus its writes. The writes and the status change commit
   * together. `dryRun`: the same checks and comparison, then `{ dryRun: true, reReviewRequired }`, nothing written.
   */
  async listEdit(
    organizationId: string,
    id: string,
    orgVerified: boolean,
    dryRun: boolean,
    run: (tx: Prisma.TransactionClient, r: { needsReview: boolean; event: Event }) => Promise<{ review: boolean; write: () => Promise<unknown> }>,
  ) {
    const review = await this.prisma.$transaction(
      async (tx) => {
        const { review, write } = await run(tx, await this.lockEditable(tx, organizationId, id, orgVerified));
        if (dryRun) return review;
        await write();
        if (review) await tx.event.update({ where: { id }, data: { status: 'SUBMITTED', submittedAt: new Date() } });
        return review;
      },
      { timeout: 30_000 },
    );
    return dryRun ? dryRunResult(review) : this.afterListEdit(id, review);
  }

  /** The staff detail (every info card, groups with ticket types) plus reReviewRequired, read after an edit committed. */
  async afterListEdit(id: string, reReviewRequired: boolean) {
    const e = await this.prisma.event.findUniqueOrThrow({ where: { id }, include: staffInclude });
    return { ...this.toDto(e, { full: true, staff: true }), reReviewRequired };
  }

  private assertKeys(keys: (string | undefined)[]) {
    for (const k of keys) if (k && !this.media.isOwnKey(k)) throw new BadRequestException(`Invalid media key: ${k}`);
  }

  replaceSessions(organizationId: string, id: string, items: SessionItemDto[], orgVerified: boolean, dryRun = false) {
    return this.listEdit(organizationId, id, orgVerified, dryRun, async (tx, { needsReview: published, event }) => {
      const guide = event.conferenceGuide;
      for (const x of items) if (new Date(x.endsAt) <= new Date(x.startsAt)) throw new BadRequestException(`"${x.title}": end must be after start`);
      // Sessions are matched by id so their live channels (and stream keys) survive schedule edits.
      const existing = await tx.eventSession.findMany({
        where: { eventId: id },
        include: { liveChannel: true, performers: { orderBy: { sortOrder: 'asc' }, select: { performerId: true } } },
      });
      const byId = new Map(existing.map((e) => [e.id, e]));
      const keep = new Set(items.map((x) => x.id).filter((x): x is string => !!x && byId.has(x)));
      const removed = existing.filter((e) => !keep.has(e.id));
      if (removed.some((e) => e.liveChannel?.status === 'LIVE')) throw new ConflictException('A session that is streaming right now cannot be removed');

      if (guide) {
        await this.assertOwnIds('group', 'eventGroup', id, items.flatMap((x) => x.groupIds ?? []), tx);
        await this.assertOwnIds('performer', 'eventPerformer', id, items.flatMap((x) => x.performerIds ?? []), tx);
        for (const x of items) {
          const doors = x.doorsAt !== undefined ? (x.doorsAt ? new Date(x.doorsAt) : null) : (x.id ? byId.get(x.id)?.doorsAt ?? null : null);
          if (doors && doors > new Date(x.startsAt)) throw new BadRequestException(`"${x.title}": doors must not open after the start`);
        }
      }

      // Guide on: only the public-facing parts of a session send a published event back to review.
      let needsReview = published;
      if (published && guide) {
        const same = (a: unknown, b: unknown) => (a instanceof Date && b instanceof Date ? a.getTime() === b.getTime() : a === b);
        const changed = items.some((x) => {
          const ex = x.id && keep.has(x.id) ? byId.get(x.id)! : null;
          if (!ex) return true; // added
          // "" and null are the same (nothing entered)
          if (['title', 'titleMy', 'description', 'descriptionMy', 'location'].some((f) => (x as any)[f] !== undefined && !same(blank((x as any)[f]), blank((ex as any)[f])))) return true;
          if (!same(new Date(x.startsAt), ex.startsAt) || !same(new Date(x.endsAt), ex.endsAt)) return true;
          const cur = ex.performers.map((p) => p.performerId);
          return x.performerIds !== undefined && [...new Set(x.performerIds)].join() !== cur.join();
        });
        needsReview = removed.length > 0 || changed;
      }

      const write = async () => {
        await tx.eventSession.deleteMany({ where: { id: { in: removed.map((e) => e.id) } } });
        const links: (() => Promise<unknown>)[] = [];
        for (const { id: sid, groupIds, performerIds, kind, kindMy, dressCode, dressCodeMy, doorsAt, note, noteMy, ...x } of items) {
          const data: Prisma.EventSessionUncheckedUpdateInput = { ...x, startsAt: new Date(x.startsAt), endsAt: new Date(x.endsAt) };
          if (guide) {
            const nz = (v: string | null | undefined) => (v === '' ? null : v); // "" stores as nothing; undefined keeps
            Object.assign(data, { kind: nz(kind), kindMy: nz(kindMy), dressCode: nz(dressCode), dressCodeMy: nz(dressCodeMy), note: nz(note), noteMy: nz(noteMy) });
            if (doorsAt !== undefined) data.doorsAt = doorsAt ? new Date(doorsAt) : null;
          }
          const kept = !!sid && keep.has(sid);
          const rowId = kept ? sid! : randomUUID();
          if (guide) {
            if (groupIds !== undefined) {
              links.push(() => tx.sessionGroup.deleteMany({ where: { sessionId: rowId } }));
              links.push(() => tx.sessionGroup.createMany({ data: [...new Set(groupIds)].map((groupId) => ({ sessionId: rowId, groupId })) }));
            }
            if (performerIds !== undefined) {
              links.push(() => tx.sessionPerformer.deleteMany({ where: { sessionId: rowId } }));
              links.push(() => tx.sessionPerformer.createMany({ data: [...new Set(performerIds)].map((performerId, sortOrder) => ({ sessionId: rowId, performerId, sortOrder })) }));
            }
          }
          if (kept) await tx.eventSession.update({ where: { id: rowId }, data });
          else await tx.eventSession.create({ data: { ...(data as Prisma.EventSessionUncheckedCreateInput), id: rowId, eventId: id } });
        }
        for (const l of links) await l();
      };
      return { review: needsReview, write };
    });
  }

  /** 400 unless every id is a row of this event (a group or performer of another event is never linkable). */
  async assertOwnIds(what: string, model: 'eventGroup' | 'eventPerformer', eventId: string, ids: string[], db: Prisma.TransactionClient = this.prisma) {
    const unique = [...new Set(ids)];
    if (!unique.length) return;
    const found = await (db[model] as any).count({ where: { id: { in: unique }, eventId } });
    if (found !== unique.length) throw new BadRequestException(`Unknown ${what}`);
  }

  replacePerformers(organizationId: string, id: string, items: PerformerItemDto[], orgVerified: boolean, dryRun = false) {
    return this.listEdit(organizationId, id, orgVerified, dryRun, async (tx, { needsReview: published }) => {
      this.assertKeys(items.map((x) => x.photoKey));
      // Matched by id, so a line-up edit keeps each speaker's links to sessions; the ones left out go (with their links).
      const current = await tx.eventPerformer.findMany({ where: { eventId: id }, orderBy: { sortOrder: 'asc' } });
      const existing = new Set(current.map((p) => p.id));
      const seen = new Set<string>();
      const rows = items.map(({ id: pid, ...x }, sortOrder) => {
        const kept = !!pid && existing.has(pid) && !seen.has(pid);
        if (kept) seen.add(pid!);
        // replace-all: a field left out is cleared
        const data = { name: x.name, nameMy: x.nameMy ?? null, role: x.role ?? null, roleMy: x.roleMy ?? null, bio: x.bio ?? null, bioMy: x.bioMy ?? null, photoKey: x.photoKey ?? null, sortOrder };
        return { kept, id: kept ? pid! : randomUUID(), data };
      });
      // Guide on or off: a save identical to what is stored (""/null alike, same rows in the same order) leaves the event as it is.
      let needsReview = published;
      if (published) {
        const byId = new Map(current.map((p) => [p.id, p]));
        const fields = ['name', 'nameMy', 'role', 'roleMy', 'bio', 'bioMy', 'photoKey'] as const;
        needsReview =
          rows.length !== current.length ||
          rows.some((r, i) => {
            const ex = byId.get(r.id);
            return !ex || current[i].id !== r.id || fields.some((f) => blank(ex[f]) !== blank(r.data[f]));
          });
      }
      const write = async () => {
        await tx.eventPerformer.deleteMany({ where: { eventId: id, id: { notIn: [...seen] } } });
        for (const r of rows) {
          if (r.kept) await tx.eventPerformer.update({ where: { id: r.id }, data: r.data });
          else await tx.eventPerformer.create({ data: { ...r.data, id: r.id, eventId: id } });
        }
      };
      return { review: needsReview, write };
    });
  }

  /** Re-review only when the gallery changed: count, order, image, caption or Myanmar caption (""/null alike). */
  replaceMedia(organizationId: string, id: string, items: MediaItemDto[], orgVerified: boolean, dryRun = false) {
    return this.listEdit(organizationId, id, orgVerified, dryRun, async (tx, { needsReview: published }) => {
      this.assertKeys(items.map((x) => x.key));
      const review = published && listChanged(await tx.eventMedia.findMany({ where: { eventId: id }, orderBy: { sortOrder: 'asc' } }), items, ['key', 'caption', 'captionMy']);
      const write = async () => {
        await tx.eventMedia.deleteMany({ where: { eventId: id } });
        await tx.eventMedia.createMany({ data: items.map((x, i) => ({ ...x, eventId: id, sortOrder: i })) });
      };
      return { review, write };
    });
  }

  /** Re-review only when the FAQ changed: count, order, or a question or answer in either language (""/null alike). */
  replaceFaqs(organizationId: string, id: string, items: FaqItemDto[], orgVerified: boolean, dryRun = false) {
    return this.listEdit(organizationId, id, orgVerified, dryRun, async (tx, { needsReview: published }) => {
      const review = published && listChanged(await tx.eventFaq.findMany({ where: { eventId: id }, orderBy: { sortOrder: 'asc' } }), items, ['question', 'questionMy', 'answer', 'answerMy']);
      const write = async () => {
        await tx.eventFaq.deleteMany({ where: { eventId: id } });
        await tx.eventFaq.createMany({ data: items.map((x, i) => ({ ...x, eventId: id, sortOrder: i })) });
      };
      return { review, write };
    });
  }

  // ───────────── Organizer public profile ─────────────

  async updateOrgProfile(organizationId: string, dto: OrgProfileDto) {
    const { logoKey, ...rest } = dto;
    this.assertKeys([logoKey]);
    await this.prisma.organization.update({
      where: { id: organizationId },
      data: { ...rest, ...(logoKey !== undefined ? { logoUrl: logoKey } : {}) },
    });
    return this.orgProfileFor(organizationId);
  }

  private async orgProfileFor(id: string) {
    const o = await this.prisma.organization.findUniqueOrThrow({ where: { id } });
    return {
      ...pick(o, ['id', 'name', 'slug', 'description', 'descriptionMy', 'website', 'facebookUrl', 'contactEmail', 'contactPhone', 'showContact', 'kycStatus'] as const),
      logoKey: o.logoUrl,
      logoUrl: this.media.url(o.logoUrl),
    };
  }

  getOrgProfile(organizationId: string) {
    return this.orgProfileFor(organizationId);
  }

  /** Public organizer page: profile plus upcoming public events. Contact details only if the organizer allows it. */
  async publicOrganizer(slug: string) {
    const o = await this.prisma.organization.findUnique({ where: { slug } });
    if (!o) throw new NotFoundException('Organizer not found');
    const events = await this.prisma.event.findMany({
      where: { organizationId: o.id, status: 'PUBLISHED', visibility: 'PUBLIC', endsAt: { gte: new Date() } },
      include: cardInclude,
      orderBy: { startsAt: 'asc' },
      take: 50,
    });
    return {
      ...pick(o, ['id', 'name', 'slug', 'description', 'descriptionMy', 'website', 'facebookUrl'] as const),
      logoUrl: this.media.url(o.logoUrl),
      verified: o.kycStatus === 'APPROVED',
      contactEmail: o.showContact ? o.contactEmail : null,
      contactPhone: o.showContact ? o.contactPhone : null,
      events: events.map((e) => this.toDto(e)),
    };
  }

  // ───────────── Calendar (.ics) ─────────────

  async calendar(idOrSlug: string): Promise<{ filename: string; body: string }> {
    const e = await this.getPublic(idOrSlug);
    const esc = (v: string) => v.replace(/\\/g, '\\\\').replace(/\n/g, '\\n').replace(/([,;])/g, '\\$1');
    const ts = (d: Date | string) => new Date(d).toISOString().replace(/[-:]/g, '').replace(/\.\d{3}/, '');
    // RFC 5545: lines are at most 75 octets; Myanmar characters are 3 bytes in UTF-8, so fold by bytes.
    const fold = (line: string) => {
      const parts: string[] = [];
      let cur = '';
      for (const ch of line) {
        if (Buffer.byteLength(cur + ch) > (parts.length ? 74 : 75)) {
          parts.push(cur);
          cur = '';
        }
        cur += ch;
      }
      parts.push(cur);
      return parts.join('\r\n ');
    };
    const location = e.venue ? [e.venue.name, e.venue.address, e.venue.city].filter(Boolean).join(', ') : 'Online';
    const desc = [e.summary, e.titleMy, e.summaryMy].filter(Boolean).join('\n');
    const lines = [
      'BEGIN:VCALENDAR',
      'VERSION:2.0',
      'PRODID:-//Event 360//EN',
      'CALSCALE:GREGORIAN',
      'METHOD:PUBLISH',
      'BEGIN:VEVENT',
      `UID:${e.id}@event360.app`,
      `DTSTAMP:${ts(new Date())}`,
      `DTSTART:${ts(e.startsAt)}`,
      `DTEND:${ts(e.endsAt)}`,
      `SUMMARY:${esc(e.title)}`,
      `LOCATION:${esc(location)}`,
      `DESCRIPTION:${esc(desc)}`,
      `ORGANIZER;CN=${esc(e.organization.name)}:mailto:noreply@event360.app`,
      ...(e.status === 'CANCELLED' ? ['STATUS:CANCELLED'] : ['STATUS:CONFIRMED']),
      'END:VEVENT',
      'END:VCALENDAR',
    ].map(fold);
    return { filename: `${e.slug}.ics`, body: lines.join('\r\n') + '\r\n' };
  }

  // ───────────── Admin moderation ─────────────

  listForAdmin(status: EventStatus) {
    return this.prisma.event
      .findMany({ where: { status }, include: staffInclude, orderBy: { submittedAt: 'asc' } })
      .then((rows) => rows.map((e) => this.toDto(e, { full: true, staff: true })));
  }

  async approve(id: string) {
    // Under the event row lock (see lockEvent), re-read inside it
    const { e, updated } = await this.prisma.$transaction(async (tx) => {
      await this.lockEvent(tx, id);
      const e = await tx.event.findUniqueOrThrow({ where: { id } });
      if (e.status !== 'SUBMITTED') throw new ConflictException(`Only SUBMITTED events can be approved (is ${e.status})`);
      const updated = await tx.event.update({
        where: { id },
        data: {
          status: 'PUBLISHED',
          publishedAt: e.publishedAt ?? new Date(),
          rejectionReason: null,
          ...onPublish(e),
        },
        include: staffInclude,
      });
      return { e, updated };
    });
    void this.notify.eventReviewed(e, true);
    return this.toDto(updated, { full: true, staff: true });
  }

  /** Reject a submission, or take down a published event. */
  async reject(id: string, reason: string) {
    const e = await this.prisma.event.findUnique({ where: { id } });
    if (!e) throw new NotFoundException('Event not found');
    if (!['SUBMITTED', 'PUBLISHED'].includes(e.status)) throw new ConflictException(`Cannot reject an event that is ${e.status}`);
    const updated = await this.prisma.event.update({ where: { id }, data: { status: 'REJECTED', rejectionReason: reason }, include: staffInclude });
    void this.notify.eventReviewed(e, false, reason);
    return this.toDto(updated, { full: true, staff: true });
  }
}
