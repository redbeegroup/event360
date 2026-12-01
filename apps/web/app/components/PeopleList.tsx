'use client';

import Link from 'next/link';
import { useState, useTransition } from 'react';
import { searchPeopleAction } from '../organizer/actions';
import type { StaffPersonDto } from '../lib/types';

export interface PeopleLabels {
  search: string;
  searchLabel: string;
  stateLabel: string;
  all: string;
  listed: string;
  removed: string;
  byDefault: string;
  joined: string;
  removedTag: string;
  noName: string;
  noPeople: string;
  emptyPage: string;
  next: string;
  first: string;
  open: string;
  restore: string;
}

const initial = (name: string) => Array.from(name.trim())[0]?.toUpperCase() ?? '—';

/**
 * The attendee list, one API page at a time. What is typed in the search box goes to a server action only, never into
 * the page's address (and so never into access logs). Rows are plain links: nothing is built per row except the row.
 */
export function PeopleList({ orgId, eventId, base, first, labels }: {
  orgId: string; eventId: string; base: string; first: { items: StaffPersonDto[]; nextCursor: string | null }; labels: PeopleLabels;
}) {
  const [q, setQ] = useState('');
  const [state, setState] = useState('');
  const [page, setPage] = useState(first);
  const [error, setError] = useState<string | null>(null);
  const [cursors, setCursors] = useState<(string | null)[]>([null]); // cursor used for each page shown so far
  const [pending, start] = useTransition();
  const load = (cursor: string | null, trail: (string | null)[]) =>
    start(async () => {
      const r = await searchPeopleAction(orgId, eventId, q, state, cursor);
      if ('error' in r) return setError(r.error);
      setError(null);
      setPage(r);
      setCursors(trail);
    });
  return (
    <div aria-busy={pending}>
      <form
        className="row"
        style={{ marginBottom: 12 }}
        onSubmit={(e) => {
          e.preventDefault();
          load(null, [null]);
        }}
      >
        <input value={q} onChange={(e) => setQ(e.target.value)} maxLength={60} aria-label={labels.searchLabel} placeholder={labels.searchLabel} style={{ maxWidth: 260 }} />
        <select value={state} onChange={(e) => setState(e.target.value)} aria-label={labels.stateLabel} style={{ maxWidth: 180 }}>
          <option value="">{labels.all}</option>
          <option value="LISTED">{labels.listed}</option>
          <option value="REMOVED">{labels.removed}</option>
        </select>
        <button type="submit" className="secondary" disabled={pending}>{labels.search}</button>
      </form>
      {error && <div className="error">{error}</div>}
      {page.items.length === 0 ? (
        <p className="muted">{page.nextCursor ? labels.emptyPage : labels.noPeople}</p>
      ) : (
        <div className="table-card">
          <table>
            <tbody>
              {page.items.map((p) => (
                <tr key={p.userId} className={p.state === 'REMOVED' ? 'dim' : undefined}>
                  <td style={{ width: 40 }}><span className="badge" aria-hidden>{initial(p.name)}</span></td>
                  <td>
                    <strong>{p.name || labels.noName}</strong>
                    {p.state === 'LISTED' && (p.company || p.jobTitle) && <div className="muted small">{[p.jobTitle, p.company].filter(Boolean).join(' · ')}</div>}
                  </td>
                  <td>
                    {p.state === 'REMOVED' ? <span className="badge CANCELLED">{labels.removedTag}</span> : p.source === 'DEFAULT' || p.listedByDefault ? <span className="badge badge-gold">{labels.byDefault}</span> : <span className="badge">{labels.joined}</span>}
                  </td>
                  <td><Link href={`${base}?community=people&person=${p.userId}#community-person`}>{p.state === 'REMOVED' ? labels.restore : labels.open}</Link></td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
      <div className="row">
        {cursors.length > 1 && <button type="button" className="secondary" disabled={pending} onClick={() => load(null, [null])}>{labels.first}</button>}
        {page.nextCursor && <button type="button" className="secondary" disabled={pending} onClick={() => load(page.nextCursor, [...cursors, page.nextCursor])}>{labels.next}</button>}
      </div>
    </div>
  );
}
