import { BadRequestException } from '@nestjs/common';
import { checkImage } from '../media/media.module';
import { jpeg, png, webp } from '../../../test/community-images';
import { minimalExif, readJpegOrientation, stripImageMetadata } from './image-strip';

const has = (b: Buffer, s: string) => b.includes(Buffer.from(s, 'latin1'));
const file = (buffer: Buffer, mimetype: string) => ({ buffer, mimetype }) as Express.Multer.File;
const MARKERS = ['GPS', 'Exif', 'xap', 'xmp', 'comment-with-location', 'iptc', 'secret-home', 'trailing-gps', 'Comment', 'XMP '];

describe('image metadata stripper', () => {
  it('JPEG with GPS EXIF: stripped, orientation 1 leaves no EXIF at all, still a valid image', () => {
    const src = jpeg(1);
    expect(has(src, 'GPSLatitudeRef')).toBe(true);
    const out = stripImageMetadata(src, 'image/jpeg');
    for (const m of MARKERS) expect([m, has(out, m)]).toEqual([m, false]);
    expect(has(out, 'JFIF')).toBe(true);
    expect(has(out, 'ICC_PROFILE')).toBe(true);
    expect(out.subarray(out.length - 8).equals(src.subarray(src.length - 8))).toBe(true); // scan data untouched
    expect(() => checkImage(file(out, 'image/jpeg'))).not.toThrow();
    expect(readJpegOrientation(out)).toBe(1);
  });

  it('JPEG orientation is kept as a minimal EXIF holding only that tag', () => {
    for (const o of [3, 6, 8]) {
      const out = stripImageMetadata(jpeg(o), 'image/jpeg');
      expect(readJpegOrientation(out)).toBe(o);
      for (const m of ['GPS', 'secret-home', 'xap', 'Latitude']) expect(has(out, m)).toBe(false);
      expect(out.indexOf(minimalExif(o))).toBeGreaterThan(0);
      expect(() => checkImage(file(out, 'image/jpeg'))).not.toThrow();
    }
    expect(readJpegOrientation(jpeg(null))).toBe(1);
    expect(has(stripImageMetadata(jpeg(null), 'image/jpeg'), 'Exif')).toBe(false);
  });

  it('PNG: eXIf, text, time chunks and trailing data removed, critical chunks kept', () => {
    const out = stripImageMetadata(png(), 'image/png');
    for (const m of [...MARKERS, 'eXIf', 'tEXt', 'zTXt', 'iTXt', 'tIME']) expect([m, has(out, m)]).toEqual([m, false]);
    for (const m of ['IHDR', 'IDAT', 'IEND', 'pixels']) expect(has(out, m)).toBe(true);
    expect(out.subarray(out.length - 12, out.length - 8).readUInt32BE(0)).toBe(0); // ends with IEND
    expect(() => checkImage(file(out, 'image/png'))).not.toThrow();
  });

  it('WebP: EXIF and XMP chunks removed, VP8X flags cleared, RIFF size fixed', () => {
    const src = webp();
    const out = stripImageMetadata(src, 'image/webp');
    for (const m of ['EXIF', 'XMP ', 'GPS', 'xmpmeta', 'secret-home']) expect([m, has(out, m)]).toEqual([m, false]);
    const x = out.indexOf('VP8X');
    expect(out[x + 8] & 0x0c).toBe(0);
    expect(out[x + 8] & 0x20).toBe(0x20); // ICC flag kept (ICCP chunk kept)
    expect(has(out, 'ICCP')).toBe(true);
    expect(out.readUInt32LE(4)).toBe(out.length - 8);
    expect(() => checkImage(file(out, 'image/webp'))).not.toThrow();
  });

  it('refuses images above 6000 pixels on a side and damaged files', () => {
    expect(() => stripImageMetadata(jpeg(1, [6001, 10]), 'image/jpeg')).toThrow(BadRequestException);
    expect(() => stripImageMetadata(jpeg(1, [6000, 6000]), 'image/jpeg')).not.toThrow();
    expect(() => stripImageMetadata(png(100000, 4), 'image/png')).toThrow(BadRequestException);
    expect(() => stripImageMetadata(webp(7000, 8), 'image/webp')).toThrow(BadRequestException);
    expect(() => stripImageMetadata(jpeg(1).subarray(0, 30), 'image/jpeg')).toThrow(BadRequestException);
    expect(() => stripImageMetadata(png().subarray(0, 40), 'image/png')).toThrow(BadRequestException);
    expect(() => stripImageMetadata(webp().subarray(0, 25), 'image/webp')).toThrow(BadRequestException);
  });
});

