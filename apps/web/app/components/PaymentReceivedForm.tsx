import { recordPaymentReceivedAction } from '../admin/actions';
import { ActionForm } from './ActionForm';
import { fmtMmk, type t } from '../lib/i18n';

/** Admin: money an organizer paid back to Event 360 after direct-sale fees took the balance below zero. */
export function PaymentReceivedForm({ orgId, owedMmk, nowLocal, tr }: { orgId: string; owedMmk: number; nowLocal: string; tr: Awaited<ReturnType<typeof t>> }) {
  return (
    <div data-testid={`received-${orgId}`}>
      <strong>{tr.tbReceivedForm}</strong>
      <p className="muted small">{tr.tbReceivedHint.replace('{amount}', fmtMmk(-owedMmk, tr.lang))}</p>
      <ActionForm
        action={recordPaymentReceivedAction}
        submitLabel={tr.tbReceivedSave}
        confirm={tr.tbReceivedConfirm}
        okText={{ recorded: tr.tbReceivedDone }}
        errorText={{ moreThanOwed: tr.tbReceivedTooMuch }}
      >
        <input type="hidden" name="orgId" value={orgId} />
        <div className="grid">
          <div className="field"><label htmlFor={`pr-amt-${orgId}`}>{tr.pyAmount}</label><input id={`pr-amt-${orgId}`} name="amountMmk" type="number" min={1} max={-owedMmk} step={1} required defaultValue={-owedMmk} /></div>
          <div className="field"><label htmlFor={`pr-at-${orgId}`}>{tr.tbReceivedDate}</label><input id={`pr-at-${orgId}`} name="receivedAt" type="datetime-local" required defaultValue={nowLocal} /></div>
          <div className="field"><label htmlFor={`pr-ref-${orgId}`}>{tr.pyReference}</label><input id={`pr-ref-${orgId}`} name="reference" required minLength={1} maxLength={200} /></div>
          <div className="field"><label htmlFor={`pr-note-${orgId}`}>{tr.note}</label><input id={`pr-note-${orgId}`} name="note" maxLength={1000} /></div>
        </div>
      </ActionForm>
    </div>
  );
}
