import { applyDecorators, Body, CallHandler, Controller, Delete, ExecutionContext, Get, HttpCode, Injectable, NestInterceptor, Param, ParseUUIDPipe, Post, Put, Query, Res, UseGuards, UseInterceptors } from '@nestjs/common';
import { ApiTags } from '@nestjs/swagger';
import { Throttle } from '@nestjs/throttler';
import type { Response } from 'express';
import { Auth, AuthUser, CurrentUser } from '../../common/auth';
import { AttendeesQuery, CreatePostDto, ListingDto, PostsQuery, ReportPostDto } from './community.dto';
import { CommunityService } from './community.service';
import { PerUserLimit, PerUserThrottleGuard } from './user-throttle';

/** Sets `Cache-Control: private, no-store` before the handler runs, so error responses carry it too. */
@Injectable()
export class NoStoreInterceptor implements NestInterceptor {
  intercept(ctx: ExecutionContext, next: CallHandler) {
    ctx.switchToHttp().getResponse<Response>().setHeader('Cache-Control', 'private, no-store');
    return next.handle();
  }
}

/**
 * `perUser` per signed-in person per minute. The per-IP bucket (100×) is only a loose backstop: a venue shares one
 * address, so for signed-in people the per-person limit is the control.
 */
export const IP_BACKSTOP = 100;
export const limit = (perUser: number) => applyDecorators(PerUserLimit(perUser), Throttle({ default: { ttl: 60_000, limit: perUser * IP_BACKSTOP } }));
const READS = 60;
const PHOTOS = 300;
const LISTING = 20;
const WRITES = 10;

/**
 * Event community for ticket holders (VALID or CHECKED_IN ticket of the event). Same access rule as
 * GET /v1/me/events/:eventId/announcements: unknown event 404, no usable ticket 403; then community off 404
 * COMMUNITY_OFF, and reads after the window 410 COMMUNITY_CLOSED (deleting one's own post only needs the event).
 * Nothing here is cacheable. Rate limits are per signed-in person, with a 100× per-IP backstop.
 */
@ApiTags('community')
@Controller('me/events/:eventId')
@Auth()
@UseInterceptors(NoStoreInterceptor)
@UseGuards(PerUserThrottleGuard)
export class CommunityController {
  constructor(private readonly community: CommunityService) {}

  @limit(READS)
  @Get('community')
  get(@CurrentUser() u: AuthUser, @Param('eventId', ParseUUIDPipe) eventId: string) {
    return this.community.community(u.sub, eventId);
  }

  @limit(LISTING)
  @Put('listing')
  setListing(@CurrentUser() u: AuthUser, @Param('eventId', ParseUUIDPipe) eventId: string, @Body() dto: ListingDto) {
    return this.community.setListing(u.sub, eventId, dto.listed);
  }

  @limit(READS)
  @Get('attendees')
  attendees(@CurrentUser() u: AuthUser, @Param('eventId', ParseUUIDPipe) eventId: string, @Query() q: AttendeesQuery) {
    return this.community.attendees(u.sub, eventId, q.q, q.cursor);
  }

  @limit(READS)
  @Get('attendees/:userId')
  attendee(@CurrentUser() u: AuthUser, @Param('eventId', ParseUUIDPipe) eventId: string, @Param('userId', ParseUUIDPipe) userId: string) {
    return this.community.attendee(u.sub, eventId, userId);
  }

  @limit(PHOTOS)
  @Get('attendees/:userId/photo')
  async photo(@CurrentUser() u: AuthUser, @Param('eventId', ParseUUIDPipe) eventId: string, @Param('userId', ParseUUIDPipe) userId: string, @Res() res: Response) {
    const p = await this.community.attendeePhoto(u.sub, eventId, userId);
    res.setHeader('Content-Type', p.contentType);
    res.setHeader('X-Content-Type-Options', 'nosniff');
    return res.send(p.body);
  }

  @limit(READS)
  @Get('posts')
  posts(@CurrentUser() u: AuthUser, @Param('eventId', ParseUUIDPipe) eventId: string, @Query() q: PostsQuery) {
    return this.community.posts(u.sub, eventId, q.kind, q.cursor);
  }

  @limit(WRITES)
  @Post('posts')
  createPost(@CurrentUser() u: AuthUser, @Param('eventId', ParseUUIDPipe) eventId: string, @Body() dto: CreatePostDto) {
    return this.community.createPost(u.sub, eventId, dto);
  }

  @limit(WRITES)
  @Delete('posts/:postId')
  @HttpCode(204)
  async deletePost(@CurrentUser() u: AuthUser, @Param('eventId', ParseUUIDPipe) eventId: string, @Param('postId', ParseUUIDPipe) postId: string) {
    await this.community.deletePost(u.sub, eventId, postId);
  }

  @limit(WRITES)
  @Post('posts/:postId/report')
  @HttpCode(200)
  report(@CurrentUser() u: AuthUser, @Param('eventId', ParseUUIDPipe) eventId: string, @Param('postId', ParseUUIDPipe) postId: string, @Body() dto: ReportPostDto) {
    return this.community.reportPost(u.sub, eventId, postId, dto.reason);
  }
}
