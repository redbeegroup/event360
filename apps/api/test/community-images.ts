/** Byte-level image fixtures carrying GPS EXIF / XMP / text chunks, for the metadata stripper tests. */
export const seg = (marker: number, body: Buffer) => {
  const h = Buffer.alloc(4);
  h[0] = 0xff;
  h[1] = marker;
  h.writeUInt16BE(body.length + 2, 2);
  return Buffer.concat([h, body]);
};

/** Big-endian TIFF with orientation (optional) and a GPS IFD holding a latitude/longitude string marker. */
export function exifWithGps(orientation: number | null): Buffer {
  const entries = orientation ? 2 : 1;
  const ifd0Len = 2 + entries * 12 + 4;
  const gpsOffset = 8 + ifd0Len;
  const ifd0 = Buffer.alloc(ifd0Len);
  ifd0.writeUInt16BE(entries, 0);
  let o = 2;
  if (orientation) {
    ifd0.writeUInt16BE(0x0112, o);
    ifd0.writeUInt16BE(3, o + 2);
    ifd0.writeUInt32BE(1, o + 4);
    ifd0.writeUInt16BE(orientation, o + 8);
    o += 12;
  }
  ifd0.writeUInt16BE(0x8825, o); // GPSInfo pointer
  ifd0.writeUInt16BE(4, o + 2);
  ifd0.writeUInt32BE(1, o + 4);
  ifd0.writeUInt32BE(gpsOffset, o + 8);
  const tiffHead = Buffer.from([0x4d, 0x4d, 0x00, 0x2a, 0, 0, 0, 8]);
  const gps = Buffer.from('\u0000\u0001GPSLatitudeRef=N 16.8409 GPSLongitudeRef=E 96.1735 secret-home-address', 'latin1');
  return Buffer.concat([Buffer.from('Exif\0\0', 'latin1'), tiffHead, ifd0, gps]);
}

export function jpeg(orientation: number | null, dims = [8, 8]): Buffer {
  const sof = Buffer.alloc(15);
  sof[0] = 8;
  sof.writeUInt16BE(dims[1], 1);
  sof.writeUInt16BE(dims[0], 3);
  sof[5] = 1;
  return Buffer.concat([
    Buffer.from([0xff, 0xd8]),
    seg(0xe0, Buffer.from('JFIF\0\x01\x01\0\0\x01\0\x01\0\0', 'latin1')),
    seg(0xe1, exifWithGps(orientation)),
    seg(0xe1, Buffer.from('http://ns.adobe.com/xap/1.0/\0<x:xmpmeta>gps:Latitude</x:xmpmeta>', 'latin1')),
    seg(0xe2, Buffer.concat([Buffer.from('ICC_PROFILE\0', 'latin1'), Buffer.from([1, 1, 9, 9, 9])])),
    seg(0xed, Buffer.from('Photoshop 3.0\0iptc-caption', 'latin1')),
    seg(0xfe, Buffer.from('comment-with-location', 'latin1')),
    seg(0xc0, sof.subarray(0, 15)),
    seg(0xda, Buffer.from([1, 1, 0, 0, 0x3f, 0])),
    Buffer.from([0x12, 0x34, 0x56, 0xff, 0x00, 0x78, 0xff, 0xd9]),
  ]);
}

export const crc = Buffer.alloc(4);
export const chunk = (type: string, data: Buffer) => {
  const h = Buffer.alloc(8);
  h.writeUInt32BE(data.length, 0);
  h.write(type, 4, 'latin1');
  return Buffer.concat([h, data, crc]);
};
export function png(w = 4, h = 4): Buffer {
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(w, 0);
  ihdr.writeUInt32BE(h, 4);
  return Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    chunk('IHDR', ihdr),
    chunk('eXIf', exifWithGps(6)),
    chunk('tEXt', Buffer.from('Comment\0GPS 16.84,96.17')),
    chunk('zTXt', Buffer.from('x\0\0zz')),
    chunk('iTXt', Buffer.from('XML:com.adobe.xmp\0\0\0\0\0<xmp/>')),
    chunk('tIME', Buffer.alloc(7)),
    chunk('IDAT', Buffer.from('pixels')),
    chunk('IEND', Buffer.alloc(0)),
    Buffer.from('trailing-gps-data'),
  ]);
}

export const riff = (chunks: Buffer[]) => {
  const body = Buffer.concat(chunks);
  const h = Buffer.alloc(12);
  h.write('RIFF', 0, 'latin1');
  h.writeUInt32LE(body.length + 4, 4);
  h.write('WEBP', 8, 'latin1');
  return Buffer.concat([h, body]);
};
export const wchunk = (type: string, data: Buffer) => {
  const h = Buffer.alloc(8);
  h.write(type, 0, 'latin1');
  h.writeUInt32LE(data.length, 4);
  return Buffer.concat([h, data, data.length & 1 ? Buffer.alloc(1) : Buffer.alloc(0)]);
};
export function webp(w = 8, h = 8): Buffer {
  const vp8x = Buffer.alloc(10);
  vp8x[0] = 0x20 | 0x08 | 0x04; // ICC, EXIF, XMP
  vp8x.writeUIntLE(w - 1, 4, 3);
  vp8x.writeUIntLE(h - 1, 7, 3);
  const vp8 = Buffer.alloc(14);
  vp8.set([0x9d, 0x01, 0x2a], 3);
  vp8.writeUInt16LE(w, 6);
  vp8.writeUInt16LE(h, 8);
  return riff([wchunk('VP8X', vp8x), wchunk('ICCP', Buffer.from('icc!')), wchunk('VP8 ', vp8), wchunk('EXIF', exifWithGps(3)), wchunk('XMP ', Buffer.from('<x:xmpmeta>gps</x:xmpmeta>'))]);
}

