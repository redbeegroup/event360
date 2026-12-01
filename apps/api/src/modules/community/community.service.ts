import { BadRequestException, ConflictException, ForbiddenException, GoneException, Injectable, NotFoundException } from '@nestjs/common';
import { Prisma, type Profile } from '@prisma/client';
import { MediaService } from '../media/media.module';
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
import type { StoredPhoto } from './photo-store';
import { ProfileService } from './profile.service';
import type { ContactDto } from './profile.dto';
import { communityWindow, hasName, USABLE_TICKET_STATUSES, visiblePeopleWhere } from './visibility';

type Ev = { id: string; status: string; endsAt: Date; community: boolean; needsLeads: boolean; companiesPublic: boolean; attendeeListMode: 'OPT_IN' | 'DEFAULT_LISTED' };

const encodeCursor = (a: string, b: string) => Buffer.from(JSON.stringify([a, b])).toString('base64url');
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
function decodeCursor(c: string | undefined): [string, string] | null {
  if (!c) return null;
  try {
    const v = JSON.parse(Buffer.from(c, 'base64url').toString('utf8'));
    if (Array.isArray(v) && v.length === 2 && typeof v[0] === 'string' && typeof v[1] === 'string' && UUID_RE.test(v[1])) return [v[0], v[1]];
  } catch {
    /* fall through */
  }
  throw new BadRequestException('Invalid cursor');
}
const likePattern = (q: string) => `%${q.replace(/[\\%_]/g, (m) => `\\${m}`)}%`;

/**
 * Ticket-holder side of the event community. Every method starts with `access` (unknown event 404, no usable
 * ticket 403, community off 404 COMMUNITY_OFF, and for reads, closed 410 COMMUNITY_CLOSED). Who is visible is
 * always computed at read time from listing + usable ticket (visiblePeopleWhere), and only fields a person shows
 * leave the server (ProfileService.toPublicFields); contacts only on the person endpoint.
 */
@Injectable()
export class CommunityService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly profiles: ProfileService,
    private readonly media: MediaService,
  ) {}

  private async access(userId: string, eventId: string, read: boolean): Promise<Ev & { readable: boolean; postingOpen: boolean }> {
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

  private async visibleIds(eventId: string, userIds: string[]): Promise<Set<string>> {
    if (!userIds.length) return new Set();
    const rows = await this.prisma.$queryRaw<{ id: string }[]>`
      SELECT u.id FROM users u WHERE u.id = ANY(${userIds}::uuid[]) AND ${visiblePeopleWhere(eventId)}`;
    return new Set(rows.map((r) => r.id));
  }

  private person(eventId: string, u: { id: string; displayName: string | null; profile: Profile | null; listings: { source: string }[] }): PersonDto {
    const f = this.profiles.toPublicFields(u, u.profile);
    return {
      userId: u.id,
      name: f.name,
      company: f.company,
      jobTitle: f.jobTitle,
      headline: f.headline,
      photoUrl: f.hasPhoto ? `/v1/me/events/${eventId}/attendees/${u.id}/photo?v=${u.profile!.updatedAt.getTime()}` : null,
      listedByDefault: u.listings[0]?.source === 'DEFAULT',
    };
  }

  private loadPeople(eventId: string, ids: string[]) {
    return this.prisma.user.findMany({
      where: { id: { in: ids } },
      select: { id: true, displayName: true, profile: true, listings: { where: { eventId }, select: { source: true } } },
    });
  }

  // ───────────── community + listing ─────────────

  async community(userId: string, eventId: string): Promise<CommunityDto> {
    return this.summary(userId, await this.access(userId, eventId, false));
  }

  private async summary(userId: string, e: Awaited<ReturnType<CommunityService['access']>>): Promise<CommunityDto> {
    const eventId = e.id;
    const [row, people, kinds, mine, companies] = await Promise.all([
      this.prisma.eventAttendeeListing.findUnique({ where: { eventId_userId: { eventId, userId } }, select: { state: true, source: true } }),
      e.readable ? this.prisma.$queryRaw<{ n: number }[]>`SELECT count(*)::int AS n FROM users u WHERE ${visiblePeopleWhere(eventId)}` : [{ n: 0 }],
      e.readable && e.needsLeads
        ? this.prisma.$queryRaw<{ kind: PostKindName; n: number }[]>`
            SELECT p.kind::text AS kind, count(*)::int AS n FROM event_posts p JOIN users u ON u.id = p.user_id
            WHERE p.event_id = ${eventId}::uuid AND p.removed_at IS NULL AND ${visiblePeopleWhere(eventId)}
            GROUP BY p.kind`
        : [],
      this.prisma.eventPost.count({ where: { eventId, userId, removedAt: null } }),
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
      counts: { people: people[0]?.n ?? 0, needs: kinds.find((k) => k.kind === 'NEED')?.n ?? 0, offers: kinds.find((k) => k.kind === 'OFFER')?.n ?? 0 },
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
      if (!hasName(me?.displayName)) throw new BadRequestException({ message: 'Add your name in My profile first', reasonCode: 'NAME_REQUIRED' });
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

  // ───────────── people ─────────────

  async attendees(userId: string, eventId: string, q: string | undefined, cursor: string | undefined): Promise<{ items: PersonDto[]; nextCursor: string | null }> {
    await this.access(userId, eventId, true);
    const after = decodeCursor(cursor);
    const term = q?.trim();
    // Search only looks at what the person shows: the name, and the company when shown
    const search = term
      ? Prisma.sql`AND (u.display_name ILIKE ${likePattern(term)} ESCAPE '\\' OR (p.show_company AND p.company ILIKE ${likePattern(term)} ESCAPE '\\'))`
      : Prisma.empty;
    const page = after ? Prisma.sql`AND (u.display_name, u.id) > (${after[0]}, ${after[1]}::uuid)` : Prisma.empty;
    const rows = await this.prisma.$queryRaw<{ id: string; name: string }[]>`
      SELECT u.id, u.display_name AS name FROM users u LEFT JOIN profiles p ON p.user_id = u.id
      WHERE ${visiblePeopleWhere(eventId)} ${search} ${page}
      ORDER BY u.display_name, u.id
      LIMIT ${PEOPLE_PAGE + 1}`;
    const more = rows.length > PEOPLE_PAGE;
    const pageRows = rows.slice(0, PEOPLE_PAGE);
    const byId = new Map((await this.loadPeople(eventId, pageRows.map((r) => r.id))).map((u) => [u.id, u]));
    const items = pageRows.filter((r) => byId.has(r.id)).map((r) => this.person(eventId, byId.get(r.id)!));
    const last = pageRows[pageRows.length - 1];
    return { items, nextCursor: more && last ? encodeCursor(last.name, last.id) : null };
  }

  async attendee(userId: string, eventId: string, personId: string): Promise<PersonDetailDto> {
    await this.access(userId, eventId, true);
    if (!(await this.visibleIds(eventId, [personId])).has(personId)) throw notVisible();
    const [u] = await this.loadPeople(eventId, [personId]);
    if (!u) throw notVisible();
    const contacts = ((u.profile?.contacts as unknown as ContactDto[] | undefined) ?? [])
      .filter((c) => c.show === true)
      .map((c) => ({ kind: c.kind, value: c.value, label: c.label ?? null }));
    return { ...this.person(eventId, u), contacts };
  }

  /** Another holder's photo: only while that person is visible at this event and shows a photo. */
  async attendeePhoto(userId: string, eventId: string, personId: string): Promise<StoredPhoto> {
    await this.access(userId, eventId, true);
    if (!(await this.visibleIds(eventId, [personId])).has(personId)) throw notVisible();
    const p = await this.prisma.profile.findUnique({ where: { userId: personId }, select: { showPhoto: true, photoKey: true } });
    if (!p?.showPhoto || !p.photoKey) throw notVisible();
    const bytes = await this.profiles.photoBytes(personId);
    if (!bytes) throw notVisible();
    return bytes;
  }

  // ───────────── posts ─────────────

  private needsLeadsOn(e: Ev) {
    if (!e.needsLeads) throw new NotFoundException({ message: 'Needs and leads are off for this event', reasonCode: 'NEEDS_LEADS_OFF' });
  }

  private async toPosts(userId: string, eventId: string, ids: string[]): Promise<PostDto[]> {
    if (!ids.length) return [];
    const [rows, reports] = await Promise.all([
      this.prisma.eventPost.findMany({
        where: { id: { in: ids } },
        include: { user: { select: { id: true, displayName: true, profile: true, listings: { where: { eventId }, select: { source: true } } } } },
      }),
      this.prisma.eventPostReport.findMany({ where: { userId, postId: { in: ids } }, select: { postId: true } }),
    ]);
    const reported = new Set(reports.map((r) => r.postId));
    const byId = new Map(rows.map((r) => [r.id, r]));
    return ids
      .filter((id) => byId.has(id))
      .map((id) => {
        const p = byId.get(id)!;
        return { id: p.id, kind: p.kind, body: p.body, createdAt: p.createdAt, author: this.person(eventId, p.user), mine: p.userId === userId, reportedByMe: reported.has(p.id) };
      });
  }

  async posts(userId: string, eventId: string, kind: PostKindName | undefined, cursor: string | undefined): Promise<{ items: PostDto[]; nextCursor: string | null }> {
    const e = await this.access(userId, eventId, true);
    this.needsLeadsOn(e);
    const after = decodeCursor(cursor);
    if (after && Number.isNaN(Date.parse(after[0]))) throw new BadRequestException('Invalid cursor');
    const rows = await this.prisma.$queryRaw<{ id: string; created_at: Date }[]>`
      SELECT p.id, p.created_at FROM event_posts p JOIN users u ON u.id = p.user_id
      WHERE p.event_id = ${eventId}::uuid AND p.removed_at IS NULL AND ${visiblePeopleWhere(eventId)}
        ${kind ? Prisma.sql`AND p.kind = ${kind}::"PostKind"` : Prisma.empty}
        ${after ? Prisma.sql`AND (p.created_at, p.id) < (${new Date(after[0])}, ${after[1]}::uuid)` : Prisma.empty}
      ORDER BY p.created_at DESC, p.id DESC
      LIMIT ${POSTS_PAGE + 1}`;
    const more = rows.length > POSTS_PAGE;
    const pageRows = rows.slice(0, POSTS_PAGE);
    const last = pageRows[pageRows.length - 1];
    return { items: await this.toPosts(userId, eventId, pageRows.map((r) => r.id)), nextCursor: more && last ? encodeCursor(last.created_at.toISOString(), last.id) : null };
  }

  async createPost(userId: string, eventId: string, dto: CreatePostDto): Promise<PostDto> {
    const e = await this.access(userId, eventId, false);
    this.needsLeadsOn(e);
    if (!e.postingOpen) throw new ConflictException({ message: 'Posting has closed for this event', reasonCode: 'POSTING_CLOSED' });
    const body = dto.body.trim();
    const len = Array.from(body).length;
    if (len < 1 || len > POST_MAX) throw new BadRequestException(`A post is 1 to ${POST_MAX} characters`);
    const id = await this.prisma.$transaction(async (tx) => {
      // The person's listing row serializes their posts, so the limit holds under concurrent requests
      await tx.$queryRaw`SELECT id FROM event_attendee_listings WHERE event_id = ${eventId}::uuid AND user_id = ${userId}::uuid FOR UPDATE`;
      const me = await tx.$queryRaw<{ id: string }[]>`SELECT u.id FROM users u WHERE u.id = ${userId}::uuid AND ${visiblePeopleWhere(eventId)}`;
      if (!me.length) throw new ForbiddenException({ message: 'Join the attendee list to post', reasonCode: 'JOIN_FIRST' });
      const open = await tx.eventPost.count({ where: { eventId, userId, removedAt: null } });
      if (open >= OPEN_POSTS_MAX) throw new ConflictException({ message: `At most ${OPEN_POSTS_MAX} open posts per event`, reasonCode: 'POST_LIMIT' });
      return (await tx.eventPost.create({ data: { eventId, userId, kind: dto.kind, body }, select: { id: true } })).id;
    });
    return (await this.toPosts(userId, eventId, [id]))[0];
  }

  async deletePost(userId: string, eventId: string, postId: string): Promise<void> {
    await this.access(userId, eventId, false);
    const n = await this.prisma.eventPost.deleteMany({ where: { id: postId, eventId, userId } });
    if (!n.count) throw new NotFoundException('Post not found');
  }

  async reportPost(userId: string, eventId: string, postId: string, reason: string | undefined): Promise<{ ok: true }> {
    const e = await this.access(userId, eventId, true);
    this.needsLeadsOn(e);
    // Only a post the reporter can see: in this event, not removed, its author visible
    const rows = await this.prisma.$queryRaw<{ user_id: string }[]>`
      SELECT p.user_id FROM event_posts p JOIN users u ON u.id = p.user_id
      WHERE p.id = ${postId}::uuid AND p.event_id = ${eventId}::uuid AND p.removed_at IS NULL AND ${visiblePeopleWhere(eventId)}`;
    if (!rows.length) throw new NotFoundException('Post not found');
    if (rows[0].user_id === userId) throw new BadRequestException('You cannot report your own post');
    try {
      await this.prisma.eventPostReport.create({ data: { postId, userId, reason: reason?.trim() || null } });
    } catch (err) {
      if (err instanceof Prisma.PrismaClientKnownRequestError && err.code === 'P2002') throw new ConflictException({ message: 'You already reported this post', reasonCode: 'ALREADY_REPORTED' });
      throw err;
    }
    return { ok: true };
  }
}

const closed = () => new GoneException({ message: 'The community for this event has closed', reasonCode: 'COMMUNITY_CLOSED' });
const notVisible = () => new NotFoundException('Person not found');
