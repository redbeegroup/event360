/**
 * The whole-table selection rule of the seats page, pure. The same rule is in the two apps; all three run the cases
 * in apps/api/src/modules/seating/__fixtures__/table-selection.cases.json.
 *
 * A place whose ticket type is priced per table ('TABLE') acts on every place of its table; any other place acts
 * alone. A tap on a group adds all of it unless all of it is selected already, then removes all of it. Whether a
 * place may be selected at all (sold, held ...) is not part of the rule: the screen decides that.
 */
import { expandSeats, type Layout } from './seat-layout';

export type Unit = 'SEAT' | 'TABLE' | null;

export interface SelectionMap {
  tableOf(seatKey: string): string | undefined;
  placesOf(tableKey: string): string[];
  unitOf(seatKey: string): Unit;
}

export function selectionMapOf(layout: Layout, unitOf: (seatKey: string) => Unit): SelectionMap {
  const tableOf = new Map<string, string>();
  const places = new Map<string, string[]>();
  for (const s of expandSeats(layout)) {
    if (!s.tableKey) continue;
    tableOf.set(s.seatKey, s.tableKey);
    const list = places.get(s.tableKey);
    if (list) list.push(s.seatKey);
    else places.set(s.tableKey, [s.seatKey]);
  }
  return { tableOf: (k) => tableOf.get(k), placesOf: (t) => places.get(t) ?? [], unitOf };
}

/** The places a tap on `seatKey` acts on: its whole table when its own type is priced per table, else itself. */
export function wholeTableGroup(m: SelectionMap, seatKey: string): string[] {
  const tk = m.tableOf(seatKey);
  return tk && m.unitOf(seatKey) === 'TABLE' ? m.placesOf(tk) : [seatKey];
}

export function toggleWholeTable(m: SelectionMap, selected: ReadonlySet<string>, seatKey: string): Set<string> {
  const out = new Set(selected);
  const group = wholeTableGroup(m, seatKey);
  if (group.every((k) => out.has(k))) group.forEach((k) => out.delete(k));
  else group.forEach((k) => out.add(k));
  return out;
}

/**
 * A selection after ticket types or availability changed: a place of a table now priced per table grows to its whole
 * table, and a whole table stays only while every place of it is available (else every selected place of it is lost).
 * Other places stay while available.
 */
export function tidyWholeTables(
  m: SelectionMap,
  selected: Iterable<string>,
  available: (seatKey: string) => boolean,
): { kept: Set<string>; lost: Set<string> } {
  const kept = new Set<string>();
  const lost = new Set<string>();
  for (const k of selected) {
    const group = wholeTableGroup(m, k);
    if (group.every(available)) group.forEach((p) => kept.add(p));
    else lost.add(k);
  }
  // a place lost with its group is lost for every selected member, even one that was listed before the bad place
  for (const k of lost) kept.delete(k);
  return { kept, lost };
}
