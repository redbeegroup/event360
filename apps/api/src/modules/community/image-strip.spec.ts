import { BadRequestException } from '@nestjs/common';
import { checkImage } from '../media/media.module';
import { chunk, exifWithGps, jpeg, png, riff, seg, wchunk, webp } from '../../../test/community-images';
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


// ───────── allowlist: crafted files that carry location text in places a blocklist misses ─────────

const SOI = Buffer.from([0xff, 0xd8]);
const EOI = Buffer.from([0xff, 0xd9]);
const sof = (marker: number, w = 8, h = 8) => {
  const b = Buffer.alloc(15);
  b[0] = 8;
  b.writeUInt16BE(h, 1);
  b.writeUInt16BE(w, 3);
  b[5] = 1;
  return seg(marker, b.subarray(0, 15));
};
const sos = seg(0xda, Buffer.from([1, 1, 0, 0, 0x3f, 0]));
const LOC = 'GPSLocation-16.84-96.17';
const clean = (out: Buffer, mime: string) => {
  for (const m of ['GPS', 'Exif', 'EXIF', 'exif', 'xmp', 'xap', 'secret', 'LOC', 'prVt', 'caBX', 'exIf']) expect([m, has(out, m)]).toEqual([m, false]);
  expect(() => checkImage(file(out, mime))).not.toThrow();
  expect(stripImageMetadata(out, mime).equals(out)).toBe(true); // still parses, sizes readable, nothing more to strip
};

describe('metadata stripper is an allowlist', () => {
  it('JPEG: a second JPEG with its own Exif after EOI is truncated', () => {
    const first = Buffer.concat([SOI, seg(0xe0, Buffer.from('JFIF\0\x01\x01\0\0\x01\0\x01\0\0', 'latin1')), sof(0xc0), sos, Buffer.from([1, 2, 0xff, 0x00, 3]), EOI]);
    const out = stripImageMetadata(Buffer.concat([first, jpeg(6), Buffer.from('MPF-gain-map secret')]), 'image/jpeg');
    expect(out.equals(first)).toBe(true);
    clean(out, 'image/jpeg');
  });

  it('JPEG: an APP1 between progressive scans is dropped, scan data (stuffing, RST) kept', () => {
    const scan1 = Buffer.from([0x11, 0xff, 0x00, 0x22, 0xff, 0xd0, 0x33]);
    const scan2 = Buffer.from([0x44, 0xff, 0xff, 0x00, 0xff, 0xd7, 0x55]);
    const src = Buffer.concat([SOI, sof(0xc2), sos, scan1, seg(0xe1, exifWithGps(1)), seg(0xfe, Buffer.from(LOC)), sos, scan2, EOI]);
    const out = stripImageMetadata(src, 'image/jpeg');
    expect(out.equals(Buffer.concat([SOI, sof(0xc2), sos, scan1, sos, scan2, EOI]))).toBe(true);
    clean(out, 'image/jpeg');
  });

  it('JPEG: non-JFIF APP0, JPGn, COM, other APPn and a non-ICC APP2 / non-Adobe APP14 are dropped', () => {
    const src = Buffer.concat([
      SOI,
      seg(0xe0, Buffer.from(`NOTJFIF ${LOC}`)),
      seg(0xe2, Buffer.from(`MPF\0 ${LOC}`)),
      seg(0xee, Buffer.from(`NotAdobe ${LOC}`)),
      seg(0xf0, Buffer.from(`secret ${LOC}`)),
      seg(0xfd, Buffer.from(`secret ${LOC}`)),
      seg(0xfe, Buffer.from(LOC)),
      seg(0xe5, Buffer.from(LOC)),
      sof(0xc0),
      seg(0xdb, Buffer.alloc(65)),
      sos,
      Buffer.from([9, 9]),
      EOI,
    ]);
    const out = stripImageMetadata(src, 'image/jpeg');
    expect(has(out, 'NOTJFIF')).toBe(false);
    expect(out.length).toBeLessThan(src.length - 100);
    clean(out, 'image/jpeg');
    expect(has(out, '\u0000\u0000')).toBe(true); // DQT kept
  });

  it('JPEG: JFIF, ICC and Adobe segments are kept; truncated scans and no-EOI files are 400', () => {
    const adobe = seg(0xee, Buffer.from('Adobe\0\x64\0\0\0\0\x02', 'latin1'));
    const out = stripImageMetadata(Buffer.concat([SOI, adobe, sof(0xc0), sos, Buffer.from([1]), EOI]), 'image/jpeg');
    expect(has(out, 'Adobe')).toBe(true);
    expect(() => stripImageMetadata(Buffer.concat([SOI, sof(0xc0), sos, Buffer.from([1, 2, 3])]), 'image/jpeg')).toThrow(BadRequestException);
    expect(() => stripImageMetadata(Buffer.concat([SOI, EOI]), 'image/jpeg')).toThrow(BadRequestException);
    expect(() => stripImageMetadata(Buffer.concat([SOI, sos, EOI]), 'image/jpeg')).toThrow(BadRequestException);
  });

  it('PNG: unknown and look-alike chunks (exIf, caBX, EXIF, prVt) are dropped, the allowlist is kept', () => {
    const ihdr = Buffer.alloc(13);
    ihdr.writeUInt32BE(4, 0);
    ihdr.writeUInt32BE(4, 4);
    const src = Buffer.concat([
      Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
      chunk('IHDR', ihdr),
      chunk('exIf', Buffer.from(LOC)),
      chunk('caBX', Buffer.from(LOC)),
      chunk('EXIF', Buffer.from(LOC)),
      chunk('prVt', Buffer.from(LOC)),
      chunk('gAMA', Buffer.alloc(4)),
      chunk('pHYs', Buffer.alloc(9)),
      chunk('IDAT', Buffer.from('pixels')),
      chunk('IEND', Buffer.alloc(0)),
    ]);
    const out = stripImageMetadata(src, 'image/png');
    for (const t of ['gAMA', 'pHYs', 'IDAT', 'IHDR', 'IEND']) expect(has(out, t)).toBe(true);
    clean(out, 'image/png');
    expect(() => stripImageMetadata(src.subarray(0, src.length - 12), 'image/png')).toThrow(BadRequestException);
  });

  const vp8 = (w = 8, h = 8, len = 14) => {
    const d = Buffer.alloc(Math.max(len, 0));
    if (len >= 10) {
      d.set([0x9d, 0x01, 0x2a], 3);
      d.writeUInt16LE(w, 6);
      d.writeUInt16LE(h, 8);
    }
    return d;
  };

  it('WebP: lowercase exif / xmp chunks and unknown chunks are dropped', () => {
    const out = stripImageMetadata(riff([wchunk('VP8 ', vp8()), wchunk('exif', Buffer.from(LOC)), wchunk('xmp ', Buffer.from(LOC)), wchunk('JUNK', Buffer.from(LOC)), wchunk('EXIF', Buffer.from(LOC))]), 'image/webp');
    clean(out, 'image/webp');
    expect(has(out, 'VP8 ')).toBe(true);
    expect(out.readUInt32LE(4)).toBe(out.length - 8);
  });

  it('WebP: EXIF nested inside ANMF is dropped, frames and the canvas size are kept', () => {
    const vp8x = Buffer.alloc(10);
    vp8x[0] = 0x02 | 0x08 | 0x04;
    vp8x.writeUIntLE(7, 4, 3);
    vp8x.writeUIntLE(7, 7, 3);
    const frame = (extra: Buffer[]) => wchunk('ANMF', Buffer.concat([Buffer.alloc(16), wchunk('VP8 ', vp8()), ...extra]));
    const src = riff([wchunk('VP8X', vp8x), wchunk('ANIM', Buffer.alloc(6)), frame([wchunk('EXIF', Buffer.from(LOC)), wchunk('XMP ', Buffer.from(LOC)), wchunk('exif', Buffer.from(LOC))]), frame([])]);
    const out = stripImageMetadata(src, 'image/webp');
    clean(out, 'image/webp');
    expect(out.indexOf('ANMF')).toBeGreaterThan(0);
    expect(out.indexOf('ANIM')).toBeGreaterThan(0);
    expect(out[out.indexOf('VP8X') + 8] & 0x0c).toBe(0);
    expect(out[out.indexOf('VP8X') + 8] & 0x02).toBe(0x02); // animation flag kept
  });

  it('WebP: no bitstream chunk, a short VP8 chunk or no readable size are 400', () => {
    expect(() => stripImageMetadata(riff([wchunk('EXIF', Buffer.from(LOC)), wchunk('ICCP', Buffer.from('x'))]), 'image/webp')).toThrow(BadRequestException);
    expect(() => stripImageMetadata(riff([wchunk('ALPH', Buffer.alloc(4))]), 'image/webp')).toThrow(BadRequestException);
    expect(() => stripImageMetadata(riff([wchunk('VP8 ', vp8(8, 8, 9))]), 'image/webp')).toThrow(BadRequestException);
    expect(() => stripImageMetadata(riff([wchunk('VP8L', Buffer.from([0x2f, 0, 0]))]), 'image/webp')).toThrow(BadRequestException);
    expect(() => stripImageMetadata(riff([wchunk('ANMF', Buffer.alloc(4))]), 'image/webp')).toThrow(BadRequestException);
  });

  it('damaged files only ever give 400 (truncations and byte flips), never another error', () => {
    const samples: [Buffer, string][] = [[jpeg(6), 'image/jpeg'], [png(), 'image/png'], [webp(), 'image/webp']];
    let seed = 12345;
    const rnd = () => (seed = (seed * 1103515245 + 12345) & 0x7fffffff);
    for (const [buf, mime] of samples) {
      for (let n = 0; n < buf.length; n += 3) {
        try {
          stripImageMetadata(buf.subarray(0, n), mime);
        } catch (e) {
          expect(e).toBeInstanceOf(BadRequestException);
        }
      }
      for (let k = 0; k < 400; k++) {
        const b = Buffer.from(buf);
        for (let j = 0; j < 3; j++) b[rnd() % b.length] = rnd() & 0xff;
        try {
          stripImageMetadata(b, mime);
        } catch (e) {
          expect(e).toBeInstanceOf(BadRequestException);
        }
      }
    }
  });
});
