import { ApiPropertyOptional } from '@nestjs/swagger';
import { Type } from 'class-transformer';
import { ArrayMaxSize, IsArray, IsBoolean, IsIn, IsOptional, IsString, MaxLength, ValidateNested } from 'class-validator';

export const CONTACT_KINDS = ['EMAIL', 'PHONE', 'LINK'] as const;
export type ContactKind = (typeof CONTACT_KINDS)[number];

/** One contact detail the person typed themselves; `show` decides whether others may see it. */
export class ContactDto {
  @IsIn(CONTACT_KINDS as unknown as string[]) kind!: ContactKind;
  @IsString() @MaxLength(200) value!: string;
  @IsOptional() @IsString() @MaxLength(40) label!: string | null;
  @IsBoolean() show!: boolean;
}

/** PUT /v1/me/profile: a missing field keeps its value, `null` clears it (the name cannot be cleared). */
export class UpdateProfileDto {
  @ApiPropertyOptional() @IsOptional() @IsString() displayName?: string | null;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(80) company?: string | null;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(80) jobTitle?: string | null;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(160) headline?: string | null;
  @ApiPropertyOptional({ type: [ContactDto] })
  @IsOptional()
  @IsArray()
  @ArrayMaxSize(3)
  @ValidateNested({ each: true })
  @Type(() => ContactDto)
  contacts?: ContactDto[];
  @ApiPropertyOptional() @IsOptional() @IsBoolean() showCompany?: boolean;
  @ApiPropertyOptional() @IsOptional() @IsBoolean() showJobTitle?: boolean;
  @ApiPropertyOptional() @IsOptional() @IsBoolean() showHeadline?: boolean;
  @ApiPropertyOptional() @IsOptional() @IsBoolean() showPhoto?: boolean;
}

export interface MyProfileDto {
  displayName: string | null;
  company: string | null;
  jobTitle: string | null;
  headline: string | null;
  photoUrl: string | null;
  contacts: ContactDto[];
  showCompany: boolean;
  showJobTitle: boolean;
  showHeadline: boolean;
  showPhoto: boolean;
  exists: boolean;
}

/** What another person may see of a profile (null where not shown). Contacts are never part of it. */
export interface PublicProfileFields {
  name: string;
  company: string | null;
  jobTitle: string | null;
  headline: string | null;
  hasPhoto: boolean;
}
