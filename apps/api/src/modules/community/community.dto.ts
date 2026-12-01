import { ApiProperty, ApiPropertyOptional } from '@nestjs/swagger';
import { IsBoolean, IsIn, IsOptional, IsString, MaxLength } from 'class-validator';
import type { CompanyDto } from './companies';

export const POST_KINDS = ['NEED', 'OFFER'] as const;
export type PostKindName = (typeof POST_KINDS)[number];
export const POST_MAX = 280;
export const OPEN_POSTS_MAX = 5;
export const PEOPLE_PAGE = 50;
export const POSTS_PAGE = 30;

export class ListingDto {
  @ApiProperty() @IsBoolean() listed: boolean;
}

export class AttendeesQuery {
  @ApiPropertyOptional({ description: 'Searches the name, and the company where shown' }) @IsOptional() @IsString() @MaxLength(60) q?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(400) cursor?: string;
}

export class PostsQuery {
  @ApiPropertyOptional({ enum: POST_KINDS }) @IsOptional() @IsIn(POST_KINDS) kind?: PostKindName;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(400) cursor?: string;
}

export class CreatePostDto {
  @ApiProperty({ enum: POST_KINDS }) @IsIn(POST_KINDS) kind: PostKindName;
  @ApiProperty({ description: '1-280 characters after trimming' }) @IsString() @MaxLength(2000) body: string;
}

export class ReportPostDto {
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(200) reason?: string;
}

/** What other holders see of a person: only fields the person shows (null otherwise). Never contacts or the account phone. */
export interface PersonDto {
  userId: string;
  name: string;
  company: string | null;
  jobTitle: string | null;
  headline: string | null;
  photoUrl: string | null;
  listedByDefault: boolean;
}

export interface PersonDetailDto extends PersonDto {
  contacts: { kind: string; value: string; label: string | null }[];
}

export interface PostDto {
  id: string;
  kind: PostKindName;
  body: string;
  createdAt: Date;
  author: PersonDto;
  mine: boolean;
  reportedByMe: boolean;
}

export interface CommunityDto {
  listing: { state: 'NONE' | 'LISTED' | 'HIDDEN' | 'REMOVED'; source: 'JOINED' | 'DEFAULT' | null };
  canJoin: boolean;
  attendeeListMode: 'OPT_IN' | 'DEFAULT_LISTED';
  needsLeads: boolean;
  companiesPublic: boolean;
  readable: boolean;
  postingOpen: boolean;
  counts: { people: number; needs: number; offers: number };
  myOpenPosts: number;
  companies: CompanyDto[];
}

// ───────────── Organizer and admin side ─────────────

export const ATTENDEE_LIST_MODES = ['OPT_IN', 'DEFAULT_LISTED'] as const;

/** PUT /v1/organizations/:orgId/events/:id/community: a missing field keeps its value. */
export class CommunitySettingsDto {
  @ApiPropertyOptional() @IsOptional() @IsBoolean() enabled?: boolean;
  @ApiPropertyOptional({ enum: ATTENDEE_LIST_MODES }) @IsOptional() @IsIn(ATTENDEE_LIST_MODES) attendeeListMode?: (typeof ATTENDEE_LIST_MODES)[number];
  @ApiPropertyOptional() @IsOptional() @IsBoolean() needsLeads?: boolean;
  @ApiPropertyOptional() @IsOptional() @IsBoolean() companiesPublic?: boolean;
}

export const STAFF_STATES = ['LISTED', 'REMOVED'] as const;

export class StaffAttendeesQuery extends AttendeesQuery {
  @ApiPropertyOptional({ enum: STAFF_STATES }) @IsOptional() @IsIn(STAFF_STATES) state?: (typeof STAFF_STATES)[number];
}

export class CursorQuery {
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(400) cursor?: string;
}

export class ClearProfileDto {
  @ApiPropertyOptional({ description: 'Delete the photo (and its stored file)' }) @IsOptional() @IsBoolean() photo?: boolean;
  @ApiPropertyOptional({ description: 'Clear company, job title, short line and contact details' }) @IsOptional() @IsBoolean() text?: boolean;
  @ApiPropertyOptional({ description: "Reset the account's display name (the person is then on no list until they set a new one)" }) @IsOptional() @IsBoolean() name?: boolean;
}

export type ListingStateName = 'LISTED' | 'HIDDEN' | 'REMOVED';

/**
 * A person in the organizer's attendee view: what a holder sees (only fields the person shows; never contacts or
 * the account phone), plus the listing state and how they got there. Hidden people are never in it.
 */
export interface StaffPersonDto extends PersonDto {
  state: 'LISTED' | 'REMOVED';
  source: 'JOINED' | 'DEFAULT';
  visible: boolean;
  /** When the person was removed (REMOVED only; null when LISTED). A REMOVED person shows only name, state, source and this. */
  removedAt: Date | null;
}

export interface StaffPersonDetailDto extends StaffPersonDto {
  contacts: { kind: string; value: string; label: string | null }[];
}

export interface ModerationPostDto {
  id: string;
  kind: PostKindName;
  body: string;
  createdAt: Date;
  author: PersonDto & { state: ListingStateName | 'NONE' };
  removedAt: Date | null;
  deletedByAuthor: boolean;
  reports: { count: number; reasons: string[] };
}

export interface AdminReportDto extends ModerationPostDto {
  event: { id: string; title: string; organizationId: string };
}

/** What an admin sees of a profile: the fields the person shows (as other people see them); never the phone. */
export interface AdminProfileDto {
  userId: string;
  name: string;
  company: string | null;
  jobTitle: string | null;
  headline: string | null;
  photoUrl: string | null;
  contacts: { kind: string; value: string; label: string | null }[];
  exists: boolean;
}
