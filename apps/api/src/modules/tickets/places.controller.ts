import { Body, Controller, Get, HttpCode, Param, ParseUUIDPipe, Post, UseGuards } from '@nestjs/common';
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
const ACTIONS = 'place-actions';

@ApiTags('tickets')
@Controller('me/events/:eventId/places')
@Auth()
// The four actions share one budget of 10 a minute per person (`ACTIONS`); reading is not counted. The per-IP limit is
// only a loose backstop, since many people share a venue's address
@UseGuards(PerUserThrottleGuard)
@Throttle({ default: { ttl: 60_000, limit: 600 } })
export class PlacesController {
  constructor(private readonly places: PlacesService) {}

  /** The caller's places at one event, with the table outlines to draw them (404 when they have none). */
  @Get()
  view(@Param('eventId', ParseUUIDPipe) eventId: string, @CurrentUser() u: AuthUser) {
    return this.places.view(u.sub, eventId);
  }

  @PerUserLimit(10, 60_000, ACTIONS)
  @Post('send')
  @HttpCode(200)
  send(@Param('eventId', ParseUUIDPipe) eventId: string, @Body() dto: SendPlacesDto, @CurrentUser() u: AuthUser) {
    return this.places.send(u.sub, eventId, dto);
  }

  @PerUserLimit(10, 60_000, ACTIONS)
  @Post(':ticketId/take-back')
  @HttpCode(200)
  takeBack(@Param('eventId', ParseUUIDPipe) eventId: string, @Param('ticketId', ParseUUIDPipe) ticketId: string, @CurrentUser() u: AuthUser) {
    return this.places.takeBack(u.sub, eventId, ticketId);
  }

  @PerUserLimit(10, 60_000, ACTIONS)
  @Post(':ticketId/send-to')
  @HttpCode(200)
  sendTo(@Param('eventId', ParseUUIDPipe) eventId: string, @Param('ticketId', ParseUUIDPipe) ticketId: string, @Body() dto: SendPlaceToDto, @CurrentUser() u: AuthUser) {
    return this.places.sendTo(u.sub, eventId, ticketId, dto);
  }

  @PerUserLimit(10, 60_000, ACTIONS)
  @Post(':ticketId/release')
  @HttpCode(200)
  release(@Param('eventId', ParseUUIDPipe) eventId: string, @Param('ticketId', ParseUUIDPipe) ticketId: string, @CurrentUser() u: AuthUser) {
    return this.places.release(u.sub, eventId, ticketId);
  }
}

/** The events where the caller has places to share (also what opens the event's guide for a host with all sent). */
@ApiTags('tickets')
@Controller('me/places')
@Auth()
export class MyPlacesController {
  constructor(private readonly places: PlacesService) {}

  @Get()
  events(@CurrentUser() u: AuthUser) {
    return this.places.events(u.sub);
  }
}
