import { BadRequestException, Injectable, NotFoundException } from '@nestjs/common';
import type { Profile, User } from '@prisma/client';
import { PrismaService } from '../prisma/prisma.service';
import { checkImage } from '../media/media.module';
import { cleanDisplayName } from './names';
import { ContactDto, MyProfileDto, PublicProfileFields, UpdateProfileDto } from './profile.dto';
import { ProfilePhotoStore, StoredPhoto } from './photo-store';

const PHONE_RE = /^\+?[0-9 ()-]{3,30}$/;
const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const LINK_RE = /^https?:\/\/\S+$/i;

/** Validates and normalizes the contact list (max 3); anything over a limit is a 400 and nothing is saved. */
export function cleanContacts(items: ContactDto[]): ContactDto[] {
  if (items.length > 3) throw new BadRequestException('At most 3 contact details');
  return items.map((c) => {
    const value = c.value.trim();
    const bad = (m: string) => new BadRequestException(m);
    if (c.kind === 'EMAIL' && (value.length > 120 || !EMAIL_RE.test(value))) throw bad('Enter a valid email address (up to 120 characters)');
    if (c.kind === 'PHONE' && !PHONE_RE.test(value)) throw bad('Enter a valid phone number');
    if (c.kind === 'LINK' && (value.length > 200 || !LINK_RE.test(value))) throw bad('Enter a link starting with http:// or https:// (up to 200 characters)');
    const label = c.label?.trim() || null;
    if (label && label.length > 40) throw bad('Label must be at most 40 characters');
    return { kind: c.kind, value, label, show: c.show === true };
  });
}

const blankToNull = (v: string | null): string | null => {
  const t = v?.trim();
  return t ? t : null;
};

@Injectable()
export class ProfileService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly photos: ProfilePhotoStore,
  ) {}

  private dto(user: Pick<User, 'displayName'>, p: Profile | null): MyProfileDto {
    return {
      displayName: user.displayName,
      company: p?.company ?? null,
      jobTitle: p?.jobTitle ?? null,
      headline: p?.headline ?? null,
      photoUrl: p?.photoKey ? `/v1/me/profile/photo?v=${p.updatedAt.getTime()}` : null,
      contacts: ((p?.contacts as unknown as ContactDto[] | undefined) ?? []).map((c) => ({ kind: c.kind, value: c.value, label: c.label ?? null, show: c.show === true })),
      showCompany: p?.showCompany ?? false,
      showJobTitle: p?.showJobTitle ?? false,
      showHeadline: p?.showHeadline ?? false,
      showPhoto: p?.showPhoto ?? false,
      exists: !!p,
    };
  }

  private async load(userId: string): Promise<{ user: User; profile: Profile | null }> {
    const user = await this.prisma.user.findUnique({ where: { id: userId }, include: { profile: true } });
    if (!user) throw new NotFoundException('User not found');
    const { profile, ...rest } = user;
    return { user: rest as User, profile };
  }

  async get(userId: string): Promise<MyProfileDto> {
    const { user, profile } = await this.load(userId);
    return this.dto(user, profile);
  }

  async update(userId: string, d: UpdateProfileDto): Promise<MyProfileDto> {
    let name: string | undefined;
    if (d.displayName !== undefined) {
      if (d.displayName === null) throw new BadRequestException('Name cannot be cleared');
      name = cleanDisplayName(d.displayName);
    }
    const data: Record<string, unknown> = {};
    for (const k of ['company', 'jobTitle', 'headline'] as const) if (d[k] !== undefined) data[k] = d[k] === null ? null : blankToNull(d[k]);
    if (d.contacts !== undefined) data.contacts = cleanContacts(d.contacts);
    for (const k of ['showCompany', 'showJobTitle', 'showHeadline', 'showPhoto'] as const) if (d[k] !== undefined) data[k] = d[k];

    await this.prisma.$transaction(async (tx) => {
      if (name !== undefined) await tx.user.update({ where: { id: userId }, data: { displayName: name } });
      await tx.profile.upsert({ where: { userId }, create: { userId, ...data }, update: data });
    });
    return this.get(userId);
  }

  /** Deletes the profile, its photo file and everything the person has in events, except organizer removals (kept). */
  async delete(userId: string): Promise<void> {
    const existing = await this.prisma.profile.findUnique({ where: { userId } });
    await this.prisma.$transaction([
      this.prisma.eventAttendeeListing.deleteMany({ where: { userId, state: { not: 'REMOVED' } } }),
      this.prisma.eventPost.deleteMany({ where: { userId } }), // their reports go with them (cascade)
      this.prisma.eventPostReport.deleteMany({ where: { userId } }),
      this.prisma.profile.deleteMany({ where: { userId } }),
    ]);
    if (existing?.photoKey) await this.photos.delete(existing.photoKey);
  }

  async setPhoto(userId: string, file: Express.Multer.File | undefined): Promise<MyProfileDto> {
    const { mime } = checkImage(file);
    const key = await this.photos.put(file!.buffer, mime);
    let old: string | null | undefined;
    try {
      const prev = await this.prisma.profile.findUnique({ where: { userId }, select: { photoKey: true } });
      old = prev?.photoKey;
      await this.prisma.profile.upsert({ where: { userId }, create: { userId, photoKey: key }, update: { photoKey: key } });
    } catch (e) {
      await this.photos.delete(key);
      throw e;
    }
    if (old) await this.photos.delete(old);
    return this.get(userId);
  }

  async clearPhoto(userId: string): Promise<MyProfileDto> {
    const prev = await this.prisma.profile.findUnique({ where: { userId } });
    if (prev?.photoKey) {
      await this.prisma.profile.update({ where: { userId }, data: { photoKey: null, showPhoto: false } });
      await this.photos.delete(prev.photoKey);
    }
    return this.get(userId);
  }

  /** The person's own photo bytes, or null. Callers decide who may see it (own, or an event where listed). */
  async photoBytes(userId: string): Promise<StoredPhoto | null> {
    const p = await this.prisma.profile.findUnique({ where: { userId }, select: { photoKey: true } });
    return p?.photoKey ? this.photos.get(p.photoKey) : null;
  }

  /** The only fields of a person that may leave the server for other people; contacts and the account phone never do. */
  toPublicFields(user: Pick<User, 'displayName'>, profile: Profile | null): PublicProfileFields {
    return {
      name: user.displayName ?? '',
      company: profile?.showCompany ? profile.company : null,
      jobTitle: profile?.showJobTitle ? profile.jobTitle : null,
      headline: profile?.showHeadline ? profile.headline : null,
      hasPhoto: !!(profile?.showPhoto && profile.photoKey),
    };
  }
}
