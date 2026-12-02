import { Body, Controller, Delete, Get, Header, HttpCode, Module, Param, ParseUUIDPipe, Patch, Post, Put, Query, Res } from '@nestjs/common';
import type { Response } from 'express';
import { ApiTags } from '@nestjs/swagger';
import type { EventStatus } from '@prisma/client';
import { Auth, AuthUser, CurrentUser } from '../../common/auth';
import { DryRunnable, DryRunQuery, NoDryRunGuard } from '../../common/dry-run';
import { APP_GUARD } from '@nestjs/core';
import { ORG_EDITORS, ORG_VIEWERS, OrgAccessService } from '../../common/org-access.service';
import { TicketsModule, TicketsService } from '../tickets/tickets.module';
import {
  AdminEventsQuery,
  AttendeesQuery,
  CreateEventDto,
  FaqsDto,
  MediaListDto,
  OrgProfileDto,
  PerformersDto,
  SessionsDto,
  ListEventsQuery,
  ReasonDto,
  RegisterDto,
  PriceStepsDto,
  TicketTypeDto,
  UpdateEventDto,
  UpdateTicketTypeDto,
} from './events.dto';
import { ConferenceGuideService } from './conference.service';
import { ConferenceGuideSwitchDto, DayNotesDto, GroupsDto, InfoCardsDto, TicketGroupsDto } from './conference.dto';
import { EventsService } from './events.service';

@ApiTags('events')
@Controller('events')
export class PublicEventsController {
  constructor(
    private readonly events: EventsService,
    private readonly tickets: TicketsService,
  ) {}

  @Get()
  list(@Query() q: ListEventsQuery) {
    return this.events.listPublic(q);
  }

  @Get(':idOrSlug')
  get(@Param('idOrSlug') idOrSlug: string) {
    return this.events.getPublic(idOrSlug);
  }

  /** "Add to calendar": an iCalendar file for the event. */
  @Get(':idOrSlug/calendar.ics')
  @Header('Cache-Control', 'public, max-age=300')
  async calendar(@Param('idOrSlug') idOrSlug: string, @Res() res: Response) {
    const { filename, body } = await this.events.calendar(idOrSlug);
    res.setHeader('Content-Type', 'text/calendar; charset=utf-8');
    res.setHeader('Content-Disposition', `attachment; filename="${filename}"`);
    res.send(body);
  }

  @Post(':id/registrations')
  @Auth()
  register(@Param('id', ParseUUIDPipe) id: string, @Body() dto: RegisterDto, @CurrentUser() user: AuthUser) {
    return this.tickets.registerFree(user.sub, id, dto.ticketTypeId, dto.quantity, dto.listNoticeShown === true);
  }
}

@ApiTags('organizer')
@Controller('organizations/:orgId/events')
@Auth()
export class OrganizerEventsController {
  constructor(
    private readonly events: EventsService,
    private readonly guide: ConferenceGuideService,
    private readonly access: OrgAccessService,
  ) {}

  @Get()
  async list(@Param('orgId', ParseUUIDPipe) orgId: string, @CurrentUser() u: AuthUser) {
    await this.access.assert(u, orgId, ORG_VIEWERS);
    return this.events.listForOrg(orgId);
  }

  @Post()
  async create(@Param('orgId', ParseUUIDPipe) orgId: string, @Body() dto: CreateEventDto, @CurrentUser() u: AuthUser) {
    await this.access.assert(u, orgId, ORG_EDITORS);
    return this.events.create(orgId, dto);
  }

  @Get(':id')
  async get(@Param('orgId', ParseUUIDPipe) orgId: string, @Param('id', ParseUUIDPipe) id: string, @CurrentUser() u: AuthUser) {
    await this.access.assert(u, orgId, ORG_VIEWERS);
    return this.events.getForOrg(orgId, id);
  }

  @Patch(':id')
  @DryRunnable()
  async update(
    @Param('orgId', ParseUUIDPipe) orgId: string,
    @Param('id', ParseUUIDPipe) id: string,
    @Body() dto: UpdateEventDto,
    @Query() q: DryRunQuery,
    @CurrentUser() u: AuthUser,
  ) {
    const org = await this.access.assert(u, orgId, ORG_EDITORS);
    return this.events.update(orgId, id, dto, org.kycStatus === 'APPROVED', q.dryRun === true);
  }

  @Post(':id/submit')
  @HttpCode(200)
  async submit(@Param('orgId', ParseUUIDPipe) orgId: string, @Param('id', ParseUUIDPipe) id: string, @CurrentUser() u: AuthUser) {
    const org = await this.access.assert(u, orgId, ORG_EDITORS);
    return this.events.submit(orgId, id, org.kycStatus === 'APPROVED');
  }

  @Post(':id/cancel')
  @HttpCode(200)
  async cancel(@Param('orgId', ParseUUIDPipe) orgId: string, @Param('id', ParseUUIDPipe) id: string, @CurrentUser() u: AuthUser) {
    await this.access.assert(u, orgId, ORG_EDITORS);
    return this.events.cancel(orgId, id);
  }

  @Get(':id/attendees')
  async attendees(@Param('orgId', ParseUUIDPipe) orgId: string, @Param('id', ParseUUIDPipe) id: string, @Query() q: AttendeesQuery, @CurrentUser() u: AuthUser) {
    await this.access.assert(u, orgId, ORG_VIEWERS);
    return this.events.attendees(orgId, id, q.group);
  }

  @Put(':id/sessions')
  @DryRunnable()
  async sessions(@Param('orgId', ParseUUIDPipe) orgId: string, @Param('id', ParseUUIDPipe) id: string, @Body() dto: SessionsDto, @Query() q: DryRunQuery, @CurrentUser() u: AuthUser) {
    const org = await this.access.assert(u, orgId, ORG_EDITORS);
    return this.events.replaceSessions(orgId, id, dto.items, org.kycStatus === 'APPROVED', q.dryRun === true);
  }

  @Put(':id/performers')
  @DryRunnable()
  async performers(@Param('orgId', ParseUUIDPipe) orgId: string, @Param('id', ParseUUIDPipe) id: string, @Body() dto: PerformersDto, @Query() q: DryRunQuery, @CurrentUser() u: AuthUser) {
    const org = await this.access.assert(u, orgId, ORG_EDITORS);
    return this.events.replacePerformers(orgId, id, dto.items, org.kycStatus === 'APPROVED', q.dryRun === true);
  }

  // ── Conference guide editors ──

  @Put(':id/conference-guide')
  async guideSwitch(@Param('orgId', ParseUUIDPipe) orgId: string, @Param('id', ParseUUIDPipe) id: string, @Body() dto: ConferenceGuideSwitchDto, @CurrentUser() u: AuthUser) {
    const org = await this.access.assert(u, orgId, ORG_EDITORS);
    return this.guide.setSwitch(orgId, id, dto.enabled, org.kycStatus === 'APPROVED');
  }

  @Put(':id/groups')
  @DryRunnable()
  async groups(@Param('orgId', ParseUUIDPipe) orgId: string, @Param('id', ParseUUIDPipe) id: string, @Body() dto: GroupsDto, @Query() q: DryRunQuery, @CurrentUser() u: AuthUser) {
    const org = await this.access.assert(u, orgId, ORG_EDITORS);
    return this.guide.replaceGroups(orgId, id, dto.items, org.kycStatus === 'APPROVED', q.dryRun === true);
  }

  @Put(':id/day-notes')
  @DryRunnable()
  async dayNotes(@Param('orgId', ParseUUIDPipe) orgId: string, @Param('id', ParseUUIDPipe) id: string, @Body() dto: DayNotesDto, @Query() q: DryRunQuery, @CurrentUser() u: AuthUser) {
    const org = await this.access.assert(u, orgId, ORG_EDITORS);
    return this.guide.replaceDayNotes(orgId, id, dto.items, org.kycStatus === 'APPROVED', q.dryRun === true);
  }

  @Put(':id/info-cards')
  @DryRunnable()
  async infoCards(@Param('orgId', ParseUUIDPipe) orgId: string, @Param('id', ParseUUIDPipe) id: string, @Body() dto: InfoCardsDto, @Query() q: DryRunQuery, @CurrentUser() u: AuthUser) {
    const org = await this.access.assert(u, orgId, ORG_EDITORS);
    return this.guide.replaceInfoCards(orgId, id, dto.items, org.kycStatus === 'APPROVED', q.dryRun === true);
  }

  @Put(':id/tickets/:ticketId/groups')
  async setTicketGroups(
    @Param('orgId', ParseUUIDPipe) orgId: string,
    @Param('id', ParseUUIDPipe) id: string,
    @Param('ticketId', ParseUUIDPipe) ticketId: string,
    @Body() dto: TicketGroupsDto,
    @CurrentUser() u: AuthUser,
  ) {
    await this.access.assert(u, orgId, ORG_EDITORS);
    return this.guide.setTicketGroups(orgId, id, ticketId, dto.groupIds);
  }

  @Delete(':id/tickets/:ticketId/groups')
  async resetTicketGroups(
    @Param('orgId', ParseUUIDPipe) orgId: string,
    @Param('id', ParseUUIDPipe) id: string,
    @Param('ticketId', ParseUUIDPipe) ticketId: string,
    @CurrentUser() u: AuthUser,
  ) {
    await this.access.assert(u, orgId, ORG_EDITORS);
    return this.guide.resetTicketGroups(orgId, id, ticketId);
  }

  @Put(':id/media')
  @DryRunnable()
  async media(@Param('orgId', ParseUUIDPipe) orgId: string, @Param('id', ParseUUIDPipe) id: string, @Body() dto: MediaListDto, @Query() q: DryRunQuery, @CurrentUser() u: AuthUser) {
    const org = await this.access.assert(u, orgId, ORG_EDITORS);
    return this.events.replaceMedia(orgId, id, dto.items, org.kycStatus === 'APPROVED', q.dryRun === true);
  }

  @Put(':id/faqs')
  @DryRunnable()
  async faqs(@Param('orgId', ParseUUIDPipe) orgId: string, @Param('id', ParseUUIDPipe) id: string, @Body() dto: FaqsDto, @Query() q: DryRunQuery, @CurrentUser() u: AuthUser) {
    const org = await this.access.assert(u, orgId, ORG_EDITORS);
    return this.events.replaceFaqs(orgId, id, dto.items, org.kycStatus === 'APPROVED', q.dryRun === true);
  }

  @Post(':id/ticket-types')
  async addTicketType(
    @Param('orgId', ParseUUIDPipe) orgId: string,
    @Param('id', ParseUUIDPipe) id: string,
    @Body() dto: TicketTypeDto,
    @CurrentUser() u: AuthUser,
  ) {
    await this.access.assert(u, orgId, ORG_EDITORS);
    return this.events.addTicketType(orgId, id, dto);
  }

  @Patch(':id/ticket-types/:ttId')
  async updateTicketType(
    @Param('orgId', ParseUUIDPipe) orgId: string,
    @Param('id', ParseUUIDPipe) id: string,
    @Param('ttId', ParseUUIDPipe) ttId: string,
    @Body() dto: UpdateTicketTypeDto,
    @CurrentUser() u: AuthUser,
  ) {
    await this.access.assert(u, orgId, ORG_EDITORS);
    return this.events.updateTicketType(orgId, id, ttId, dto);
  }

  @Put(':id/ticket-types/:ttId/price-steps')
  async setPriceSteps(
    @Param('orgId', ParseUUIDPipe) orgId: string,
    @Param('id', ParseUUIDPipe) id: string,
    @Param('ttId', ParseUUIDPipe) ttId: string,
    @Body() dto: PriceStepsDto,
    @CurrentUser() u: AuthUser,
  ) {
    await this.access.assert(u, orgId, ORG_EDITORS);
    return this.events.setPriceSteps(orgId, id, ttId, dto.steps);
  }

  @Delete(':id/ticket-types/:ttId')
  async deleteTicketType(
    @Param('orgId', ParseUUIDPipe) orgId: string,
    @Param('id', ParseUUIDPipe) id: string,
    @Param('ttId', ParseUUIDPipe) ttId: string,
    @CurrentUser() u: AuthUser,
  ) {
    await this.access.assert(u, orgId, ORG_EDITORS);
    return this.events.deleteTicketType(orgId, id, ttId);
  }
}

@ApiTags('admin')
@Controller('admin/events')
@Auth('PLATFORM_ADMIN')
export class AdminEventsController {
  constructor(private readonly events: EventsService) {}

  @Get()
  list(@Query() q: AdminEventsQuery) {
    return this.events.listForAdmin((q.status ?? 'SUBMITTED') as EventStatus);
  }

  @Post(':id/approve')
  @HttpCode(200)
  approve(@Param('id', ParseUUIDPipe) id: string) {
    return this.events.approve(id);
  }

  @Post(':id/reject')
  @HttpCode(200)
  reject(@Param('id', ParseUUIDPipe) id: string, @Body() dto: ReasonDto) {
    return this.events.reject(id, dto.reason);
  }
}

/** Organizer's own public profile (shown on their organizer page in the app). */
@ApiTags('organizer')
@Controller('organizations/:orgId/profile')
@Auth()
export class OrgProfileController {
  constructor(
    private readonly events: EventsService,
    private readonly access: OrgAccessService,
  ) {}

  @Get()
  async get(@Param('orgId', ParseUUIDPipe) orgId: string, @CurrentUser() u: AuthUser) {
    await this.access.assert(u, orgId, ORG_VIEWERS);
    return this.events.getOrgProfile(orgId);
  }

  @Patch()
  async update(@Param('orgId', ParseUUIDPipe) orgId: string, @Body() dto: OrgProfileDto, @CurrentUser() u: AuthUser) {
    await this.access.assert(u, orgId, ORG_EDITORS);
    return this.events.updateOrgProfile(orgId, dto);
  }
}

@ApiTags('events')
@Controller('organizers')
export class PublicOrganizersController {
  constructor(private readonly events: EventsService) {}

  @Get(':slug')
  get(@Param('slug') slug: string) {
    return this.events.publicOrganizer(slug);
  }
}

@Module({
  imports: [TicketsModule],
  controllers: [PublicEventsController, OrganizerEventsController, AdminEventsController, OrgProfileController, PublicOrganizersController],
  // NoDryRunGuard: ?dryRun on a route without one is a 400, never a silent save (see common/dry-run.ts)
  providers: [EventsService, ConferenceGuideService, { provide: APP_GUARD, useClass: NoDryRunGuard }],
  exports: [EventsService],
})
export class EventsModule {}
