import { ConfigService } from '@nestjs/config';
import { S3ProfilePhotoStore } from './photo-store';

function store(prefix?: string) {
  const cfg = new ConfigService({ S3_PREFIX: prefix, S3_BUCKET: 'bkt' });
  const s = new S3ProfilePhotoStore(cfg);
  const send = jest.fn(async (cmd: any) => ({ Body: { transformToByteArray: async () => new Uint8Array([1, 2]) }, ContentType: 'image/png', cmd }));
  (s as any).s3 = { send };
  return { s, send };
}

describe('S3ProfilePhotoStore key layout', () => {
  it('writes under <prefix>/private/profile-photos/, never under images/', async () => {
    const { s, send } = store('prod/');
    const key = await s.put(Buffer.from('x'), 'image/webp');
    expect(key).toMatch(/^prod\/private\/profile-photos\/[0-9a-f-]{36}\.webp$/);
    expect(send.mock.calls[0][0].input).toMatchObject({ Bucket: 'bkt', Key: key, ContentType: 'image/webp', CacheControl: 'private, no-store' });
    expect(key).not.toContain('/images/');
  });
  it('defaults the prefix to dev', async () => {
    expect(await store().s.put(Buffer.from('x'), 'image/jpeg')).toMatch(/^dev\/private\/profile-photos\/.+\.jpg$/);
  });
  it('get and delete refuse any key outside its own directory (no S3 call)', async () => {
    const { s, send } = store('dev');
    for (const k of ['dev/images/2026/12/a.png', 'other/private/profile-photos/a.png', 'dev/private/profile-photos/../../images/a.png', 'dev/private/recordings/a.mp4', '']) {
      expect(await s.get(k)).toBeNull();
      await s.delete(k);
    }
    expect(send).not.toHaveBeenCalled();
    expect(await s.get('dev/private/profile-photos/a.png')).toMatchObject({ contentType: 'image/png' });
    await s.delete('dev/private/profile-photos/a.png');
    expect(send).toHaveBeenCalledTimes(2);
  });
});
