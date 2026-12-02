import { readFileSync } from 'fs';
import { join } from 'path';
import {
  expandSeats,
  expandTables,
  tablePlaceOffsets,
  validateLayout,
  SEAT_SPACING,
  TABLE_PLACE_GAP,
  Layout,
} from './layout';

const seats = (n: number) => Array.from({ length: n }, (_, i) => ({ n: i + 1 }));
const base = (over: Partial<Layout['sections'][0]> = {}): Layout => ({
  width: 1000,
  height: 800,
  sections: [
    {
      key: 'A',
      name: 'Stalls',
      kind: 'SEATED',
      x: 100,
      y: 100,
      rows: [
        { label: '1', seats: seats(3) },
        { label: '2', seats: seats(3) },
      ],
      ...over,
    },
  ],
});

describe('expandSeats', () => {
  it('expands 1 section x 2 rows x 3 seats', () => {
    const out = expandSeats(base());
    expect(out).toHaveLength(6);
    expect(out[0].seatKey).toBe('A:1:1');
    expect(out[5].seatKey).toBe('A:2:3');
    expect(out[0].label).toBe('Stalls · Row 1 · Seat 1');
    expect(out[0].labelMy).toBe('Stalls · အတန်း 1 · ခုံ 1');
    expect(out[0].seatLabel).toBe('1');
  });

  it('uses nameMy and explicit seat label when given', () => {
    const l = base({ nameMy: 'ရှေ့ခန်း', rows: [{ label: 'B', seats: [{ n: 1, label: '12' }] }] });
    const [s] = expandSeats(l);
    expect(s.seatKey).toBe('A:B:12');
    expect(s.labelMy).toBe('ရှေ့ခန်း · အတန်း B · ခုံ 12');
  });

  it('an empty nameMy falls back to the English name', () => {
    expect(expandSeats(base({ nameMy: '' }))[0].labelMy).toBe('Stalls · အတန်း 1 · ခုံ 1');
  });

  it('gapBefore shifts x by gap * SEAT_SPACING', () => {
    const l = base({ rows: [{ label: '1', seats: [{ n: 1 }, { n: 2, gapBefore: 2 }, { n: 3 }] }] });
    const out = expandSeats(l);
    expect(out[1].x - out[0].x).toBe(3 * SEAT_SPACING);
    expect(out[2].x - out[1].x).toBe(SEAT_SPACING);
  });

  it('curve moves end seats down relative to the centre', () => {
    const l = base({ curve: 0.5, rows: [{ label: '1', seats: seats(9) }] });
    const out = expandSeats(l);
    expect(out[0].y).toBeGreaterThan(out[4].y);
    expect(out[8].y).toBeGreaterThan(out[4].y);
  });

  it('curve sag is curve * halfWidth at the row ends', () => {
    const l = base({ curve: 0.5, rows: [{ label: '1', seats: seats(10) }] });
    const out = expandSeats(l);
    const halfWidth = (9 * SEAT_SPACING) / 2;
    const sag = out[0].y - out[4].y;
    expect(Math.abs(sag - 0.5 * halfWidth)).toBeLessThan(1);
    expect(out[9].y).toBeCloseTo(out[0].y, 5);
  });

  it('row y advances by SEAT_SPACING', () => {
    const out = expandSeats(base());
    expect(out[3].y - out[0].y).toBe(SEAT_SPACING);
    expect(out[0].x).toBe(100);
  });

  it('applies dx/dy overrides and rotation about the section origin', () => {
    const l = base({ rotation: 90, rows: [{ label: '1', seats: [{ n: 1 }, { n: 2 }] }] });
    const out = expandSeats(l);
    expect(out[1].x).toBeCloseTo(100, 5);
    expect(out[1].y).toBeCloseTo(100 + SEAT_SPACING, 5);
    const d = expandSeats(base({ rows: [{ label: '1', seats: [{ n: 1, dx: 5, dy: 7 }] }] }))[0];
    expect(d.x).toBe(105);
    expect(d.y).toBe(107);
  });

  it('carries attrs', () => {
    const l = base({ rows: [{ label: '1', seats: [{ n: 1, attrs: ['WHEELCHAIR'] }, { n: 2 }] }] });
    const out = expandSeats(l);
    expect(out[0].attrs).toEqual(['WHEELCHAIR']);
    expect(out[1].attrs).toEqual([]);
  });

  it('STANDING sections add no seats', () => {
    const l = base();
    l.sections.push({ key: 'P', name: 'Pit', kind: 'STANDING', x: 0, y: 0, capacity: 300 });
    expect(expandSeats(l)).toHaveLength(6);
  });
});

describe('theatre fixture', () => {
  const raw = JSON.parse(readFileSync(join(__dirname, '__fixtures__', 'theatre.json'), 'utf8'));
  it('validates and expands to 1,200 unique seats', () => {
    const v = validateLayout(raw);
    expect(v.ok).toBe(true);
    if (!v.ok) return;
    const out = expandSeats(v.layout);
    expect(out).toHaveLength(1200);
    expect(new Set(out.map((s) => s.seatKey)).size).toBe(1200);
  });
});

describe('validateLayout', () => {
  const problems = (l: unknown) => {
    const v = validateLayout(l);
    return v.ok ? [] : v.problems;
  };

  it('accepts a valid layout', () => {
    expect(validateLayout(base()).ok).toBe(true);
  });

  it('reports duplicate section keys', () => {
    const l = base();
    l.sections.push({ ...l.sections[0] });
    expect(problems(l).join('\n')).toMatch(/duplicate section key/i);
  });

  it('reports duplicate seat labels in a row', () => {
    const l = base({ rows: [{ label: '1', seats: [{ n: 1 }, { n: 1 }] }] });
    expect(problems(l).join('\n')).toMatch(/duplicate seat label/i);
  });

  it('reports an empty row', () => {
    const l = base({ rows: [{ label: '1', seats: [] }] });
    expect(problems(l).join('\n')).toMatch(/empty row/i);
  });

  it('reports a STANDING section without capacity', () => {
    const l = base();
    l.sections.push({ key: 'P', name: 'Pit', kind: 'STANDING', x: 0, y: 0 });
    expect(problems(l).join('\n')).toMatch(/capacity/i);
  });

  it('reports non-object input and a seated section without rows', () => {
    expect(problems(null).length).toBeGreaterThan(0);
    expect(problems(base({ rows: undefined })).join('\n')).toMatch(/rows/i);
  });

  it('rejects wrongly typed optional fields, one problem per field', () => {
    const bad = (v: unknown) => v as never;
    const seatRow = (seat: object) => [{ label: '1', seats: [{ n: 1, ...seat }] }];
    const cases: [unknown, RegExp][] = [
      [base({ curve: bad('0.5') }), /curve must be a number/],
      [base({ rotation: bad('90') }), /rotation must be a number/],
      [base({ w: bad('1') }), /w must be a number/],
      [base({ h: bad('1') }), /h must be a number/],
      [base({ nameMy: bad(5) }), /nameMy must be a string/],
      [base({ rows: seatRow({ dx: 'a' }) }), /dx and dy must be numbers/],
      [base({ rows: seatRow({ dy: 'a' }) }), /dx and dy must be numbers/],
      [{ ...base(), stage: { x: 0, y: 0, w: 1, h: 1, label: 3 } }, /Stage label must be a string/],
    ];
    for (const [c, re] of cases) {
      const p = problems(c);
      expect(p).toHaveLength(1);
      expect(p[0]).toMatch(re);
    }
  });

  it('accepts null-valued optional fields and treats them as absent', () => {
    const nul = null as never;
    const l = {
      ...base({
        nameMy: nul,
        rotation: nul,
        curve: nul,
        w: nul,
        h: nul,
        rows: [{ label: '1', seats: [{ n: 1, label: nul, gapBefore: nul, attrs: nul, dx: nul, dy: nul }, { n: 2 }] }],
      }),
      stage: { x: 0, y: 0, w: 1, h: 1, label: nul },
    };
    const v = validateLayout(l);
    expect(v.ok).toBe(true);
    if (!v.ok) return;
    const out = expandSeats(v.layout);
    expect(out[0].seatKey).toBe('A:1:1');
    expect(out[0].labelMy).toBe('Stalls · အတန်း 1 · ခုံ 1');
    expect(out[0].x).toBe(100);
    expect(out[1].x - out[0].x).toBe(SEAT_SPACING);
    expect(out[0].attrs).toEqual([]);
    expect(JSON.stringify(v.layout)).not.toContain('null');
  });
});

const fixture = (name: string): Layout => {
  const r = validateLayout(JSON.parse(readFileSync(join(__dirname, '__fixtures__', name), 'utf8')));
  if (!r.ok) throw new Error(r.problems.join('; '));
  return r.layout;
};

describe('table sections', () => {
  const ballroom = fixture('ballroom.json');
  const all = expandSeats(ballroom);
  const find = (k: string) => all.find((s) => s.seatKey === k)!;

  it('theatre expands exactly as before', () => {
    const snap = JSON.parse(readFileSync(join(__dirname, '__fixtures__', 'theatre.expanded.json'), 'utf8'));
    const theatre = fixture('theatre.json');
    expect(JSON.parse(JSON.stringify(expandSeats(theatre)))).toEqual(snap.seats);
    expect(expandTables(theatre)).toEqual(snap.tables);
    expect(JSON.stringify(expandSeats(theatre))).not.toContain('tableKey');
  });

  it('row seats keep their index; table places come after', () => {
    expect(all).toHaveLength(145);
    expect(all[0].seatKey).toBe('S:1:1');
    expect(all[19].seatKey).toBe('S:2:10');
    expect(all[20].seatKey).toBe('T:1:1');
    expect(all[144].seatKey).toBe('V:B:5');
    expect(all.slice(0, 20).some((s) => 'tableKey' in s)).toBe(false);
  });

  it('labels a table place in English and Myanmar', () => {
    const s = find('T:12:3');
    expect(s.label).toBe('Ballroom · Table 12 · Seat 3');
    expect(s.labelMy).toBe('ခန်းမ · စားပွဲ 12 · ခုံ 3');
    expect(s.tableKey).toBe('T:12');
    expect(s.rowLabel).toBe('12');
    expect(s.seatLabel).toBe('3');
  });

  it('round 10: place 1 above the centre, places evenly on the circle', () => {
    const off = tablePlaceOffsets({ shape: 'ROUND', places: 10 });
    const R = Math.max(24, 240 / (2 * Math.PI));
    expect(off).toHaveLength(10);
    expect(off[0].dx).toBeCloseTo(0, 9);
    expect(off[0].dy).toBeCloseTo(-R, 9);
    expect(off[1].dx).toBeGreaterThan(0); // clockwise
    const chord = 2 * R * Math.sin(Math.PI / 10);
    for (let i = 0; i < 10; i++) {
      const a = off[i];
      const b = off[(i + 1) % 10];
      expect(Math.abs(Math.hypot(a.dx - b.dx, a.dy - b.dy) - chord)).toBeLessThan(1e-9);
      expect(Math.abs(Math.hypot(a.dx, a.dy) - R)).toBeLessThan(1e-9);
    }
    expect(tablePlaceOffsets({ shape: 'ROUND', places: 2 })[0].dy).toBeCloseTo(-24, 9);
  });

  it('rect 5: 3 along the top left to right, 2 along the bottom right to left', () => {
    const off = tablePlaceOffsets({ shape: 'RECT', places: 5 });
    const edge = 12 + TABLE_PLACE_GAP;
    expect(off.map((o) => o.dy)).toEqual([-edge, -edge, -edge, edge, edge]);
    expect(off.slice(0, 3).map((o) => o.dx)).toEqual([-24, 0, 24]);
    expect(off.slice(3).map((o) => o.dx)).toEqual([12, -12]);
  });

  it('table attrs reach every place', () => {
    const a = all.filter((s) => s.tableKey === 'V:A');
    expect(a).toHaveLength(6);
    for (const s of a) expect(s.attrs).toEqual(['WHEELCHAIR']);
    expect(all.filter((s) => s.tableKey === 'V:B').every((s) => s.attrs.length === 0)).toBe(true);
  });

  it('rotates places by the table then by the section', () => {
    // V:B is unrotated in a section rotated 90 degrees: its centre (0,130) maps to (-130,0) from the origin.
    const sec = ballroom.sections.find((s) => s.key === 'V')!;
    const o = expandTables(ballroom).find((t) => t.key === 'V:B')!;
    expect(o.cx).toBeCloseTo(sec.x - 130, 9);
    expect(o.cy).toBeCloseTo(sec.y, 9);
    expect(o.rotation).toBe(90);
    const p1 = find('V:B:1'); // first top place: dx -24, dy -26 -> rotated 90: (26, -24)
    expect(p1.x).toBeCloseTo(o.cx + 26, 9);
    expect(p1.y).toBeCloseTo(o.cy - 24, 9);
  });

  it('expandTables gives 14 outlines in layout order with the decided sizes', () => {
    const t = expandTables(ballroom);
    expect(t).toHaveLength(14);
    expect(t.map((x) => x.key)).toEqual([
      ...Array.from({ length: 12 }, (_, i) => `T:${i + 1}`),
      'V:A',
      'V:B',
    ]);
    const r10 = t[0];
    const radius = Math.max(24, 240 / (2 * Math.PI)) - 14;
    expect(r10).toMatchObject({ sectionKey: 'T', label: '1', shape: 'ROUND', places: 10, rotation: 0 });
    expect(r10.w).toBeCloseTo(2 * radius, 9);
    expect(r10.h).toBeCloseTo(2 * radius, 9);
    expect(r10.cx).toBe(100);
    expect(r10.cy).toBe(220);
    expect(t[10]).toMatchObject({ key: 'T:11', shape: 'RECT', w: 48, h: 24, places: 4 });
    expect(t[12]).toMatchObject({ key: 'V:A', w: 72, h: 24, rotation: 105, places: 6 });
    expect(t[13]).toMatchObject({ key: 'V:B', w: 72, h: 24, places: 5 });
  });

  it('expandTables is empty without table sections', () => {
    expect(expandTables(base())).toEqual([]);
  });
});

describe('validateLayout, tables', () => {
  const withTables = (tables: unknown, extra: Record<string, unknown> = {}) => ({
    width: 1000,
    height: 800,
    sections: [{ key: 'T', name: 'Hall', kind: 'TABLES', x: 0, y: 0, tables, ...extra }],
  });
  const t = (over: Record<string, unknown> = {}) => ({ label: '1', shape: 'ROUND', places: 8, x: 0, y: 0, ...over });
  const problems = (l: unknown) => {
    const r = validateLayout(l);
    return r.ok ? [] : r.problems;
  };

  it('accepts the ballroom', () => {
    expect(validateLayout(JSON.parse(readFileSync(join(__dirname, '__fixtures__', 'ballroom.json'), 'utf8'))).ok).toBe(true);
  });
  it('accepts 2 and 24 places', () => {
    expect(validateLayout(withTables([t({ places: 2 }), t({ label: '2', places: 24, x: 300 })])).ok).toBe(true);
  });
  it.each([[1], [25], [3.5]])('refuses %p places', (places) => {
    expect(problems(withTables([t({ places })]))).toHaveLength(1);
  });
  it('refuses a duplicate table label', () => {
    expect(problems(withTables([t(), t({ x: 300 })]))).toHaveLength(1);
  });
  it('refuses ":" in a label', () => {
    expect(problems(withTables([t({ label: 'A:1' })]))).toHaveLength(1);
  });
  it('refuses an unknown shape', () => {
    expect(problems(withTables([t({ shape: 'OVAL' })]))).toHaveLength(1);
  });
  it('refuses two overlapping tables', () => {
    expect(problems(withTables([t(), t({ label: '2', x: 40 })]))).toHaveLength(1);
  });
  it('allows tables just clear of each other', () => {
    expect(validateLayout(withTables([t(), t({ label: '2', x: 100 })])).ok).toBe(true);
  });
  it('refuses a TABLES section without tables', () => {
    expect(problems(withTables(undefined))).toHaveLength(1);
    expect(problems(withTables([]))).toHaveLength(1);
  });
  it('refuses invalid table attrs and non-numeric position', () => {
    expect(problems(withTables([t({ attrs: ['NOPE'] })]))).toHaveLength(1);
    expect(problems(withTables([t({ x: 'a' })]))).toHaveLength(1);
  });
  it('keeps the old kind message for unknown kinds', () => {
    expect(problems({ ...withTables([t()]), sections: [{ key: 'T', name: 'H', kind: 'X', x: 0, y: 0 }] })).toHaveLength(1);
  });
});

describe('EventSeatsService.labelFor', () => {
  // eslint-disable-next-line @typescript-eslint/no-var-requires
  const { EventSeatsService } = require('./event-seats.service');
  const svc = Object.create(EventSeatsService.prototype);
  const ballroom = fixture('ballroom.json');
  it('builds table place labels like expandSeats', () => {
    const seat = expandSeats(ballroom).find((s) => s.seatKey === 'T:12:3')!;
    expect(svc.labelFor(seat, ballroom)).toEqual({ label: seat.label, labelMy: seat.labelMy });
  });
  it('keeps row labels for seated sections', () => {
    const seat = expandSeats(ballroom).find((s) => s.seatKey === 'S:2:10')!;
    expect(svc.labelFor(seat, ballroom)).toEqual({ label: seat.label, labelMy: seat.labelMy });
  });
});
