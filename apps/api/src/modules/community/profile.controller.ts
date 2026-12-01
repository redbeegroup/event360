import { Body, Controller, Delete, Get, Header, HttpCode, Put, Res, UploadedFile, UseGuards, UseInterceptors } from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import { ApiBody, ApiConsumes, ApiTags } from '@nestjs/swagger';
import { Throttle } from '@nestjs/throttler';
import type { Response } from 'express';
import { Auth, AuthUser, CurrentUser } from '../../common/auth';
import { MAX_UPLOAD_IMAGE_BYTES } from '../media/media.module';
import { UpdateProfileDto } from './profile.dto';
import { ProfileService } from './profile.service';
import { PerUserLimit, PerUserThrottleGuard } from './user-throttle';

/** "My profile": everything here is the signed-in person's own, never cached. */
@ApiTags('community')
@Controller('me/profile')
@Auth()
// Limited per person (60/min, uploads 20/min); the per-IP limit is only a loose backstop, since many people share a venue's address
@UseGuards(PerUserThrottleGuard)
@PerUserLimit(60)
@Throttle({ default: { ttl: 60_000, limit: 6000 } })
export class ProfileController {
  constructor(private readonly profiles: ProfileService) {}

  @Get()
  @Header('Cache-Control', 'private, no-store')
  get(@CurrentUser() u: AuthUser) {
    return this.profiles.get(u.sub);
  }

  @Put()
  @Header('Cache-Control', 'private, no-store')
  update(@Body() dto: UpdateProfileDto, @CurrentUser() u: AuthUser) {
    return this.profiles.update(u.sub, dto);
  }

  @Delete()
  @Header('Cache-Control', 'private, no-store')
  @HttpCode(204)
  async remove(@CurrentUser() u: AuthUser) {
    await this.profiles.delete(u.sub);
  }

  @Throttle({ default: { ttl: 60_000, limit: 2000 } })
  @PerUserLimit(20)
  @Put('photo')
  @Header('Cache-Control', 'private, no-store')
  @ApiConsumes('multipart/form-data')
  @ApiBody({ schema: { type: 'object', properties: { file: { type: 'string', format: 'binary' } } } })
  @UseInterceptors(FileInterceptor('file', { limits: { fileSize: MAX_UPLOAD_IMAGE_BYTES, files: 1 } }))
  setPhoto(@UploadedFile() file: Express.Multer.File, @CurrentUser() u: AuthUser) {
    return this.profiles.setPhoto(u.sub, file);
  }

  @Delete('photo')
  @Header('Cache-Control', 'private, no-store')
  clearPhoto(@CurrentUser() u: AuthUser) {
    return this.profiles.clearPhoto(u.sub);
  }

  /** The person's own photo bytes (Tasks 2-3 add the gated read for other attendees). */
  @Get('photo')
  async photo(@CurrentUser() u: AuthUser, @Res() res: Response) {
    const p = await this.profiles.photoBytes(u.sub);
    res.setHeader('Cache-Control', 'private, no-store');
    if (!p) return res.status(404).json({ statusCode: 404, message: 'No photo' });
    res.setHeader('Content-Type', p.contentType);
    res.setHeader('X-Content-Type-Options', 'nosniff');
    return res.send(p.body);
  }
}
