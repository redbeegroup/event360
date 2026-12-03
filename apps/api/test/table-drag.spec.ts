import { readFileSync } from 'fs';
import { join } from 'path';
import * as api from '../src/modules/seating/layout';
import * as web from '../../web/app/lib/seat-layout';
import { moveTable, onlyOverlaps, overlappingTables, tablePosition, undoMove } from '../../web/app/lib/table-drag';

const ballroom = () => JSON.parse(readFileSync(join(__dirname, '../src/modules/seating/__fixtures__/ballroom.json'), 'utf8'));
const problemsOf = (l: unknown) => {
  const r = web.validateLayout(l);
  return r.ok ? [] : r.problems;
};

describe('dragging a table (maths)', () => {
  it('a saved map is unchanged until a table is dragged', () => {
    const l = ballroom();
    const copy = JSON.parse(JSON.stringify(l));
    const moved = moveTable(l, 'T:1', { x: 300, y: 400 });
    expect(l).toEqual(copy); // input not mutated
    expect(moved).not.toBe(l);
    expect(web.validateLayout(l).ok).toBe(true);
    expect(api.validateLayout(l).ok).toBe(true);
  });

  it('a dropped table is whole numbers and inside the canvas', () => {
    const l = ballroom();
    const a = moveTable(l, 'T:1', { x: 123.4, y: 456.6 });
    const ta = a.sections.find((s) => s.key === 'T')!.tables!.find((t) => t.label === '1')!;
    expect(Number.isInteger(ta.x)).toBe(true);
    expect(Number.isInteger(ta.y)).toBe(true);
    for (const to of [{ x: -500, y: 99999 }, { x: 99999, y: -500 }]) {
      const b = moveTable(l, 'T:1', to);
      const seats = web.expandSeats(b).filter((s) => s.tableKey === 'T:1');
      expect(seats.length).toBeGreaterThan(0);
      for (const s of seats) {
        expect(s.x).toBeGreaterThanOrEqual(0);
        expect(s.x).toBeLessThanOrEqual(l.width);
        expect(s.y).toBeGreaterThanOrEqual(0);
        expect(s.y).toBeLessThanOrEqual(l.height);
      }
    }
  });

  it('a rotated section moves under the pointer', () => {
    const l = ballroom();
    for (const P of [{ x: 900, y: 400 }, { x: 1000, y: 650.5 }]) {
      const moved = moveTable(l, 'V:A', P);
      const c = api.expandTables(moved).find((t) => t.key === 'V:A')!;
      expect(Math.abs(c.cx - P.x)).toBeLessThan(1);
      expect(Math.abs(c.cy - P.y)).toBeLessThan(1);
    }
  });

  it('an overlap is marked and refused by both validators', () => {
    const l = ballroom();
    const t1 = web.expandTables(l).find((t) => t.key === 'T:1')!;
    const onto = moveTable(l, 'T:2', { x: t1.cx + 5, y: t1.cy });
    const w = web.validateLayout(onto);
    const a = api.validateLayout(onto);
    expect(w.ok).toBe(false);
    expect(a.ok).toBe(false);
    const problems = problemsOf(onto);
    expect(onlyOverlaps(problems)).toBe(true);
    expect([...overlappingTables(problems)].sort()).toEqual(['T:1', 'T:2']);
    const back = moveTable(onto, 'T:2', { x: t1.cx + 110, y: t1.cy });
    expect(web.validateLayout(back).ok).toBe(true);
    expect(api.validateLayout(back).ok).toBe(true);
    expect(onlyOverlaps(['Layout width and height must be numbers'])).toBe(false);
    expect(onlyOverlaps([])).toBe(false);
  });

  it('undo restores the table to where it was before the move, in one step', () => {
    const l = ballroom();
    const before = tablePosition(l, 'T:3')!;
    expect(before).toEqual({ x: 280, y: 60 });
    const moved = moveTable(l, 'T:3', { x: 700, y: 800 });
    expect(tablePosition(moved, 'T:3')).not.toEqual(before);
    const undone = undoMove(moved, { tableKey: 'T:3', ...before });
    expect(undone).toEqual(l);
    expect(undoMove(l, { tableKey: 'T:99', x: 1, y: 1 })).toEqual(l); // table gone: nothing happens
  });
});
