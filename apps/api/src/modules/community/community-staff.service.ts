import { BadRequestException, ConflictException, Injectable, NotFoundException } from '@nestjs/common';
import { Prisma, type Profile } from '@prisma/client';
import { randomUUID } from 'crypto';
import { dryRunResult } from '../../common/dry-run';
import { MediaService } from '../media/media.module';
import { EDITABLE_STATUSES, EventsService } from '../events/events.service';
import { PrismaService } from '../prisma/prisma.service';
import {
  decodeCursor,
  encodeCursor,
  likePattern,
  PERSON_COLUMNS,
  personJoins,
  type PersonRow,
  photoVersion,
  realNamePage,
} from './community.service';
import {
  AdminProfileDto,
  AdminReportDto,
  ClearProfileDto,
  CommunitySettingsDto,
  ListingStateName,
  ModerationPostDto,
  PEOPLE_PAGE,
  PersonDto,
  PostKindName,
  POSTS_PAGE,
  StaffPersonDetailDto,
  StaffPersonDto,
} from './community.dto';
import { CompanyItemDto } from './companies.dto';
import { ProfilePhotoStore, type StoredPhoto } from './photo-store';
import type { ContactDto } from './profile.dto';
import { isHttpUrl, ProfileService } from './profile.service';
import { countToday, DAILY_STAFF_PERSON_VIEWS, dailyLimit } from './daily-limit';
import { hasRealName, visiblePeopleOn, visiblePeopleWhere } from './visibility';

const nz = (v: string | null | undefined) => {
  const t = v?.trim();
  return t ? t : null;
};
const ADMIN_BASE = '/v1/admin/community/profiles';

type StaffRow = PersonRow & { state: ListingStateName; listing_updated_at: Date };
type ModRow = Omit<PersonRow, 'source'> & {
  source: 'JOINED' | 'DEFAULT' | null;
  state: ListingStateName | 'NONE';
  id: string;
  kind: PostKindName;
  body: string;
  created_at: Date;
  removed_at: Date | null;
  deleted_at: Date | null;
  author_visible: boolean;
};

/** Shown contacts only (label and value), as a holder would see them. */
const shownContacts = (v: unknown) =>
  ((v as ContactDto[] | null) ?? []).filter((c) => c.show === true).map((c) => ({ kind: c.kind, value: c.value, label: c.label ?? null }));

/**
 * The organizer and admin side of the event community. Settings and companies are list editors (EDITABLE statuses,
 * re-review for an unverified organizer's published event when public content changes). Moderation (attendee view,
 * Remove / Restore, posts) works in any status and never sends the event back to review.
 *
 * What staff see of a person is exactly what a holder sees (ProfileService.toPublicFields: only the fields the
 * person shows; contacts only those shown, only on the one-person call; never the account phone), plus the listing
 * state and source. HIDDEN people are not in the attendee view. There is no export: one page of 50 at a time.
 */
@Injectable()
export class CommunityStaffService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly events: EventsService,
    private readonly profiles: ProfileService,
    private readonly photos: ProfilePhotoStore,
    private readonly media: MediaService,
  ) {}

  // ───────────── shared ─────────────

  /** A person as another holder would see them; a name that is not a real one (empty, phone-like) is never served. */
  private person(r: Omit<PersonRow, 'source'> & { source: 'JOINED' | 'DEFAULT' | null }, photoBase: string | null): PersonDto {
    const profile =
      r.show_company === null
        ? null
        : ({
            company: r.company,
            jobTitle: r.job_title,
            headline: r.headline,
            photoKey: r.photo_key,
            showCompany: r.show_company === true,
            showJobTitle: r.show_job_title === true,
            showHeadline: r.show_headline === true,
            showPhoto: r.show_photo === true,
          } as Profile);
    const f = this.profiles.toPublicFields({ displayName: hasRealName(r.display_name) ? r.display_name : null }, profile);
    return {
      userId: r.user_id,
      name: f.name,
      company: f.company,
      jobTitle: f.jobTitle,
      headline: f.headline,
      photoUrl: f.hasPhoto && r.photo_key && photoBase ? `${photoBase}/${r.user_id}/photo?v=${photoVersion(r.photo_key)}` : null,
      listedByDefault: r.source === 'DEFAULT',
    };
  }

  /** The event for moderation: this organization's, any status. */
  private async staffEvent(orgId: string, id: string) {
    const e = await this.prisma.event.findFirst({ where: { id, organizationId: orgId }, select: { id: true } });
    if (!e) throw new NotFoundException('Event not found');
    return e;
  }

  // ───────────── settings ─────────────

  /**
   * Locks the event row for the rest of the transaction and checks it as editableForLists does (404 for another
   * organization's event, 409 when not editable). `published`: a change of public content needs review.
   */
  private async lockEditable(tx: Prisma.TransactionClient, orgId: string, id: string, orgVerified: boolean) {
    const locked = await tx.$queryRaw<{ id: string }[]>`SELECT id FROM events WHERE id = ${id}::uuid AND organization_id = ${orgId}::uuid FOR UPDATE`;
    if (!locked.length) throw new NotFoundException('Event not found');
    const event = await tx.event.findUniqueOrThrow({ where: { id } });
    if (!EDITABLE_STATUSES.includes(event.status)) throw new ConflictException(`Cannot edit an event that is ${event.status}`);
    return { event, published: event.status === 'PUBLISHED' && !orgVerified };
  }

  /** The staff detail plus reReviewRequired; this pod's public copy of the event is dropped (it may show less now). */
  private async afterEdit(event: { id: string; slug: string }, review: boolean) {
    this.events.forgetPublic(event);
    return { ...(await this.events.afterListEdit(event.id, false)), reReviewRequired: review };
  }

  /**
   * The switch and the three settings, in one transaction on the locked event row; only the fields sent are
   * written (switching on without a mode also writes OPT_IN). Re-review (published, unverified): switching on, changing the list mode, flipping companiesPublic
   * while there are companies; never switching off or needs and leads.
   * attendeeListDefaultSince: now when the event becomes "on + listed by default" without waiting for review; null
   * while that waits for review (onPublish sets it at publication) and whenever it stops being so. Listed by default
   * back to opt-in hides everyone still LISTED by default (their row stays, so they are never listed by default
   * again).
   */
  async setSettings(orgId: string, id: string, dto: CommunitySettingsDto, orgVerified: boolean) {
    const { event, review } = await this.prisma.$transaction(async (tx) => {
      const { event: e, published } = await this.lockEditable(tx, orgId, id, orgVerified);
      // Switching on comes back as opt-in unless the request says otherwise: a stored "listed by default" from
      // before the switch-off is never revived without the organizer choosing it (and seeing its warning) again
      const switchingOn = dto.enabled === true && !e.community;
      const mode = dto.attendeeListMode ?? (switchingOn ? 'OPT_IN' : e.attendeeListMode);
      const next = {
        community: dto.enabled ?? e.community,
        attendeeListMode: mode,
        companiesPublic: dto.companiesPublic ?? e.companiesPublic,
      };
      let review = false;
      if (published && next.community) {
        if (!e.community || next.attendeeListMode !== e.attendeeListMode) review = true;
        else if (next.companiesPublic !== e.companiesPublic) review = (await tx.eventCompany.count({ where: { eventId: id } })) > 0;
      }
      const wasDefault = e.community && e.attendeeListMode === 'DEFAULT_LISTED';
      const isDefault = next.community && next.attendeeListMode === 'DEFAULT_LISTED';
      const status = review ? 'SUBMITTED' : e.status;
      const since = !isDefault ? null : wasDefault ? e.attendeeListDefaultSince : status === 'SUBMITTED' ? null : new Date();
      const data: Prisma.EventUpdateInput = {
        ...(dto.enabled !== undefined ? { community: dto.enabled } : {}),
        ...(mode !== e.attendeeListMode ? { attendeeListMode: mode } : {}),
        ...(dto.needsLeads !== undefined ? { needsLeads: dto.needsLeads } : {}),
        ...(dto.companiesPublic !== undefined ? { companiesPublic: dto.companiesPublic } : {}),
        ...(since?.getTime() !== e.attendeeListDefaultSince?.getTime() ? { attendeeListDefaultSince: since } : {}),
        ...(review ? { status: 'SUBMITTED' as const, submittedAt: new Date() } : {}),
      };
      if (Object.keys(data).length) await tx.event.update({ where: { id }, data });
      if (e.attendeeListMode === 'DEFAULT_LISTED' && next.attendeeListMode === 'OPT_IN') {
        await tx.eventAttendeeListing.updateMany({ where: { eventId: id, state: 'LISTED', source: 'DEFAULT' }, data: { state: 'HIDDEN' } });
      }
      return { event: e, review };
    });
    return this.afterEdit(event, review);
  }

  // ───────────── companies ─────────────

  /**
   * Replace-all, matched by id, in one transaction on the locked event row (concurrent saves run one after the
   * other). 409 while community is off. Re-review when public companies change. `dryRun`: the same checks and the
   * same comparison under the same lock, then `{ reReviewRequired }` with nothing written and no cache dropped.
   */
  async replaceCompanies(orgId: string, id: string, items: CompanyItemDto[], orgVerified: boolean, dryRun = false) {
    const given = items.map((x) => x.id).filter((x): x is string => !!x);
    if (new Set(given).size !== given.length) throw new BadRequestException('A company appears twice');
    const rows = items.map((x, sortOrder) => {
      const name = x.name.trim();
      if (!name) throw new BadRequestException('A company needs a name');
      const logoKey = nz(x.logoKey);
      if (logoKey && !this.media.isOwnKey(logoKey)) throw new BadRequestException('Invalid logoKey');
      const website = nz(x.website);
      if (website && (website.length > 200 || !isHttpUrl(website))) throw new BadRequestException('Website must be an http:// or https:// link (up to 200 characters)');
      return {
        id: x.id ?? null,
        name,
        nameMy: nz(x.nameMy),
        logoKey,
        description: nz(x.description),
        descriptionMy: nz(x.descriptionMy),
        website,
        label: nz(x.label),
        labelMy: nz(x.labelMy),
        groupIds: [...new Set(x.groupIds ?? [])],
        sortOrder,
      };
    });
    const groupIds = [...new Set(rows.flatMap((r) => r.groupIds))];

    const { event, review } = await this.prisma.$transaction(async (tx) => {
      const { event: e, published } = await this.lockEditable(tx, orgId, id, orgVerified);
      if (!e.community) throw new ConflictException({ message: 'The community is switched off for this event', reasonCode: 'COMMUNITY_OFF' });
      const existing = await tx.eventCompany.findMany({ where: { eventId: id }, orderBy: [{ sortOrder: 'asc' }, { id: 'asc' }] });
      const have = new Set(existing.map((c) => c.id));
      for (const g of given) if (!have.has(g)) throw new BadRequestException('Unknown company');
      if (groupIds.length && (await tx.eventGroup.count({ where: { id: { in: groupIds }, eventId: id } })) !== groupIds.length) throw new BadRequestException('Unknown group');

      // What the public sees when companies are public: the list, in order (a company's groups in any order)
      const sig = (c: Omit<(typeof rows)[number], 'sortOrder'>) =>
        JSON.stringify([c.id, c.name, c.nameMy, c.logoKey, c.description, c.descriptionMy, c.website, c.label, c.labelMy, [...c.groupIds].sort()]);
      const before = existing.map((c) => sig({ ...c, nameMy: nz(c.nameMy), logoKey: nz(c.logoKey), description: nz(c.description), descriptionMy: nz(c.descriptionMy), website: nz(c.website), label: nz(c.label), labelMy: nz(c.labelMy) }));
      const after = rows.map((r) => sig(r));
      const changed = before.length !== after.length || before.some((x, i) => x !== after[i]);
      const review = published && e.companiesPublic && changed;
      if (dryRun) return { event: e, review };

      await tx.eventCompany.deleteMany({ where: { eventId: id, id: { notIn: given } } });
      for (const { id: rowId, ...data } of rows) {
        if (rowId) await tx.eventCompany.update({ where: { id: rowId }, data });
        else await tx.eventCompany.create({ data: { ...data, id: randomUUID(), eventId: id } });
      }
      if (review) await tx.event.update({ where: { id }, data: { status: 'SUBMITTED', submittedAt: new Date() } });
      return { event: e, review };
    }, { timeout: 30_000 });
    if (dryRun) return dryRunResult(review);
    return this.afterEdit(event, review);
  }

  // ───────────── attendee moderation ─────────────

  /** Who the attendee view holds: people a holder sees now (LISTED, usable ticket, real name) and the REMOVED. */
  private staffWhere(eventId: string) {
    return Prisma.sql`((l.state = 'LISTED' AND ${visiblePeopleWhere(eventId)}) OR l.state = 'REMOVED')`;
  }
  private staffKeep(r: StaffRow) {
    return r.state === 'REMOVED' || hasRealName(r.display_name);
  }
  /**
   * A LISTED person as a holder sees them. A REMOVED person shows only what is needed to restore them: the name
   * ('' when not a real name), state, source and when they were removed; nothing else, whatever their show flags.
   */
  private staffPerson(base: string, r: StaffRow): StaffPersonDto {
    if (r.state === 'REMOVED') {
      return {
        userId: r.user_id,
        name: hasRealName(r.display_name) ? r.display_name : '',
        company: null,
        jobTitle: null,
        headline: null,
        photoUrl: null,
        listedByDefault: r.source === 'DEFAULT',
        state: 'REMOVED',
        source: r.source,
        visible: false,
        removedAt: r.listing_updated_at,
      };
    }
    return { ...this.person(r, `${base}/community/attendees`), state: 'LISTED', source: r.source, visible: true, removedAt: null };
  }
  private static readonly STAFF_COLUMNS = Prisma.sql`${PERSON_COLUMNS}, l.state::text AS state, l.updated_at AS listing_updated_at`;

  async attendees(orgId: string, eventId: string, q: string | undefined, state: 'LISTED' | 'REMOVED' | undefined, cursor: string | undefined) {
    await this.staffEvent(orgId, eventId);
    const base = `/v1/organizations/${orgId}/events/${eventId}`;
    const term = q?.trim();
    // Search looks at what is shown: the name, and the company of a LISTED person who shows it
    const search = term
      ? Prisma.sql`AND (u.display_name ILIKE ${likePattern(term)} ESCAPE '\\' OR (l.state = 'LISTED' AND pr.show_company AND pr.company ILIKE ${likePattern(term)} ESCAPE '\\'))`
      : Prisma.empty;
    const page = await realNamePage<StaffRow>(
      PEOPLE_PAGE,
      decodeCursor(cursor),
      (after, limit) => this.prisma.$queryRaw<StaffRow[]>`
        SELECT ${CommunityStaffService.STAFF_COLUMNS} FROM users u ${personJoins(eventId)}
        WHERE ${this.staffWhere(eventId)} ${state ? Prisma.sql`AND l.state = ${state}::"ListingState"` : Prisma.empty} ${search}
          ${after ? Prisma.sql`AND (COALESCE(u.display_name, ''), u.id) > (${after[0]}, ${after[1]}::uuid)` : Prisma.empty}
        ORDER BY COALESCE(u.display_name, ''), u.id
        LIMIT ${limit}`,
      (r) => [r.display_name ?? '', r.user_id],
      // A name that is not a real one is never served, so it cannot be what a search matched either
      (r) => this.staffKeep(r) && (!term || hasRealName(r.display_name)),
    );
    return { items: page.items.map((r) => this.staffPerson(base, r)), nextCursor: page.next ? encodeCursor(...page.next) : null };
  }

  /**
   * One person: a LISTED person with the contacts they show (as a holder sees them); a REMOVED one with none.
   * At most DAILY_STAFF_PERSON_VIEWS a day per staff member per event (429 VIEW_LIMIT); each view is audited.
   */
  async attendee(orgId: string, eventId: string, userId: string, staffId: string): Promise<StaffPersonDetailDto> {
    await this.staffEvent(orgId, eventId);
    if ((await countToday(this.prisma, `staffview:${eventId}:${staffId}`)) > DAILY_STAFF_PERSON_VIEWS) {
      throw dailyLimit('VIEW_LIMIT', `You can open up to ${DAILY_STAFF_PERSON_VIEWS} people's pages a day for this event`);
    }
    const rows = await this.prisma.$queryRaw<(StaffRow & { contacts: unknown })[]>`
      SELECT ${CommunityStaffService.STAFF_COLUMNS}, pr.contacts FROM users u ${personJoins(eventId)}
      WHERE u.id = ${userId}::uuid AND ${this.staffWhere(eventId)}`;
    const r = rows[0];
    if (!r || !this.staffKeep(r)) throw new NotFoundException('Person not found');
    await this.prisma.auditLog.create({ data: { actorId: staffId, action: 'community.person.view', entityType: 'event', entityId: eventId, data: { userId } } });
    return { ...this.staffPerson(`/v1/organizations/${orgId}/events/${eventId}`, r), contacts: r.state === 'LISTED' ? shownContacts(r.contacts) : [] };
  }

  /** The photo of a person a holder sees now, when they show one. Never a REMOVED person's. */
  async attendeePhoto(orgId: string, eventId: string, userId: string): Promise<StoredPhoto> {
    await this.staffEvent(orgId, eventId);
    const rows = await this.prisma.$queryRaw<{ display_name: string | null; photo_key: string }[]>`
      SELECT u.display_name, pr.photo_key FROM users u JOIN profiles pr ON pr.user_id = u.id
      WHERE u.id = ${userId}::uuid AND pr.show_photo AND pr.photo_key IS NOT NULL AND ${visiblePeopleWhere(eventId)}`;
    const r = rows[0];
    const bytes = r && hasRealName(r.display_name) ? await this.photos.get(r.photo_key) : null;
    if (!bytes) throw new NotFoundException('Photo not found');
    return bytes;
  }

  private async listingOf(eventId: string, userId: string) {
    const r = await this.prisma.eventAttendeeListing.findUniqueOrThrow({ where: { eventId_userId: { eventId, userId } }, select: { state: true, source: true } });
    return { userId, state: r.state, source: r.source };
  }

  /**
   * Remove: REMOVED. Only for a person a holder sees on the list now, or one with a post in this event that the
   * author did not delete (a row is made when they have none); removing a REMOVED person again changes nothing.
   * Anyone else is 404, the same as an unknown person. The person and their posts disappear for holders at once,
   * they cannot join again, and deleting their profile keeps this. Audited; never re-review.
   */
  async removePerson(orgId: string, eventId: string, userId: string, actorId: string) {
    await this.staffEvent(orgId, eventId);
    const key = { eventId, userId };
    const [seen, row, post] = await Promise.all([
      this.prisma.$queryRaw<{ display_name: string | null }[]>`SELECT u.display_name FROM users u WHERE u.id = ${userId}::uuid AND ${visiblePeopleWhere(eventId)}`,
      this.prisma.eventAttendeeListing.findUnique({ where: { eventId_userId: key }, select: { state: true } }),
      this.prisma.eventPost.findFirst({ where: { eventId, userId, deletedAt: null }, select: { id: true } }),
    ]);
    if (row?.state === 'REMOVED') return this.listingOf(eventId, userId);
    if (!(seen[0] && hasRealName(seen[0].display_name)) && !post) throw new NotFoundException('Person not found');
    await this.prisma.$transaction(async (tx) => {
      const n = (await tx.eventAttendeeListing.updateMany({ where: key, data: { state: 'REMOVED' } })).count;
      if (!n) await tx.$executeRaw`INSERT INTO event_attendee_listings (id, event_id, user_id, state, source, created_at, updated_at)
        VALUES (gen_random_uuid(), ${eventId}::uuid, ${userId}::uuid, 'REMOVED', 'JOINED', now(), now())
        ON CONFLICT (event_id, user_id) DO UPDATE SET state = 'REMOVED', updated_at = now()`;
      await tx.auditLog.create({ data: { actorId, action: 'community.person.remove', entityType: 'event', entityId: eventId, data: { userId } } });
    });
    return this.listingOf(eventId, userId);
  }

  /** Undo a removal: the person becomes HIDDEN and may join again themselves. Only a REMOVED row; else 404. */
  async restorePerson(orgId: string, eventId: string, userId: string, actorId: string) {
    await this.staffEvent(orgId, eventId);
    await this.prisma.$transaction(async (tx) => {
      const n = (await tx.eventAttendeeListing.updateMany({ where: { eventId, userId, state: 'REMOVED' }, data: { state: 'HIDDEN' } })).count;
      if (!n) throw new NotFoundException('Person not found');
      await tx.auditLog.create({ data: { actorId, action: 'community.person.restore', entityType: 'event', entityId: eventId, data: { userId } } });
    });
    return this.listingOf(eventId, userId);
  }

  // ───────────── posts moderation ─────────────

  private static readonly MOD_COLUMNS = Prisma.sql`p.id, p.kind::text AS kind, p.body, p.created_at, p.removed_at, p.deleted_at,
    ${PERSON_COLUMNS}, COALESCE(l.state::text, 'NONE') AS state,
    COALESCE(l.state = 'LISTED' AND ${visiblePeopleOn(Prisma.sql`p.event_id`)}, false) AS author_visible`;
  private static readonly MOD_JOINS = Prisma.sql`JOIN users u ON u.id = p.user_id
    LEFT JOIN event_attendee_listings l ON l.event_id = p.event_id AND l.user_id = u.id
    LEFT JOIN profiles pr ON pr.user_id = u.id`;

  private async toModPosts<T extends ModRow>(rows: T[]): Promise<(ModerationPostDto & { row: T })[]> {
    if (!rows.length) return [];
    const reports = await this.prisma.eventPostReport.findMany({
      where: { postId: { in: rows.map((r) => r.id) } },
      select: { postId: true, reason: true },
      orderBy: [{ createdAt: 'asc' }, { id: 'asc' }],
    });
    return rows.map((r) => {
      const mine = reports.filter((x) => x.postId === r.id);
      return {
        id: r.id,
        kind: r.kind,
        body: r.body,
        createdAt: r.created_at,
        author: { ...this.author(r), state: r.state },
        removedAt: r.removed_at,
        deletedByAuthor: r.deleted_at !== null,
        reports: { count: mine.length, reasons: mine.map((x) => x.reason).filter((x): x is string => !!x) },
        row: r,
      };
    });
  }
  /** A post's author: what a holder sees while the author is visible; otherwise only the name (as stored, '' if not real). */
  private author(r: ModRow): PersonDto {
    if (r.author_visible && hasRealName(r.display_name)) return this.person(r, null);
    return { userId: r.user_id, name: hasRealName(r.display_name) ? r.display_name : '', company: null, jobTitle: null, headline: null, photoUrl: null, listedByDefault: r.source === 'DEFAULT' };
  }
  private strip<T extends { row: unknown }>(x: T): Omit<T, 'row'> {
    const { row: _r, ...rest } = x;
    return rest;
  }

  /**
   * Every post of the event, removed and author-deleted ones too; reported first, then newest first. 30 a page.
   * The cursor is [reported 0/1, createdAt, id].
   */
  async posts(orgId: string, eventId: string, cursor: string | undefined): Promise<{ items: ModerationPostDto[]; nextCursor: string | null }> {
    await this.staffEvent(orgId, eventId);
    const after = decodeTriple(cursor);
    const rows = await this.prisma.$queryRaw<(ModRow & { rep: number })[]>`
      SELECT ${CommunityStaffService.MOD_COLUMNS}, p.rep
      FROM (SELECT p.*, (EXISTS (SELECT 1 FROM event_post_reports r WHERE r.post_id = p.id))::int AS rep
            FROM event_posts p WHERE p.event_id = ${eventId}::uuid) p
      ${CommunityStaffService.MOD_JOINS}
      ${after ? Prisma.sql`WHERE (p.rep, p.created_at, p.id) < (${after[0]}::int, ${new Date(after[1])}, ${after[2]}::uuid)` : Prisma.empty}
      ORDER BY p.rep DESC, p.created_at DESC, p.id DESC
      LIMIT ${POSTS_PAGE + 1}`;
    const page = rows.slice(0, POSTS_PAGE);
    const last = page[page.length - 1];
    const items = (await this.toModPosts(page)).map((x) => this.strip(x));
    return { items, nextCursor: rows.length > POSTS_PAGE ? encodeTriple(last.rep, last.created_at, last.id) : null };
  }

  private async onePost(postId: string, eventId: string | null) {
    const rows = await this.prisma.$queryRaw<(ModRow & { event_title: string; organization_id: string; event_id: string })[]>`
      SELECT ${CommunityStaffService.MOD_COLUMNS}, p.event_id, e.title AS event_title, e.organization_id
      FROM event_posts p JOIN events e ON e.id = p.event_id ${CommunityStaffService.MOD_JOINS}
      WHERE p.id = ${postId}::uuid ${eventId ? Prisma.sql`AND p.event_id = ${eventId}::uuid` : Prisma.empty}`;
    if (!rows[0]) throw new NotFoundException('Post not found');
    const [x] = await this.toModPosts(rows);
    return x;
  }

  /** Remove a post (organizer or admin): hidden from holders, kept for moderation. Idempotent; audited; never re-review. */
  private async markRemoved(postId: string, by: string, role: 'ORGANIZER' | 'ADMIN') {
    await this.prisma.$transaction(async (tx) => {
      const p = await tx.eventPost.updateMany({ where: { id: postId, removedAt: null }, data: { removedAt: new Date(), removedById: by } });
      if (p.count) await tx.auditLog.create({ data: { actorId: by, action: 'community.post.remove', entityType: 'event_post', entityId: postId, data: { by: role } } });
    });
  }

  async removePost(orgId: string, eventId: string, postId: string, by: string): Promise<ModerationPostDto> {
    await this.staffEvent(orgId, eventId);
    await this.onePost(postId, eventId); // 404 unless in this event
    await this.markRemoved(postId, by, 'ORGANIZER');
    return this.strip(await this.onePost(postId, eventId));
  }

  // ───────────── admin ─────────────

  private toReport(x: Awaited<ReturnType<CommunityStaffService['onePost']>>): AdminReportDto {
    const { row, ...rest } = x;
    return { ...rest, event: { id: row.event_id, title: row.event_title, organizationId: row.organization_id } };
  }

  /** Reported posts across all events, the latest report first. 30 a page; the cursor is [last report, id]. */
  async reports(cursor: string | undefined): Promise<{ items: AdminReportDto[]; nextCursor: string | null }> {
    const after = decodeCursor(cursor);
    if (after && Number.isNaN(Date.parse(after[0]))) throw new BadRequestException('Invalid cursor');
    const rows = await this.prisma.$queryRaw<(ModRow & { event_title: string; organization_id: string; event_id: string; last_at: Date })[]>`
      SELECT ${CommunityStaffService.MOD_COLUMNS}, p.event_id, e.title AS event_title, e.organization_id, x.last_at
      FROM (SELECT post_id, max(created_at) AS last_at FROM event_post_reports GROUP BY post_id) x
      JOIN event_posts p ON p.id = x.post_id JOIN events e ON e.id = p.event_id
      ${CommunityStaffService.MOD_JOINS}
      ${after ? Prisma.sql`WHERE (x.last_at, p.id) < (${new Date(after[0])}, ${after[1]}::uuid)` : Prisma.empty}
      ORDER BY x.last_at DESC, p.id DESC
      LIMIT ${POSTS_PAGE + 1}`;
    const page = rows.slice(0, POSTS_PAGE);
    const last = page[page.length - 1];
    const items = (await this.toModPosts(page)).map((x) => this.toReport(x));
    return { items, nextCursor: rows.length > POSTS_PAGE ? encodeCursor(last.last_at.toISOString(), last.id) : null };
  }

  async adminRemovePost(postId: string, by: string): Promise<AdminReportDto> {
    await this.onePost(postId, null);
    await this.markRemoved(postId, by, 'ADMIN');
    return this.toReport(await this.onePost(postId, null));
  }

  /** An admin's view of a profile: what other people may see of it (shown fields and contacts); never the phone. */
  async adminProfile(userId: string): Promise<AdminProfileDto> {
    const u = await this.prisma.user.findUnique({ where: { id: userId }, select: { id: true, displayName: true, profile: true } });
    if (!u) throw new NotFoundException('User not found');
    const f = this.profiles.toPublicFields({ displayName: hasRealName(u.displayName) ? u.displayName : null }, u.profile);
    return {
      userId: u.id,
      name: f.name,
      company: f.company,
      jobTitle: f.jobTitle,
      headline: f.headline,
      photoUrl: f.hasPhoto && u.profile?.photoKey ? `${ADMIN_BASE}/${u.id}/photo?v=${photoVersion(u.profile.photoKey)}` : null,
      contacts: shownContacts(u.profile?.contacts),
      exists: !!u.profile,
    };
  }

  async adminPhoto(userId: string): Promise<StoredPhoto> {
    const bytes = await this.profiles.sharedPhotoBytes(userId);
    if (!bytes) throw new NotFoundException('Photo not found');
    return bytes;
  }

  /**
   * Clears the photo (the stored file is deleted), the text (company, job title, short line, contacts) and/or the
   * account's display name (the person then has no name, so they are on no list until they set a new one). Audited.
   */
  async clearProfile(userId: string, dto: ClearProfileDto, actorId: string): Promise<AdminProfileDto> {
    if (!dto.photo && !dto.text && !dto.name) throw new BadRequestException('Choose the photo, the text and/or the name');
    if (!(await this.prisma.user.findUnique({ where: { id: userId }, select: { id: true } }))) throw new NotFoundException('User not found');
    await this.prisma.auditLog.create({ data: { actorId, action: 'community.profile.clear', entityType: 'user', entityId: userId, data: { photo: !!dto.photo, text: !!dto.text, name: !!dto.name } } });
    if (dto.name) await this.prisma.user.update({ where: { id: userId }, data: { displayName: null } });
    if (dto.text) await this.prisma.profile.updateMany({ where: { userId }, data: { company: null, jobTitle: null, headline: null, contacts: [] } });
    if (dto.photo) await this.profiles.clearPhoto(userId);
    return this.adminProfile(userId);
  }
}

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const encodeTriple = (rep: number, at: Date, id: string) => Buffer.from(JSON.stringify([rep, at.toISOString(), id])).toString('base64url');
function decodeTriple(c: string | undefined): [number, string, string] | null {
  if (!c) return null;
  try {
    const v = JSON.parse(Buffer.from(c, 'base64url').toString('utf8'));
    if (Array.isArray(v) && v.length === 3 && (v[0] === 0 || v[0] === 1) && typeof v[1] === 'string' && !Number.isNaN(Date.parse(v[1])) && typeof v[2] === 'string' && UUID_RE.test(v[2])) {
      return [v[0], v[1], v[2]];
    }
  } catch {
    /* fall through */
  }
  throw new BadRequestException('Invalid cursor');
}
