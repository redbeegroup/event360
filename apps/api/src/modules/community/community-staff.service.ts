import { BadRequestException, ConflictException, Injectable, NotFoundException } from '@nestjs/common';
import { Prisma, type Profile } from '@prisma/client';
import { randomUUID } from 'crypto';
import { MediaService } from '../media/media.module';
import { EventsService } from '../events/events.service';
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
import { hasRealName, visiblePeopleWhere } from './visibility';

const nz = (v: string | null | undefined) => {
  const t = v?.trim();
  return t ? t : null;
};
const ADMIN_BASE = '/v1/admin/community/profiles';

type StaffRow = PersonRow & { state: ListingStateName };
type ModRow = Omit<PersonRow, 'source'> & {
  source: 'JOINED' | 'DEFAULT' | null;
  state: ListingStateName | 'NONE';
  id: string;
  kind: PostKindName;
  body: string;
  created_at: Date;
  removed_at: Date | null;
  deleted_at: Date | null;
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
   * The switch and the three settings. Re-review (published, unverified): switching on, changing the list mode,
   * flipping companiesPublic while there are companies; never switching off or needs and leads.
   * attendeeListDefaultSince: now when the event becomes "on + listed by default" without waiting for review; null
   * while that waits for review (approve() sets it) and whenever it stops being so. Listed by default back to opt-in
   * hides everyone still LISTED by default (their row stays, so they are never listed by default again).
   */
  async setSettings(orgId: string, id: string, dto: CommunitySettingsDto, orgVerified: boolean) {
    const { needsReview: published, event: e } = await this.events.editableForLists(orgId, id, orgVerified);
    const next = {
      community: dto.enabled ?? e.community,
      attendeeListMode: dto.attendeeListMode ?? e.attendeeListMode,
      needsLeads: dto.needsLeads ?? e.needsLeads,
      companiesPublic: dto.companiesPublic ?? e.companiesPublic,
    };
    let review = false;
    if (published && next.community) {
      if (!e.community || next.attendeeListMode !== e.attendeeListMode) review = true;
      else if (next.companiesPublic !== e.companiesPublic) review = (await this.prisma.eventCompany.count({ where: { eventId: id } })) > 0;
    }
    const wasDefault = e.community && e.attendeeListMode === 'DEFAULT_LISTED';
    const isDefault = next.community && next.attendeeListMode === 'DEFAULT_LISTED';
    const status = review ? 'SUBMITTED' : e.status;
    const since = !isDefault ? null : wasDefault ? e.attendeeListDefaultSince : status === 'SUBMITTED' ? null : new Date();
    const backToOptIn = e.attendeeListMode === 'DEFAULT_LISTED' && next.attendeeListMode === 'OPT_IN';
    await this.prisma.$transaction([
      this.prisma.event.update({ where: { id }, data: { ...next, attendeeListDefaultSince: since } }),
      ...(backToOptIn
        ? [this.prisma.eventAttendeeListing.updateMany({ where: { eventId: id, state: 'LISTED', source: 'DEFAULT' }, data: { state: 'HIDDEN' } })]
        : []),
    ]);
    return this.events.afterListEdit(id, review);
  }

  // ───────────── companies ─────────────

  /** Replace-all, matched by id. 409 while community is off. Re-review when public companies change. */
  async replaceCompanies(orgId: string, id: string, items: CompanyItemDto[], orgVerified: boolean) {
    const { needsReview: published, event } = await this.events.editableForLists(orgId, id, orgVerified);
    if (!event.community) throw new ConflictException({ message: 'The community is switched off for this event', reasonCode: 'COMMUNITY_OFF' });
    const given = items.map((x) => x.id).filter((x): x is string => !!x);
    if (new Set(given).size !== given.length) throw new BadRequestException('A company appears twice');
    const existing = await this.prisma.eventCompany.findMany({ where: { eventId: id }, orderBy: [{ sortOrder: 'asc' }, { id: 'asc' }] });
    const have = new Set(existing.map((c) => c.id));
    for (const g of given) if (!have.has(g)) throw new BadRequestException('Unknown company');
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
    if (groupIds.length && (await this.prisma.eventGroup.count({ where: { id: { in: groupIds }, eventId: id } })) !== groupIds.length) throw new BadRequestException('Unknown group');

    // What the public sees when companies are public: the list, in order
    const sig = (c: Omit<(typeof rows)[number], 'sortOrder'>) =>
      JSON.stringify([c.id, c.name, c.nameMy, c.logoKey, c.description, c.descriptionMy, c.website, c.label, c.labelMy, c.groupIds]);
    const before = existing.map((c) => sig({ ...c, nameMy: nz(c.nameMy), logoKey: nz(c.logoKey), description: nz(c.description), descriptionMy: nz(c.descriptionMy), website: nz(c.website), label: nz(c.label), labelMy: nz(c.labelMy) }));
    const after = rows.map((r) => sig(r));
    const changed = before.length !== after.length || before.some((s, i) => s !== after[i]);

    await this.prisma.$transaction([
      this.prisma.eventCompany.deleteMany({ where: { eventId: id, id: { notIn: given } } }),
      ...rows.map(({ id: rowId, ...data }) =>
        rowId ? this.prisma.eventCompany.update({ where: { id: rowId }, data }) : this.prisma.eventCompany.create({ data: { ...data, id: randomUUID(), eventId: id } }),
      ),
    ]);
    return this.events.afterListEdit(id, published && event.companiesPublic && changed);
  }

  // ───────────── attendee moderation ─────────────

  /** Who the attendee view holds: people a holder sees now (LISTED, usable ticket, real name) and the REMOVED. */
  private staffWhere(eventId: string) {
    return Prisma.sql`((l.state = 'LISTED' AND ${visiblePeopleWhere(eventId)}) OR l.state = 'REMOVED')`;
  }
  private staffKeep(r: StaffRow) {
    return r.state === 'REMOVED' || hasRealName(r.display_name);
  }
  private staffPerson(base: string, r: StaffRow): StaffPersonDto {
    return { ...this.person(r, `${base}/community/attendees`), state: r.state as 'LISTED' | 'REMOVED', source: r.source, visible: r.state === 'LISTED' };
  }

  async attendees(orgId: string, eventId: string, q: string | undefined, state: 'LISTED' | 'REMOVED' | undefined, cursor: string | undefined) {
    await this.staffEvent(orgId, eventId);
    const base = `/v1/organizations/${orgId}/events/${eventId}`;
    const term = q?.trim();
    const search = term
      ? Prisma.sql`AND (u.display_name ILIKE ${likePattern(term)} ESCAPE '\\' OR (pr.show_company AND pr.company ILIKE ${likePattern(term)} ESCAPE '\\'))`
      : Prisma.empty;
    const lower = term?.toLowerCase();
    const page = await realNamePage<StaffRow>(
      PEOPLE_PAGE,
      decodeCursor(cursor),
      (after, limit) => this.prisma.$queryRaw<StaffRow[]>`
        SELECT ${PERSON_COLUMNS}, l.state::text AS state FROM users u ${personJoins(eventId)}
        WHERE ${this.staffWhere(eventId)} ${state ? Prisma.sql`AND l.state = ${state}::"ListingState"` : Prisma.empty} ${search}
          ${after ? Prisma.sql`AND (COALESCE(u.display_name, ''), u.id) > (${after[0]}, ${after[1]}::uuid)` : Prisma.empty}
        ORDER BY COALESCE(u.display_name, ''), u.id
        LIMIT ${limit}`,
      (r) => [r.display_name ?? '', r.user_id],
      // A name that is not a real one is never served, so it cannot be what a search matched either
      (r) => this.staffKeep(r) && (!lower || hasRealName(r.display_name) || (r.show_company === true && !!r.company?.toLowerCase().includes(lower))),
    );
    return { items: page.items.map((r) => this.staffPerson(base, r)), nextCursor: page.next ? encodeCursor(...page.next) : null };
  }

  async attendee(orgId: string, eventId: string, userId: string): Promise<StaffPersonDetailDto> {
    await this.staffEvent(orgId, eventId);
    const rows = await this.prisma.$queryRaw<(StaffRow & { contacts: unknown })[]>`
      SELECT ${PERSON_COLUMNS}, l.state::text AS state, pr.contacts FROM users u ${personJoins(eventId)}
      WHERE u.id = ${userId}::uuid AND ${this.staffWhere(eventId)}`;
    const r = rows[0];
    if (!r || !this.staffKeep(r)) throw new NotFoundException('Person not found');
    return { ...this.staffPerson(`/v1/organizations/${orgId}/events/${eventId}`, r), contacts: shownContacts(r.contacts) };
  }

  async attendeePhoto(orgId: string, eventId: string, userId: string): Promise<StoredPhoto> {
    await this.staffEvent(orgId, eventId);
    const rows = await this.prisma.$queryRaw<(StaffRow & { photo_key: string })[]>`
      SELECT ${PERSON_COLUMNS}, l.state::text AS state FROM users u ${personJoins(eventId)}
      WHERE u.id = ${userId}::uuid AND pr.show_photo AND pr.photo_key IS NOT NULL AND ${this.staffWhere(eventId)}`;
    const r = rows[0];
    const bytes = r && this.staffKeep(r) ? await this.photos.get(r.photo_key) : null;
    if (!bytes) throw new NotFoundException('Photo not found');
    return bytes;
  }

  /** Someone with a part in this event: a listing row, a ticket they hold (any status), or a post. */
  private async takesPart(eventId: string, userId: string) {
    const [row, ticket, post] = await Promise.all([
      this.prisma.eventAttendeeListing.findUnique({ where: { eventId_userId: { eventId, userId } }, select: { id: true } }),
      this.prisma.ticket.findFirst({ where: { holderUserId: userId, ticketType: { eventId } }, select: { id: true } }),
      this.prisma.eventPost.findFirst({ where: { eventId, userId }, select: { id: true } }),
    ]);
    return !!(row || ticket || post);
  }

  private async listingOf(eventId: string, userId: string) {
    const r = await this.prisma.eventAttendeeListing.findUniqueOrThrow({ where: { eventId_userId: { eventId, userId } }, select: { state: true, source: true } });
    return { userId, state: r.state, source: r.source };
  }

  /**
   * Remove: REMOVED (a row is made when the person has none). The person and their posts disappear for holders at
   * once, they cannot join again, and deleting their profile keeps this. Never re-review.
   */
  async removePerson(orgId: string, eventId: string, userId: string) {
    await this.staffEvent(orgId, eventId);
    if (!(await this.takesPart(eventId, userId))) throw new NotFoundException('Person not found');
    const key = { eventId, userId };
    let n = (await this.prisma.eventAttendeeListing.updateMany({ where: key, data: { state: 'REMOVED' } })).count;
    if (!n) n = (await this.prisma.eventAttendeeListing.createMany({ data: [{ ...key, state: 'REMOVED', source: 'JOINED' }], skipDuplicates: true })).count;
    if (!n) await this.prisma.eventAttendeeListing.updateMany({ where: key, data: { state: 'REMOVED' } }); // made meanwhile
    return this.listingOf(eventId, userId);
  }

  /** Undo a removal: the person becomes HIDDEN and may join again themselves. 409 NOT_REMOVED otherwise. */
  async restorePerson(orgId: string, eventId: string, userId: string) {
    await this.staffEvent(orgId, eventId);
    const n = (await this.prisma.eventAttendeeListing.updateMany({ where: { eventId, userId, state: 'REMOVED' }, data: { state: 'HIDDEN' } })).count;
    if (!n) {
      if (!(await this.takesPart(eventId, userId))) throw new NotFoundException('Person not found');
      throw new ConflictException({ message: 'This person was not removed', reasonCode: 'NOT_REMOVED' });
    }
    return this.listingOf(eventId, userId);
  }

  // ───────────── posts moderation ─────────────

  private static readonly MOD_COLUMNS = Prisma.sql`p.id, p.kind::text AS kind, p.body, p.created_at, p.removed_at, p.deleted_at,
    ${PERSON_COLUMNS}, COALESCE(l.state::text, 'NONE') AS state`;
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
        author: { ...this.person(r, null), state: r.state },
        removedAt: r.removed_at,
        deletedByAuthor: r.deleted_at !== null,
        reports: { count: mine.length, reasons: mine.map((x) => x.reason).filter((x): x is string => !!x) },
        row: r,
      };
    });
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

  /** Remove a post (organizer or admin): hidden from holders, kept for moderation. Idempotent; never re-review. */
  private async markRemoved(postId: string, by: string) {
    await this.prisma.eventPost.updateMany({ where: { id: postId, removedAt: null }, data: { removedAt: new Date(), removedById: by } });
  }

  async removePost(orgId: string, eventId: string, postId: string, by: string): Promise<ModerationPostDto> {
    await this.staffEvent(orgId, eventId);
    await this.onePost(postId, eventId); // 404 unless in this event
    await this.markRemoved(postId, by);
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
    await this.markRemoved(postId, by);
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

  /** Clears the photo (the stored file is deleted) and/or the text (company, job title, short line, contacts). */
  async clearProfile(userId: string, dto: ClearProfileDto): Promise<AdminProfileDto> {
    if (!dto.photo && !dto.text) throw new BadRequestException('Choose the photo, the text or both');
    if (!(await this.prisma.user.findUnique({ where: { id: userId }, select: { id: true } }))) throw new NotFoundException('User not found');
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
