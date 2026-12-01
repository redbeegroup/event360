import { BadRequestException } from '@nestjs/common';

/**
 * Removes metadata (EXIF incl. GPS, XMP, comments, text chunks, timestamps, appended images) from an uploaded JPEG,
 * PNG or WebP without re-encoding the pixels, and refuses images larger than 6000 pixels on a side
 * (decompression-bomb guard). It is an ALLOWLIST: only the segments/chunks needed to decode are copied, everything
 * else (known or unknown) is dropped, and anything after the image's end is truncated.
 *
 * JPEG orientation lives in EXIF. Choice: the orientation tag is read first and, when it is not 1, a minimal
 * EXIF segment holding ONLY the orientation tag is written back, so the photo still displays upright. PNG and WebP
 * orientation is not preserved (rare, and viewers mostly ignore it there).
 */
export const MAX_PHOTO_SIDE = 6000;

const bad = (m = 'The image file is damaged') => new BadRequestException(m);

function checkSize(w: number, h: number) {
  if (!(w > 0 && h > 0)) throw bad();
  if (w > MAX_PHOTO_SIDE || h > MAX_PHOTO_SIDE) throw new BadRequestException(`Image is too large (at most ${MAX_PHOTO_SIDE} x ${MAX_PHOTO_SIDE} pixels)`);
}

export function stripImageMetadata(buf: Buffer, mime: string): Buffer {
  if (mime === 'image/jpeg') return stripJpeg(buf);
  if (mime === 'image/png') return stripPng(buf);
  if (mime === 'image/webp') return stripWebp(buf);
  throw new BadRequestException('Only JPEG, PNG or WebP images are allowed');
}

// ───────────────────────────── JPEG ─────────────────────────────

/** Orientation (1-8) from the first EXIF APP1 segment, or 1. */
export function readJpegOrientation(buf: Buffer): number {
  let i = 2;
  while (i + 4 <= buf.length && buf[i] === 0xff) {
    const m = buf[i + 1];
    if (m === 0xda || m === 0xd9) break;
    const len = buf.readUInt16BE(i + 2);
    if (m === 0xe1 && buf.subarray(i + 4, i + 10).toString('latin1') === 'Exif\0\0') {
      return tiffOrientation(buf.subarray(i + 10, i + 2 + len));
    }
    i += 2 + len;
  }
  return 1;
}

function tiffOrientation(t: Buffer): number {
  if (t.length < 8) return 1;
  const le = t.toString('latin1', 0, 2) === 'II';
  if (!le && t.toString('latin1', 0, 2) !== 'MM') return 1;
  const u16 = (o: number) => (le ? t.readUInt16LE(o) : t.readUInt16BE(o));
  const u32 = (o: number) => (le ? t.readUInt32LE(o) : t.readUInt32BE(o));
  try {
    const ifd = u32(4);
    const n = u16(ifd);
    for (let k = 0; k < n; k++) {
      const e = ifd + 2 + k * 12;
      if (u16(e) === 0x0112 && u16(e + 2) === 3) {
        const v = u16(e + 8);
        return v >= 1 && v <= 8 ? v : 1;
      }
    }
  } catch {
    /* out of range: no orientation */
  }
  return 1;
}

/** A complete APP1 segment whose only tag is the orientation. */
export function minimalExif(orientation: number): Buffer {
  const tiff = Buffer.alloc(8 + 2 + 12 + 4);
  tiff.write('MM', 0, 'latin1');
  tiff.writeUInt16BE(0x002a, 2);
  tiff.writeUInt32BE(8, 4);
  tiff.writeUInt16BE(1, 8); // one entry
  tiff.writeUInt16BE(0x0112, 10);
  tiff.writeUInt16BE(3, 12); // SHORT
  tiff.writeUInt32BE(1, 14);
  tiff.writeUInt16BE(orientation, 18);
  const body = Buffer.concat([Buffer.from('Exif\0\0', 'latin1'), tiff]);
  const head = Buffer.alloc(4);
  head[0] = 0xff;
  head[1] = 0xe1;
  head.writeUInt16BE(body.length + 2, 2);
  return Buffer.concat([head, body]);
}

function stripJpeg(buf: Buffer): Buffer {
  if (buf.length < 4 || buf[0] !== 0xff || buf[1] !== 0xd8) throw bad();
  const orientation = readJpegOrientation(buf);
  const out: Buffer[] = [buf.subarray(0, 2)];
  let exifPlaced = orientation === 1;
  let sawSize = false;
  let scans = 0;
  const placeExif = () => {
    if (!exifPlaced) {
      out.push(minimalExif(orientation));
      exifPlaced = true;
    }
  };
  let i = 2;
  for (;;) {
    if (i + 2 > buf.length || buf[i] !== 0xff) throw bad();
    let m = buf[i + 1];
    while (m === 0xff) {
      // fill bytes before a marker
      i++;
      if (i + 2 > buf.length) throw bad();
      m = buf[i + 1];
    }
    if (m === 0xd9) {
      if (!scans) throw bad();
      out.push(Buffer.from([0xff, 0xd9]));
      return Buffer.concat(out); // anything after the first EOI (second JPEG, MPF, gain map) is dropped
    }
    if (m === 0x00 || m === 0x01 || (m >= 0xd0 && m <= 0xd8)) {
      i += 2; // stray standalone markers outside a scan: dropped
      continue;
    }
    if (i + 4 > buf.length) throw bad();
    const len = buf.readUInt16BE(i + 2);
    const end = i + 2 + len;
    if (len < 2 || end > buf.length) throw bad();
    const seg = buf.subarray(i, end);
    const isSof = m >= 0xc0 && m <= 0xcf && m !== 0xc4 && m !== 0xc8 && m !== 0xcc;
    if (isSof) {
      if (len < 9) throw bad();
      checkSize(buf.readUInt16BE(i + 7), buf.readUInt16BE(i + 5));
      sawSize = true;
    }
    // allowlist: SOFn, DHT, DAC, DQT, DRI, DNL, SOS, and three APPn kinds that are needed to decode
    let keep = isSof || m === 0xc4 || m === 0xcc || m === 0xdb || m === 0xdd || m === 0xdc || m === 0xda;
    if (m === 0xe0 && seg.subarray(4, 9).toString('latin1') === 'JFIF\0') keep = true;
    if (m === 0xe2 && seg.subarray(4, 16).toString('latin1') === 'ICC_PROFILE\0') keep = true;
    if (m === 0xee && seg.subarray(4, 9).toString('latin1') === 'Adobe') keep = true;
    if (keep && m !== 0xe0) placeExif();
    if (keep) out.push(seg);
    i = end;
    if (m === 0xda) {
      if (!sawSize) throw bad();
      scans++;
      // entropy-coded data: byte-stuffed FF00 and RSTn belong to the scan; any other marker ends it
      const start = i;
      for (;;) {
        if (i + 1 >= buf.length) throw bad();
        if (buf[i] !== 0xff) {
          i++;
          continue;
        }
        const n = buf[i + 1];
        if (n === 0x00 || (n >= 0xd0 && n <= 0xd7)) i += 2;
        else if (n === 0xff) i++;
        else break;
      }
      out.push(buf.subarray(start, i));
    }
  }
}

// ───────────────────────────── PNG ─────────────────────────────

const PNG_SIG = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
const PNG_KEEP = new Set(['IHDR', 'PLTE', 'IDAT', 'IEND', 'tRNS', 'gAMA', 'cHRM', 'sRGB', 'iCCP', 'sBIT', 'pHYs', 'bKGD', 'acTL', 'fcTL', 'fdAT']);

function stripPng(buf: Buffer): Buffer {
  if (buf.length < 8 || !buf.subarray(0, 8).equals(PNG_SIG)) throw bad();
  const out: Buffer[] = [PNG_SIG];
  let i = 8;
  let first = true;
  for (;;) {
    if (i + 12 > buf.length) throw bad();
    const len = buf.readUInt32BE(i);
    const type = buf.toString('latin1', i + 4, i + 8);
    const end = i + 12 + len;
    if (len > 0x7fffffff || end > buf.length) throw bad();
    if (first) {
      if (type !== 'IHDR' || len < 13) throw bad();
      checkSize(buf.readUInt32BE(i + 8), buf.readUInt32BE(i + 12));
      first = false;
    }
    if (PNG_KEEP.has(type)) out.push(buf.subarray(i, end));
    i = end;
    if (type === 'IEND') return Buffer.concat(out); // anything after IEND is dropped
  }
}

// ───────────────────────────── WebP ─────────────────────────────

const WEBP_TOP = new Set(['VP8X', 'VP8 ', 'VP8L', 'ALPH', 'ICCP', 'ANIM', 'ANMF']);
const WEBP_FRAME = new Set(['VP8 ', 'VP8L', 'ALPH']);

const wchunk = (type: string, data: Buffer): Buffer => {
  const h = Buffer.alloc(8);
  h.write(type, 0, 'latin1');
  h.writeUInt32LE(data.length, 4);
  return Buffer.concat([h, data, data.length & 1 ? Buffer.alloc(1) : Buffer.alloc(0)]);
};

/** Splits RIFF chunks in `b` (starting at `from`); a chunk that overruns the data is a damaged file. */
function riffChunks(b: Buffer, from: number): { type: string; data: Buffer }[] {
  const list: { type: string; data: Buffer }[] = [];
  let i = from;
  while (i + 8 <= b.length) {
    const len = b.readUInt32LE(i + 4);
    if (i + 8 + len > b.length) throw bad();
    list.push({ type: b.toString('latin1', i, i + 4), data: b.subarray(i + 8, i + 8 + len) });
    i += 8 + len + (len & 1);
  }
  return list;
}

/** Validates (and reads the size of) a bitstream chunk. Returns true when it carried a size. */
function checkBitstream(type: string, data: Buffer): boolean {
  if (type === 'VP8 ') {
    if (data.length < 10 || data[3] !== 0x9d || data[4] !== 0x01 || data[5] !== 0x2a) throw bad();
    checkSize(data.readUInt16LE(6) & 0x3fff, data.readUInt16LE(8) & 0x3fff);
    return true;
  }
  if (type === 'VP8L') {
    if (data.length < 5 || data[0] !== 0x2f) throw bad();
    const bits = data.readUInt32LE(1);
    checkSize((bits & 0x3fff) + 1, ((bits >>> 14) & 0x3fff) + 1);
    return true;
  }
  return false;
}

function stripWebp(buf: Buffer): Buffer {
  if (buf.length < 20 || buf.toString('latin1', 0, 4) !== 'RIFF' || buf.toString('latin1', 8, 12) !== 'WEBP') throw bad();
  const total = Math.min(buf.length, buf.readUInt32LE(4) + 8);
  const out: Buffer[] = [];
  let sized = false;
  let bitstream = false;
  for (const { type, data } of riffChunks(buf.subarray(0, total), 12)) {
    if (!WEBP_TOP.has(type)) continue;
    if (type === 'VP8X') {
      if (data.length < 10) throw bad();
      checkSize((data[4] | (data[5] << 8) | (data[6] << 16)) + 1, (data[7] | (data[8] << 8) | (data[9] << 16)) + 1);
      sized = true;
      bitstream = true;
      const x = Buffer.from(data);
      x[0] &= ~(0x08 | 0x04); // EXIF and XMP flags
      out.push(wchunk(type, x));
    } else if (type === 'ANMF') {
      if (data.length < 16) throw bad();
      const frames = riffChunks(data, 16).filter((c) => WEBP_FRAME.has(c.type));
      for (const f of frames) checkBitstream(f.type, f.data);
      out.push(wchunk(type, Buffer.concat([data.subarray(0, 16), ...frames.map((f) => wchunk(f.type, f.data))])));
    } else {
      if (checkBitstream(type, data)) {
        sized = true;
        bitstream = true;
      }
      out.push(wchunk(type, data));
    }
  }
  if (!bitstream || !sized) throw bad();
  const body = Buffer.concat(out);
  const head = Buffer.alloc(12);
  head.write('RIFF', 0, 'latin1');
  head.writeUInt32LE(body.length + 4, 4);
  head.write('WEBP', 8, 'latin1');
  return Buffer.concat([head, body]);
}
