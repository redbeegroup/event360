import { Controller, Get, UseGuards, UseInterceptors } from '@nestjs/common';
import { ApiTags } from '@nestjs/swagger';
import { Auth, AuthUser, CurrentUser } from '../../common/auth';
import { limit, NoStoreInterceptor } from './community.controller';
import { CommunityService } from './community.service';
import { PerUserThrottleGuard } from './user-throttle';

/**
 * GET /v1/me/listings: "Where you are listed" on My profile, in one call. The signed-in person's own listing state
 * (NONE, LISTED, HIDDEN, REMOVED and its source) at each event whose community is open to them (a VALID or
 * CHECKED_IN ticket, community on, until 7 days after the end; not cancelled). Nothing about anyone else. Not
 * cacheable; 60 a minute per person, with the 100x per-IP backstop of the community routes.
 */
@ApiTags('community')
@Controller('me')
@Auth()
@UseInterceptors(NoStoreInterceptor)
@UseGuards(PerUserThrottleGuard)
export class MyListingsController {
  constructor(private readonly community: CommunityService) {}

  @limit(60)
  @Get('listings')
  listings(@CurrentUser() u: AuthUser) {
    return this.community.myListings(u.sub);
  }
}
