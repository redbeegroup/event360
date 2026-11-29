import { ApiProperty, ApiPropertyOptional } from '@nestjs/swagger';
import { InfoCardKind } from '@prisma/client';
import { Type } from 'class-transformer';
import { ArrayMaxSize, IsArray, IsBoolean, IsEnum, IsIn, IsOptional, IsString, IsUUID, Length, Matches, MaxLength, ValidateNested } from 'class-validator';

export const INFO_ICONS = ['wifi', 'arrival', 'hotel', 'dress', 'info', 'food', 'map', 'parking', 'schedule', 'star', 'emergency', 'team'] as const;
export const MAX_GROUPS = 20;
export const MAX_CARDS = 20;
export const MAX_PHONES = 6;

export class ConferenceGuideSwitchDto {
  @ApiProperty() @IsBoolean() enabled: boolean;
}

export class GroupItemDto {
  @ApiPropertyOptional({ description: 'Existing group id (kept, with its links)' }) @IsOptional() @IsUUID() id?: string;
  @ApiProperty() @IsString() @Length(1, 60) name: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(60) nameMy?: string;
  @ApiPropertyOptional({ example: '#1a2b3c' }) @IsOptional() @Matches(/^#[0-9a-fA-F]{6}$/) color?: string;
  @ApiProperty({ type: [String], description: 'Ticket types whose holders are in this group' }) @IsArray() @ArrayMaxSize(100) @IsUUID('all', { each: true }) ticketTypeIds: string[];
}
export class GroupsDto {
  @ApiProperty({ type: [GroupItemDto] }) @IsArray() @ArrayMaxSize(MAX_GROUPS) @ValidateNested({ each: true }) @Type(() => GroupItemDto) items: GroupItemDto[];
}

export class DayNoteItemDto {
  @ApiProperty({ example: '2027-03-10' }) @Matches(/^\d{4}-\d{2}-\d{2}$/) day: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(120) title?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(120) titleMy?: string;
  @ApiProperty() @IsString() @Length(1, 1000) body: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(1000) bodyMy?: string;
}
export class DayNotesDto {
  @ApiProperty({ type: [DayNoteItemDto] }) @IsArray() @ArrayMaxSize(60) @ValidateNested({ each: true }) @Type(() => DayNoteItemDto) items: DayNoteItemDto[];
}

export class PhoneItemDto {
  @ApiProperty() @IsString() @Length(1, 40) label: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(40) labelMy?: string;
  @ApiProperty() @Matches(/^\+?[0-9 ()-]{3,30}$/) number: string;
}
export class InfoCardItemDto {
  @ApiPropertyOptional({ description: 'Existing card id (kept)' }) @IsOptional() @IsUUID() id?: string;
  @ApiProperty({ enum: InfoCardKind }) @IsEnum(InfoCardKind) kind: InfoCardKind;
  @ApiProperty({ enum: INFO_ICONS }) @IsIn(INFO_ICONS as unknown as string[]) icon: string;
  @ApiProperty() @IsString() @Length(1, 80) title: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(80) titleMy?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(2000) body?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(2000) bodyMy?: string;
  @ApiProperty({ type: [PhoneItemDto] }) @IsArray() @ArrayMaxSize(MAX_PHONES) @ValidateNested({ each: true }) @Type(() => PhoneItemDto) phones: PhoneItemDto[];
  @ApiProperty() @IsBoolean() isPublic: boolean;
}
export class InfoCardsDto {
  @ApiProperty({ type: [InfoCardItemDto] }) @IsArray() @ArrayMaxSize(MAX_CARDS) @ValidateNested({ each: true }) @Type(() => InfoCardItemDto) items: InfoCardItemDto[];
}

export class TicketGroupsDto {
  @ApiProperty({ type: [String] }) @IsArray() @ArrayMaxSize(MAX_GROUPS) @IsUUID('all', { each: true }) groupIds: string[];
}
