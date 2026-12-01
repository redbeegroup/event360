import { Module } from '@nestjs/common';
import { CommunityController } from './community.controller';
import { CommunityService } from './community.service';
import { ProfileController } from './profile.controller';
import { ProfileService } from './profile.service';
import { ProfilePhotoStore, S3ProfilePhotoStore } from './photo-store';

/** Event community: profiles and private photos; the holder side (attendee list, companies, posts). */
@Module({
  controllers: [ProfileController, CommunityController],
  providers: [ProfileService, CommunityService, { provide: ProfilePhotoStore, useClass: S3ProfilePhotoStore }],
  exports: [ProfileService, ProfilePhotoStore, CommunityService],
})
export class CommunityModule {}
