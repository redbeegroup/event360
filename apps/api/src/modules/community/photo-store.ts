import { DeleteObjectCommand, GetObjectCommand, PutObjectCommand, S3Client } from '@aws-sdk/client-s3';
import { Injectable, Logger } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { randomUUID } from 'crypto';

export interface StoredPhoto {
  body: Buffer;
  contentType: string;
}

/**
 * Private profile photos. Kept apart from the public images (`<S3_PREFIX>/images/`, served by GET /v1/media/*):
 * these live under `<S3_PREFIX>/private/profile-photos/` and are only ever read back through the API.
 * Tests replace this provider with an in-memory store.
 */
export abstract class ProfilePhotoStore {
  abstract put(buf: Buffer, mime: string): Promise<string>;
  abstract get(key: string): Promise<StoredPhoto | null>;
  abstract delete(key: string): Promise<void>;
}

const EXT: Record<string, string> = { 'image/jpeg': 'jpg', 'image/png': 'png', 'image/webp': 'webp' };

@Injectable()
export class S3ProfilePhotoStore extends ProfilePhotoStore {
  private readonly log = new Logger('ProfilePhotoStore');
  private readonly s3: S3Client;
  private readonly bucket: string;
  private readonly dir: string;

  constructor(config: ConfigService) {
    super();
    this.s3 = new S3Client({
      endpoint: config.get('S3_ENDPOINT'),
      region: config.get('S3_REGION') ?? 'us-east-1',
      forcePathStyle: true,
      credentials: {
        accessKeyId: config.get('S3_ACCESS_KEY_ID') ?? '',
        secretAccessKey: config.get('S3_SECRET_ACCESS_KEY') ?? '',
      },
    });
    this.bucket = config.get('S3_BUCKET') ?? 'event360';
    this.dir = `${(config.get<string>('S3_PREFIX') ?? 'dev').replace(/\/+$/, '')}/private/profile-photos/`;
  }

  private own(key: string): boolean {
    return key.startsWith(this.dir) && !key.includes('..');
  }

  async put(buf: Buffer, mime: string): Promise<string> {
    const key = `${this.dir}${randomUUID()}.${EXT[mime] ?? 'bin'}`;
    await this.s3.send(
      new PutObjectCommand({ Bucket: this.bucket, Key: key, Body: buf, ContentType: mime, CacheControl: 'private, no-store' }),
    );
    return key;
  }

  async get(key: string): Promise<StoredPhoto | null> {
    if (!this.own(key)) return null;
    try {
      const r = await this.s3.send(new GetObjectCommand({ Bucket: this.bucket, Key: key }));
      const bytes = await r.Body?.transformToByteArray();
      if (!bytes) return null;
      return { body: Buffer.from(bytes), contentType: r.ContentType ?? 'application/octet-stream' };
    } catch (e) {
      this.log.warn(`photo read failed: ${(e as Error).message}`);
      return null;
    }
  }

  async delete(key: string): Promise<void> {
    if (!this.own(key)) return;
    try {
      await this.s3.send(new DeleteObjectCommand({ Bucket: this.bucket, Key: key }));
    } catch (e) {
      this.log.warn(`photo delete failed: ${(e as Error).message}`);
    }
  }
}
