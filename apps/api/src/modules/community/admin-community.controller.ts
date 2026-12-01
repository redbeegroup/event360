import { Body, Controller, Get, HttpCode, Param, ParseUUIDPipe, Post, Query, Res, UseInterceptors } from '@nestjs/common';
import { ApiTags } from '@nestjs/swagger';
import type { Response } from 'express';
import { Auth, AuthUser, CurrentUser } from '../../common/auth';
import { NoStoreInterceptor } from './community.controller';
import { ClearProfileDto, CursorQuery } from './community.dto';
import { CommunityStaffService } from './community-staff.service';

/** Platform admins: reported posts across events, removing a post, and clearing a profile's photo or text. */
@ApiTags('admin')
@Controller('admin/community')
@Auth('PLATFORM_ADMIN')
@UseInterceptors(NoStoreInterceptor)
export class AdminCommunityController {
  constructor(private readonly staff: CommunityStaffService) {}

  @Get('reports')
  reports(@Query() q: CursorQuery) {
    return this.staff.reports(q.cursor);
  }

  @Post('posts/:postId/remove')
  @HttpCode(200)
  removePost(@Param('postId', ParseUUIDPipe) postId: string, @CurrentUser() u: AuthUser) {
    return this.staff.adminRemovePost(postId, u.sub);
  }

  @Get('profiles/:userId')
  profile(@Param('userId', ParseUUIDPipe) userId: string) {
    return this.staff.adminProfile(userId);
  }

  @Get('profiles/:userId/photo')
  async photo(@Param('userId', ParseUUIDPipe) userId: string, @Res() res: Response) {
    const p = await this.staff.adminPhoto(userId);
    res.setHeader('Content-Type', p.contentType);
    res.setHeader('X-Content-Type-Options', 'nosniff');
    return res.send(p.body);
  }

  @Post('profiles/:userId/clear')
  @HttpCode(200)
  clear(@Param('userId', ParseUUIDPipe) userId: string, @Body() dto: ClearProfileDto, @CurrentUser() u: AuthUser) {
    return this.staff.clearProfile(userId, dto, u.sub);
  }
}
