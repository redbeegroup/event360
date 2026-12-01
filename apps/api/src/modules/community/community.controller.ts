import { Body, CallHandler, Controller, Delete, ExecutionContext, Get, HttpCode, Injectable, NestInterceptor, Param, ParseUUIDPipe, Post, Put, Query, Res, UseInterceptors } from '@nestjs/common';
import { ApiTags } from '@nestjs/swagger';
import { Throttle } from '@nestjs/throttler';
import type { Response } from 'express';
import { Auth, AuthUser, CurrentUser } from '../../common/auth';
import { AttendeesQuery, CreatePostDto, ListingDto, PostsQuery, ReportPostDto } from './community.dto';
import { CommunityService } from './community.service';

/** Sets `Cache-Control: private, no-store` before the handler runs, so error responses carry it too. */
@Injectable()
export class NoStoreInterceptor implements NestInterceptor {
  intercept(ctx: ExecutionContext, next: CallHandler) {
    ctx.switchToHttp().getResponse<Response>().setHeader('Cache-Control', 'private, no-store');
    return next.handle();
  }
}

const READS = { default: { ttl: 60_000, limit: 60 } };
const LISTING = { default: { ttl: 60_000, limit: 20 } };
const WRITES = { default: { ttl: 60_000, limit: 10 } };

/**
 * Event community for ticket holders (VALID or CHECKED_IN ticket of the event). Same access rule as
 * GET /v1/me/events/:eventId/announcements: unknown event 404, no usable ticket 403; then community off 404
 * COMMUNITY_OFF, and reads after the window 410 COMMUNITY_CLOSED. Nothing here is cacheable.
 */
@ApiTags('community')
@Controller('me/events/:eventId')
@Auth()
@UseInterceptors(NoStoreInterceptor)
export class CommunityController {
  constructor(private readonly community: CommunityService) {}

  @Throttle(READS)
  @Get('community')
  get(@CurrentUser() u: AuthUser, @Param('eventId', ParseUUIDPipe) eventId: string) {
    return this.community.community(u.sub, eventId);
  }

  @Throttle(LISTING)
  @Put('listing')
  setListing(@CurrentUser() u: AuthUser, @Param('eventId', ParseUUIDPipe) eventId: string, @Body() dto: ListingDto) {
    return this.community.setListing(u.sub, eventId, dto.listed);
  }

  @Throttle(READS)
  @Get('attendees')
  attendees(@CurrentUser() u: AuthUser, @Param('eventId', ParseUUIDPipe) eventId: string, @Query() q: AttendeesQuery) {
    return this.community.attendees(u.sub, eventId, q.q, q.cursor);
  }

  @Throttle(READS)
  @Get('attendees/:userId')
  attendee(@CurrentUser() u: AuthUser, @Param('eventId', ParseUUIDPipe) eventId: string, @Param('userId', ParseUUIDPipe) userId: string) {
    return this.community.attendee(u.sub, eventId, userId);
  }

  @Throttle(READS)
  @Get('attendees/:userId/photo')
  async photo(@CurrentUser() u: AuthUser, @Param('eventId', ParseUUIDPipe) eventId: string, @Param('userId', ParseUUIDPipe) userId: string, @Res() res: Response) {
    const p = await this.community.attendeePhoto(u.sub, eventId, userId);
    res.setHeader('Content-Type', p.contentType);
    res.setHeader('X-Content-Type-Options', 'nosniff');
    return res.send(p.body);
  }

  @Throttle(READS)
  @Get('posts')
  posts(@CurrentUser() u: AuthUser, @Param('eventId', ParseUUIDPipe) eventId: string, @Query() q: PostsQuery) {
    return this.community.posts(u.sub, eventId, q.kind, q.cursor);
  }

  @Throttle(WRITES)
  @Post('posts')
  createPost(@CurrentUser() u: AuthUser, @Param('eventId', ParseUUIDPipe) eventId: string, @Body() dto: CreatePostDto) {
    return this.community.createPost(u.sub, eventId, dto);
  }

  @Throttle(WRITES)
  @Delete('posts/:postId')
  @HttpCode(204)
  async deletePost(@CurrentUser() u: AuthUser, @Param('eventId', ParseUUIDPipe) eventId: string, @Param('postId', ParseUUIDPipe) postId: string) {
    await this.community.deletePost(u.sub, eventId, postId);
  }

  @Throttle(WRITES)
  @Post('posts/:postId/report')
  @HttpCode(200)
  report(@CurrentUser() u: AuthUser, @Param('eventId', ParseUUIDPipe) eventId: string, @Param('postId', ParseUUIDPipe) postId: string, @Body() dto: ReportPostDto) {
    return this.community.reportPost(u.sub, eventId, postId, dto.reason);
  }
}
