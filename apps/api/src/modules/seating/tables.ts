/**
 * The whole-table rule, pure part. A table is a row of real seats in a TABLES section: (sectionKey, rowLabel), its
 * key "<section>:<label>". A place whose current ticket type has unit TABLE belongs to a table sold whole: a set of
 * seats being claimed, held, released, sold, voided or returned must hold all places of that table or none.
 * table-rule.ts applies it inside a transaction.
 */
import type { SeatState } from './best-available';
import type { Layout, TableOutline } from './layout';

export const tableKeyOf = (s: { sectionKey: string; rowLabel: string }) => `${s.sectionKey}:${s.rowLabel}`;
/** The table key of a table place's seat key ("<section>:<label>:<n>"), for when its seat row is not at hand. */
export const tableKeyOfSeatKey = (seatKey: string) => seatKey.slice(0, seatKey.lastIndexOf(':'));

export type UnitSeat = { seatKey: string; sectionKey: string; rowLabel: string; unit: 'SEAT' | 'TABLE' | null };

/**
 * The whole tables `keys` touches without taking all their places. `tableSeats` holds every place of the tables in
 * question (other seats are ignored); a table is sold whole when any of its places has unit TABLE (the unit rule
 * keeps a table on one type). Tables and missing places are sorted, so refusals read the same every time.
 */
export function wholeTableViolations(keys: string[], tableSeats: UnitSeat[]): { table: string; missing: string[] }[] {
  const byTable = new Map<string, UnitSeat[]>();
  for (const s of tableSeats) {
    const k = tableKeyOf(s);
    byTable.set(k, [...(byTable.get(k) ?? []), s]);
  }
  const wanted = new Set(keys);
  const out: { table: string; missing: string[] }[] = [];
  for (const [table, places] of byTable) {
    if (!places.some((p) => p.unit === 'TABLE')) continue; // by the seat
    if (!places.some((p) => wanted.has(p.seatKey))) continue; // none of it: fine
    const missing = places.map((p) => p.seatKey).filter((k) => !wanted.has(k));
    if (missing.length) out.push({ table, missing: missing.sort(bySeatKey) });
  }
  return out.sort((a, b) => bySeatKey(a.table, b.table));
}

/** Natural order ("T:2" before "T:10"), so refusals list tables and places as the map shows them. */
const bySeatKey = (a: string, b: string) => a.localeCompare(b, 'en', { numeric: true });

/** The most places one order may name (whole tables), and the most of them not of a TABLE type (as before tables). */
export const MAX_ORDER_PLACES = 48;
export const MAX_ROW_PLACES = 20;

export type SeatLine = { ticketTypeId: string; quantity: number; seatKeys: string[]; wholeTable: boolean };

/**
 * Order lines of seats, one per ticket type in the order the types first appear. A TABLE type's line counts tables
 * (quantity = tables, seatKeys = all their places, priced per table); any other type's line counts places.
 */
export function groupSeatLines(seats: (UnitSeat & { ticketTypeId: string })[]): SeatLine[] {
  const lines = new Map<string, SeatLine & { tables: Set<string> }>();
  for (const s of seats) {
    let l = lines.get(s.ticketTypeId);
    if (!l) lines.set(s.ticketTypeId, (l = { ticketTypeId: s.ticketTypeId, quantity: 0, seatKeys: [], wholeTable: s.unit === 'TABLE', tables: new Set() }));
    l.seatKeys.push(s.seatKey);
    l.tables.add(tableKeyOf(s));
  }
  return [...lines.values()].map(({ tables, ...l }) => ({ ...l, quantity: l.wholeTable ? tables.size : l.seatKeys.length }));
}

/**
 * Best available for a TABLE type: the `quantity` whole free tables of `ticketTypeId` (every place AVAILABLE and of
 * that type) nearest `stage` by their centre, ties in label order; their places in `states` order, or null. Offers
 * fewer tables than asked when more would pass MAX_ORDER_PLACES places, so the answer can always be checked out.
 */
export function bestTables(states: SeatState[], tables: TableOutline[], stage: { x: number; y: number }, ticketTypeId: string, quantity: number): string[] | null {
  if (!Number.isInteger(quantity) || quantity < 1) return null;
  const places = new Map<string, SeatState[]>();
  for (const s of states) if (s.tableKey) places.set(s.tableKey, [...(places.get(s.tableKey) ?? []), s]);
  const free = tables
    .filter((t) => {
      const p = places.get(t.key) ?? [];
      return p.length === t.places && p.every((s) => s.status === 'AVAILABLE' && s.ticketTypeId === ticketTypeId);
    })
    .map((t) => ({ t, d: Math.hypot(t.cx - stage.x, t.cy - stage.y) }))
    .sort((a, b) => (Math.abs(a.d - b.d) > 1e-9 ? a.d - b.d : bySeatKey(a.t.label, b.t.label) || bySeatKey(a.t.key, b.t.key)));
  // Never more tables than one order can take: nearest first while their places fit MAX_ORDER_PLACES
  const chosen: TableOutline[] = [];
  let n = 0;
  let capped = false;
  for (const { t } of free) {
    if (chosen.length === quantity) break;
    if (n + t.places > MAX_ORDER_PLACES) {
      capped = true;
      break;
    }
    chosen.push(t);
    n += t.places;
  }
  // Too few free tables, unless one more would not have fit anyway
  const smallest = Math.min(...free.map(({ t }) => t.places));
  if (!chosen.length || (chosen.length < quantity && !capped && n + smallest <= MAX_ORDER_PLACES)) return null;
  return chosen.flatMap((t) => places.get(t.key)!.map((s) => s.seatKey));
}

export type TableInfo = { key: string; label: string; labelMy: string; places: number };

/** Every table of a layout by key, with the names a ticket or order shows for it ("Ballroom · Table 12"). */
export function tableInfo(layout: Layout): Map<string, TableInfo> {
  const out = new Map<string, TableInfo>();
  for (const sec of layout.sections) {
    if (sec.kind !== 'TABLES' || !sec.tables) continue;
    for (const t of sec.tables) {
      const key = tableKeyOf({ sectionKey: sec.key, rowLabel: t.label });
      out.set(key, { key, label: `${sec.name} · Table ${t.label}`, labelMy: `${sec.nameMy || sec.name} · စားပွဲ ${t.label}`, places: t.places });
    }
  }
  return out;
}
