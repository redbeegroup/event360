import { ApiProperty, ApiPropertyOptional } from '@nestjs/swagger';
import { Type } from 'class-transformer';
import { ArrayMaxSize, IsArray, IsOptional, IsString, IsUUID, Length, MaxLength, ValidateNested } from 'class-validator';

export const MAX_COMPANIES = 200;

/** One company at an event (organizer content). Missing or "" optional fields are stored as nothing. */
export class CompanyItemDto {
  @ApiPropertyOptional({ description: 'Existing company id (kept)' }) @IsOptional() @IsUUID() id?: string;
  @ApiProperty({ description: '1-120 characters after trimming' }) @IsString() @Length(1, 120) name: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(120) nameMy?: string;
  @ApiPropertyOptional({ description: 'An image key from POST /v1/media/images' }) @IsOptional() @IsString() @MaxLength(300) logoKey?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(2000) description?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(2000) descriptionMy?: string;
  @ApiPropertyOptional({ description: 'http(s), up to 200 characters' }) @IsOptional() @IsString() @MaxLength(200) website?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(40) label?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(40) labelMy?: string;
  @ApiPropertyOptional({ type: [String], description: "The event's groups (conference guide)" })
  @IsOptional()
  @IsArray()
  @ArrayMaxSize(20)
  @IsUUID('all', { each: true })
  groupIds?: string[];
}

export class CompaniesDto {
  @ApiProperty({ type: [CompanyItemDto] })
  @IsArray()
  @ArrayMaxSize(MAX_COMPANIES)
  @ValidateNested({ each: true })
  @Type(() => CompanyItemDto)
  items: CompanyItemDto[];
}
