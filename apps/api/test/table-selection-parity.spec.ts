import { readFileSync } from 'fs';
import { join } from 'path';
import { expandSeats, type Layout } from '../../web/app/lib/seat-layout';
import { selectionMapOf, toggleWholeTable, tidyWholeTables, type Unit } from '../../web/app/lib/table-selection';
import { wholeTableViolations, type UnitSeat } from '../src/modules/seating/tables';

const dir = join(__dirname, '../src/modules/seating/__fixtures__');
const file = 'table-selection.cases.json';
type Case = {
  name: string;
  layout?: Layout;
  units: Record<string, 'TABLE' | 'SEAT'>;
  selected: string[];
  unavailable?: string[];
  tap?: string;
  /** false: the case is outside what the server allows (a table with two ticket types) */
  server?: boolean;
  expect?: string[];
  tidy?: boolean;
  expectKept?: string[];
  expectLost?: string[];
};
const doc = JSON.parse(readFileSync(join(dir, file), 'utf8')) as { layout: string; cases: Case[] };
const baseLayout = JSON.parse(readFileSync(join(dir, doc.layout), 'utf8')) as Layout;
const sorted = (s: Iterable<string>) => [...s].sort();

const prepared = (c: Case) => {
  const layout = c.layout ?? baseLayout;
  const seats = expandSeats(layout);
  const unitOf = (k: string): Unit => {
    const s = seats.find((x) => x.seatKey === k);
    return c.units[k] ?? (s?.tableKey ? c.units[s.tableKey] : undefined) ?? null;
  };
  return { layout, seats, unitOf, map: selectionMapOf(layout, unitOf) };
};

describe('whole-table selection cases', () => {
  it('the cases file and the apps copy are identical', () => {
    const a = readFileSync(join(dir, file));
    const b = readFileSync(join(__dirname, '../../../mobile/packages/ui/test/fixtures', file));
    expect(b.equals(a)).toBe(true);
  });

  it('covers taps and tidies', () => {
    expect(doc.cases.filter((c) => c.tap).length).toBeGreaterThanOrEqual(10);
    expect(doc.cases.filter((c) => c.tidy).length).toBeGreaterThanOrEqual(4);
  });

  it.each(doc.cases.map((c) => [c.name, c] as const))('portal: %s', (_n, c) => {
    const { map } = prepared(c);
    if (c.tidy) {
      const un = new Set(c.unavailable ?? []);
      const r = tidyWholeTables(map, c.selected, (k) => !un.has(k));
      expect(sorted(r.kept)).toEqual(sorted(c.expectKept ?? []));
      expect(sorted(r.lost)).toEqual(sorted(c.expectLost ?? []));
    } else {
      expect(sorted(toggleWholeTable(map, new Set(c.selected), c.tap!))).toEqual(sorted(c.expect ?? []));
    }
  });

  it.each(doc.cases.filter((c) => !c.tidy && c.server !== false).map((c) => [c.name, c] as const))('server: %s never splits a whole table', (_n, c) => {
    const { seats, unitOf } = prepared(c);
    const tableSeats: UnitSeat[] = seats
      .filter((s) => s.tableKey)
      .map((s) => {
        const i = s.tableKey!.indexOf(':');
        return { seatKey: s.seatKey, sectionKey: s.tableKey!.slice(0, i), rowLabel: s.tableKey!.slice(i + 1), unit: unitOf(s.seatKey) };
      });
    expect(wholeTableViolations(c.expect ?? [], tableSeats)).toEqual([]);
  });
});
