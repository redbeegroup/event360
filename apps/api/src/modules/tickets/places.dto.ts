import { ApiProperty, ApiPropertyOptional } from '@nestjs/swagger';
import { Type } from 'class-transformer';
import { ArrayMaxSize, ArrayMinSize, IsArray, IsBoolean, IsOptional, IsString, IsUUID, Length, MaxLength, ValidateNested } from 'class-validator';
import { PLACES_PER_REQUEST } from './hosting';

export class PlaceToSendDto {
  @ApiProperty() @IsUUID() ticketId: string;
  /** Latin or Myanmar digits; one number may receive several places, never the sender's own. */
  @ApiProperty({ example: '09xxxxxxxxx' }) @IsString() @Length(6, 30) phone: string;
  /** The name the host types for the guest (shown back to the host, never the guest's profile name). */
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(60) name?: string;
}

export class SendPlacesDto {
  @ApiProperty({ type: [PlaceToSendDto] })
  @IsArray()
  @ArrayMinSize(1)
  @ArrayMaxSize(PLACES_PER_REQUEST)
  @ValidateNested({ each: true })
  @Type(() => PlaceToSendDto)
  places: PlaceToSendDto[];
  /** Ask Event 360 to text guests who have no app (Task 5; accepted and ignored until then). */
  @ApiPropertyOptional() @IsOptional() @IsBoolean() alsoText?: boolean;
}

export class SendPlaceToDto {
  @ApiProperty({ example: '09xxxxxxxxx' }) @IsString() @Length(6, 30) phone: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(60) name?: string;
  @ApiPropertyOptional() @IsOptional() @IsBoolean() alsoText?: boolean;
}
