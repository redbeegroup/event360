import { tableKeyOf, UnitSeat, wholeTableViolations } from './tables';

/** A table of `n` places sold as `unit` ("<section>:<label>:<n>" keys, as expandSeats makes them). */
const table = (section: string, label: string, n: number, unit: UnitSeat['unit']): UnitSeat[] =>
  Array.from({ length: n }, (_, i) => ({ seatKey: `${section}:${label}:${i + 1}`, sectionKey: section, rowLabel: label, unit }));
const keys = (seats: UnitSeat[]) => seats.map((s) => s.seatKey);

describe('tableKeyOf', () => {
  it('is "<section>:<label>"', () => {
    expect(tableKeyOf({ sectionKey: 'T', rowLabel: '12' })).toBe('T:12');
  });
});

describe('wholeTableViolations', () => {
  const t12 = table('T', '12', 10, 'TABLE');
  const t11 = table('T', '11', 4, 'TABLE');
  const va = table('V', 'A', 6, 'SEAT');

  it('none: no table place in the keys', () => {
    expect(wholeTableViolations(['S:1:1', 'S:1:2'], [...t12, ...t11])).toEqual([]);
    expect(wholeTableViolations([], t12)).toEqual([]);
  });

  it('whole: every place of the table', () => {
    expect(wholeTableViolations(keys(t12), t12)).toEqual([]);
    expect(wholeTableViolations([...keys(t11), ...keys(t12), 'S:1:1'], [...t12, ...t11])).toEqual([]);
  });

  it('partial: names the table and the places left out', () => {
    expect(wholeTableViolations(['T:12:1', 'T:12:2', 'T:12:3'], t12)).toEqual([
      { table: 'T:12', missing: ['T:12:4', 'T:12:5', 'T:12:6', 'T:12:7', 'T:12:8', 'T:12:9', 'T:12:10'] },
    ]);
  });

  it('two tables: each partial one is named, in table order', () => {
    const out = wholeTableViolations([...keys(t12).slice(1), 'T:11:1'], [...t12, ...t11]);
    expect(out).toEqual([
      { table: 'T:11', missing: ['T:11:2', 'T:11:3', 'T:11:4'] },
      { table: 'T:12', missing: ['T:12:1'] },
    ]);
    // one whole, one partial: only the partial one
    expect(wholeTableViolations([...keys(t11), 'T:12:5'], [...t12, ...t11]).map((v) => v.table)).toEqual(['T:12']);
  });

  it('by-the-seat tables (and places with no type) are ignored', () => {
    expect(wholeTableViolations(['V:A:1'], va)).toEqual([]);
    expect(wholeTableViolations(['V:A:1', 'T:12:1'], [...va, ...t12]).map((v) => v.table)).toEqual(['T:12']);
    expect(wholeTableViolations(['W:1:1'], table('W', '1', 4, null))).toEqual([]);
  });
});
