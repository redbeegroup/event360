import { readFileSync } from 'fs';
import { join } from 'path';
import * as api from '../src/modules/seating/layout';
import * as web from '../../web/app/lib/seat-layout';
import { canUndoMove, moveTable, onlyOverlaps, overlapParts, overlappingTables, tablePosition, undoMove } from '../../web/app/lib/table-drag';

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

  it('an overlap is still seen when a table label contains a double quote', () => {
    const l = ballroom();
    const t1 = web.expandTables(l).find((t) => t.key === 'T:1')!;
    const labelled = JSON.parse(JSON.stringify(l));
    labelled.sections.find((s: any) => s.key === 'T').tables.find((t: any) => t.label === '1').label = 'A"1';
    expect(web.validateLayout(labelled).ok).toBe(true);
    const onto = moveTable(labelled, 'T:2', { x: t1.cx + 5, y: t1.cy });
    const problems = problemsOf(onto);
    expect(problems).toEqual(['Section "T": tables "A"1" and "2" overlap']);
    expect(onlyOverlaps(problems)).toBe(true);
    expect([...overlappingTables(problems, onto)].sort()).toEqual(['T:2', 'T:A"1']);
    // a section key with quotes and a label that imitates the message text
    const odd = JSON.parse(JSON.stringify(labelled));
    odd.sections.find((s: any) => s.key === 'T').tables.find((t: any) => t.label === '2').label = 'x" and "y';
    const onto2 = moveTable(odd, 'T:x" and "y', { x: t1.cx + 5, y: t1.cy });
    const p2 = problemsOf(onto2);
    expect(onlyOverlaps(p2)).toBe(true);
    expect([...overlappingTables(p2, onto2)].sort()).toEqual(['T:A"1', 'T:x" and "y']);
    // other problems are still not overlaps
    expect(onlyOverlaps([...problems, 'Layout width and height must be numbers'])).toBe(false);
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

  it('a move that is not finite changes nothing', () => {
    const l = ballroom();
    const copy = JSON.parse(JSON.stringify(l));
    for (const to of [{ x: NaN, y: 10 }, { x: 10, y: Infinity }, { x: -Infinity, y: NaN }]) {
      const r = moveTable(l, 'T:1', to);
      expect(r).toEqual(copy);
      expect(JSON.stringify(r)).not.toContain('null');
    }
    const bad = { ...l, width: NaN };
    expect(moveTable(bad, 'T:1', { x: 10, y: 10 })).toEqual(bad);
  });

  describe('undo only applies to the last drag while nothing else changed', () => {
    const dragged = () => {
      const l = ballroom();
      const from = tablePosition(l, 'T:3')!;
      const moved = moveTable(l, 'T:3', { x: 700, y: 800 });
      return { moved, last: { tableKey: 'T:3', ...from, after: JSON.stringify(moved) } };
    };
    it('is available right after the drag', () => {
      const { moved, last } = dragged();
      expect(canUndoMove(moved, last)).toBe(true);
    });
    it('drag, then type a position: disabled', () => {
      const { moved, last } = dragged();
      const typed = JSON.parse(JSON.stringify(moved));
      typed.sections.find((s: any) => s.key === 'T').tables.find((t: any) => t.label === '3').x += 5;
      expect(canUndoMove(typed, last)).toBe(false);
    });
    it('drag, remove the table, add one with the same label: disabled', () => {
      const { moved, last } = dragged();
      const e = JSON.parse(JSON.stringify(moved));
      const sec = e.sections.find((s: any) => s.key === 'T');
      const old = sec.tables.find((t: any) => t.label === '3');
      sec.tables = sec.tables.filter((t: any) => t.label !== '3');
      expect(canUndoMove(e, last)).toBe(false);
      sec.tables.push({ label: '3', shape: 'ROUND', places: 4, x: old.x, y: old.y });
      expect(canUndoMove(e, last)).toBe(false);
    });
    it('drag, rotate the section: disabled', () => {
      const { moved, last } = dragged();
      const r = JSON.parse(JSON.stringify(moved));
      r.sections.find((s: any) => s.key === 'T').rotation = 30;
      expect(canUndoMove(r, last)).toBe(false);
    });
  });
});

describe('overlap problem parts (for showing the problem in the portal language)', () => {
  it('names the section and the two tables, whatever characters labels hold', () => {
    const l = ballroom();
    const t1 = web.expandTables(l).find((t) => t.key === 'T:1')!;
    const onto = moveTable(l, 'T:2', { x: t1.cx + 5, y: t1.cy });
    const ps = problemsOf(onto);
    expect(ps).toEqual(['Section "T": tables "1" and "2" overlap']);
    expect(overlapParts(ps[0], onto)).toEqual({ section: 'T', a: '1', b: '2' });
    const odd = JSON.parse(JSON.stringify(l));
    odd.sections.find((s: any) => s.key === 'T').tables.find((t: any) => t.label === '1').label = 'A" and "B';
    const onto2 = moveTable(odd, 'T:2', { x: t1.cx + 5, y: t1.cy });
    const p2 = problemsOf(onto2);
    expect(overlapParts(p2[0], onto2)).toEqual({ section: 'T', a: 'A" and "B', b: '2' });
  });
  it('is null for other problems', () => {
    expect(overlapParts('Layout width and height must be numbers', ballroom())).toBeNull();
    expect(overlapParts('Section "Z": tables "1" and "2" overlap', ballroom())).toBeNull();
  });
});
