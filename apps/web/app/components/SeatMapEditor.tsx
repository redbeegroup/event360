'use client';

import { useEffect, useMemo, useRef, useState, useTransition } from 'react';
import type { FormState } from '../actions';
import { expandSeats, SEAT_SPACING, TABLE_MAX_PLACES, TABLE_MIN_PLACES, TABLE_PLACE_GAP, validateLayout, type Layout, type LayoutRow, type LayoutSection, type LayoutTable, type SeatAttr, type TableShape } from '../lib/seat-layout';
import { canUndoMove, moveTable, onlyOverlaps, overlapParts, overlappingTables, tablePosition, undoMove } from '../lib/table-drag';
import { SeatMapView } from './SeatMapView';

type Labels = Record<string, string>;

export interface SeatMapEditorProps {
  initial: Layout;
  /** Saves the layout as the draft. */
  onSave: (layout: Layout) => Promise<FormState>;
  /** Imports a layout through the API's import endpoint (also saves it as the draft). */
  onImport?: (layout: Layout) => Promise<FormState>;
  /** Publishes the saved draft. */
  onPublish?: () => Promise<FormState>;
  labels: Labels;
  lang?: 'en' | 'my';
}

const clone = <T,>(v: T): T => JSON.parse(JSON.stringify(v));
const rowLabelFor = (i: number) => (i < 26 ? String.fromCharCode(65 + i) : String(i + 1));
const numOr = (v: string, d?: number) => (v.trim() === '' || !Number.isFinite(Number(v)) ? d : Number(v));

/** Builds rows of seats for the "add seated section" form. */
function buildRows(rows: number, perRow: number, start: number, dir: 'LTR' | 'RTL', parity: 'ALL' | 'ODD' | 'EVEN'): LayoutRow[] {
  const step = parity === 'ALL' ? 1 : 2;
  let base = start;
  if (parity === 'ODD' && base % 2 === 0) base += 1;
  if (parity === 'EVEN' && base % 2 !== 0) base += 1;
  return Array.from({ length: rows }, (_, r) => ({
    label: rowLabelFor(r),
    seats: Array.from({ length: perRow }, (_, i) => ({ n: base + step * (dir === 'LTR' ? i : perRow - 1 - i) })),
  }));
}

/**
 * An input that keeps what is typed until it loses focus or Enter is pressed, so it can be cleared and retyped
 * ("10" to "12" never passes through a one-place table). An empty entry is dropped and the old value comes back.
 */
function BufferedInput({ value, onCommit, type = 'text', label, min, max, width }: { value: string | number; onCommit: (v: string) => void; type?: 'text' | 'number'; label: string; min?: number; max?: number; width?: number }) {
  // Numbers show at most two decimals (an old map may hold 583.1971863420)
  const shown = typeof value === 'number' ? String(Math.round(value * 100) / 100) : String(value);
  const [text, setText] = useState(shown);
  const [focused, setFocused] = useState(false);
  useEffect(() => {
    if (!focused) setText(shown);
  }, [shown, focused]);
  const commit = () => {
    if (text.trim() !== '' && text !== shown) onCommit(text);
    else setText(shown);
  };
  return (
    <input
      type={type}
      aria-label={label}
      min={min}
      max={max}
      style={width ? { width } : undefined}
      value={text}
      onFocus={() => setFocused(true)}
      onChange={(e) => setText(e.target.value)}
      onBlur={() => {
        commit();
        setFocused(false);
      }}
      onKeyDown={(e) => {
        if (e.key === 'Enter') {
          e.preventDefault();
          commit();
        }
      }}
    />
  );
}

/** How far a table and its places reach from its centre. Mirrors tableReach in seat-layout (not exported there; +9 margin). */
function reachOf(shape: TableShape, places: number): number {
  if (shape === 'ROUND') return Math.max(SEAT_SPACING, (places * SEAT_SPACING) / (2 * Math.PI)) + 9;
  return Math.hypot((Math.ceil(places / 2) * SEAT_SPACING) / 2, SEAT_SPACING / 2 + TABLE_PLACE_GAP) + 9;
}

/**
 * Lays `count` tables out as a grid, `columns` per row, labelled start, start+1, ...
 * Spacing is twice the largest reach plus 24, so no two tables of the grid overlap. Positions are relative to the
 * section origin; the first table sits one reach in from it.
 */
export function buildTables(count: number, places: number, shape: TableShape, start: number, columns: number): LayoutTable[] {
  const n = Math.max(0, Math.floor(count));
  const cols = Math.max(1, Math.floor(columns));
  const p = Math.min(TABLE_MAX_PLACES, Math.max(TABLE_MIN_PLACES, Math.floor(places)));
  const reach = reachOf(shape, p);
  const pitch = 2 * reach + 24;
  return Array.from({ length: n }, (_, i) => ({
    label: String(start + i),
    shape,
    places: p,
    x: Math.round(reach + (i % cols) * pitch),
    y: Math.round(reach + Math.floor(i / cols) * pitch),
  }));
}

/** Index of the seat after which a gap sits (0 = none). */
const gapIndexes = (row: LayoutRow) => row.seats.flatMap((s, idx) => (idx > 0 && (s.gapBefore ?? 0) > 0 ? [idx] : []));
const gapAfterOf = (row: LayoutRow) => gapIndexes(row)[0] ?? 0;

export function SeatMapEditor({ initial, onSave, onImport, onPublish, labels: L, lang }: SeatMapEditorProps) {
  const [layout, setLayout] = useState<Layout>(() => clone(initial));
  const [activeKey, setActiveKey] = useState<string | null>(initial.sections[0]?.key ?? null);
  const [selected, setSelected] = useState<Set<string>>(new Set());
  const [json, setJson] = useState('');
  const [result, setResult] = useState<FormState | null>(null);
  const [dirty, setDirty] = useState(false);
  const [fitSignal, setFitSignal] = useState(0);
  const [pending, start] = useTransition();

  // new seated section form
  const [ns, setNs] = useState({ key: '', name: '', rows: '5', perRow: '10', start: '1', dir: 'LTR', parity: 'ALL' });
  // new standing section form
  const [nt, setNt] = useState({ key: '', name: '', capacity: '200', w: '300', h: '120' });
  // new tables section form
  const [nb, setNb] = useState({ key: '', name: '', nameMy: '', count: '12', places: '10', shape: 'ROUND', start: '1', columns: '4' });
  const [picked, setPicked] = useState<{ sec: string; label: string } | null>(null);
  useEffect(() => {
    setPicked((p) => (p && p.sec !== activeKey ? null : p));
  }, [activeKey]);

  const check = useMemo(() => validateLayout(layout), [layout]);
  const lastValid = useRef<Layout | null>(null);
  if (check.ok) lastValid.current = check.layout;
  const problems = check.ok ? [] : check.problems;
  // While the only problems are overlapping tables the map can still be drawn: the preview shows the layout as it is
  // being changed (e.g. mid-drag) with the overlapping tables marked red; any other problem keeps the last valid map.
  const liveOverlap = !check.ok && onlyOverlaps(problems);
  const previewLayout = check.ok || liveOverlap ? layout : lastValid.current;
  const tableMarks = useMemo(() => {
    const marks: Record<string, { stroke: string }> = {};
    if (liveOverlap) for (const k of overlappingTables(problems, layout)) marks[k] = { stroke: '#d92d20' };
    return marks;
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [check]);
  // The real total for the layout as it stands: overlapping tables do not change how many places there are. With any
  // other problem the layout cannot be counted, so no total is shown (never a wrong 0).
  const seatCount = useMemo(() => (check.ok ? expandSeats(check.layout).length : liveOverlap ? expandSeats(layout).length : null), [check]);
  // Problem text for display: overlaps are shown as a sentence in the portal language; other problems stay as they are.
  const shown = (p: string) => {
    const o = overlapParts(p, layout);
    return o && L.tbOverlapProblem ? L.tbOverlapProblem.replace('{section}', o.section).replace('{a}', o.a).replace('{b}', o.b) : p;
  };
  const active = layout.sections.find((s) => s.key === activeKey) ?? null;
  const pickedLabel = picked && picked.sec === active?.key ? picked.label : null;
  // Problems that name the section being edited, and which of its tables they point at
  const sectionProblems = active ? problems.filter((p) => p.startsWith(`Section "${active.key}"`)) : [];
  const badTables = new Set<string>();
  const badIndexes = new Set<number>();
  for (const p of sectionProblems) {
    for (const m of p.matchAll(/tables? "([^"]*)"(?: and "([^"]*)")?/g)) {
      badTables.add(m[1]);
      if (m[2]) badTables.add(m[2]);
    }
    const n = p.match(/table #(\d+)/);
    if (n) badIndexes.add(Number(n[1]) - 1);
  }

  // Dragging a table in the preview: where it started (for Cancel) and the table moved last (for "Undo move")
  const layoutRef = useRef(layout);
  layoutRef.current = layout;
  const dragFrom = useRef<{ tableKey: string; x: number; y: number; wasDirty: boolean } | null>(null);
  // Pointer moves arrive faster than the map can be redrawn: keep the latest one and apply it once per frame
  const pendingMove = useRef<{ tableKey: string; p: { x: number; y: number } } | null>(null);
  const frame = useRef(0);
  const dirtyRef = useRef(dirty);
  dirtyRef.current = dirty;
  useEffect(() => () => { if (frame.current) cancelAnimationFrame(frame.current); }, []);
  // True while a table is being dragged. Nothing above the map may change height meanwhile (the map would move under
  // the pointer), so the problem list is shown over the map until the table is dropped.
  const [dragging, setDragging] = useState(false);
  const [lastMove, setLastMove] = useState<{ tableKey: string; x: number; y: number; after: string } | null>(null);
  const onTableDrag = (tableKey: string, p: { x: number; y: number }, phase: 'move' | 'end' | 'cancel') => {
    if (!dragFrom.current || dragFrom.current.tableKey !== tableKey) {
      const at = tablePosition(layoutRef.current, tableKey);
      if (!at) return;
      dragFrom.current = { tableKey, ...at, wasDirty: dirtyRef.current };
    }
    const from = dragFrom.current;
    if (phase === 'move') {
      pendingMove.current = { tableKey, p };
      setDragging(true);
      if (!frame.current) {
        frame.current = requestAnimationFrame(() => {
          frame.current = 0;
          const m = pendingMove.current;
          pendingMove.current = null;
          if (!m) return;
          setLayout((prev) => moveTable(prev, m.tableKey, m.p));
          setDirty(true);
        });
      }
      return;
    }
    if (frame.current) cancelAnimationFrame(frame.current);
    frame.current = 0;
    pendingMove.current = null;
    dragFrom.current = null;
    setDragging(false);
    setResult(null);
    if (phase === 'cancel') {
      setLayout((prev) => undoMove(prev, from));
      setDirty(from.wasDirty);
      return;
    }
    const final = moveTable(layoutRef.current, tableKey, p);
    const at = tablePosition(final, tableKey)!;
    setLayout(final);
    if (at.x !== from.x || at.y !== from.y) {
      setDirty(true);
      setLastMove({ tableKey, x: from.x, y: from.y, after: JSON.stringify(final) });
    } else setDirty(from.wasDirty);
  };
  const undoLastMove = () => {
    if (!lastMove) return;
    setLayout((prev) => undoMove(prev, lastMove));
    setLastMove(null);
    setDirty(true);
    setResult(null);
  };
  // "Undo move" applies to the last drag only while nothing else has changed the map since
  const canUndo = useMemo(() => !!lastMove && !dragging && canUndoMove(layout, lastMove), [lastMove, layout, dragging]);

  const edit = (fn: (l: Layout) => void) => {
    setLayout((prev) => {
      const next = clone(prev);
      fn(next);
      return next;
    });
    setDirty(true);
    setResult(null);
  };
  const editSection = (key: string, fn: (s: LayoutSection) => void) =>
    edit((l) => {
      const s = l.sections.find((x) => x.key === key);
      if (s) fn(s);
    });

  const sectionHeight = (s: LayoutSection) =>
    s.kind === 'STANDING' ? (s.h ?? 100) : s.kind === 'TABLES' ? (s.tables ?? []).reduce((m, t) => Math.max(m, t.y + Math.ceil(reachOf(t.shape, t.places))), 0) : (s.rows?.length ?? 0) * 24;
  const nextY = () => Math.ceil(layout.sections.reduce((m, s) => Math.max(m, s.y + sectionHeight(s)), 140)) + 60;
  const uniqueKey = (wanted: string) => {
    let k = wanted.trim().replace(/:/g, '') || `S${layout.sections.length + 1}`;
    const taken = new Set(layout.sections.map((s) => s.key));
    let i = 2;
    const base = k;
    while (taken.has(k)) k = `${base}${i++}`;
    return k;
  };

  const addSeated = () => {
    const key = uniqueKey(ns.key);
    const rows = buildRows(Math.max(1, numOr(ns.rows, 1)!), Math.max(1, numOr(ns.perRow, 1)!), numOr(ns.start, 1)!, ns.dir as 'LTR' | 'RTL', ns.parity as 'ALL' | 'ODD' | 'EVEN');
    edit((l) => {
      l.sections.push({ key, name: ns.name.trim() || key, kind: 'SEATED', x: 120, y: nextY(), rows });
    });
    setActiveKey(key);
    setFitSignal((n) => n + 1);
  };
  const addStanding = () => {
    const key = uniqueKey(nt.key);
    edit((l) => {
      l.sections.push({ key, name: nt.name.trim() || key, kind: 'STANDING', x: 120, y: nextY(), capacity: Math.max(1, numOr(nt.capacity, 1)!), w: numOr(nt.w, 300), h: numOr(nt.h, 120) });
    });
    setActiveKey(key);
  };
  const isInt = (v: string) => v.trim() !== '' && Number.isInteger(Number(v));
  const nbError = !isInt(nb.count) || Number(nb.count) < 1 || Number(nb.count) > 200 ? L.tbErrCount
    : !isInt(nb.places) || Number(nb.places) < TABLE_MIN_PLACES || Number(nb.places) > TABLE_MAX_PLACES ? L.tbErrPlaces
    : !isInt(nb.columns) || Number(nb.columns) < 1 || Number(nb.columns) > 50 ? L.tbErrColumns
    : !isInt(nb.start) || Number(nb.start) < 0 ? L.tbErrStart
    : null;
  const nbOffCanvas = (() => {
    if (nbError) return false;
    const ts = buildTables(Number(nb.count), Number(nb.places), nb.shape as TableShape, Number(nb.start), Number(nb.columns));
    const reach = reachOf(nb.shape as TableShape, Number(nb.places));
    return 120 + Math.max(...ts.map((t) => t.x)) + reach > layout.width || nextY() + Math.max(...ts.map((t) => t.y)) + reach > layout.height;
  })();
  const addTables = () => {
    if (nbError) return;
    const key = uniqueKey(nb.key);
    const tables = buildTables(numOr(nb.count, 1)!, numOr(nb.places, 10)!, nb.shape as TableShape, numOr(nb.start, 1)!, numOr(nb.columns, 1)!);
    edit((l) => {
      const sec: LayoutSection = { key, name: nb.name.trim() || key, kind: 'TABLES', x: 120, y: nextY(), tables };
      if (nb.nameMy.trim()) sec.nameMy = nb.nameMy.trim();
      l.sections.push(sec);
    });
    setActiveKey(key);
    setPicked(null);
    setFitSignal((n) => n + 1);
  };
  const editTable = (sec: string, ti: number, fn: (t: LayoutTable) => void) =>
    editSection(sec, (s) => {
      if (s.tables?.[ti]) fn(s.tables[ti]);
    });
  const removeTable = (sec: string, ti: number) => {
    editSection(sec, (s) => {
      s.tables?.splice(ti, 1);
    });
    setPicked(null);
  };
  const removeSection = (key: string) => {
    edit((l) => {
      l.sections = l.sections.filter((s) => s.key !== key);
    });
    setActiveKey(null);
  };

  const pickTable = (secKey: string, label: string) => {
    setActiveKey(secKey);
    setPicked({ sec: secKey, label });
  };
  const setSectionKey = (oldKey: string, newKey: string) => {
    editSection(oldKey, (s) => {
      s.key = newKey;
    });
    setActiveKey(newKey);
    setSelected(new Set());
  };

  // ---- seat-level editing ----
  const toggleSeat = (k: string) =>
    setSelected((prev) => {
      const n = new Set(prev);
      if (n.has(k)) n.delete(k);
      else n.add(k);
      return n;
    });
  const seatKeyOf = (secKey: string, row: LayoutRow, s: { n: number; label?: string }) => `${secKey}:${row.label}:${s.label ?? s.n}`;
  const eachSelectedSeat = (l: Layout, fn: (seat: LayoutRow['seats'][number], row: LayoutRow, sec: LayoutSection) => void) => {
    for (const sec of l.sections) for (const row of sec.rows ?? []) for (const seat of row.seats) if (selected.has(seatKeyOf(sec.key, row, seat))) fn(seat, row, sec);
  };
  const removeSelected = () => {
    edit((l) => {
      for (const sec of l.sections) {
        if (!sec.rows) continue;
        for (const row of sec.rows) row.seats = row.seats.filter((s) => !selected.has(seatKeyOf(sec.key, row, s)));
        sec.rows = sec.rows.filter((r) => r.seats.length > 0);
      }
    });
    setSelected(new Set());
  };
  const mark = (attr: SeatAttr) =>
    edit((l) =>
      eachSelectedSeat(l, (seat) => {
        const set = new Set(seat.attrs ?? []);
        set.add(attr);
        seat.attrs = [...set];
      }),
    );
  const clearMarks = () =>
    edit((l) =>
      eachSelectedSeat(l, (seat) => {
        delete seat.attrs;
      }),
    );

  // ---- row editing ----
  const setRowSeatCount = (sec: string, ri: number, count: number) =>
    editSection(sec, (s) => {
      const row = s.rows![ri];
      const c = Math.max(1, count);
      while (row.seats.length > c) row.seats.pop();
      const used = new Set(row.seats.map((x) => x.label ?? String(x.n)));
      while (row.seats.length < c) {
        const len = row.seats.length;
        const last = row.seats[len - 1]?.n ?? 0;
        // Step from the last two seats (RTL rows descend, odd/even rows step by 2); default +1.
        let step = len >= 2 ? last - row.seats[len - 2].n : 1;
        if (!step) step = 1;
        let n = last + step;
        while (n < 1 || used.has(String(n))) n = n < 1 ? Math.max(...row.seats.map((x) => x.n), 0) + 1 : n + (step > 0 ? step : 1);
        used.add(String(n));
        row.seats.push({ n });
      }
    });
  const setRowGap = (sec: string, ri: number, after: number) =>
    editSection(sec, (s) => {
      const row = s.rows![ri];
      const old = gapIndexes(row)[0];
      const width = old != null ? row.seats[old].gapBefore || 1 : 1;
      if (old != null) delete row.seats[old].gapBefore;
      if (after > 0 && after < row.seats.length) row.seats[after].gapBefore = width;
    });
  const setRowLabel = (sec: string, ri: number, label: string) =>
    editSection(sec, (s) => {
      s.rows![ri].label = label;
    });

  // ---- server calls ----
  const run = (fn: () => Promise<FormState>, after?: (r: FormState) => void) =>
    start(async () => {
      const r = await fn();
      setResult(r);
      if (!r.error && !r.problems?.length) {
        setDirty(false);
        after?.(r);
      }
    });
  const save = () => run(() => onSave(layout));
  const publish = () => {
    if (!onPublish || !window.confirm(L.smPublishConfirm)) return;
    run(async () => {
      const s = await onSave(layout);
      if (s.error || s.problems?.length) return s;
      return onPublish();
    });
  };
  const doExport = () => setJson(JSON.stringify(layout, null, 2));
  const doImport = () => {
    let parsed: unknown;
    try {
      parsed = JSON.parse(json);
    } catch {
      setResult({ error: L.smInvalidJson });
      return;
    }
    const v = validateLayout(parsed);
    if (!v.ok) {
      setResult({ error: L.smInvalidLayout, problems: v.problems });
      return;
    }
    setLayout(v.layout);
    setLastMove(null);
    setActiveKey(v.layout.sections[0]?.key ?? null);
    setSelected(new Set());
    setDirty(true);
    run(() => (onImport ?? onSave)(v.layout), () => setResult({ ok: 'imported' }));
  };

  const okText: Record<string, string> = { saved: L.smSaved, published: L.smPublishedOk, imported: L.smImported };

  return (
    <div className="seat-editor">
      <div className="seat-editor-side">
        <div className="card">
          <h3 style={{ marginTop: 0 }}>{L.smSections}</h3>
          {layout.sections.length === 0 && <p className="muted">{L.smNoSections}</p>}
          <div className="col" style={{ display: 'grid', gap: 6 }}>
            {layout.sections.map((s) => (
              <button key={s.key} type="button" className={s.key === activeKey ? '' : 'secondary'} onClick={() => setActiveKey(s.key)} style={{ textAlign: 'left', justifyContent: 'flex-start' }}>
                {s.key} · {s.name} {s.kind === 'STANDING' ? `(${L.smStanding})` : s.kind === 'TABLES' ? `(${L.tbTables})` : ''}
              </button>
            ))}
          </div>
        </div>

        <details className="card">
          <summary>{L.smAddSeated}</summary>
          <div className="grid" style={{ gridTemplateColumns: '1fr 1fr' }}>
            <div className="field"><label>{L.smKey}</label><input value={ns.key} onChange={(e) => setNs({ ...ns, key: e.target.value })} /></div>
            <div className="field"><label>{L.smSectionName}</label><input value={ns.name} onChange={(e) => setNs({ ...ns, name: e.target.value })} /></div>
            <div className="field"><label>{L.smRows}</label><input type="number" min={1} value={ns.rows} onChange={(e) => setNs({ ...ns, rows: e.target.value })} /></div>
            <div className="field"><label>{L.smSeatsPerRow}</label><input type="number" min={1} value={ns.perRow} onChange={(e) => setNs({ ...ns, perRow: e.target.value })} /></div>
            <div className="field"><label>{L.smStartNumber}</label><input type="number" value={ns.start} onChange={(e) => setNs({ ...ns, start: e.target.value })} /></div>
            <div className="field">
              <label>{L.smDirection}</label>
              <select value={ns.dir} onChange={(e) => setNs({ ...ns, dir: e.target.value })}>
                <option value="LTR">{L.smLtr}</option>
                <option value="RTL">{L.smRtl}</option>
              </select>
            </div>
            <div className="field">
              <label>{L.smNumbering}</label>
              <select value={ns.parity} onChange={(e) => setNs({ ...ns, parity: e.target.value })}>
                <option value="ALL">{L.smAll}</option>
                <option value="ODD">{L.smOdd}</option>
                <option value="EVEN">{L.smEven}</option>
              </select>
            </div>
          </div>
          <button type="button" onClick={addSeated}>{L.smAdd}</button>
        </details>

        <details className="card">
          <summary>{L.smAddStanding}</summary>
          <div className="grid" style={{ gridTemplateColumns: '1fr 1fr' }}>
            <div className="field"><label>{L.smKey}</label><input value={nt.key} onChange={(e) => setNt({ ...nt, key: e.target.value })} /></div>
            <div className="field"><label>{L.smSectionName}</label><input value={nt.name} onChange={(e) => setNt({ ...nt, name: e.target.value })} /></div>
            <div className="field"><label>{L.smCapacity}</label><input type="number" min={1} value={nt.capacity} onChange={(e) => setNt({ ...nt, capacity: e.target.value })} /></div>
            <div className="field"><label>{L.smWidth}</label><input type="number" value={nt.w} onChange={(e) => setNt({ ...nt, w: e.target.value })} /></div>
            <div className="field"><label>{L.smHeight}</label><input type="number" value={nt.h} onChange={(e) => setNt({ ...nt, h: e.target.value })} /></div>
          </div>
          <button type="button" onClick={addStanding}>{L.smAdd}</button>
        </details>

        <details className="card">
          <summary>{L.tbAddTables}</summary>
          <div className="grid" style={{ gridTemplateColumns: '1fr 1fr' }}>
            <div className="field"><label>{L.smKey}</label><input value={nb.key} onChange={(e) => setNb({ ...nb, key: e.target.value })} /></div>
            <div className="field"><label>{L.smSectionName}</label><input value={nb.name} onChange={(e) => setNb({ ...nb, name: e.target.value })} /></div>
            <div className="field"><label>{L.smSectionNameMy}</label><input value={nb.nameMy} onChange={(e) => setNb({ ...nb, nameMy: e.target.value })} /></div>
            <div className="field"><label>{L.tbCount}</label><input type="number" min={1} value={nb.count} onChange={(e) => setNb({ ...nb, count: e.target.value })} /></div>
            <div className="field"><label>{L.tbPlacesEach}</label><input type="number" min={TABLE_MIN_PLACES} max={TABLE_MAX_PLACES} value={nb.places} onChange={(e) => setNb({ ...nb, places: e.target.value })} /></div>
            <div className="field">
              <label>{L.tbShape}</label>
              <select value={nb.shape} onChange={(e) => setNb({ ...nb, shape: e.target.value })}>
                <option value="ROUND">{L.tbRound}</option>
                <option value="RECT">{L.tbRect}</option>
              </select>
            </div>
            <div className="field"><label>{L.tbNumberFrom}</label><input type="number" value={nb.start} onChange={(e) => setNb({ ...nb, start: e.target.value })} /></div>
            <div className="field"><label>{L.tbColumns}</label><input type="number" min={1} value={nb.columns} onChange={(e) => setNb({ ...nb, columns: e.target.value })} /></div>
          </div>
          {nbError && <div className="error" data-testid="add-tables-error">{nbError}</div>}
          {!nbError && nbOffCanvas && <div className="muted" data-testid="add-tables-warn" style={{ color: '#b45309' }}>{L.tbOffCanvas}</div>}
          <button type="button" onClick={addTables} disabled={!!nbError}>{L.smAdd}</button>
        </details>

        <details className="card">
          <summary>{L.smCanvas} / {L.smStage}</summary>
          <div className="grid" style={{ gridTemplateColumns: '1fr 1fr' }}>
            <div className="field"><label>{L.smWidth}</label><input type="number" value={layout.width} onChange={(e) => edit((l) => { l.width = Math.max(1, numOr(e.target.value, 1)!); })} /></div>
            <div className="field"><label>{L.smHeight}</label><input type="number" value={layout.height} onChange={(e) => edit((l) => { l.height = Math.max(1, numOr(e.target.value, 1)!); })} /></div>
            {!layout.stage && (
              <div className="field"><button type="button" className="secondary" onClick={() => edit((l) => { l.stage = { x: Math.round(l.width / 2 - 280), y: 40, w: 560, h: 60 }; })}>{L.smAddStage}</button></div>
            )}
            {layout.stage && (
              <>
                {(['x', 'y', 'w', 'h'] as const).map((f) => (
                  <div className="field" key={f}>
                    <label>{L.smStage} {f}</label>
                    <input type="number" value={layout.stage![f]} onChange={(e) => edit((l) => { l.stage![f] = numOr(e.target.value, 0)!; })} />
                  </div>
                ))}
                <div className="field"><label>{L.smStageLabel}</label><input value={layout.stage.label ?? ''} onChange={(e) => edit((l) => { l.stage!.label = e.target.value; })} /></div>
              </>
            )}
          </div>
        </details>

        {active && (
          <div className="card">
            <h3 style={{ marginTop: 0 }}>{L.smEditSection}: {active.key}</h3>
            <div className="grid" style={{ gridTemplateColumns: '1fr 1fr' }}>
              <div className="field"><label>{L.smKey}</label><input value={active.key} onChange={(e) => setSectionKey(active.key, e.target.value)} /></div>
              <div className="field"><label>{L.smSectionName}</label><input value={active.name} onChange={(e) => editSection(active.key, (s) => { s.name = e.target.value; })} /></div>
              <div className="field"><label>{L.smSectionNameMy}</label><input value={active.nameMy ?? ''} onChange={(e) => editSection(active.key, (s) => { s.nameMy = e.target.value || undefined; })} /></div>
              <div className="field"><label>X</label><input type="number" value={Math.round(active.x * 100) / 100} onChange={(e) => editSection(active.key, (s) => { s.x = numOr(e.target.value, 0)!; })} /></div>
              <div className="field"><label>Y</label><input type="number" value={Math.round(active.y * 100) / 100} onChange={(e) => editSection(active.key, (s) => { s.y = numOr(e.target.value, 0)!; })} /></div>
              <div className="field"><label>{L.smRotation}</label><input type="number" value={active.rotation ?? 0} onChange={(e) => editSection(active.key, (s) => { s.rotation = numOr(e.target.value, 0); })} /></div>
              {active.kind === 'SEATED' ? (
                <div className="field"><label>{L.smCurve}</label><input type="number" step="0.01" value={active.curve ?? 0} onChange={(e) => editSection(active.key, (s) => { s.curve = numOr(e.target.value, 0); })} /></div>
              ) : active.kind === 'TABLES' ? null : (
                <>
                  <div className="field"><label>{L.smCapacity}</label><input type="number" min={1} value={active.capacity ?? 0} onChange={(e) => editSection(active.key, (s) => { s.capacity = numOr(e.target.value, 0); })} /></div>
                  <div className="field"><label>{L.smWidth}</label><input type="number" value={active.w ?? 0} onChange={(e) => editSection(active.key, (s) => { s.w = numOr(e.target.value, 0); })} /></div>
                  <div className="field"><label>{L.smHeight}</label><input type="number" value={active.h ?? 0} onChange={(e) => editSection(active.key, (s) => { s.h = numOr(e.target.value, 0); })} /></div>
                </>
              )}
            </div>
            {active.kind === 'SEATED' && (
              <div className="table-card">
                <table>
                  <thead><tr><th>{L.smRowLabel}</th><th>{L.smSeatCount}</th><th>{L.smGapAfter}</th></tr></thead>
                  <tbody>
                    {(active.rows ?? []).map((row, ri) => (
                      <tr key={ri}>
                        <td><input style={{ width: 70 }} value={row.label} onChange={(e) => setRowLabel(active.key, ri, e.target.value)} /></td>
                        <td><input style={{ width: 70 }} type="number" min={1} value={row.seats.length} onChange={(e) => setRowSeatCount(active.key, ri, numOr(e.target.value, 1)!)} /></td>
                        <td><input style={{ width: 70 }} type="number" min={0} value={gapAfterOf(row)} disabled={gapIndexes(row).length > 1} title={gapIndexes(row).length > 1 ? L.smMultiGapHint : undefined} onChange={(e) => setRowGap(active.key, ri, numOr(e.target.value, 0)!)} />
                          {gapIndexes(row).length > 1 && <div className="muted" style={{ fontSize: 12 }}>{L.smMultiGapHint}</div>}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
            {active.kind === 'TABLES' && (
              <div data-testid="table-list" style={{ display: 'grid', gap: 8, marginTop: 8 }}>
                {sectionProblems.length > 0 && (
                  <div className="error" data-testid="table-problems">
                    <strong>{L.smProblems}</strong>
                    <ul className="fine-list">{sectionProblems.map((p) => <li key={p}>{shown(p)}</li>)}</ul>
                  </div>
                )}
                {(active.tables ?? []).map((t, ti) => {
                  const bad = badTables.has(t.label) || badIndexes.has(ti);
                  const num = (label: string, value: number, set: (x: LayoutTable, v: number) => void, extra?: { min?: number; max?: number }) => (
                    <div className="field" style={{ margin: 0 }}>
                      <label>{label}</label>
                      <BufferedInput type="number" label={label} value={value} {...extra} onCommit={(v) => { const n = Number(v); if (Number.isFinite(n)) editTable(active.key, ti, (x) => set(x, n)); }} />
                    </div>
                  );
                  return (
                    <div key={ti} data-table={t.label} data-bad={bad ? 'true' : undefined} style={{ border: bad ? '2px solid #c0392b' : '1px solid #ddd9ec', borderRadius: 8, padding: 8, background: t.label === pickedLabel ? 'rgba(108,43,217,0.12)' : undefined }}>
                      <div className="grid" style={{ gridTemplateColumns: 'repeat(3, 1fr)', gap: 6 }}>
                        <div className="field" style={{ margin: 0 }}>
                          <label>{L.tbTableLabel}</label>
                          <BufferedInput label={L.tbTableLabel} value={t.label} onCommit={(v) => { editTable(active.key, ti, (x) => { x.label = v; }); setPicked({ sec: active.key, label: v }); }} />
                        </div>
                        {num(L.tbPlaces, t.places, (x, v) => { x.places = v; }, { min: TABLE_MIN_PLACES, max: TABLE_MAX_PLACES })}
                        {num(L.tbX, t.x, (x, v) => { x.x = v; })}
                        {num(L.tbY, t.y, (x, v) => { x.y = v; })}
                        {num(L.smRotation, t.rotation ?? 0, (x, v) => { x.rotation = v; })}
                      </div>
                      <button type="button" className="secondary" style={{ marginTop: 6 }} onClick={() => removeTable(active.key, ti)}>{L.tbRemoveTable}</button>
                    </div>
                  );
                })}
              </div>
            )}
            <button type="button" className="danger" style={{ marginTop: 8 }} onClick={() => removeSection(active.key)}>{L.smRemoveSection}</button>
          </div>
        )}
      </div>

      <div className="seat-editor-main">
        <div className="card">
          <div className="row" style={{ justifyContent: 'space-between', minHeight: 30 }}>
            {seatCount !== null ? <strong data-testid="seat-total">{L.smSeatTotal}: {seatCount.toLocaleString('en')}</strong> : <span />}
            {dirty && <span className="badge PENDING">{L.smUnsaved}</span>}
          </div>
          {result?.error && <div className="error">{result.error}</div>}
          {result?.problems?.length ? (
            <div className="error"><ul className="fine-list">{result.problems.map((p) => <li key={p}>{p}</li>)}</ul></div>
          ) : null}
          {result?.ok && <div className="ok">{okText[result.ok] ?? result.ok}</div>}
          <div className="row" style={{ margin: '8px 0' }}>
            <button type="button" className="btn-gold" onClick={save} disabled={pending || problems.length > 0}>{L.smSaveDraft}</button>
            {onPublish && <button type="button" className="secondary" onClick={publish} disabled={pending || problems.length > 0}>{L.smPublish}</button>}
          </div>
          <div className="row" style={{ margin: '8px 0' }}>
            <span className="muted">{selected.size > 0 ? `${L.smSelectedSeats}: ${selected.size}` : L.smHintClick}</span>
            <button type="button" className="secondary" disabled={!selected.size} onClick={removeSelected}>{L.smRemoveSelected}</button>
            <button type="button" className="secondary" disabled={!selected.size} onClick={() => mark('RESTRICTED_VIEW')}>{L.smMarkRestricted}</button>
            <button type="button" className="secondary" disabled={!selected.size} onClick={() => mark('WHEELCHAIR')}>{L.smMarkWheelchair}</button>
            <button type="button" className="secondary" disabled={!selected.size} onClick={clearMarks}>{L.smClearMarks}</button>
            <button type="button" className="secondary" disabled={!selected.size} onClick={() => setSelected(new Set())}>{L.smClearSelection}</button>
          </div>
          <div className="row" style={{ margin: '8px 0' }}>
            <span className="muted small">{L.tcDragHint}</span>
            <button type="button" className="secondary" disabled={!canUndo} onClick={undoLastMove}>{L.tcUndoMove}</button>
          </div>
          <div className="row muted small">
            <span style={{ color: '#d97706' }}>● {L.smRestricted}</span>
            <span style={{ color: '#1d6fd8' }}>● {L.smWheelchair}</span>
          </div>
          {problems.length > 0 && !liveOverlap && !dragging && <div className="muted small" data-testid="stale-preview">{L.tbPreviewStale}</div>}
          {previewLayout && (
            <div style={{ position: 'relative' }}>
            <SeatMapView layout={previewLayout} fitContent fitSignal={fitSignal} selected={selected} onToggle={toggleSeat} onSectionClick={setActiveKey} onTableClick={pickTable} onTableDrag={check.ok || liveOverlap || dragging ? onTableDrag : undefined} tableMarks={tableMarks} showRowLabels lang={lang} ariaLabel={L.smSeatMap} stageLabel={L.smStage} />
            </div>
          )}
          {/* Below the map, so it appearing or going away never moves the map under the pointer */}
          {problems.length > 0 && (
            <div className="error" data-testid="problems" style={{ marginTop: 8 }}>
              <strong>{L.smProblems}</strong>
              <ul className="fine-list">{problems.map((p) => <li key={p}>{shown(p)}</li>)}</ul>
            </div>
          )}
        </div>

        <div className="card">
          <div className="field">
            <label>{L.smJsonBox}</label>
            <textarea data-testid="layout-json" rows={8} value={json} onChange={(e) => setJson(e.target.value)} className="mono-area" />
          </div>
          <div className="row">
            <button type="button" className="secondary" onClick={doExport}>{L.smExportJson}</button>
            <button type="button" className="secondary" onClick={doImport} disabled={pending || !json.trim()}>{L.smImportJson}</button>
          </div>
        </div>
      </div>
    </div>
  );
}
