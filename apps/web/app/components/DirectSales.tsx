'use client';

import { useRouter } from 'next/navigation';
import { useRef, useState, useTransition } from 'react';
import {
  cancelDirectSaleAction,
  previewDirectSaleAction,
  recordDirectSaleAction,
  type DirectSaleBody,
  type DirectSalePreview,
  type DirectSaleRow,
  type SeatRes,
} from '../organizer/actions';
import { nPlaces, nTables } from '../lib/plural';
import { cleanPhone, seatError, validPhone } from '../lib/seat-errors';

type Labels = Record<string, string>;
type Lang = 'en' | 'my';

const fill = (s: string, vars: Record<string, string | number>) => Object.entries(vars).reduce((a, [k, v]) => a.replaceAll(`{${k}}`, String(v)), s);

const METHODS = ['BANK_TRANSFER', 'CASH', 'OTHER'] as const;
const methodName = (m: string, L: Labels) => (m === 'BANK_TRANSFER' ? L.tbDsBank : m === 'CASH' ? L.tbDsCash : L.tbDsOther);

/** A list row with its money and times already formatted on the server (a browser formats Myanmar digits differently, which breaks hydration). */
export type DirectSaleRowView = DirectSaleRow & { text: { amount: string; fee: string; listed: string; created: string; cancelled: string | null } };

/** Words for a failed record / cancel; falls back to the API's own message. */
export const directSaleError = (r: Extract<SeatRes<unknown>, { ok: false }>, L: Labels): string => seatError(r, L);

/**
 * "Record a direct sale" for the places or tables selected on the map. Two steps: a check (nothing saved) that shows the
 * listed price, the rate and the fee, then Save, which sends the checked fee back so a change in between is refused.
 */
export function DirectSaleForm({
  orgId,
  eventId,
  lang,
  labels: L,
  keys,
  places,
  tables,
  ready,
  onSaved,
}: {
  orgId: string;
  eventId: string;
  lang: Lang;
  labels: Labels;
  keys: string[];
  places: number;
  tables: number;
  /** Every selected place is available or on the organizer's hold, and has a ticket type. */
  ready: boolean;
  onSaved: () => void;
}) {
  const router = useRouter();
  const [pending, start] = useTransition();
  const [phone, setPhone] = useState('');
  const [buyerName, setBuyerName] = useState('');
  const [amount, setAmount] = useState('');
  const saving = useRef(false);
  const [phoneBad, setPhoneBad] = useState(false);
  const [method, setMethod] = useState<DirectSaleBody['method']>('BANK_TRANSFER');
  const [note, setNote] = useState('');
  const [checked, setChecked] = useState<{ preview: DirectSalePreview; sig: string } | null>(null);
  const [msg, setMsg] = useState<{ kind: 'error' | 'ok'; text: string } | null>(null);

  const amountN = amount.trim() === '' ? NaN : Number(amount);
  const phoneClean = cleanPhone(phone);
  const valid = ready && keys.length > 0 && validPhone(phoneClean) && buyerName.trim() !== '' && Number.isInteger(amountN) && amountN >= 0;
  const body = (): Omit<DirectSaleBody, 'expectedFeeMmk'> => ({
    seats: keys,
    phone: phoneClean,
    buyerName: buyerName.trim(),
    amountMmk: amountN,
    method,
    ...(note.trim() ? { note: note.trim() } : {}),
  });
  const sig = JSON.stringify(valid ? body() : null);
  const fresh = checked !== null && checked.sig === sig;

  const check = () => {
    setMsg(null);
    start(async () => {
      const r = await previewDirectSaleAction(orgId, eventId, body());
      if (r.ok) setChecked({ preview: r.data, sig });
      else {
        setChecked(null);
        setMsg({ kind: 'error', text: directSaleError(r, L) });
      }
    });
  };
  const save = () => {
    if (!checked || saving.current) return;
    saving.current = true; // set before anything renders, so a second click cannot send again
    setMsg(null);
    start(async () => {
      const r = await recordDirectSaleAction(orgId, eventId, { ...body(), expectedFeeMmk: checked.preview.feeMmk });
      saving.current = false;
      if (r.ok) {
        setMsg({ kind: 'ok', text: L.tbDsSaved });
        setChecked(null);
        setPhone('');
        setBuyerName('');
        setAmount('');
        setNote('');
        onSaved();
        router.refresh();
      } else if (r.code === 'FEE_CHANGED' && r.extra) {
        // Show the new figures; the organizer must look at them and save again
        const x = r.extra as Partial<DirectSalePreview>;
        if (typeof x.feeMmk === 'number' && typeof x.listedPriceMmk === 'number' && typeof x.feeBp === 'number') {
          const next = { places: x.places ?? places, tables: x.tables ?? tables, listedPriceMmk: x.listedPriceMmk, feeBp: x.feeBp, feeMmk: x.feeMmk, text: x.text };
          setMsg({ kind: 'error', text: fill(L.tbDsFeeChangedFrom, { old: checked.preview.text?.fee ?? checked.preview.feeMmk, new: next.text?.fee ?? next.feeMmk }) });
          setChecked({ preview: next, sig });
        } else {
          setChecked(null);
          setMsg({ kind: 'error', text: L.tbDsFeeChanged });
        }
      } else {
        setMsg({ kind: 'error', text: directSaleError(r, L) });
      }
    });
  };

  const p = checked?.preview;
  return (
    <div className="card" aria-label={L.tbDsRecord}>
      <strong>{L.tbDsRecord}</strong>
      <p className="muted" style={{ margin: '6px 0' }}>{L.tbDsHint}</p>
      <p>
        <strong>
          {L.stSelected}: {nPlaces(places, L)}
        </strong>
        {tables > 0 && <span className="muted"> · {nTables(tables, L)}</span>}
      </p>
      {keys.length === 0 && <p className="muted">{L.tbDsNothing}</p>}
      {keys.length > 0 && !ready && <div className="error" role="status">{L.tbDsNotReady}</div>}
      {msg && <div className={msg.kind === 'error' ? 'error' : 'ok'} role="status">{msg.text}</div>}

      <div className="field"><label htmlFor="ds-phone">{L.phone}</label><input id="ds-phone" inputMode="tel" placeholder="09xxxxxxxxx" maxLength={30} value={phone} aria-invalid={phoneBad || undefined} onChange={(e) => { setPhone(e.target.value); setPhoneBad(false); }} onBlur={() => setPhoneBad(phone.trim() !== '' && !validPhone(phoneClean))} />{phoneBad && <span className="error-text small">{L.tbErrPhone}</span>}</div>
      <div className="field"><label htmlFor="ds-buyer">{L.tbDsBuyer}</label><input id="ds-buyer" maxLength={200} value={buyerName} onChange={(e) => setBuyerName(e.target.value)} /></div>
      <div className="field">
        <label htmlFor="ds-amount">{L.tbDsAmount}</label>
        <input id="ds-amount" type="number" min={0} step={1} inputMode="numeric" required value={amount} onChange={(e) => setAmount(e.target.value)} />
        <span className="muted small">{L.tbDsAmountHint}</span>
      </div>
      <div className="field">
        <label htmlFor="ds-method">{L.tbDsMethod}</label>
        <select id="ds-method" value={method} onChange={(e) => setMethod(e.target.value as DirectSaleBody['method'])}>
          {METHODS.map((m) => <option key={m} value={m}>{methodName(m, L)}</option>)}
        </select>
      </div>
      <div className="field"><label htmlFor="ds-note">{L.tbDsNote}</label><input id="ds-note" maxLength={200} value={note} onChange={(e) => setNote(e.target.value)} /></div>

      {p && (
        <div className="card inset" role="group" aria-label={L.tbDsBefore} data-testid="ds-check">
          <strong>{L.tbDsBefore}</strong>
          <table style={{ width: '100%' }}>
            <tbody>
              <tr><td>{L.tbDsListed}</td><td><strong>{p.text?.listed ?? p.listedPriceMmk}</strong></td></tr>
              <tr><td>{L.tbDsRate}</td><td><strong>{p.text?.rate ?? p.feeBp / 100 + '%'}</strong></td></tr>
              <tr><td>{L.tbDsFee}</td><td><strong>{p.text?.fee ?? p.feeMmk}</strong></td></tr>
            </tbody>
          </table>
          <p className="muted small" style={{ margin: '6px 0 0' }}>{p.feeBp === 0 ? L.tbDsNoFee : L.tbDsFeeNote}</p>
          {!fresh && <p className="error" role="status">{L.tbDsStale}</p>}
        </div>
      )}

      <div className="row" style={{ marginTop: 10 }}>
        <button type="button" className="secondary" disabled={!valid || pending} aria-busy={pending} onClick={check}>
          {p ? L.tbDsCheckAgain : L.tbDsCheck}
        </button>
        {fresh && (
          <button type="button" className="btn-gold" disabled={!valid || pending || !fresh} aria-busy={pending} onClick={save}>
            {L.tbDsSave}
          </button>
        )}
      </div>
    </div>
  );
}

/** The direct sales of the event, newest first. Owners and managers can cancel; finance members only read. */
export function DirectSaleList({
  orgId,
  eventId,
  lang,
  labels: L,
  rows,
  canEdit,
  canCancel,
  holdOnly,
}: {
  orgId: string;
  eventId: string;
  lang: Lang;
  labels: Labels;
  rows: DirectSaleRowView[];
  canEdit: boolean;
  /** The organizer may still cancel: before the start, or the event was cancelled before its start. Otherwise only support can. */
  canCancel: boolean;
  /** A cancelled event sells nothing, so there is no "back on sale" choice: one neutral confirm. */
  holdOnly: boolean;
}) {
  const [msg, setMsg] = useState<{ kind: 'error' | 'ok'; text: string } | null>(null);

  return (
    <>
      <h2>{L.tbDsList}</h2>
      <p className="muted">{L.tbDsListHint}</p>
      {!canEdit && rows.length > 0 && <p className="muted">{L.tbDsReadOnly}</p>}
      {canEdit && !canCancel && rows.some((r) => r.status === 'CONFIRMED') && <p className="muted">{L.tbDsOnlySupport}</p>}
      {msg && <div className={msg.kind === 'error' ? 'error' : 'ok'} role="status">{msg.text}</div>}
      <div className="table-card">
        {rows.length === 0 ? (
          <p className="muted">{L.tbDsNone}</p>
        ) : (
          <table>
            <thead>
              <tr><th>{L.tbDsColBuyer}</th><th>{L.tbDsColSeats}</th><th>{L.tbDsColAmount}</th><th>{L.tbDsColMethod}</th><th>{L.note}</th><th>{L.tbDsColBy}</th><th /></tr>
            </thead>
            <tbody>
              {rows.map((r) => {
                const cancelled = r.status === 'CANCELLED';
                const labelsOf = r.seats.map((s) => (lang === 'my' && s.labelMy) || s.label);
                return (
                  <tr key={r.orderId} className={cancelled ? 'dim' : undefined} data-testid="direct-sale-row">
                    <td>{r.buyer.name}<div className="muted small">{r.buyer.phone}</div></td>
                    <td>
                      {r.tables > 0 ? `${nTables(r.tables, L)} · ` : ''}{nPlaces(r.places, L)}
                      <details>
                        <summary className="muted small">{L.tbDsShowPlaces}</summary>
                        <div className="small">{labelsOf.join(', ')}</div>
                      </details>
                    </td>
                    <td>
                      <strong>{r.text.amount}</strong>
                      <div className="muted small">{L.tbDsTyped}</div>
                      {r.feeMmk > 0 && <div className="muted small">{cancelled ? fill(L.tbDsFeeReturned, { fee: r.text.fee }) : fill(L.tbDsFeeLine, { fee: r.text.fee, listed: r.text.listed })}</div>}
                    </td>
                    <td>{methodName(r.method, L)}</td>
                    <td>{r.note ?? ''}</td>
                    <td>
                      {r.recordedBy.name ?? '—'}
                      <div className="muted small">{r.text.created}</div>
                    </td>
                    <td style={{ minWidth: 200 }}>
                      {cancelled ? (
                        <span className="small">
                          <span className="badge CANCELLED">{L.tbDsCancelledBadge}</span>{' '}
                          {r.cancelOutcome === 'ON_HOLD' ? L.tbDsKeptHold : L.tbDsWentBack}
                          {r.text.cancelled && <div className="muted">{r.text.cancelled}</div>}
                        </span>
                      ) : (
                        canEdit && canCancel && <CancelSaleControl orgId={orgId} eventId={eventId} orderId={r.orderId} labels={L} holdOnly={holdOnly} onDone={() => setMsg({ kind: 'ok', text: L.tbDsCancelledOk })} />
                      )}
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        )}
      </div>
    </>
  );
}

/**
 * Cancel one direct sale: a button, then a confirm step with what happens to the places (back on sale or kept on hold;
 * only "keep on hold" when the event is cancelled, started or over). Used by the organizer's list and the admin's.
 */
export function CancelSaleControl({
  orgId,
  eventId,
  orderId,
  labels: L,
  holdOnly,
  onDone,
}: {
  orgId: string;
  eventId: string;
  orderId: string;
  labels: Labels;
  holdOnly: boolean;
  onDone?: () => void;
}) {
  const router = useRouter();
  const [pending, start] = useTransition();
  const [asking, setAsking] = useState(false);
  const [outcome, setOutcome] = useState<'ON_SALE' | 'ON_HOLD'>(holdOnly ? 'ON_HOLD' : 'ON_SALE');
  const [err, setErr] = useState<string | null>(null);

  const cancel = () => {
    setErr(null);
    start(async () => {
      const r = await cancelDirectSaleAction(orgId, eventId, orderId, holdOnly ? 'ON_HOLD' : outcome);
      if (r.ok) {
        setAsking(false);
        onDone?.();
        router.refresh();
      } else setErr(directSaleError(r, L));
    });
  };

  if (!asking) {
    return (
      <>
        <button type="button" className="secondary" disabled={pending} onClick={() => { setErr(null); setOutcome(holdOnly ? 'ON_HOLD' : 'ON_SALE'); setAsking(true); }}>{L.tbDsCancel}</button>
        {err && <div className="error small" role="status">{err}</div>}
      </>
    );
  }
  return (
    <div role="group" aria-label={L.tbDsCancelAsk}>
      {!holdOnly && (
        <>
          <strong className="small">{L.tbDsCancelAsk}</strong>
          <label className="check"><input type="radio" name={`out-${orderId}`} checked={outcome === 'ON_SALE'} onChange={() => setOutcome('ON_SALE')} /> {L.tbDsBackOnSale}</label>
          <label className="check"><input type="radio" name={`out-${orderId}`} checked={outcome === 'ON_HOLD'} onChange={() => setOutcome('ON_HOLD')} /> {L.tbDsKeepHold}</label>
        </>
      )}
      <p className="muted small">{L.tbDsCancelConfirm}</p>
      {err && <div className="error small" role="status">{err}</div>}
      <div className="row">
        <button type="button" className="danger" disabled={pending} aria-busy={pending} onClick={cancel}>{L.tbDsCancelDo}</button>
        <button type="button" className="secondary" disabled={pending} onClick={() => setAsking(false)}>{L.tbDsKeep}</button>
      </div>
    </div>
  );
}
