/**
 * The whole-table rule, pure part. A table is a row of real seats in a TABLES section: (sectionKey, rowLabel), its
 * key "<section>:<label>". A place whose current ticket type has unit TABLE belongs to a table sold whole: a set of
 * seats being claimed, held, released, sold, voided or returned must hold all places of that table or none.
 * table-rule.ts applies it inside a transaction.
 */
export const tableKeyOf = (s: { sectionKey: string; rowLabel: string }) => `${s.sectionKey}:${s.rowLabel}`;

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
