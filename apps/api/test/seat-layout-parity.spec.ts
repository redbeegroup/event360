import { readFileSync } from 'fs';
import { join } from 'path';
import * as api from '../src/modules/seating/layout';
import * as webCopy from '../../web/app/lib/seat-layout';
import * as siteCopy from '../../site/app/lib/seat-layout';

const fx = (n: string) => JSON.parse(readFileSync(join(__dirname, '../src/modules/seating/__fixtures__', n), 'utf8'));

describe.each([
  ['portal', webCopy],
  ['public site', siteCopy],
])('%s seat-layout copy', (_name, web) => {
  it.each([
    ['ballroom.json', 'ballroom.expanded.json'],
    ['theatre.json', 'theatre.expanded.json'],
  ])('layout matches the API on both fixtures (%s)', (layoutFile, expandedFile) => {
    const layout = fx(layoutFile);
    const ref = fx(expandedFile);
    const seats = web.expandSeats(layout);
    expect(seats).toHaveLength(ref.seats.length);
    seats.forEach((s, i) => {
      const r = ref.seats[i];
      expect(s.seatKey).toBe(r.seatKey);
      expect(s.label).toBe(r.label);
      expect(s.labelMy).toBe(r.labelMy);
      expect(s.tableKey).toBe(r.tableKey);
      expect(s.attrs).toEqual(r.attrs);
      expect(Math.abs(s.x - r.x)).toBeLessThan(1e-9);
      expect(Math.abs(s.y - r.y)).toBeLessThan(1e-9);
    });
    const tables = web.expandTables(layout);
    const refTables = ref.tables ?? [];
    expect(tables).toHaveLength(refTables.length);
    tables.forEach((t, i) => {
      const { cx, cy, w, h, ...rest } = t;
      const { cx: rcx, cy: rcy, w: rw, h: rh, ...rrest } = refTables[i];
      expect(rest).toEqual(rrest);
      for (const [a, b] of [[cx, rcx], [cy, rcy], [w, rw], [h, rh]]) expect(Math.abs(a - b)).toBeLessThan(1e-9);
    });
    expect(tables).toEqual(api.expandTables(layout));
  });

  it('validateLayout gives the same problems as the API for bad table layouts', () => {
    const withTables = (tables: unknown, extra: Record<string, unknown> = {}) => ({
      width: 1000,
      height: 800,
      sections: [{ key: 'T', name: 'Hall', kind: 'TABLES', x: 0, y: 0, tables, ...extra }],
    });
    const t = (over: Record<string, unknown> = {}) => ({ label: '1', shape: 'ROUND', places: 8, x: 0, y: 0, ...over });
    const bad = [
      withTables([t({ places: 1 })]),
      withTables([t({ places: 25 })]),
      withTables([t({ places: 3.5 })]),
      withTables([t(), t({ x: 300 })]),
      withTables([t({ label: 'A:1' })]),
      withTables([t({ shape: 'OVAL' })]),
      withTables([t(), t({ label: '2', x: 40 })]),
      withTables(undefined),
      withTables([]),
      withTables([t({ attrs: ['NOPE'] })]),
      withTables([t({ x: 'a' })]),
      { ...withTables([t()]), sections: [{ key: 'T', name: 'H', kind: 'X', x: 0, y: 0 }] },
    ];
    for (const l of bad) {
      const a = api.validateLayout(l);
      const w = web.validateLayout(l);
      expect(a.ok).toBe(false);
      expect(w).toEqual(a);
    }
    for (const f of ['ballroom.json', 'theatre.json']) {
      expect(web.validateLayout(fx(f)).ok).toBe(true);
    }
  });
});

describe('fixture copies', () => {
  it.each(['theatre.json', 'ballroom.json', 'ballroom.expanded.json', 'table-selection.cases.json'])('Flutter ui fixture copy of %s is byte-identical', (n) => {
    const src = readFileSync(join(__dirname, '../src/modules/seating/__fixtures__', n));
    const copy = readFileSync(join(__dirname, '../../../mobile/packages/ui/test/fixtures', n));
    expect(copy.equals(src)).toBe(true);
  });
});
