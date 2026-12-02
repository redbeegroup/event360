import type { SeatState } from './best-available';
import type { TableOutline } from './layout';
import { bestTables, groupSeatLines, tableKeyOf, UnitSeat, wholeTableViolations } from './tables';

/** A table of `n` places sold as `unit` ("<section>:<label>:<n>" keys, as expandSeats makes them). */
const table = (section: string, label: string, n: number, unit: UnitSeat['unit']): UnitSeat[] =>
  Array.from({ length: n }, (_, i) => ({ seatKey: `${section}:${label}:${i + 1}`, sectionKey: section, rowLabel: label, unit }));
const keys = (seats: { seatKey: string }[]) => seats.map((s) => s.seatKey);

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

describe('groupSeatLines', () => {
  const typed = (seats: UnitSeat[], ticketTypeId: string) => seats.map((s) => ({ ...s, ticketTypeId }));
  it('one line per table type: quantity = tables, seatKeys = every place', () => {
    const t12 = typed(table('T', '12', 10, 'TABLE'), 'x');
    const t5 = typed(table('T', '5', 10, 'TABLE'), 'x');
    const rows = typed(table('S', '1', 2, 'SEAT'), 'r');
    const lines = groupSeatLines([...rows, ...t12, ...t5]);
    expect(lines).toEqual([
      { ticketTypeId: 'r', quantity: 2, seatKeys: ['S:1:1', 'S:1:2'], wholeTable: false },
      { ticketTypeId: 'x', quantity: 2, seatKeys: [...keys(t12), ...keys(t5)], wholeTable: true },
    ]);
  });
  it('a by-the-seat table counts places', () => {
    const va = typed(table('V', 'A', 6, 'SEAT'), 'y');
    expect(groupSeatLines(va.slice(0, 5))).toEqual([{ ticketTypeId: 'y', quantity: 5, seatKeys: keys(va).slice(0, 5), wholeTable: false }]);
  });
  it('none: no lines', () => expect(groupSeatLines([])).toEqual([]));
});

describe('bestTables', () => {
  const outline = (key: string, cx: number, cy: number, places: number): TableOutline => ({ key, sectionKey: key.split(':')[0], label: key.split(':')[1], shape: 'ROUND', cx, cy, w: 40, h: 40, rotation: 0, places });
  const placesOf = (o: TableOutline, type: string | null, status = 'AVAILABLE'): SeatState[] =>
    Array.from({ length: o.places }, (_, i) => ({
      seatKey: `${o.key}:${i + 1}`, sectionKey: o.sectionKey, rowLabel: o.label, seatLabel: String(i + 1), label: '', labelMy: '', x: o.cx, y: o.cy, attrs: [], tableKey: o.key, status, ticketTypeId: type,
    }));
  const near = outline('T:2', 100, 100, 4);
  const far = outline('T:1', 100, 400, 4);
  const mid = outline('T:10', 100, 200, 4);
  const stage = { x: 100, y: 0 };

  it('whole free tables, nearest the stage first', () => {
    const states = [...placesOf(far, 'x'), ...placesOf(near, 'x'), ...placesOf(mid, 'x')];
    expect(bestTables(states, [far, near, mid], stage, 'x', 2)).toEqual([...keys(placesOf(near, 'x')), ...keys(placesOf(mid, 'x'))]);
  });
  it('a table with one place taken, or of another type, is skipped', () => {
    const nearStates = placesOf(near, 'x');
    nearStates[2].status = 'SOLD';
    const states = [...placesOf(far, 'x'), ...nearStates, ...placesOf(mid, 'y')];
    expect(bestTables(states, [far, near, mid], stage, 'x', 1)).toEqual(keys(placesOf(far, 'x')));
    expect(bestTables(states, [far, near, mid], stage, 'x', 2)).toBeNull();
  });
  it('ties go by label order', () => {
    const a = outline('T:10', 50, 100, 2);
    const b = outline('T:9', 150, 100, 2);
    expect(bestTables([...placesOf(a, 'x'), ...placesOf(b, 'x')], [a, b], stage, 'x', 1)).toEqual(['T:9:1', 'T:9:2']);
  });
  it('quantity below one: null', () => expect(bestTables(placesOf(near, 'x'), [near], stage, 'x', 0)).toBeNull());
  it('never more tables than fit 48 places: five 12-place tables asked, four offered', () => {
    const big = Array.from({ length: 6 }, (_, i) => outline(`T:${i + 1}`, 100, 100 + i * 100, 12));
    const states = big.flatMap((o) => placesOf(o, 'x'));
    const out = bestTables(states, big, stage, 'x', 5)!;
    expect(out).toHaveLength(48);
    expect(new Set(out.map((k) => k.split(':').slice(0, 2).join(':')))).toEqual(new Set(['T:1', 'T:2', 'T:3', 'T:4']));
    // exactly four free: the cap of four is met, so they are offered
    expect(bestTables(states.slice(0, 48), big, stage, 'x', 5)).toHaveLength(48);
    // fewer free tables than asked (and under the cap): null, as before
    expect(bestTables(states.slice(0, 24), big, stage, 'x', 3)).toBeNull();
  });
});
