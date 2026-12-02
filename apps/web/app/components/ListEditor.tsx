'use client';

import { useContext, useState } from 'react';
import { SavesContext } from './ActionForm';

export interface FieldDef {
  name: string;
  label: string;
  type?: 'text' | 'textarea' | 'datetime' | 'image' | 'number' | 'multi' | 'select';
  required?: boolean;
  lang?: 'my';
  /** For image fields: the row key holding the current image URL (for the preview). */
  previewKey?: string;
  /** For number fields. */
  min?: number;
  max?: number;
  step?: number | 'any';
  /** For select and multi fields. A multi field's value is the chosen ids, comma-joined, in the order they were ticked. */
  options?: { value: string; label: string }[];
  /** For select fields: the label of the empty choice. */
  blankLabel?: string;
  /** Small help text under a multi field. */
  hint?: string;
}

type Row = Record<string, string>;

/**
 * Editable list of rows (schedule items, performers, gallery images, FAQ). Rows are submitted as JSON in
 * the hidden "items" input; image fields are submitted as files named `file_<row>_<field>`.
 */
export function ListEditor({
  fields,
  initial,
  labels,
  removeGuard,
  max,
  reloadOnSave,
}: {
  fields: FieldDef[];
  initial: Row[];
  labels: { add: string; remove: string; up: string; empty: string; /** Shown instead of the add button once `max` rows are in. */ full?: string };
  /** Asks before removing a row that other things point at: `counts` is by row id, `message` has `{n}` for the count. */
  removeGuard?: { counts: Record<string, number>; message: string };
  /** Most rows allowed; at the limit the add button is replaced by `labels.full`. */
  max?: number;
  /**
   * Instead of being rebuilt whenever the saved rows change (a `key` on the server's rows), reload the rows from `initial`
   * only when the form around it finishes a save. Nothing else, a changed prop included, touches what is typed.
   */
  reloadOnSave?: boolean;
}) {
  const blank = (): Row => Object.fromEntries(fields.map((f) => [f.name, '']));
  const [rows, setRows] = useState<Row[]>(initial);
  const saves = useContext(SavesContext);
  const [seenSaves, setSeenSaves] = useState(saves);
  if (reloadOnSave && seenSaves !== saves) {
    setSeenSaves(saves);
    setRows(initial);
  }
  const update = (i: number, k: string, v: string) => setRows((r) => r.map((row, j) => (j === i ? { ...row, [k]: v } : row)));
  const move = (i: number) => setRows((r) => (i === 0 ? r : [...r.slice(0, i - 1), r[i], r[i - 1], ...r.slice(i + 1)]));
  const remove = (i: number) => {
    const n = removeGuard && rows[i]?.id ? removeGuard.counts[rows[i].id] ?? 0 : 0;
    if (n > 0 && !window.confirm(removeGuard!.message.replace('{n}', String(n)))) return;
    setRows((r) => r.filter((_, j) => j !== i));
  };
  const toggle = (i: number, k: string, id: string) => {
    const cur = (rows[i]?.[k] ?? '').split(',').filter(Boolean);
    update(i, k, (cur.includes(id) ? cur.filter((x) => x !== id) : [...cur, id]).join(','));
  };
  // Ticks for a speaker or group that no longer exists are dropped when saving (the API would answer 400 for a foreign id)
  const known = Object.fromEntries(fields.filter((f) => f.type === 'multi').map((f) => [f.name, new Set((f.options ?? []).map((o) => o.value))]));
  const serialized = rows.map((row) =>
    Object.fromEntries(
      Object.entries(row)
        .filter(([k]) => !k.startsWith('_'))
        .map(([k, v]) => [k, known[k] ? v.split(',').filter((x) => known[k].has(x)).join(',') : v]),
    ),
  );

  return (
    <div>
      <input type="hidden" name="items" value={JSON.stringify(serialized)} />
      {rows.length === 0 && <p className="muted">{labels.empty}</p>}
      {rows.map((row, i) => (
        <div key={i} className="card inset">
          <div className="grid">
            {fields.map((f) => (
              <div className="field" key={f.name} style={f.type === 'textarea' ? { gridColumn: '1 / -1' } : undefined}>
                <label>{f.label}</label>
                {f.type === 'textarea' ? (
                  <textarea lang={f.lang} value={row[f.name] ?? ''} onChange={(e) => update(i, f.name, e.target.value)} style={{ minHeight: 70 }} />
                ) : f.type === 'select' ? (
                  <select value={row[f.name] ?? ''} onChange={(e) => update(i, f.name, e.target.value)}>
                    <option value="">{f.blankLabel ?? ''}</option>
                    {(f.options ?? []).map((o) => <option key={o.value} value={o.value}>{o.label}</option>)}
                  </select>
                ) : f.type === 'multi' ? (
                  <>
                    {(f.options ?? []).map((o) => (
                      <label key={o.value} className="check">
                        <input type="checkbox" checked={(row[f.name] ?? '').split(',').includes(o.value)} onChange={() => toggle(i, f.name, o.value)} /> {o.label}
                      </label>
                    ))}
                    {f.hint && <span className="muted small">{f.hint}</span>}
                  </>
                ) : f.type === 'image' ? (
                  <>
                    {row[f.previewKey ?? '_url'] && (
                      // eslint-disable-next-line @next/next/no-img-element
                      <img src={row[f.previewKey ?? '_url']} alt="" className="thumb" style={{ marginBottom: 6 }} />
                    )}
                    <input type="file" name={`file_${i}_${f.name}`} accept="image/jpeg,image/png,image/webp" />
                  </>
                ) : (
                  <input
                    type={f.type === 'datetime' ? 'datetime-local' : f.type === 'number' ? 'number' : 'text'}
                    {...(f.type === 'number' ? { min: f.min, max: f.max, step: f.step } : {})}
                    lang={f.lang}
                    required={f.required}
                    value={row[f.name] ?? ''}
                    onChange={(e) => update(i, f.name, e.target.value)}
                  />
                )}
              </div>
            ))}
          </div>
          <div className="row">
            {i > 0 && (
              <button type="button" className="secondary" onClick={() => move(i)}>
                ↑ {labels.up}
              </button>
            )}
            <button type="button" className="secondary" onClick={() => remove(i)}>
              {labels.remove}
            </button>
          </div>
        </div>
      ))}
      {max !== undefined && rows.length >= max ? (
        labels.full && <p className="muted">{labels.full}</p>
      ) : (
        <button type="button" className="secondary" onClick={() => setRows((r) => [...r, blank()])} style={{ marginBottom: 12 }}>
          + {labels.add}
        </button>
      )}
    </div>
  );
}
