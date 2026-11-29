'use client';

import { useState } from 'react';
import { DEFAULT_SEAT_COLORS } from './SeatMapView';

interface GroupRow {
  id?: string;
  name: string;
  nameMy: string;
  color: string;
  ticketTypeIds: string[];
}

export interface GroupsLabels {
  name: string;
  nameMy: string;
  color: string;
  noColor: string;
  ticketTypes: string;
  noTicketTypes: string;
  add: string;
  remove: string;
  up: string;
  empty: string;
  full: string;
}

const MAX_GROUPS = 20;

/** Groups of guests (labels for the programme): name in both languages, a colour, and the ticket types that belong. Submitted as JSON in "items". */
export function GroupsEditor({
  initial,
  ticketTypes,
  labels,
}: {
  initial: { id: string; name: string; nameMy: string | null; color: string | null; ticketTypeIds?: string[] }[];
  ticketTypes: { id: string; name: string }[];
  labels: GroupsLabels;
}) {
  const [rows, setRows] = useState<GroupRow[]>(
    initial.map((g) => ({
      id: g.id,
      name: g.name,
      nameMy: g.nameMy ?? '',
      color: g.color ?? '',
      ticketTypeIds: g.ticketTypeIds ?? [],
    })),
  );
  const update = (i: number, patch: Partial<GroupRow>) => setRows((r) => r.map((row, j) => (j === i ? { ...row, ...patch } : row)));
  const toggle = (i: number, id: string) =>
    update(i, { ticketTypeIds: rows[i].ticketTypeIds.includes(id) ? rows[i].ticketTypeIds.filter((x) => x !== id) : [...rows[i].ticketTypeIds, id] });

  return (
    <div>
      <input type="hidden" name="items" value={JSON.stringify(rows)} />
      {rows.length === 0 && <p className="muted">{labels.empty}</p>}
      {rows.map((row, i) => (
        <div key={row.id ?? `new-${i}`} className="card inset">
          <div className="grid">
            <div className="field">
              <label>{labels.name}</label>
              <input value={row.name} required maxLength={60} onChange={(e) => update(i, { name: e.target.value })} />
            </div>
            <div className="field">
              <label>{labels.nameMy}</label>
              <input lang="my" value={row.nameMy} maxLength={60} onChange={(e) => update(i, { nameMy: e.target.value })} />
            </div>
            <div className="field">
              <label>{labels.color}</label>
              <input type="color" value={row.color || '#cccccc'} onChange={(e) => update(i, { color: e.target.value })} style={{ width: 64, padding: 2 }} />
              {!row.color && <span className="muted small">{labels.noColor}</span>}
            </div>
          </div>
          <div className="field">
            <label>{labels.ticketTypes}</label>
            {ticketTypes.length === 0 && <span className="muted small">{labels.noTicketTypes}</span>}
            {ticketTypes.map((tt) => (
              <label key={tt.id} className="check">
                <input type="checkbox" checked={row.ticketTypeIds.includes(tt.id)} onChange={() => toggle(i, tt.id)} /> {tt.name}
              </label>
            ))}
          </div>
          <div className="row">
            {i > 0 && (
              <button type="button" className="secondary" onClick={() => setRows((r) => [...r.slice(0, i - 1), r[i], r[i - 1], ...r.slice(i + 1)])}>
                ↑ {labels.up}
              </button>
            )}
            <button type="button" className="secondary" onClick={() => setRows((r) => r.filter((_, j) => j !== i))}>
              {labels.remove}
            </button>
          </div>
        </div>
      ))}
      <button
        type="button"
        className="secondary"
        disabled={rows.length >= MAX_GROUPS}
        onClick={() => setRows((r) => [...r, { name: '', nameMy: '', color: DEFAULT_SEAT_COLORS[r.length % DEFAULT_SEAT_COLORS.length], ticketTypeIds: [] }])}
        style={{ marginBottom: 12 }}
      >
        + {labels.add}
      </button>
      {rows.length >= MAX_GROUPS && <p className="muted small">{labels.full}</p>}
    </div>
  );
}
