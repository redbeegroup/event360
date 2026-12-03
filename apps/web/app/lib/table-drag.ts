import { expandSeats, expandTables, type Layout } from './seat-layout';

/** Radius of a drawn place (same as SeatMapView's SEAT_RADIUS; kept here so this file stays free of React). */
const PLACE_RADIUS = 9;
/** Rounding to whole numbers in the section's own frame can shift a place by up to this much in the layout. */
const SNAP_SLACK = 1;

const rot = (x: number, y: number, deg: number) => {
  const r = (deg * Math.PI) / 180;
  const c = Math.cos(r);
  const s = Math.sin(r);
  return { x: x * c - y * s, y: x * s + y * c };
};

const clone = <T,>(v: T): T => JSON.parse(JSON.stringify(v));

function find(l: Layout, tableKey: string) {
  for (const sec of l.sections) {
    if (sec.kind !== 'TABLES' || !sec.tables) continue;
    const t = sec.tables.find((x) => `${sec.key}:${x.label}` === tableKey);
    if (t) return { sec, t };
  }
  return null;
}

/** A table's x / y as stored (in its section's own frame), or null when there is no such table. */
export function tablePosition(l: Layout, tableKey: string): { x: number; y: number } | null {
  const f = find(l, tableKey);
  return f ? { x: f.t.x, y: f.t.y } : null;
}

/**
 * Moves a table so its centre sits at `to` (layout coordinates, e.g. the pointer minus the grab offset).
 * The position is stored in the section's own frame (the section's rotation undone), rounded to whole numbers, and
 * kept so that every place of the table stays inside the canvas. Returns a copy; the input is not changed.
 */
export function moveTable(l: Layout, tableKey: string, to: { x: number; y: number }): Layout {
  if (![to.x, to.y, l.width, l.height].every(Number.isFinite)) return l;
  const out = clone(l);
  const f = find(out, tableKey);
  if (!f) return out;
  // How far the table's places reach from its centre, in layout coordinates (the same wherever the table sits).
  // Measured on a one-table layout: the whole map need not be expanded for every pointer move.
  const one: Layout = { ...l, sections: [{ ...f.sec, tables: [f.t] }] };
  const centre = expandTables(one)[0];
  const seats = expandSeats(one);
  let loX = 0, hiX = 0, loY = 0, hiY = 0;
  if (centre && seats.length) {
    loX = Math.min(...seats.map((s) => s.x - centre.cx));
    hiX = Math.max(...seats.map((s) => s.x - centre.cx));
    loY = Math.min(...seats.map((s) => s.y - centre.cy));
    hiY = Math.max(...seats.map((s) => s.y - centre.cy));
  }
  const m = PLACE_RADIUS + SNAP_SLACK;
  const clamp = (v: number, lo: number, hi: number) => (lo > hi ? (lo + hi) / 2 : Math.min(Math.max(v, lo), hi));
  const cx = clamp(to.x, m - loX, l.width - m - hiX);
  const cy = clamp(to.y, m - loY, l.height - m - hiY);
  const local = rot(cx - f.sec.x, cy - f.sec.y, -(f.sec.rotation ?? 0));
  if (!Number.isFinite(local.x) || !Number.isFinite(local.y)) return l;
  f.t.x = Math.round(local.x);
  f.t.y = Math.round(local.y);
  return out;
}

/** Puts a table back where it was before a move (`x` / `y` as stored). A table that is gone is left alone. */
export function undoMove(l: Layout, last: { tableKey: string; x: number; y: number }): Layout {
  const out = clone(l);
  const f = find(out, last.tableKey);
  if (f) {
    f.t.x = last.x;
    f.t.y = last.y;
  }
  return out;
}

/**
 * "Undo move" is offered only while the map is exactly as that drag left it: `after` is the layout (as JSON) right after
 * the drop, so any other edit (typing, adding or removing a table, a section change, an import) turns it off.
 */
export function canUndoMove(l: Layout, last: { tableKey: string; x: number; y: number; after: string }): boolean {
  return tablePosition(l, last.tableKey) !== null && JSON.stringify(l) === last.after;
}

const OVERLAP = /^Section "([^"]*)": tables "([^"]*)" and "([^"]*)" overlap$/;

/** Table keys ("<section>:<label>") named by the validator's overlap problems. */
export function overlappingTables(problems: string[]): Set<string> {
  const out = new Set<string>();
  for (const p of problems) {
    const m = OVERLAP.exec(p);
    if (m) {
      out.add(`${m[1]}:${m[2]}`);
      out.add(`${m[1]}:${m[3]}`);
    }
  }
  return out;
}

/** True when there are problems and every one of them is a table overlap (the map can still be drawn). */
export function onlyOverlaps(problems: string[]): boolean {
  return problems.length > 0 && problems.every((p) => OVERLAP.test(p));
}
