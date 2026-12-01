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
