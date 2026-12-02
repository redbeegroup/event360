import { Body, Controller, HttpCode, Param, ParseUUIDPipe, Post, UseGuards } from '@nestjs/common';
import { ApiTags } from '@nestjs/swagger';
import { Throttle } from '@nestjs/throttler';
import { Auth, AuthUser, CurrentUser } from '../../common/auth';
import { PerUserLimit, PerUserThrottleGuard } from '../community/user-throttle';
import { SendPlacesDto, SendPlaceToDto } from './places.dto';
import { PlacesService } from './places.service';

/**
 * A host's places at one event: send, take back, send to someone else, give away fully. Answers are the same
 * whatever the numbers (`{ ok: true, places }` / `{ ok: true }`); the app reads the places again afterwards.
 */
@ApiTags('tickets')
@Controller('me/events/:eventId/places')
@Auth()
// 10 actions a minute per person; the per-IP limit is only a loose backstop, since many people share a venue's address
@UseGuards(PerUserThrottleGuard)
@PerUserLimit(10)
@Throttle({ default: { ttl: 60_000, limit: 600 } })
export class PlacesController {
  constructor(private readonly places: PlacesService) {}

  @Post('send')
  @HttpCode(200)
  send(@Param('eventId', ParseUUIDPipe) eventId: string, @Body() dto: SendPlacesDto, @CurrentUser() u: AuthUser) {
    return this.places.send(u.sub, eventId, dto);
  }

  @Post(':ticketId/take-back')
  @HttpCode(200)
  takeBack(@Param('eventId', ParseUUIDPipe) eventId: string, @Param('ticketId', ParseUUIDPipe) ticketId: string, @CurrentUser() u: AuthUser) {
    return this.places.takeBack(u.sub, eventId, ticketId);
  }

  @Post(':ticketId/send-to')
  @HttpCode(200)
  sendTo(@Param('eventId', ParseUUIDPipe) eventId: string, @Param('ticketId', ParseUUIDPipe) ticketId: string, @Body() dto: SendPlaceToDto, @CurrentUser() u: AuthUser) {
    return this.places.sendTo(u.sub, eventId, ticketId, dto);
  }

  @Post(':ticketId/release')
  @HttpCode(200)
  release(@Param('eventId', ParseUUIDPipe) eventId: string, @Param('ticketId', ParseUUIDPipe) ticketId: string, @CurrentUser() u: AuthUser) {
    return this.places.release(u.sub, eventId, ticketId);
  }
}
