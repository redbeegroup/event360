import { Module } from '@nestjs/common';
import { ProfileController } from './profile.controller';
import { ProfileService } from './profile.service';
import { ProfilePhotoStore, S3ProfilePhotoStore } from './photo-store';

/** Event community: profiles, private photos (this task); attendee list, companies, posts follow. */
@Module({
  controllers: [ProfileController],
  providers: [ProfileService, { provide: ProfilePhotoStore, useClass: S3ProfilePhotoStore }],
  exports: [ProfileService, ProfilePhotoStore],
})
export class CommunityModule {}
