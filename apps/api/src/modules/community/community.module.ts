import { Module } from '@nestjs/common';
import { CommunityController } from './community.controller';
import { CommunityService } from './community.service';
import { CommunityStaffController } from './community-staff.controller';
import { CommunityStaffService } from './community-staff.service';
import { MyListingsController } from './my-listings.controller';
import { AdminCommunityController } from './admin-community.controller';
import { EventsModule } from '../events/events.module';
import { ProfileController } from './profile.controller';
import { ProfileService } from './profile.service';
import { ProfilePhotoStore, S3ProfilePhotoStore } from './photo-store';

/** Event community: profiles and private photos; the holder side (attendee list, companies, posts); the organizer and admin side. */
@Module({
  imports: [EventsModule],
  controllers: [ProfileController, CommunityController, MyListingsController, CommunityStaffController, AdminCommunityController],
  providers: [ProfileService, CommunityService, CommunityStaffService, { provide: ProfilePhotoStore, useClass: S3ProfilePhotoStore }],
  exports: [ProfileService, ProfilePhotoStore, CommunityService],
})
export class CommunityModule {}
