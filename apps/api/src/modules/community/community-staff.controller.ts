import { Body, Controller, Get, HttpCode, Param, ParseUUIDPipe, Post, Put, Query, Res, UseGuards, UseInterceptors } from '@nestjs/common';
import { ApiTags } from '@nestjs/swagger';
import type { Response } from 'express';
import { Auth, AuthUser, CurrentUser } from '../../common/auth';
import { DryRunnable, DryRunQuery } from '../../common/dry-run';
import { ORG_EDITORS, OrgAccessService } from '../../common/org-access.service';
import { limit, NoStoreInterceptor } from './community.controller';
import { PerUserThrottleGuard } from './user-throttle';
import { CommunitySettingsDto, CursorQuery, StaffAttendeesQuery } from './community.dto';
import { CommunityStaffService } from './community-staff.service';
import { CompaniesDto } from './companies.dto';

/**
 * Event community for the organizer (owners and managers; finance 403; another organization's event 404): the
 * switch and settings, the companies editor, and moderation of the attendee list and posts. Writes to settings and
 * companies return the staff event detail plus reReviewRequired. Moderation works in any status and never sends the
 * event back to review. Nothing here is cacheable, and there is no export of the list or of contact details.
 * Rate limits are per staff member (per minute), with a 100× per-IP backstop; people's pages also have a daily cap.
 */
@ApiTags('organizer')
@Controller('organizations/:orgId/events/:id')
@Auth()
@UseInterceptors(NoStoreInterceptor)
@UseGuards(PerUserThrottleGuard)
export class CommunityStaffController {
  constructor(
    private readonly staff: CommunityStaffService,
    private readonly access: OrgAccessService,
  ) {}

  @limit(30)
  @Put('community')
  async settings(@Param('orgId', ParseUUIDPipe) orgId: string, @Param('id', ParseUUIDPipe) id: string, @Body() dto: CommunitySettingsDto, @CurrentUser() u: AuthUser) {
    const org = await this.access.assert(u, orgId, ORG_EDITORS);
    return this.staff.setSettings(orgId, id, dto, org.kycStatus === 'APPROVED');
  }

  @limit(30)
  @Put('companies')
  @DryRunnable()
  async companies(@Param('orgId', ParseUUIDPipe) orgId: string, @Param('id', ParseUUIDPipe) id: string, @Body() dto: CompaniesDto, @Query() q: DryRunQuery, @CurrentUser() u: AuthUser) {
    const org = await this.access.assert(u, orgId, ORG_EDITORS);
    return this.staff.replaceCompanies(orgId, id, dto.items, org.kycStatus === 'APPROVED', q.dryRun === true);
  }

  @limit(60)
  @Get('community/attendees')
  async attendees(@Param('orgId', ParseUUIDPipe) orgId: string, @Param('id', ParseUUIDPipe) id: string, @Query() q: StaffAttendeesQuery, @CurrentUser() u: AuthUser) {
    await this.access.assert(u, orgId, ORG_EDITORS);
    return this.staff.attendees(orgId, id, q.q, q.state, q.cursor);
  }

  @limit(30)
  @Get('community/attendees/:userId')
  async attendee(@Param('orgId', ParseUUIDPipe) orgId: string, @Param('id', ParseUUIDPipe) id: string, @Param('userId', ParseUUIDPipe) userId: string, @CurrentUser() u: AuthUser) {
    await this.access.assert(u, orgId, ORG_EDITORS);
    return this.staff.attendee(orgId, id, userId, u.sub);
  }

  @limit(300)
  @Get('community/attendees/:userId/photo')
  async photo(
    @Param('orgId', ParseUUIDPipe) orgId: string,
    @Param('id', ParseUUIDPipe) id: string,
    @Param('userId', ParseUUIDPipe) userId: string,
    @CurrentUser() u: AuthUser,
    @Res() res: Response,
  ) {
    await this.access.assert(u, orgId, ORG_EDITORS);
    const p = await this.staff.attendeePhoto(orgId, id, userId);
    res.setHeader('Content-Type', p.contentType);
    res.setHeader('X-Content-Type-Options', 'nosniff');
    return res.send(p.body);
  }

  @limit(60)
  @Post('community/attendees/:userId/remove')
  @HttpCode(200)
  async remove(@Param('orgId', ParseUUIDPipe) orgId: string, @Param('id', ParseUUIDPipe) id: string, @Param('userId', ParseUUIDPipe) userId: string, @CurrentUser() u: AuthUser) {
    await this.access.assert(u, orgId, ORG_EDITORS);
    return this.staff.removePerson(orgId, id, userId, u.sub);
  }

  @limit(60)
  @Post('community/attendees/:userId/restore')
  @HttpCode(200)
  async restore(@Param('orgId', ParseUUIDPipe) orgId: string, @Param('id', ParseUUIDPipe) id: string, @Param('userId', ParseUUIDPipe) userId: string, @CurrentUser() u: AuthUser) {
    await this.access.assert(u, orgId, ORG_EDITORS);
    return this.staff.restorePerson(orgId, id, userId, u.sub);
  }

  @limit(60)
  @Get('community/posts')
  async posts(@Param('orgId', ParseUUIDPipe) orgId: string, @Param('id', ParseUUIDPipe) id: string, @Query() q: CursorQuery, @CurrentUser() u: AuthUser) {
    await this.access.assert(u, orgId, ORG_EDITORS);
    return this.staff.posts(orgId, id, q.cursor);
  }

  @limit(60)
  @Post('community/posts/:postId/remove')
  @HttpCode(200)
  async removePost(@Param('orgId', ParseUUIDPipe) orgId: string, @Param('id', ParseUUIDPipe) id: string, @Param('postId', ParseUUIDPipe) postId: string, @CurrentUser() u: AuthUser) {
    await this.access.assert(u, orgId, ORG_EDITORS);
    return this.staff.removePost(orgId, id, postId, u.sub);
  }
}
