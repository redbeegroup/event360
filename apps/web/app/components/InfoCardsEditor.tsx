'use client';

import { useState } from 'react';
import { INFO_ICONS, STARTERS } from '../lib/conference-starters';

type Kind = 'CARD' | 'EMERGENCY' | 'CONTACT';
interface Phone { label: string; labelMy: string; number: string }
interface CardRow {
  id?: string;
  kind: Kind;
  icon: string;
  title: string;
  titleMy: string;
  body: string;
  bodyMy: string;
  phones: Phone[];
  isPublic: boolean;
}

export interface InfoCardsLabels {
  starter: string;
  addBlank: string;
  addEmergency: string;
  addTeam: string;
  full: string;
  icon: string;
  icons: Record<string, string>;
  title: string;
  titleMy: string;
  body: string;
  bodyMy: string;
  visibleToAll: string;
  teamNote: string;
  emergencyTag: string;
  teamTag: string;
  phones: string;
  phoneLabel: string;
  phoneLabelMy: string;
  phoneNumber: string;
  phoneLabelRequired: string;
  phoneNumberRequired: string;
  phoneNumberBad: string;
  addPhone: string;
  remove: string;
  up: string;
  empty: string;
}

const MAX_CARDS = 20;
const MAX_PHONES = 6;

const blank = (kind: Kind): CardRow => ({
  kind,
  icon: kind === 'EMERGENCY' ? 'emergency' : kind === 'CONTACT' ? 'team' : 'info',
  title: '',
  titleMy: '',
  body: '',
  bodyMy: '',
  phones: [],
  isPublic: false,
});

/** Information cards for the guide: starters, icon, both languages, "visible to everyone", and phones on the emergency and team cards. Submitted as JSON in "items". */
export function InfoCardsEditor({
  initial,
  lang,
  labels,
}: {
  initial: { id: string; kind: Kind; icon: string; title: string; titleMy: string | null; body: string | null; bodyMy: string | null; phones: Phone[]; isPublic: boolean }[];
  lang: 'en' | 'my';
  labels: InfoCardsLabels;
}) {
  const [rows, setRows] = useState<CardRow[]>(
    initial.map((c) => ({
      id: c.id,
      kind: c.kind,
      icon: c.icon,
      title: c.title,
      titleMy: c.titleMy ?? '',
      body: c.body ?? '',
      bodyMy: c.bodyMy ?? '',
      phones: c.phones.map((p) => ({ label: p.label, labelMy: p.labelMy ?? '', number: p.number })),
      isPublic: c.isPublic,
    })),
  );
  const [starter, setStarter] = useState('');
  const full = rows.length >= MAX_CARDS;
  const has = (k: Kind) => rows.some((r) => r.kind === k);
  const update = (i: number, patch: Partial<CardRow>) => setRows((r) => r.map((row, j) => (j === i ? { ...row, ...patch } : row)));
  const updatePhone = (i: number, p: number, patch: Partial<Phone>) =>
    update(i, { phones: rows[i].phones.map((x, j) => (j === p ? { ...x, ...patch } : x)) });

  return (
    <div>
      <input type="hidden" name="items" value={JSON.stringify(rows)} />
      {rows.length === 0 && <p className="muted">{labels.empty}</p>}
      {rows.map((row, i) => {
        const special = row.kind !== 'CARD';
        return (
          <div key={row.id ?? `new-${i}`} className="card inset">
            {special && <span className="badge">{row.kind === 'EMERGENCY' ? labels.emergencyTag : labels.teamTag}</span>}
            <div className="grid">
              <div className="field">
                <label>{labels.title}</label>
                <input value={row.title} required maxLength={80} onChange={(e) => update(i, { title: e.target.value })} />
              </div>
              <div className="field">
                <label>{labels.titleMy}</label>
                <input lang="my" value={row.titleMy} maxLength={80} onChange={(e) => update(i, { titleMy: e.target.value })} />
              </div>
              <div className="field">
                <label>{labels.icon}</label>
                <select value={row.icon} onChange={(e) => update(i, { icon: e.target.value })}>
                  {INFO_ICONS.map((k) => <option key={k} value={k}>{labels.icons[k] ?? k}</option>)}
                </select>
              </div>
              <div className="field" style={{ gridColumn: '1 / -1' }}>
                <label>{labels.body}</label>
                <textarea value={row.body} maxLength={2000} onChange={(e) => update(i, { body: e.target.value })} style={{ minHeight: 70 }} />
              </div>
              <div className="field" style={{ gridColumn: '1 / -1' }}>
                <label>{labels.bodyMy}</label>
                <textarea lang="my" value={row.bodyMy} maxLength={2000} onChange={(e) => update(i, { bodyMy: e.target.value })} style={{ minHeight: 70 }} />
              </div>
            </div>
            {row.kind === 'CONTACT' ? (
              <p className="muted small">{labels.teamNote}</p>
            ) : (
              <label className="check">
                <input type="checkbox" checked={row.isPublic} onChange={(e) => update(i, { isPublic: e.target.checked })} /> {labels.visibleToAll}
              </label>
            )}
            {(special || row.phones.length > 0) && (
              <div className="field">
                <label>{labels.phones}</label>
                {row.phones.map((p, k) => {
                  // Field-level messages in the portal's language (also block the submit), instead of the API's English ones
                  // A row left completely blank is dropped on save, so it must not block the form
                  const empty = p.label.trim() === '' && p.number.trim() === '';
                  const labelMsg = !empty && p.label.trim() === '' ? labels.phoneLabelRequired : '';
                  const numberMsg = empty ? '' : p.number.trim() === '' ? labels.phoneNumberRequired : !/^\+?[0-9 ()-]{3,30}$/.test(p.number.trim()) ? labels.phoneNumberBad : '';
                  return (
                    <div key={k} style={{ marginBottom: 8 }}>
                      <div className="row">
                        <input placeholder={labels.phoneLabel} aria-label={labels.phoneLabel} value={p.label} maxLength={40} ref={(el) => el?.setCustomValidity(labelMsg)} onChange={(e) => updatePhone(i, k, { label: e.target.value })} />
                        <input lang="my" placeholder={labels.phoneLabelMy} aria-label={labels.phoneLabelMy} value={p.labelMy} maxLength={40} onChange={(e) => updatePhone(i, k, { labelMy: e.target.value })} />
                        <input type="tel" placeholder={labels.phoneNumber} aria-label={labels.phoneNumber} value={p.number} maxLength={30} ref={(el) => el?.setCustomValidity(numberMsg)} onChange={(e) => updatePhone(i, k, { number: e.target.value })} />
                        <button type="button" className="secondary" onClick={() => update(i, { phones: row.phones.filter((_, j) => j !== k) })}>{labels.remove}</button>
                      </div>
                      {(labelMsg || numberMsg) && (p.label.trim() !== '' || p.number.trim() !== '') && <span className="error small">{labelMsg || numberMsg}</span>}
                    </div>
                  );
                })}
                <button
                  type="button"
                  className="secondary"
                  disabled={row.phones.length >= MAX_PHONES}
                  onClick={() => update(i, { phones: [...row.phones, { label: '', labelMy: '', number: '' }] })}
                >
                  + {labels.addPhone}
                </button>
              </div>
            )}
            <div className="row">
              {i > 0 && (
                <button type="button" className="secondary" onClick={() => setRows((r) => [...r.slice(0, i - 1), r[i], r[i - 1], ...r.slice(i + 1)])}>
                  ↑ {labels.up}
                </button>
              )}
              <button type="button" className="secondary" onClick={() => setRows((r) => r.filter((_, j) => j !== i))}>{labels.remove}</button>
            </div>
          </div>
        );
      })}
      <div className="row" style={{ marginBottom: 12 }}>
        <select aria-label={labels.starter} value={starter} disabled={full} onChange={(e) => {
          const s = STARTERS.find((x) => x.key === e.target.value);
          setStarter('');
          if (s) setRows((r) => [...r, { ...blank('CARD'), icon: s.icon, title: s.title, titleMy: s.titleMy, body: s.body, bodyMy: s.bodyMy }]);
        }}>
          <option value="">{labels.starter}</option>
          {STARTERS.map((s) => <option key={s.key} value={s.key}>{lang === 'my' ? s.titleMy : s.title}</option>)}
        </select>
        <button type="button" className="secondary" disabled={full} onClick={() => setRows((r) => [...r, blank('CARD')])}>+ {labels.addBlank}</button>
        <button type="button" className="secondary" disabled={full || has('EMERGENCY')} onClick={() => setRows((r) => [...r, blank('EMERGENCY')])}>+ {labels.addEmergency}</button>
        <button type="button" className="secondary" disabled={full || has('CONTACT')} onClick={() => setRows((r) => [...r, blank('CONTACT')])}>+ {labels.addTeam}</button>
      </div>
      {full && <p className="muted small">{labels.full}</p>}
    </div>
  );
}
