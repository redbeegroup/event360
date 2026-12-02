// Copy of the pure layout maths in apps/api/src/modules/seating/layout.ts (types, validateLayout, expandSeats,
// expandTables, tablePlaceOffsets). Same copy as apps/web/app/lib/seat-layout.ts. Keep it in sync: the seat order here is
// the index into the public seats endpoint's `seatTypes` string. The shared references are
// apps/api/src/modules/seating/__fixtures__/theatre.json and ballroom.json (with their .expanded.json), checked by
// apps/api/test/seat-layout-parity.spec.ts. Do not change logic here without changing the API file.

export type SeatAttr = 'RESTRICTED_VIEW' | 'WHEELCHAIR';
export interface LayoutSeat {
  n: number;
  label?: string;
  gapBefore?: number;
  attrs?: SeatAttr[];
  dx?: number;
  dy?: number;
}
export type TableShape = 'ROUND' | 'RECT';
export interface LayoutTable {
  label: string;
  shape: TableShape;
  places: number;
  x: number;
  y: number;
  rotation?: number;
  attrs?: SeatAttr[];
}
export interface LayoutRow {
  label: string;
  seats: LayoutSeat[];
}
export interface LayoutSection {
  key: string;
  name: string;
  nameMy?: string;
  kind: 'SEATED' | 'STANDING' | 'TABLES';
  x: number;
  y: number;
  rotation?: number;
  curve?: number;
  rows?: LayoutRow[];
  tables?: LayoutTable[];
  capacity?: number;
  w?: number;
  h?: number;
}
export interface Layout {
  width: number;
  height: number;
  stage?: { x: number; y: number; w: number; h: number; label?: string };
  sections: LayoutSection[];
}
export interface ExpandedSeat {
  seatKey: string;
  sectionKey: string;
  rowLabel: string;
  seatLabel: string;
  label: string;
  labelMy: string;
  x: number;
  y: number;
  attrs: SeatAttr[];
  /** "<section>:<table>"; present only on table places. */
  tableKey?: string;
}
/** A table as drawn: centre, size and rotation in layout coordinates (rotation includes the section's). */
export interface TableOutline {
  key: string;
  sectionKey: string;
  label: string;
  shape: TableShape;
  cx: number;
  cy: number;
  w: number;
  h: number;
  rotation: number;
  places: number;
}

/** Layout units between seats and rows. */
export const SEAT_SPACING = 24;
/** Distance between a table's edge and its places. */
export const TABLE_PLACE_GAP = 14;
export const TABLE_MIN_PLACES = 2;
export const TABLE_MAX_PLACES = 24;
/** Slack added to each table's reach in the overlap check. */
const TABLE_REACH_MARGIN = 9;

const ATTRS: SeatAttr[] = ['RESTRICTED_VIEW', 'WHEELCHAIR'];
const isNum = (v: unknown): v is number => typeof v === 'number' && Number.isFinite(v);
const isStr = (v: unknown): v is string => typeof v === 'string' && v.length > 0;
/** Optional field: absent (undefined or null) is fine, otherwise it must pass `ok`. */
const badOpt = (v: unknown, ok: (x: unknown) => boolean) => v != null && !ok(v);
const seatLabelOf = (s: LayoutSeat) => s.label ?? String(s.n);

type TableSpec = Pick<LayoutTable, 'shape' | 'places'>;
/** Radius of the circle the places of a round table sit on. */
const placeRadius = (places: number) => Math.max(SEAT_SPACING, (places * SEAT_SPACING) / (2 * Math.PI));
function tableSize(t: TableSpec): { w: number; h: number } {
  if (t.shape === 'ROUND') {
    const d = 2 * (placeRadius(t.places) - TABLE_PLACE_GAP);
    return { w: d, h: d };
  }
  return { w: Math.ceil(t.places / 2) * SEAT_SPACING, h: SEAT_SPACING };
}
/** How far a table and its places reach from its centre (overlap check). */
function tableReach(t: TableSpec): number {
  if (t.shape === 'ROUND') return placeRadius(t.places) + TABLE_REACH_MARGIN;
  const { w, h } = tableSize(t);
  return Math.hypot(w / 2, h / 2 + TABLE_PLACE_GAP) + TABLE_REACH_MARGIN;
}

/**
 * Place positions relative to the table centre, unrotated, in place order.
 * Round: on a circle, place 1 straight above the centre, clockwise. Rect: ceil(n/2) along the top left to right,
 * floor(n/2) along the bottom right to left, each side centred, SEAT_SPACING apart, TABLE_PLACE_GAP from the edge.
 */
export function tablePlaceOffsets(t: TableSpec): { dx: number; dy: number }[] {
  const n = t.places;
  if (t.shape === 'ROUND') {
    const r = placeRadius(n);
    return Array.from({ length: n }, (_, i) => {
      const a = (2 * Math.PI * i) / n;
      return { dx: r * Math.sin(a), dy: -r * Math.cos(a) };
    });
  }
  const top = Math.ceil(n / 2);
  const bottom = n - top;
  const edge = SEAT_SPACING / 2 + TABLE_PLACE_GAP;
  const out: { dx: number; dy: number }[] = [];
  for (let i = 0; i < top; i++) out.push({ dx: (i - (top - 1) / 2) * SEAT_SPACING, dy: -edge });
  for (let i = 0; i < bottom; i++) out.push({ dx: ((bottom - 1) / 2 - i) * SEAT_SPACING, dy: edge });
  return out;
}

const rot = (x: number, y: number, deg: number) => {
  const r = (deg * Math.PI) / 180;
  const c = Math.cos(r);
  const s = Math.sin(r);
  return { x: x * c - y * s, y: x * s + y * c };
};

function validateTables(s: Record<string, unknown>, where: string, problems: string[]) {
  if (!Array.isArray(s.tables) || s.tables.length === 0) {
    problems.push(`${where}: TABLES section needs tables`);
    return;
  }
  const labels = new Set<string>();
  const good: { label: string; x: number; y: number; spec: TableSpec }[] = [];
  for (const [ti, tt] of (s.tables as unknown[]).entries()) {
    const t = tt as Record<string, unknown> | null;
    if (!t || typeof t !== 'object' || !isStr(t.label)) {
      problems.push(`${where}: table #${ti + 1} needs a label`);
      continue;
    }
    const tl = t.label;
    const at = `${where}, table "${tl}"`;
    let ok = true;
    if (tl.includes(':')) {
      problems.push(`${at}: label must not contain ":"`);
      ok = false;
    }
    if (labels.has(tl)) {
      problems.push(`${where}: duplicate table label "${tl}"`);
      ok = false;
    }
    labels.add(tl);
    if (t.shape !== 'ROUND' && t.shape !== 'RECT') {
      problems.push(`${at}: shape must be ROUND or RECT`);
      ok = false;
    }
    if (!isNum(t.places) || !Number.isInteger(t.places) || t.places < TABLE_MIN_PLACES || t.places > TABLE_MAX_PLACES) {
      problems.push(`${at}: places must be a whole number from ${TABLE_MIN_PLACES} to ${TABLE_MAX_PLACES}`);
      ok = false;
    }
    if (!isNum(t.x) || !isNum(t.y)) {
      problems.push(`${at}: needs numeric x and y`);
      ok = false;
    }
    if (badOpt(t.rotation, isNum)) {
      problems.push(`${at}: rotation must be a number`);
      ok = false;
    }
    if (t.attrs != null && (!Array.isArray(t.attrs) || t.attrs.some((a) => !ATTRS.includes(a as SeatAttr)))) {
      problems.push(`${at}: invalid attrs`);
      ok = false;
    }
    if (ok) good.push({ label: tl, x: t.x as number, y: t.y as number, spec: { shape: t.shape as TableShape, places: t.places as number } });
  }
  for (let i = 0; i < good.length; i++) {
    for (let j = i + 1; j < good.length; j++) {
      const a = good[i];
      const b = good[j];
      if (Math.hypot(a.x - b.x, a.y - b.y) < tableReach(a.spec) + tableReach(b.spec)) {
        problems.push(`${where}: tables "${a.label}" and "${b.label}" overlap`);
      }
    }
  }
}

export function validateLayout(l: unknown): { ok: true; layout: Layout } | { ok: false; problems: string[] } {
  const problems: string[] = [];
  if (!l || typeof l !== 'object' || Array.isArray(l)) {
    return { ok: false, problems: ['Layout must be an object'] };
  }
  const o = l as Record<string, unknown>;
  if (!isNum(o.width) || !isNum(o.height)) problems.push('Layout width and height must be numbers');
  if (o.stage != null) {
    const st = o.stage as Record<string, unknown> | null;
    if (!st || typeof st !== 'object' || !isNum(st.x) || !isNum(st.y) || !isNum(st.w) || !isNum(st.h)) {
      problems.push('Stage must have numeric x, y, w, h');
    } else if (badOpt(st.label, (x) => typeof x === 'string')) {
      problems.push('Stage label must be a string');
    }
  }
  if (!Array.isArray(o.sections)) {
    problems.push('Layout sections must be an array');
    return { ok: false, problems };
  }
  const keys = new Set<string>();
  for (const [si, raw] of (o.sections as unknown[]).entries()) {
    const s = raw as Record<string, unknown> | null;
    if (!s || typeof s !== 'object') {
      problems.push(`Section #${si + 1} must be an object`);
      continue;
    }
    const k = isStr(s.key) ? s.key : '';
    const where = k ? `Section "${k}"` : `Section #${si + 1}`;
    if (!k) problems.push(`${where} needs a key`);
    else if (k.includes(':')) problems.push(`${where}: key must not contain ":"`);
    else if (keys.has(k)) problems.push(`Duplicate section key "${k}"`);
    else keys.add(k);
    if (!isStr(s.name)) problems.push(`${where} needs a name`);
    if (!isNum(s.x) || !isNum(s.y)) problems.push(`${where} needs numeric x and y`);
    if (badOpt(s.nameMy, (x) => typeof x === 'string')) problems.push(`${where}: nameMy must be a string`);
    for (const f of ['rotation', 'curve', 'w', 'h'] as const) {
      if (badOpt(s[f], isNum)) problems.push(`${where}: ${f} must be a number`);
    }
    if (s.kind === 'STANDING') {
      if (!isNum(s.capacity) || !Number.isInteger(s.capacity) || s.capacity <= 0) {
        problems.push(`${where}: STANDING section needs a positive integer capacity`);
      }
    } else if (s.kind === 'SEATED') {
      if (!Array.isArray(s.rows) || s.rows.length === 0) {
        problems.push(`${where}: SEATED section needs rows`);
        continue;
      }
      const rowLabels = new Set<string>();
      for (const [ri, rr] of (s.rows as unknown[]).entries()) {
        const r = rr as Record<string, unknown> | null;
        if (!r || typeof r !== 'object' || !isStr(r.label)) {
          problems.push(`${where}: row #${ri + 1} needs a label`);
          continue;
        }
        const rl = r.label;
        if (rl.includes(':')) problems.push(`${where}, row "${rl}": label must not contain ":"`);
        if (rowLabels.has(rl)) problems.push(`${where}: duplicate row label "${rl}"`);
        rowLabels.add(rl);
        if (!Array.isArray(r.seats) || r.seats.length === 0) {
          problems.push(`${where}, row "${rl}": empty row`);
          continue;
        }
        const labels = new Set<string>();
        for (const ss of r.seats as unknown[]) {
          const seat = ss as Record<string, unknown> | null;
          if (!seat || typeof seat !== 'object' || !isNum(seat.n)) {
            problems.push(`${where}, row "${rl}": seat needs a numeric n`);
            continue;
          }
          if (badOpt(seat.dx, isNum) || badOpt(seat.dy, isNum)) {
            problems.push(`${where}, row "${rl}": seat dx and dy must be numbers`);
          }
          if (badOpt(seat.label, isStr)) {
            problems.push(`${where}, row "${rl}": seat label must be a non-empty string`);
            continue;
          }
          const lab = seatLabelOf(seat as unknown as LayoutSeat);
          if (lab.includes(':')) problems.push(`${where}, row "${rl}": seat label "${lab}" must not contain ":"`);
          if (labels.has(lab)) problems.push(`${where}, row "${rl}": duplicate seat label "${lab}"`);
          labels.add(lab);
          if (badOpt(seat.gapBefore, (x) => isNum(x) && x >= 0)) {
            problems.push(`${where}, row "${rl}", seat "${lab}": gapBefore must be >= 0`);
          }
          if (seat.attrs != null) {
            if (!Array.isArray(seat.attrs) || seat.attrs.some((a) => !ATTRS.includes(a as SeatAttr))) {
              problems.push(`${where}, row "${rl}", seat "${lab}": invalid attrs`);
            }
          }
        }
      }
    } else if (s.kind === 'TABLES') {
      validateTables(s, where, problems);
    } else {
      problems.push(`${where}: kind must be SEATED, STANDING or TABLES`);
    }
  }
  if (problems.length) return { ok: false, problems };
  // Null-valued optional fields (e.g. from an editor) are treated as absent: drop them.
  const layout = JSON.parse(JSON.stringify(l, (_k, v) => (v === null ? undefined : v))) as Layout;
  return { ok: true, layout };
}

/** Every SEATED row seat first (layout order), then table places (layout order). */
export function expandSeats(l: Layout): ExpandedSeat[] {
  const out: ExpandedSeat[] = [];
  for (const sec of l.sections) {
    if (sec.kind !== 'SEATED' || !sec.rows) continue;
    const rad = ((sec.rotation ?? 0) * Math.PI) / 180;
    const cos = Math.cos(rad);
    const sin = Math.sin(rad);
    const curve = sec.curve ?? 0;
    sec.rows.forEach((row, ri) => {
      // Local (unrotated) x offsets from the section origin, before overrides.
      let col = 0;
      const xs = row.seats.map((s, i) => {
        col += i === 0 ? (s.gapBefore ?? 0) : 1 + (s.gapBefore ?? 0);
        return col * SEAT_SPACING;
      });
      const min = Math.min(...xs);
      const max = Math.max(...xs);
      const centre = (min + max) / 2;
      const half = (max - min) / 2 || 1; // row half width in layout units
      row.seats.forEach((s, i) => {
        const lx = xs[i] + (s.dx ?? 0);
        const t = (xs[i] - centre) / half;
        const ly = ri * SEAT_SPACING + curve * half * t * t + (s.dy ?? 0);
        const seatLabel = seatLabelOf(s);
        const name = sec.name;
        out.push({
          seatKey: `${sec.key}:${row.label}:${seatLabel}`,
          sectionKey: sec.key,
          rowLabel: row.label,
          seatLabel,
          label: `${name} · Row ${row.label} · Seat ${seatLabel}`,
          labelMy: `${sec.nameMy || name} · အတန်း ${row.label} · ခုံ ${seatLabel}`,
          x: sec.x + lx * cos - ly * sin,
          y: sec.y + lx * sin + ly * cos,
          attrs: s.attrs ? [...s.attrs] : [],
        });
      });
    });
  }
  for (const sec of l.sections) {
    if (sec.kind !== 'TABLES' || !sec.tables) continue;
    for (const t of sec.tables) {
      const tableKey = `${sec.key}:${t.label}`;
      tablePlaceOffsets(t).forEach((o, i) => {
        const local = rot(o.dx, o.dy, t.rotation ?? 0);
        const p = rot(t.x + local.x, t.y + local.y, sec.rotation ?? 0);
        const n = String(i + 1);
        out.push({
          seatKey: `${tableKey}:${n}`,
          sectionKey: sec.key,
          rowLabel: t.label,
          seatLabel: n,
          label: `${sec.name} · Table ${t.label} · Seat ${n}`,
          labelMy: `${sec.nameMy || sec.name} · စားပွဲ ${t.label} · ခုံ ${n}`,
          x: sec.x + p.x,
          y: sec.y + p.y,
          attrs: t.attrs ? [...t.attrs] : [],
          tableKey,
        });
      });
    }
  }
  return out;
}

/** Outlines of every table, in layout order, in layout coordinates. */
export function expandTables(l: Layout): TableOutline[] {
  const out: TableOutline[] = [];
  for (const sec of l.sections) {
    if (sec.kind !== 'TABLES' || !sec.tables) continue;
    for (const t of sec.tables) {
      const c = rot(t.x, t.y, sec.rotation ?? 0);
      const { w, h } = tableSize(t);
      out.push({
        key: `${sec.key}:${t.label}`,
        sectionKey: sec.key,
        label: t.label,
        shape: t.shape,
        cx: sec.x + c.x,
        cy: sec.y + c.y,
        w,
        h,
        rotation: (t.rotation ?? 0) + (sec.rotation ?? 0),
        places: t.places,
      });
    }
  }
  return out;
}
