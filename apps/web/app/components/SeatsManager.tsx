'use client';

import { useRouter } from 'next/navigation';
import { useMemo, useState, useTransition } from 'react';
import {
  holdSeatsAction,
  issueCompsAction,
  releaseSeatsAction,
  revokeCompAction,
  saveAssignmentsAction,
  type SeatRes,
  type SeatRule,
} from '../organizer/actions';
import { seatError, cleanPhone } from '../lib/seat-errors';
import { expandSeats, type Layout } from '../lib/seat-layout';
import { DirectSaleForm, DirectSaleList, type DirectSaleRowView } from './DirectSales';
import { DEFAULT_SEAT_COLORS, SeatMapView } from './SeatMapView';

export interface SeatRow {
  seatKey: string;
  status: string;
  ticketTypeId: string | null;
  holdLabel: string | null;
}
export interface Counts {
  available: number;
  held: number;
  guest: number;
  sold: number;
  comp: number;
  /** TABLE types only: the same figures in tables. */
  tables?: { available: number; held: number; guest: number; sold: number; comp: number; total: number };
}
export interface GuestRow {
  id: string;
  seatKey?: string | null;
  /** "<section>:<table>" when the place is at a table. */
  tableKey?: string;
  guestName: string | null;
  /** Sent places only: the host's name. */
  hostName?: string;
  phone: string | null;
  seatLabel: string | null;
  seatLabelMy: string | null;
  label: string | null;
  status: string;
  checkedIn: boolean;
}
export interface TypeRow {
  id: string;
  name: string;
  nameMy: string | null;
  /** Present only for a ticket type priced per table. */
  unit?: 'TABLE';
}

type Target = { sectionKey: string; rowLabel?: string };

const fill = (s: string, n: number) => s.replace('{n}', String(n));
const tablesWord = (L: Record<string, string>, n: number) => fill(n === 1 ? L.tbNTable : L.tbNTables, n);
const placesWord = (L: Record<string, string>, n: number) => fill(n === 1 ? L.tbNPlace : L.tbNPlaces, n);
/** Natural order: "Seat 2" before "Seat 10", "Table 9" before "Table 11". */
const natural = new Intl.Collator('en', { numeric: true, sensitivity: 'base' });
/** One line of the guest list: one ticket, or every place of a table that was issued whole. */
interface GuestLine {
  key: string;
  rows: GuestRow[];
  whole: boolean;
}

/** Rules after setting (or clearing, with null) the ticket type of a whole section or one row. */
export function applyRule(rules: SeatRule[], layout: Layout, target: Target, typeId: string | null): SeatRule[] {
  const { sectionKey, rowLabel } = target;
  if (rowLabel == null) {
    const next = rules.filter((r) => r.sectionKey !== sectionKey);
    if (typeId) next.push({ sectionKey, ticketTypeId: typeId });
    return next;
  }
  const sectionRule = rules.find((r) => r.sectionKey === sectionKey && r.rowLabel == null);
  let next = rules.filter((r) => !(r.sectionKey === sectionKey && r.rowLabel === rowLabel));
  if (typeId) {
    next.push({ sectionKey, rowLabel, ticketTypeId: typeId });
  } else if (sectionRule) {
    // A row cannot be carved out of a section rule, so spell the section out row by row without this one
    next = next.filter((r) => !(r.sectionKey === sectionKey && r.rowLabel == null));
    const sec = layout.sections.find((s) => s.key === sectionKey);
    // A table is the row of a TABLES section, so a rule for one table is a rule for one row
    const rows = sec?.kind === 'TABLES' ? (sec.tables ?? []).map((t) => ({ label: t.label })) : (sec?.rows ?? []);
    for (const row of rows) {
      if (row.label !== rowLabel && !next.some((r) => r.sectionKey === sectionKey && r.rowLabel === row.label)) {
        next.push({ sectionKey, rowLabel: row.label, ticketTypeId: sectionRule.ticketTypeId });
      }
    }
  }
  return next;
}

export function SeatsManager({
  orgId,
  eventId,
  lang,
  labels: L,
  layout,
  types,
  rules: initialRules,
  seats,
  counts,
  colors,
  guests,
  directSales,
  canEdit,
  canSeeSales,
  canCancel,
  holdOnly,
}: {
  orgId: string;
  eventId: string;
  lang: 'en' | 'my';
  labels: Record<string, string>;
  layout: Layout;
  types: TypeRow[];
  rules: SeatRule[];
  seats: SeatRow[];
  counts: Record<string, Counts>;
  /** Ticket type id -> map colour, as the API gives the buyer apps (GET seating `colors`). */
  colors: Record<string, string>;
  guests: GuestRow[];
  directSales: DirectSaleRowView[];
  canEdit: boolean;
  /** Finance members read the direct-sale list; only owners and managers (canEdit) record or cancel. */
  canSeeSales: boolean;
  /** The organizer may cancel a direct sale (before the start, or the event was cancelled before it); else only support can. */
  canCancel: boolean;
  /** Event cancelled: a cancelled sale's places can only stay on hold. */
  holdOnly: boolean;
}) {
  const router = useRouter();
  const [pending, start] = useTransition();
  const [mode, setMode] = useState<'assign' | 'guests' | 'direct'>('assign');
  const [areaMode, setAreaMode] = useState(false);
  const [target, setTarget] = useState<Target | null>(null);
  const [standing, setStanding] = useState(false);
  const [selected, setSelected] = useState<Set<string>>(new Set());
  const [msg, setMsg] = useState<{ kind: 'error' | 'ok'; text: string } | null>(null);
  const [holdLabel, setHoldLabel] = useState('');
  const [guestName, setGuestName] = useState('');
  const [phone, setPhone] = useState('');
  const [compLabel, setCompLabel] = useState('');
  const [picked, setPicked] = useState<Set<string>>(new Set());

  const rules = useMemo(() => initialRules.map((r) => ({ ...r, rowLabel: r.rowLabel ?? undefined })), [initialRules]);
  const tName = (t: TypeRow) => (lang === 'my' && t.nameMy) || t.name;
  const typeIdx = useMemo(() => new Map(types.map((t, i) => [t.id, i])), [types]);
  const typeColors = useMemo(() => types.map((t, i) => colors[t.id] ?? DEFAULT_SEAT_COLORS[i % DEFAULT_SEAT_COLORS.length]), [types, colors]);
  const bySeat = useMemo(() => new Map(seats.map((s) => [s.seatKey, s])), [seats]);

  const unitOf = useMemo(() => new Map(types.map((t) => [t.id, t.unit === 'TABLE' ? 'TABLE' : 'SEAT'] as const)), [types]);
  /** Every place of every table by table key, and the table of each table place. */
  const { placesOfTable, tableOfSeat } = useMemo(() => {
    const placesOfTable = new Map<string, string[]>();
    const tableOfSeat = new Map<string, string>();
    for (const s of expandSeats(layout)) {
      if (!s.tableKey) continue;
      tableOfSeat.set(s.seatKey, s.tableKey);
      const list = placesOfTable.get(s.tableKey);
      if (list) list.push(s.seatKey);
      else placesOfTable.set(s.tableKey, [s.seatKey]);
    }
    return { placesOfTable, tableOfSeat };
  }, [layout]);
  /** A table is whole when its places carry a ticket type priced per table. */
  const isWhole = (tableKey: string) => (placesOfTable.get(tableKey) ?? []).some((k) => unitOf.get(bySeat.get(k)?.ticketTypeId ?? '') === 'TABLE');
  /** The keys a selection really takes: every place of a table that is sold whole. */
  const expand = (ks: Iterable<string>) => {
    const out = new Set<string>();
    for (const k of ks) {
      const tk = tableOfSeat.get(k);
      if (tk && isWhole(tk)) for (const p of placesOfTable.get(tk) ?? []) out.add(p);
      else out.add(k);
    }
    return out;
  };

  const { seatTypes, status, held } = useMemo(() => {
    const seatTypes: Record<string, number> = {};
    const status: Record<string, string> = {};
    const held = new Set<string>();
    for (const s of seats) {
      if (s.ticketTypeId && typeIdx.has(s.ticketTypeId)) seatTypes[s.seatKey] = typeIdx.get(s.ticketTypeId)!;
      if (s.status === 'SOLD' || s.status === 'CHECKOUT_HOLD') status[s.seatKey] = 'SOLD';
      if (s.status === 'GUEST_HOLD') held.add(s.seatKey);
    }
    return { seatTypes, status, held };
  }, [seats, typeIdx]);

  const tableMarks = useMemo(() => {
    const m: Record<string, { title: string; stroke?: string }> = {};
    for (const tk of placesOfTable.keys()) {
      const typeId = (placesOfTable.get(tk) ?? []).map((k) => bySeat.get(k)?.ticketTypeId).find(Boolean);
      const idx = typeId ? typeIdx.get(typeId) : undefined;
      const whole = typeId ? unitOf.get(typeId) === 'TABLE' : false;
      m[tk] = { title: typeId ? (whole ? L.tbWholeTable : L.tbBySeat) : L.stUnassigned, ...(whole && idx != null ? { stroke: typeColors[idx] } : {}) };
    }
    return m;
  }, [placesOfTable, bySeat, typeIdx, unitOf, typeColors, L]);

  const legend = useMemo(() => {
    const n = new Map<string, number>();
    let none = 0;
    for (const s of seats) {
      if (s.ticketTypeId) n.set(s.ticketTypeId, (n.get(s.ticketTypeId) ?? 0) + 1);
      else none++;
    }
    return { n, none, guest: held.size, taken: Object.keys(status).length };
  }, [seats, held, status]);

  const explain = (r: Extract<SeatRes<unknown>, { ok: false }>) => seatError(r, L);
  const run = (f: () => Promise<SeatRes<unknown>>, ok: string, after?: () => void) => {
    setMsg(null);
    start(async () => {
      const r = await f();
      if (r.ok) {
        setMsg({ kind: 'ok', text: ok });
        after?.();
        router.refresh();
      } else {
        setMsg({ kind: 'error', text: explain(r) });
      }
    });
  };

  // ── assign mode
  const openTarget = (t: Target) => {
    const sec = layout.sections.find((s) => s.key === t.sectionKey);
    setMsg(null);
    if (!sec) return;
    // A standing area is picked like any zone (it has no rows); its quota is still set on the event page
    setStanding(sec.kind === 'STANDING');
    setTarget(t);
  };
  const assign = (typeId: string | null) => {
    if (!target) return;
    run(() => saveAssignmentsAction(orgId, eventId, applyRule(rules, layout, target, typeId)), L.stAssigned, () => setTarget(null));
  };
  const currentTypeOf = (t: Target) =>
    rules.find((r) => r.sectionKey === t.sectionKey && r.rowLabel === t.rowLabel)?.ticketTypeId ??
    (t.rowLabel != null ? rules.find((r) => r.sectionKey === t.sectionKey && r.rowLabel == null)?.ticketTypeId : undefined);
  const dropsOverrides = (t: Target) => t.rowLabel == null && rules.some((r) => r.sectionKey === t.sectionKey && r.rowLabel != null);
  const targetName = (t: Target) => {
    const sec = layout.sections.find((s) => s.key === t.sectionKey);
    const secName = (lang === 'my' && sec?.nameMy) || sec?.name || t.sectionKey;
    if (t.rowLabel != null) return `${secName} · ${sec?.kind === 'TABLES' ? L.tbTableLabel : L.stRowWord} ${t.rowLabel}`;
    return `${secName} (${sec?.kind === 'TABLES' ? L.tbZoneWord : L.stSectionWord})`;
  };
  /** Types a target may take: a type priced per table only goes on tables. */
  const typesFor = (t: Target) => (layout.sections.find((s) => s.key === t.sectionKey)?.kind === 'TABLES' ? types : types.filter((x) => x.unit !== 'TABLE'));
  /** "Whole table" / "By the seat" for the table (or the tables of a zone) as its ticket type says. */
  const modeOf = (t: Target): string | null => {
    const sec = layout.sections.find((s) => s.key === t.sectionKey);
    if (sec?.kind !== 'TABLES') return null;
    const id = currentTypeOf(t);
    if (!id) return null;
    return unitOf.get(id) === 'TABLE' ? L.tbWholeTable : L.tbBySeat;
  };

  // ── guests mode
  // A place of a table sold whole selects the whole table; a by-the-seat table works place by place
  const toggle = (key: string) => {
    setMsg(null);
    setSelected((cur) => {
      const n = new Set(cur);
      const group = [...expand([key])];
      if (n.has(key)) group.forEach((k) => n.delete(k));
      else group.forEach((k) => n.add(k));
      return n;
    });
  };
  const selectMany = (keys: string[], add: boolean) => {
    setMsg(null);
    setSelected((cur) => new Set(add ? [...cur, ...expand(keys)] : expand(keys)));
  };
  /** A click on a table's outline takes all its places (selected again: all of them off). */
  const toggleTable = (sectionKey: string, label: string) => {
    setMsg(null);
    const all = placesOfTable.get(`${sectionKey}:${label}`) ?? [];
    setSelected((cur) => {
      const n = new Set(cur);
      if (all.length > 0 && all.every((k) => n.has(k))) all.forEach((k) => n.delete(k));
      else all.forEach((k) => n.add(k));
      return n;
    });
  };
  const sel = useMemo(() => {
    let available = 0;
    let heldN = 0;
    let other = 0;
    const heldLabels = new Set<string>();
    let untyped = 0;
    const wholeTables = new Set<string>();
    for (const k of selected) {
      const s = bySeat.get(k);
      if (!s?.ticketTypeId) untyped++;
      const tk = tableOfSeat.get(k);
      if (tk && isWhole(tk)) wholeTables.add(tk);
      if (s?.status === 'AVAILABLE') available++;
      else if (s?.status === 'GUEST_HOLD') {
        heldN++;
        if (s.holdLabel) heldLabels.add(s.holdLabel);
      } else other++;
    }
    return { available, heldN, other, untyped, tables: wholeTables.size, heldLabels: [...heldLabels] };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [selected, bySeat, unitOf]);
  const keys = [...selected];
  const canHold = canEdit && !pending && keys.length > 0 && sel.available === keys.length && holdLabel.trim() !== '';
  const canRelease = canEdit && !pending && keys.length > 0 && sel.heldN === keys.length;
  const canIssue = canRelease && guestName.trim() !== '' && phone.trim() !== '';

  const sellable = canEdit && keys.length > 0 && sel.available + sel.heldN === keys.length && sel.untyped === 0;
  const changeMode = (m: 'assign' | 'guests' | 'direct') => {
    setMode(m);
    setMsg(null);
    setTarget(null);
    setStanding(false);
  };

  const printBase = `/organizer/${orgId}/events/${eventId}`;
  const guestLines = useMemo(() => {
    const sorted = [...guests].sort((a, b) => natural.compare(a.seatLabel ?? '', b.seatLabel ?? ''));
    const lines: GuestLine[] = [];
    const byGroup = new Map<string, GuestLine[]>();
    for (const g of sorted) {
      const whole = !!g.tableKey && !!g.seatKey && unitOf.get(bySeat.get(g.seatKey)?.ticketTypeId ?? '') === 'TABLE';
      if (!whole) {
        lines.push({ key: g.id, rows: [g], whole: false });
        continue;
      }
      // One line per table and state; a table issued and revoked more than once has a line for each round (a place appears once per line)
      const gk = `${g.tableKey}|${g.status}`;
      const open = byGroup.get(gk) ?? [];
      const hit = open.find((l) => !l.rows.some((r) => r.seatKey === g.seatKey));
      if (hit) hit.rows.push(g);
      else {
        const line: GuestLine = { key: `${gk}|${g.id}`, rows: [g], whole: true };
        open.push(line);
        byGroup.set(gk, open);
        lines.push(line);
      }
    }
    return lines;
  }, [guests, unitOf, bySeat]);
  const live = guests.filter((g) => g.status === 'VALID');
  const liveIds = new Set(live.map((g) => g.id));
  const pickedLive = [...picked].filter((x) => liveIds.has(x));
  const ids = pickedLive.join(',');
  const printHref = `${printBase}/seats/print${ids ? `?ids=${ids}` : ''}`;
  const pdfHref = `${printBase}/comps.pdf${ids ? `?ids=${ids}` : ''}`;

  return (
    <>
      <div className="row" role="tablist" style={{ marginBottom: 12 }}>
        {(canEdit ? (['assign', 'guests', 'direct'] as const) : (['assign', 'guests'] as const)).map((m) => (
          <button key={m} type="button" role="tab" aria-selected={mode === m} className={mode === m ? undefined : 'secondary'} onClick={() => changeMode(m)}>
            {m === 'assign' ? L.stModeAssign : m === 'guests' ? L.stModeGuests : L.tbDsRecord}
          </button>
        ))}
      </div>

      {msg && <div className={msg.kind === 'error' ? 'error' : 'ok'} role="status">{msg.text}</div>}

      <div className="seats-grid">
        <div className="seats-map">
          {mode !== 'assign' && (
            <label className="check">
              <input type="checkbox" checked={areaMode} onChange={(e) => setAreaMode(e.target.checked)} />
              <span>{L.stSelectArea}</span>
            </label>
          )}
          <SeatMapView
            layout={layout}
            seatTypes={seatTypes}
            status={status}
            colors={typeColors}
            held={held}
            selected={mode !== 'assign' ? selected : undefined}
            onToggle={mode !== 'assign' ? toggle : undefined}
            onSelectMany={mode !== 'assign' ? selectMany : undefined}
            boxSelect={mode !== 'assign' ? (areaMode ? 'always' : 'shift') : 'off'}
            tableMarks={tableMarks}
            onTableClick={mode === 'assign' ? (canEdit ? (k, l) => openTarget({ sectionKey: k, rowLabel: l }) : undefined) : toggleTable}
            onSectionClick={mode === 'assign' && canEdit ? (k) => openTarget({ sectionKey: k }) : undefined}
            onRowClick={mode === 'assign' && canEdit ? (k, r) => openTarget({ sectionKey: k, rowLabel: r }) : undefined}
            showRowLabels
            lang={lang}
            ariaLabel={L.smSeatMap}
            stageLabel={L.smStage}
          />
        </div>

        <div className="seats-side">
          <div className="card">
            <strong>{L.stLegend}</strong>
            <ul className="legend">
              {types.map((t, i) => (
                <li key={t.id}>
                  <span className="sw" style={{ background: typeColors[i] }} />
                  <span>{tName(t)}</span>
                  <span className="muted">{t.unit === 'TABLE' ? tablesWord(L, counts[t.id]?.tables?.total ?? 0) : `${legend.n.get(t.id) ?? 0} ${L.stSeatsWord}`}</span>
                </li>
              ))}
              <li><span className="sw" style={{ background: '#e5e3ee' }} /><span>{L.stUnassigned}</span><span className="muted">{legend.none} {L.stSeatsWord}</span></li>
              <li><span className="sw hatched" /><span>{L.stLegGuest}</span><span className="muted">{legend.guest}</span></li>
              <li><span className="sw" style={{ background: '#c9c7d1' }} /><span>{L.stLegTaken}</span><span className="muted">{legend.taken}</span></li>
            </ul>
          </div>

          {mode === 'assign' && (
            <div className="card">
              <p className="muted" style={{ marginTop: 0 }}>{placesOfTable.size > 0 ? L.tbAssignHint : L.stAssignHint}</p>
              {standing && <p className="muted">{L.stStandingNote}</p>}
              {target && (
                <div role="dialog" aria-label={`${L.stPickFor} ${targetName(target)}`}>
                  <strong>{L.stPickFor} {targetName(target)}</strong>
                  {modeOf(target) && <p className="muted" style={{ margin: '6px 0 0' }}>{L.tbSoldAs}: <strong>{modeOf(target)}</strong></p>}
                  {dropsOverrides(target) && <p className="muted" style={{ margin: '6px 0 0' }}>{L.stOverrideHint}</p>}
                  <div className="type-picker">
                    {types.map((t, i) => ({ t, i })).filter(({ t }) => typesFor(target).includes(t)).map(({ t, i }) => (
                      <button
                        key={t.id}
                        type="button"
                        className={currentTypeOf(target) === t.id ? undefined : 'secondary'}
                        disabled={pending}
                        onClick={() => assign(t.id)}
                      >
                        <span className="sw" style={{ background: typeColors[i] }} /> {tName(t)}{t.unit === 'TABLE' ? ` · ${L.tbWholeTable}` : ''}
                      </button>
                    ))}
                    <button type="button" className="secondary" disabled={pending} onClick={() => assign(null)}>{L.stUnassign}</button>
                    <button type="button" className="link" onClick={() => setTarget(null)}>{L.stClose}</button>
                  </div>
                </div>
              )}
            </div>
          )}

          {mode === 'guests' && (
            <div className="card">
              <p className="muted" style={{ marginTop: 0 }}>{L.stHint}</p>
              <p>
                <strong>{L.stSelected}: {keys.length}{sel.tables > 0 ? ` · ${tablesWord(L, sel.tables)}` : ''}</strong>
                {keys.length > 0 && (
                  <span className="muted">
                    {' '}({sel.available} {L.stSelAvailable}, {sel.heldN} {L.stSelHeld}{sel.other ? `, ${sel.other} ${L.stSelOther}` : ''})
                  </span>
                )}{' '}
                {keys.length > 0 && <button type="button" className="link" onClick={() => setSelected(new Set())}>{L.stClear}</button>}
              </p>
              <div className="field">
                <label htmlFor="hold-label">{L.stHoldLabel}</label>
                <input id="hold-label" value={holdLabel} maxLength={100} onChange={(e) => setHoldLabel(e.target.value)} />
              </div>
              <div className="row">
                <button type="button" disabled={!canHold} onClick={() => run(() => holdSeatsAction(orgId, eventId, keys, holdLabel.trim()), fill(L.stHeldOk, keys.length), () => setSelected(new Set()))}>
                  {L.stHold}
                </button>
                <button type="button" className="secondary" disabled={!canRelease} onClick={() => run(() => releaseSeatsAction(orgId, eventId, keys), fill(L.stReleasedOk, keys.length), () => setSelected(new Set()))}>
                  {L.stRelease}
                </button>
              </div>

              <h3 style={{ marginBottom: 6 }}>{L.stIssueTitle}</h3>
              <p className="muted" style={{ marginTop: 0 }}>{L.stIssueHint}</p>
              <div className="field"><label htmlFor="g-name">{L.stGuestName}</label><input id="g-name" value={guestName} maxLength={200} onChange={(e) => setGuestName(e.target.value)} /></div>
              <div className="field"><label htmlFor="g-phone">{L.phone}</label><input id="g-phone" inputMode="tel" placeholder="09xxxxxxxxx" value={phone} maxLength={30} onChange={(e) => setPhone(e.target.value)} /></div>
              <div className="field">
                <label htmlFor="g-label">{L.stCompLabel}</label>
                <input id="g-label" value={compLabel} placeholder={sel.heldLabels.join(', ')} maxLength={100} onChange={(e) => setCompLabel(e.target.value)} />
              </div>
              <button
                type="button"
                className="btn-gold"
                disabled={!canIssue}
                onClick={() =>
                  run(
                    () => issueCompsAction(orgId, eventId, { seats: keys, guestName: guestName.trim(), phone: cleanPhone(phone), label: compLabel.trim() || undefined }),
                    fill(L.stIssuedOk, keys.length),
                    () => {
                      setSelected(new Set());
                      setGuestName('');
                      setPhone('');
                      setCompLabel('');
                    },
                  )
                }
              >
                {L.stIssue}
              </button>
            </div>
          )}
          {mode === 'direct' && canEdit && (
            <>
              <p className="muted" style={{ margin: 0 }}>{L.stHint}{keys.length > 0 && <> <button type="button" className="link" onClick={() => setSelected(new Set())}>{L.stClear}</button></>}</p>
              <DirectSaleForm
                orgId={orgId}
                eventId={eventId}
                lang={lang}
                labels={L}
                keys={keys}
                places={keys.length}
                tables={sel.tables}
                ready={sellable}
                onSaved={() => setSelected(new Set())}
              />
            </>
          )}
        </div>
      </div>

      <h2>{L.stCounts}</h2>
      <div className="table-card">
        <table>
          <thead>
            <tr><th>{L.name}</th><th>{L.stAvailable}</th><th>{L.stCheckout}</th><th>{L.stGuestHeld}</th><th>{L.stSold}</th><th>{L.stComps}</th></tr>
          </thead>
          <tbody>
            {types.map((t, i) => {
              const c = counts[t.id];
              return (
                <tr key={t.id}>
                  <td><span className="sw" style={{ background: typeColors[i] }} /> {tName(t)}{t.unit === 'TABLE' && <span className="muted small"> · {L.tbWholeTable}</span>}</td>
                  {t.unit === 'TABLE' && c?.tables ? (
                    <>
                      <td>{fill(L.tbOfTables, c.tables.available).replace('{total}', String(c.tables.total))}</td><td>{c.tables.held}</td><td>{c.tables.guest}</td><td>{c.tables.sold}</td><td>{c.tables.comp}</td>
                    </>
                  ) : (
                    <><td>{c?.available ?? 0}</td><td>{c?.held ?? 0}</td><td>{c?.guest ?? 0}</td><td>{c?.sold ?? 0}</td><td>{c?.comp ?? 0}</td></>
                  )}
                </tr>
              );
            })}
          </tbody>
        </table>
      </div>

      <h2>{L.stGuestList}</h2>
      <div className="table-card">
        {guests.length === 0 ? (
          <p className="muted">{L.stNoGuests}</p>
        ) : (
          <>
            <div className="card-pad row">
              <a className="btn" href={printHref} target="_blank" rel="noreferrer">
                {pickedLive.length ? fill(L.stPrintSel, pickedLive.length) : L.stPrint}
              </a>
              <a className="btn secondary" href={pdfHref}>{pickedLive.length ? fill(L.stPdfSel, pickedLive.length) : L.stPdfAll}</a>
              <span className="muted small">{L.stPdfNote}</span>
            </div>
            <table>
              <thead>
                <tr>
                  <th>
                    <input type="checkbox" aria-label={L.stSelectAll} checked={live.length > 0 && pickedLive.length === live.length} onChange={(e) => setPicked(e.target.checked ? new Set(live.map((g) => g.id)) : new Set())} />
                  </th>
                  <th>{L.stGuestName}</th><th>{L.phone}</th><th>{L.stSeat}</th><th>{L.stCompLabel}</th><th>{L.status}</th><th />
                </tr>
              </thead>
              <tbody>
                {guestLines.map((line) => {
                  const g = line.rows[0];
                  const place = (r: GuestRow) => (lang === 'my' && r.seatLabelMy) || r.seatLabel || '';
                  const tableName = place(g).split(' · ').slice(0, -1).join(' · ') || place(g);
                  const validIds = line.rows.filter((r) => r.status === 'VALID').map((r) => r.id);
                  const inCount = line.rows.filter((r) => r.checkedIn).length;
                  const everyIn = inCount === line.rows.length;
                  return (
                    <tr key={line.key} className={g.status === 'VALID' || g.status === 'CHECKED_IN' ? undefined : 'dim'}>
                      <td>
                        {validIds.length > 0 && (
                          <input
                            type="checkbox"
                            aria-label={g.guestName ?? g.id}
                            checked={validIds.every((id) => picked.has(id))}
                            onChange={(e) => setPicked((cur) => { const n = new Set(cur); for (const id of validIds) { if (e.target.checked) n.add(id); else n.delete(id); } return n; })}
                          />
                        )}
                      </td>
                      <td>
                        {g.guestName ?? '—'}
                        {g.hostName && <div className="muted small">{L.shGuestOf.replace('{name}', g.hostName)}</div>}
                      </td>
                      <td>{g.phone ?? '—'}</td>
                      <td>
                        {line.whole ? (
                          <div data-testid="guest-table-group">
                            <strong>{tableName}</strong> <span className="muted">· {L.tbWholeTable} · {placesWord(L, line.rows.length)}</span>
                            <details>
                              <summary className="muted small">{L.tbDsShowPlaces}</summary>
                              <div className="small">{line.rows.map((r) => place(r).split(' · ').slice(-1)[0]).join(', ')}</div>
                            </details>
                          </div>
                        ) : place(g)}
                      </td>
                      <td>{g.label ?? ''}</td>
                      <td>
                        {everyIn ? <span className="badge PUBLISHED">{L.stIn}</span> : g.status === 'VALID' ? <span className="badge">{inCount > 0 ? fill(L.tbNIn, inCount).replace('{total}', String(line.rows.length)) : L.stNotIn}</span> : <span className="badge CANCELLED">{L.stRevoked}</span>}
                      </td>
                      <td>
                        {canEdit && g.status === 'VALID' && (
                          <button
                            type="button"
                            className="danger"
                            disabled={pending}
                            onClick={() => {
                              if (window.confirm(line.whole ? L.tbRevokeWhole : L.stRevokeConfirm)) run(() => revokeCompAction(orgId, eventId, g.id, line.whole), L.stRevokedOk, () => setPicked((cur) => { const n = new Set(cur); for (const id of validIds) n.delete(id); return n; }));
                            }}
                          >
                            {line.whole ? L.tbRevokeWholeBtn : L.stRevoke}
                          </button>
                        )}
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </>
        )}
      </div>
      {(canSeeSales || directSales.length > 0) && <DirectSaleList orgId={orgId} eventId={eventId} lang={lang} labels={L} rows={directSales} canEdit={canEdit} canCancel={canCancel} holdOnly={holdOnly} />}
    </>
  );
}
