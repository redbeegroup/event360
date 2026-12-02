import { BadRequestException, ConflictException, ForbiddenException, GoneException, Injectable, NotFoundException } from '@nestjs/common';
import { Prisma, type Profile } from '@prisma/client';
import { createHash } from 'crypto';
import { MediaService } from '../media/media.module';
import { NotifyService } from '../notifications/notify.service';
import { assertPlainText } from './names';
import { countToday, DAILY_PERSON_VIEWS, DAILY_POSTS, dailyLimit } from './daily-limit';
import { PrismaService } from '../prisma/prisma.service';
import { COMPANY_ORDER, toCompanyDto } from './companies';
import {
  CommunityDto,
  CreatePostDto,
  OPEN_POSTS_MAX,
  PEOPLE_PAGE,
  PersonDetailDto,
  PersonDto,
  POST_MAX,
  PostDto,
  PostKindName,
  POSTS_PAGE,
} from './community.dto';
import { ProfilePhotoStore, type StoredPhoto } from './photo-store';
import { ProfileService } from './profile.service';
import type { ContactDto } from './profile.dto';
import { communityWindow, hasRealName, READABLE_AFTER_END_MS, SURE_NAME_SQL, USABLE_TICKET_STATUSES, visiblePeopleWhere } from './visibility';

type Ev = { id: string; status: string; endsAt: Date; community: boolean; needsLeads: boolean; companiesPublic: boolean; attendeeListMode: 'OPT_IN' | 'DEFAULT_LISTED' };
type Access = Ev & { readable: boolean; postingOpen: boolean };

/** One person's row as read together with the visibility condition (so a hide or refund cannot slip in between). */
export type PersonRow = {
  user_id: string;
  display_name: string | null;
  source: 'JOINED' | 'DEFAULT';
  company: string | null;
  job_title: string | null;
  headline: string | null;
  photo_key: string | null;
  show_company: boolean | null;
  show_job_title: boolean | null;
  show_headline: boolean | null;
  show_photo: boolean | null;
};
/** Columns of PersonRow; the query must join `event_attendee_listings l` (this event) and `LEFT JOIN profiles pr`. */
export const PERSON_COLUMNS = Prisma.sql`u.id AS user_id, u.display_name, l.source::text AS source, pr.company, pr.job_title, pr.headline, pr.photo_key,
  pr.show_company, pr.show_job_title, pr.show_headline, pr.show_photo`;
export const personJoins = (eventId: string) => Prisma.sql`
  JOIN event_attendee_listings l ON l.event_id = ${eventId}::uuid AND l.user_id = u.id
  LEFT JOIN profiles pr ON pr.user_id = u.id`;

export const encodeCursor = (a: string, b: string) => Buffer.from(JSON.stringify([a, b])).toString('base64url');
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export function decodeCursor(c: string | undefined): [string, string] | null {
  if (!c) return null;
  try {
    const v = JSON.parse(Buffer.from(c, 'base64url').toString('utf8'));
    if (Array.isArray(v) && v.length === 2 && typeof v[0] === 'string' && typeof v[1] === 'string' && UUID_RE.test(v[1])) return [v[0], v[1]];
  } catch {
    /* fall through */
  }
  throw new BadRequestException('Invalid cursor');
}
export const likePattern = (q: string) => `%${q.replace(/[\\%_]/g, (m) => `\\${m}`)}%`;
/** Photo version for cache busting: derived from the photo itself only, so it says nothing about other edits. */
export const photoVersion = (key: string) => createHash('sha256').update(key).digest('base64url').slice(0, 12);

/**
 * Reads rows in key order until `size + 1` rows with a real name (or that `keep` accepts) are found (or the rows run out). SQL cannot tell a
 * phone-like name, so those rows are dropped here; the page stays full and the cursor stays exact (it is the key
 * of the last row served). After MAX_BATCHES reads a page may be short; its cursor is then the last row read.
 */
export async function realNamePage<T extends { display_name: string | null }>(
  size: number,
  start: [string, string] | null,
  fetch: (after: [string, string] | null, limit: number) => Promise<T[]>,
  key: (r: T) => [string, string],
  keep: (r: T) => boolean = (r) => hasRealName(r.display_name),
): Promise<{ items: T[]; next: [string, string] | null }> {
  const out: T[] = [];
  let after = start;
  for (let i = 0; ; i++) {
    const batch = await fetch(after, size + 1);
    for (const r of batch) if (keep(r) && out.length <= size) out.push(r);
    if (out.length > size || batch.length < size + 1) break;
    after = key(batch[batch.length - 1]);
    // A pathological run of dropped rows: serve what was found and continue from the last row read
    if (i + 1 >= MAX_BATCHES) return { items: out, next: after };
  }
  const items = out.slice(0, size);
  return { items, next: out.length > size ? key(items[items.length - 1]) : null };
}
/** At most this many reads per page (the SQL prefilter already drops the obviously phone-like names). */
export const MAX_BATCHES = 20;

/**
 * Ticket-holder side of the event community. Every method starts with `access` (unknown event 404, no usable
 * ticket 403, community off 404 COMMUNITY_OFF, and for reads, closed 410 COMMUNITY_CLOSED). Who is visible is
 * computed at read time, in the same statement that loads what is served: visiblePeopleWhere (listing + usable
 * ticket) plus hasRealName on each row. Only fields a person shows leave the server (ProfileService.toPublicFields);
 * contacts only on the person endpoint.
 */
@Injectable()
export class CommunityService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly profiles: ProfileService,
    private readonly photos: ProfilePhotoStore,
    private readonly media: MediaService,
    private readonly notify: NotifyService,
  ) {}

  private async access(userId: string, eventId: string, read: boolean): Promise<Access> {
    const e = await this.prisma.event.findUnique({
      where: { id: eventId },
      select: { id: true, status: true, endsAt: true, community: true, needsLeads: true, companiesPublic: true, attendeeListMode: true },
    });
    if (!e) throw new NotFoundException('Event not found');
    const held = await this.prisma.ticket.findFirst({
      where: { holderUserId: userId, ticketType: { eventId }, status: { in: [...USABLE_TICKET_STATUSES] } },
      select: { id: true },
    });
    if (!held) throw new ForbiddenException('You do not hold a ticket for this event');
    if (!e.community) throw new NotFoundException({ message: 'This event has no community', reasonCode: 'COMMUNITY_OFF' });
    const w = communityWindow(e);
    if (read && !w.readable) throw closed();
    return { ...e, ...w };
  }

  private person(eventId: string, r: PersonRow): PersonDto {
    const profile = {
      company: r.company,
      jobTitle: r.job_title,
      headline: r.headline,
      photoKey: r.photo_key,
      showCompany: r.show_company === true,
      showJobTitle: r.show_job_title === true,
      showHeadline: r.show_headline === true,
      showPhoto: r.show_photo === true,
    } as Profile;
    const f = this.profiles.toPublicFields({ displayName: r.display_name }, r.show_company === null ? null : profile);
    return {
      userId: r.user_id,
      name: f.name,
      company: f.company,
      jobTitle: f.jobTitle,
      headline: f.headline,
      photoUrl: f.hasPhoto && r.photo_key ? `/v1/me/events/${eventId}/attendees/${r.user_id}/photo?v=${photoVersion(r.photo_key)}` : null,
      listedByDefault: r.source === 'DEFAULT',
    };
  }

  // ───────────── community + listing ─────────────

  async community(userId: string, eventId: string): Promise<CommunityDto> {
    return this.summary(userId, await this.access(userId, eventId, false));
  }

  private async summary(userId: string, e: Access): Promise<CommunityDto> {
    const eventId = e.id;
    // Counts match what is listed: the same condition, and the same real-name check on each name
    // Counted in SQL: names that are surely real are counted there; only the rest are read and checked in code
    type Tally = { kind: PostKindName | null; sure: bigint; doubtful: (string | null)[] | null };
    const tally = (rows: Tally[], kind: PostKindName | null) =>
      rows.filter((r) => r.kind === kind).reduce((n, r) => n + Number(r.sure) + (r.doubtful ?? []).filter((d) => hasRealName(d)).length, 0);
    const [row, people, posts, mine, companies] = await Promise.all([
      this.prisma.eventAttendeeListing.findUnique({ where: { eventId_userId: { eventId, userId } }, select: { state: true, source: true } }),
      e.readable
        ? this.prisma.$queryRaw<Tally[]>`
            SELECT NULL AS kind, count(*) FILTER (WHERE u.display_name ~ ${SURE_NAME_SQL}) AS sure,
                   array_agg(u.display_name) FILTER (WHERE u.display_name !~ ${SURE_NAME_SQL}) AS doubtful
            FROM users u WHERE ${visiblePeopleWhere(eventId)}`
        : [],
      e.readable && e.needsLeads
        ? this.prisma.$queryRaw<Tally[]>`
            SELECT p.kind::text AS kind, count(*) FILTER (WHERE u.display_name ~ ${SURE_NAME_SQL}) AS sure,
                   array_agg(u.display_name) FILTER (WHERE u.display_name !~ ${SURE_NAME_SQL}) AS doubtful
            FROM event_posts p JOIN users u ON u.id = p.user_id
            WHERE p.event_id = ${eventId}::uuid AND p.removed_at IS NULL AND p.deleted_at IS NULL AND ${visiblePeopleWhere(eventId)}
            GROUP BY p.kind`
        : [],
      this.prisma.eventPost.count({ where: { eventId, userId, removedAt: null, deletedAt: null } }),
      e.readable || e.companiesPublic ? this.prisma.eventCompany.findMany({ where: { eventId }, orderBy: COMPANY_ORDER }) : [],
    ]);
    const state = row?.state ?? 'NONE';
    return {
      listing: { state, source: row?.source ?? null },
      canJoin: e.readable && state !== 'LISTED' && state !== 'REMOVED',
      attendeeListMode: e.attendeeListMode,
      needsLeads: e.needsLeads,
      companiesPublic: e.companiesPublic,
      readable: e.readable,
      postingOpen: e.postingOpen,
      counts: {
        people: tally(people, null),
        needs: tally(posts, 'NEED'),
        offers: tally(posts, 'OFFER'),
      },
      myOpenPosts: mine,
      companies: companies.map((c) => toCompanyDto(c, (k) => this.media.url(k))),
    };
  }

  /** Join (LISTED / JOINED) or hide (HIDDEN). A REMOVED row is never changed here; hiding works even when closed. */
  async setListing(userId: string, eventId: string, listed: boolean): Promise<CommunityDto> {
    const e = await this.access(userId, eventId, false);
    const key = { eventId, userId };
    if (listed) {
      if (!e.readable) throw closed();
      const me = await this.prisma.user.findUnique({ where: { id: userId }, select: { displayName: true } });
      if (!hasRealName(me?.displayName)) throw new BadRequestException({ message: 'Add your name in My profile first', reasonCode: 'NAME_REQUIRED' });
      // Conditional writes only, so a concurrent removal by the organizer always wins
      const set = { state: 'LISTED' as const, source: 'JOINED' as const };
      let n = (await this.prisma.eventAttendeeListing.updateMany({ where: { ...key, state: { not: 'REMOVED' } }, data: set })).count;
      if (!n) n = (await this.prisma.eventAttendeeListing.createMany({ data: [{ ...key, ...set }], skipDuplicates: true })).count;
      if (!n) n = (await this.prisma.eventAttendeeListing.updateMany({ where: { ...key, state: { not: 'REMOVED' } }, data: set })).count;
      if (!n) throw new ForbiddenException({ message: 'The organizer removed you from this list', reasonCode: 'LISTING_REMOVED' });
    } else {
      const n = (await this.prisma.eventAttendeeListing.updateMany({ where: { ...key, state: 'LISTED' }, data: { state: 'HIDDEN' } })).count;
      // No row yet: remember the choice, so a later listed-by-default ticket does not list the person
      if (!n) await this.prisma.eventAttendeeListing.createMany({ data: [{ ...key, state: 'HIDDEN', source: 'JOINED' }], skipDuplicates: true });
    }
    return this.summary(userId, e);
  }

  /**
   * "Where I am listed": the caller's own listing state at each event where the community is open to them (the
   * holder rule of `access`: a VALID or CHECKED_IN ticket, community on, the window readable). Only the caller's own
   * row is read; nothing about anyone else. Not ended first (soonest start), then ended (latest end first).
   */
  async myListings(userId: string): Promise<{ items: MyListingDto[] }> {
    const now = new Date();
    const events = await this.prisma.event.findMany({
      where: {
        community: true,
        status: { not: 'CANCELLED' },
        endsAt: { gt: new Date(now.getTime() - READABLE_AFTER_END_MS) },
        ticketTypes: { some: { tickets: { some: { holderUserId: userId, status: { in: [...USABLE_TICKET_STATUSES] } } } } },
      },
      select: { id: true, title: true, titleMy: true, startsAt: true, endsAt: true, status: true },
    });
    const open = events.filter((e) => communityWindow(e, now).readable);
    const rows = open.length
      ? await this.prisma.eventAttendeeListing.findMany({ where: { userId, eventId: { in: open.map((e) => e.id) } }, select: { eventId: true, state: true, source: true } })
      : [];
    const mine = new Map(rows.map((r) => [r.eventId, r]));
    const ended = (e: { endsAt: Date }) => e.endsAt.getTime() <= now.getTime();
    open.sort((a, b) =>
      ended(a) !== ended(b)
        ? Number(ended(a)) - Number(ended(b))
        : ended(a)
          ? b.endsAt.getTime() - a.endsAt.getTime() || a.id.localeCompare(b.id)
          : a.startsAt.getTime() - b.startsAt.getTime() || a.id.localeCompare(b.id),
    );
    return {
      items: open.map((e) => {
        const r = mine.get(e.id);
        return { eventId: e.id, title: e.title, titleMy: e.titleMy, startsAt: e.startsAt, endsAt: e.endsAt, state: r?.state ?? 'NONE', source: r?.source ?? null };
      }),
    };
  }

  // ───────────── people ─────────────

  async attendees(userId: string, eventId: string, q: string | undefined, cursor: string | undefined): Promise<{ items: PersonDto[]; nextCursor: string | null }> {
    await this.access(userId, eventId, true);
    const term = q?.trim();
    // Search only looks at what the person shows: the name, and the company when shown
    const search = term
      ? Prisma.sql`AND (u.display_name ILIKE ${likePattern(term)} ESCAPE '\\' OR (pr.show_company AND pr.company ILIKE ${likePattern(term)} ESCAPE '\\'))`
      : Prisma.empty;
    const page = await realNamePage<PersonRow>(
      PEOPLE_PAGE,
      decodeCursor(cursor),
      (after, limit) => this.prisma.$queryRaw<PersonRow[]>`
        SELECT ${PERSON_COLUMNS} FROM users u ${personJoins(eventId)}
        WHERE ${visiblePeopleWhere(eventId)} ${search}
          ${after ? Prisma.sql`AND (u.display_name, u.id) > (${after[0]}, ${after[1]}::uuid)` : Prisma.empty}
        ORDER BY u.display_name, u.id
        LIMIT ${limit}`,
      (r) => [r.display_name ?? '', r.user_id],
    );
    return { items: page.items.map((r) => this.person(eventId, r)), nextCursor: page.next ? encodeCursor(...page.next) : null };
  }

  async attendee(userId: string, eventId: string, personId: string): Promise<PersonDetailDto> {
    await this.access(userId, eventId, true);
    // People's pages carry contacts: at most DAILY_PERSON_VIEWS a day per viewer per event (only a count is kept)
    if ((await countToday(this.prisma, `view:${eventId}:${userId}`)) > DAILY_PERSON_VIEWS) {
      throw dailyLimit('VIEW_LIMIT', `You can open up to ${DAILY_PERSON_VIEWS} people's pages a day at this event`);
    }
    const rows = await this.prisma.$queryRaw<(PersonRow & { contacts: unknown })[]>`
      SELECT ${PERSON_COLUMNS}, pr.contacts FROM users u ${personJoins(eventId)}
      WHERE u.id = ${personId}::uuid AND ${visiblePeopleWhere(eventId)}`;
    const r = rows[0];
    if (!r || !hasRealName(r.display_name)) throw notVisible();
    const contacts = ((r.contacts as ContactDto[] | null) ?? [])
      .filter((c) => c.show === true)
      .map((c) => ({ kind: c.kind, value: c.value, label: c.label ?? null }));
    return { ...this.person(eventId, r), contacts };
  }

  /**
   * Another holder's photo: only while that person is visible at this event and shows a photo. Visibility, the
   * show flag and the key are read in one statement, and that key's bytes are served (so this cannot use
   * ProfileService.sharedPhotoBytes, which reads the profile again by itself).
   */
  async attendeePhoto(userId: string, eventId: string, personId: string): Promise<StoredPhoto> {
    await this.access(userId, eventId, true);
    const rows = await this.prisma.$queryRaw<{ display_name: string | null; photo_key: string }[]>`
      SELECT u.display_name, pr.photo_key FROM users u JOIN profiles pr ON pr.user_id = u.id
      WHERE u.id = ${personId}::uuid AND pr.show_photo AND pr.photo_key IS NOT NULL AND ${visiblePeopleWhere(eventId)}`;
    const r = rows[0];
    if (!r || !hasRealName(r.display_name)) throw notVisible();
    const bytes = await this.photos.get(r.photo_key);
    if (!bytes) throw notVisible();
    return bytes;
  }

  // ───────────── posts ─────────────

  private needsLeadsOn(e: Ev) {
    if (!e.needsLeads) throw new NotFoundException({ message: 'Needs and leads are off for this event', reasonCode: 'NEEDS_LEADS_OFF' });
  }

  private async toPosts(userId: string, eventId: string, rows: PostRow[]): Promise<PostDto[]> {
    if (!rows.length) return [];
    const reports = await this.prisma.eventPostReport.findMany({ where: { userId, postId: { in: rows.map((r) => r.id) } }, select: { postId: true } });
    const reported = new Set(reports.map((r) => r.postId));
    return rows.map((p) => ({ id: p.id, kind: p.kind, body: p.body, createdAt: p.created_at, author: this.person(eventId, p), mine: p.user_id === userId, reportedByMe: reported.has(p.id) }));
  }

  /** Posts with their authors, in one statement with the author's visibility; not removed, not deleted. */
  private postRows(eventId: string, where: Prisma.Sql, limit: number) {
    return this.prisma.$queryRaw<PostRow[]>`
      SELECT p.id, p.kind::text AS kind, p.body, p.created_at, ${PERSON_COLUMNS}
      FROM event_posts p JOIN users u ON u.id = p.user_id ${personJoins(eventId)}
      WHERE p.event_id = ${eventId}::uuid AND p.removed_at IS NULL AND p.deleted_at IS NULL AND ${visiblePeopleWhere(eventId)} ${where}
      ORDER BY p.created_at DESC, p.id DESC
      LIMIT ${limit}`;
  }

  async posts(userId: string, eventId: string, kind: PostKindName | undefined, cursor: string | undefined): Promise<{ items: PostDto[]; nextCursor: string | null }> {
    const e = await this.access(userId, eventId, true);
    this.needsLeadsOn(e);
    const start = decodeCursor(cursor);
    if (start && Number.isNaN(Date.parse(start[0]))) throw new BadRequestException('Invalid cursor');
    const page = await realNamePage<PostRow>(
      POSTS_PAGE,
      start,
      (after, limit) =>
        this.postRows(
          eventId,
          Prisma.sql`${kind ? Prisma.sql`AND p.kind = ${kind}::"PostKind"` : Prisma.empty}
            ${after ? Prisma.sql`AND (p.created_at, p.id) < (${new Date(after[0])}, ${after[1]}::uuid)` : Prisma.empty}`,
          limit,
        ),
      (r) => [r.created_at.toISOString(), r.id],
    );
    return { items: await this.toPosts(userId, eventId, page.items), nextCursor: page.next ? encodeCursor(...page.next) : null };
  }

  async createPost(userId: string, eventId: string, dto: CreatePostDto): Promise<PostDto> {
    const e = await this.access(userId, eventId, false);
    this.needsLeadsOn(e);
    if (!e.postingOpen) throw new ConflictException({ message: 'Posting has closed for this event', reasonCode: 'POSTING_CLOSED' });
    const body = dto.body.replace(/\r\n?/g, '\n').trim();
    const len = Array.from(body).length;
    if (len < 1 || len > POST_MAX) throw new BadRequestException(`A post is 1 to ${POST_MAX} characters`);
    assertPlainText(body.replace(/\n/g, ''), 'Post'); // line breaks are fine; no control or invisible characters
    const id = await this.prisma.$transaction(async (tx) => {
      // The person's listing row serializes their posts, so the limit holds under concurrent requests
      await tx.$queryRaw`SELECT id FROM event_attendee_listings WHERE event_id = ${eventId}::uuid AND user_id = ${userId}::uuid FOR UPDATE`;
      const me = await tx.$queryRaw<{ display_name: string | null }[]>`SELECT u.display_name FROM users u WHERE u.id = ${userId}::uuid AND ${visiblePeopleWhere(eventId)}`;
      if (!me.length || !hasRealName(me[0].display_name)) throw new ForbiddenException({ message: 'Join the attendee list to post', reasonCode: 'JOIN_FIRST' });
      const open = await tx.eventPost.count({ where: { eventId, userId, removedAt: null, deletedAt: null } });
      if (open >= OPEN_POSTS_MAX) throw new ConflictException({ message: `At most ${OPEN_POSTS_MAX} open posts per event`, reasonCode: 'POST_LIMIT' });
      // Counted in this transaction, so a refused post does not use up the day's budget
      if ((await countToday(tx, `post:${eventId}:${userId}`)) > DAILY_POSTS) {
        throw dailyLimit('POST_LIMIT_DAY', `At most ${DAILY_POSTS} new posts a day at this event`);
      }
      return (await tx.eventPost.create({ data: { eventId, userId, kind: dto.kind, body }, select: { id: true } })).id;
    });
    const [row] = await this.postRows(eventId, Prisma.sql`AND p.id = ${id}::uuid`, 1);
    if (!row) throw new ForbiddenException({ message: 'Join the attendee list to post', reasonCode: 'JOIN_FIRST' }); // hidden meanwhile
    return (await this.toPosts(userId, eventId, [row]))[0];
  }

  /**
   * The author deletes their own post, whatever their ticket or listing is now (signed in, event exists, own post).
   * A post that was reported or removed is kept for moderation (soft delete: hidden from everyone); otherwise it is
   * deleted.
   */
  async deletePost(userId: string, eventId: string, postId: string): Promise<void> {
    if (!(await this.prisma.event.findUnique({ where: { id: eventId }, select: { id: true } }))) throw new NotFoundException('Event not found');
    const mine = { id: postId, eventId, userId, deletedAt: null };
    const soft = await this.prisma.eventPost.updateMany({
      where: { ...mine, OR: [{ removedAt: { not: null } }, { reports: { some: {} } }] },
      data: { deletedAt: new Date() },
    });
    if (soft.count) return;
    const hard = await this.prisma.eventPost.deleteMany({ where: { ...mine, removedAt: null, reports: { none: {} } } });
    if (hard.count) return;
    // A report or removal landed between the two statements: keep it
    const late = await this.prisma.eventPost.updateMany({ where: mine, data: { deletedAt: new Date() } });
    if (!late.count) throw new NotFoundException('Post not found');
  }

  async reportPost(userId: string, eventId: string, postId: string, reason: string | undefined): Promise<{ ok: true }> {
    const e = await this.access(userId, eventId, true);
    this.needsLeadsOn(e);
    // Only a post the reporter can see: in this event, not removed or deleted, its author visible
    const [row] = await this.postRows(eventId, Prisma.sql`AND p.id = ${postId}::uuid`, 1);
    if (!row || !hasRealName(row.display_name)) throw new NotFoundException('Post not found');
    if (row.user_id === userId) throw new BadRequestException('You cannot report your own post');
    const why = reason?.replace(/\r\n?/g, '\n').trim() || null;
    if (why) assertPlainText(why.replace(/\n/g, ''), 'Reason');
    let created: { id: string };
    try {
      created = await this.prisma.eventPostReport.create({ data: { postId, userId, reason: why }, select: { id: true } });
    } catch (err) {
      if (err instanceof Prisma.PrismaClientKnownRequestError && err.code === 'P2002') throw new ConflictException({ message: 'You already reported this post', reasonCode: 'ALREADY_REPORTED' });
      throw err;
    }
    // The first report reaches the event's owners and managers (inbox and organizer app; no SMS). With concurrent
    // first reports, only the one that sorts first notifies.
    const first = await this.prisma.eventPostReport.findFirst({ where: { postId }, orderBy: [{ createdAt: 'asc' }, { id: 'asc' }], select: { id: true } });
    if (first?.id === created.id) {
      const ev = await this.prisma.event.findUnique({ where: { id: eventId }, select: { id: true, organizationId: true, title: true, titleMy: true } });
      if (ev) void this.notify.postReported(ev);
    }
    return { ok: true };
  }
}

/** One row of GET /v1/me/listings: the caller's own state only. */
export interface MyListingDto {
  eventId: string;
  title: string;
  titleMy: string | null;
  startsAt: Date;
  endsAt: Date;
  state: 'NONE' | 'LISTED' | 'HIDDEN' | 'REMOVED';
  source: 'JOINED' | 'DEFAULT' | null;
}

type PostRow = PersonRow & { id: string; kind: PostKindName; body: string; created_at: Date };

const closed = () => new GoneException({ message: 'The community for this event has closed', reasonCode: 'COMMUNITY_CLOSED' });
const notVisible = () => new NotFoundException('Person not found');
