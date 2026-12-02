import Link from 'next/link';
import { ActionForm } from '../../../components/ActionForm';
import { PageHeader } from '../../../components/PageHeader';
import { RecordPayout } from '../../../components/PayoutAdmin';
import { api } from '../../../lib/api';
import { fmtDate, fmtMmk, t, toLocalInput } from '../../../lib/i18n';
import { payoutLabels } from '../../../lib/payoutLabels';
import { PaymentReceivedForm } from '../../../components/PaymentReceivedForm';
import { CancelSaleControl } from '../../../components/DirectSales';
import { nPlaces, nTables } from '../../../lib/plural';
import type { EventDto } from '../../../lib/types';
import { adminInviteMemberAction, recordPayoutAction, setDirectSaleFeeAction, setKycAction } from '../../actions';

interface OrgDetail {
  id: string;
  name: string;
  slug: string;
  description: string | null;
  kycStatus: string;
  kycNote: string | null;
  verifiedAt: string | null;
  contactEmail: string | null;
  contactPhone: string | null;
  /** Direct-sale fee in basis points; shown only when above 0. */
  directSaleFeeBp?: number;
  members: { role: string; user: { id: string; email: string | null; displayName: string | null; phone: string | null } }[];
  invitations: { id: string; email: string; orgRole: string; expiresAt: string }[];
  _count: { events: number };
}
interface AdminDirectSale {
  orderId: string;
  status: 'CONFIRMED' | 'CANCELLED';
  event: { id: string; title: string; titleMy: string | null };
  buyer: { name: string; phone: string };
  places: number;
  tables: number;
  amountMmk: number;
  listedPriceMmk: number;
  feeMmk: number;
  feeBp: number;
  method: string;
  note: string | null;
  recordedBy: { id: string; name: string | null };
  createdAt: string;
  cancelledAt: string | null;
  aboveListed?: true;
}

export default async function OrgDetailPage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  const tr = await t();
  const [o, summary, sales] = await Promise.all([api<OrgDetail>(`/admin/organizations/${id}`), api<{ owedMmk: number; directSaleFeesMmk?: number; directSales?: { count: number; amountMmk: number; listedPriceMmk: number; feesMmk: number }; directSalesAboveListed?: number }>(`/admin/finance/organizations/${id}/summary`).catch(() => null), api<AdminDirectSale[]>(`/admin/finance/organizations/${id}/direct-sales`).catch(() => [] as AdminDirectSale[])]);
  // Whether each sale's event has started or ended decides the choice offered when support cancels (a fetch that fails reads as "keep on hold")
  const eventIds = [...new Set(sales.map((r) => r.event.id))];
  const events = new Map(
    await Promise.all(eventIds.map(async (eid) => [eid, await api<EventDto>(`/organizations/${id}/events/${eid}`).catch(() => null)] as const)),
  );
  const holdOnly = (eid: string) => {
    const e = events.get(eid);
    return !e || e.status === 'CANCELLED' || e.status === 'COMPLETED' || new Date(e.startsAt).getTime() <= Date.now();
  };
  const labels = Object.fromEntries(Object.entries(tr).filter(([k, v]) => typeof v === 'string' && /^(tb|st)[A-Z]/.test(k))) as Record<string, string>;
  return (
    <>
      <PageHeader
        breadcrumb={<Link href="/admin/organizations">← {tr.organizations}</Link>}
        title={o.name}
        badge={<span className={`badge ${o.kycStatus}`}>{tr.kycStatus[o.kycStatus]}</span>}
        subtitle={`${o.contactEmail ?? ''} · ${o.contactPhone ?? '—'} · ${o._count.events} ${tr.events}`}
      />
      <div className="card">
        {o.description && <p>{o.description}</p>}
        <p className="muted">{o.kycStatus === 'APPROVED' ? tr.verifiedNote : tr.unverifiedNote}</p>
        {o.kycNote && <p className="muted">{tr.note}: {o.kycNote}</p>}
        <div className="row">
          <ActionForm action={setKycAction} submitLabel={tr.verify}>
            <input type="hidden" name="id" value={o.id} />
            <input type="hidden" name="status" value="APPROVED" />
          </ActionForm>
          <ActionForm action={setKycAction} submitLabel={tr.unverify} variant="danger" className="row">
            <input type="hidden" name="id" value={o.id} />
            <input type="hidden" name="status" value="REJECTED" />
            <input name="note" placeholder={tr.note} style={{ width: 220 }} />
          </ActionForm>
        </div>
      </div>

      <h2>{tr.tbFeeRateTitle}</h2>
      <div className="card">
        <p className="muted">{tr.tbFeeRateHint}</p>
        <ActionForm action={setDirectSaleFeeAction} submitLabel={tr.save} okText={{ saved: tr.saved }} errorText={{ badRate: tr.tbFeeRateBad }}>
          <input type="hidden" name="id" value={o.id} />
          <div className="field"><label htmlFor="ds-fee">{tr.tbFeeRateLabel}</label><input id="ds-fee" name="percent" type="number" min={0} max={100} step={0.01} defaultValue={(o.directSaleFeeBp ?? 0) / 100} required /></div>
        </ActionForm>
      </div>

      {summary && (
        <>
          <h2>{tr.pyTitle}</h2>
          <div className="card">
            <div className="card-head">
              <strong>{o.name}</strong>
              {summary.owedMmk < 0 ? <span className="danger-text">{tr.tbOwesEvent360}: <strong>{fmtMmk(-summary.owedMmk, tr.lang)}</strong></span> : <span>{tr.owed}: <strong>{fmtMmk(summary.owedMmk, tr.lang)}</strong></span>}
            </div>
            {summary.directSales && (
              <p className="muted" data-testid="org-direct">
                {tr.tbPaidOutside}: {summary.directSales.count} · {fmtMmk(summary.directSales.amountMmk, tr.lang)} ({tr.tbDsTyped}) · {tr.tbDsListed}: {fmtMmk(summary.directSales.listedPriceMmk, tr.lang)} · {tr.tbFeesLine}: {fmtMmk(summary.directSales.feesMmk, tr.lang)}
                {(summary.directSalesAboveListed ?? 0) > 0 && <span className="error-text"> · {tr.tbAboveListedCount.replace('{n}', String(summary.directSalesAboveListed))}</span>}
              </p>
            )}
            {summary.owedMmk < 0 ? (
              <PaymentReceivedForm orgId={o.id} owedMmk={summary.owedMmk} nowLocal={toLocalInput(new Date())} tr={tr} />
            ) : (
              <RecordPayout orgId={o.id} orgName={o.name} owedMmk={summary.owedMmk} defaultPaidAt={toLocalInput(new Date())} action={recordPayoutAction} labels={payoutLabels(tr)} errorText={{ alreadyVoided: tr.pyAlreadyVoided, balanceNegative: tr.tbBalanceNegative }} />
            )}
          </div>
        </>
      )}

      {sales.length > 0 && (
        <>
          <h2 id="direct-sales">{tr.tbAdmList}</h2>
          <p className="muted">{tr.tbAdminDirectNote}</p>
          <div className="table-card" data-testid="admin-direct-sales">
            <table>
              <thead>
                <tr><th>{tr.event}</th><th>{tr.tbDsColBuyer}</th><th>{tr.tbDsColSeats}</th><th>{tr.tbDsColAmount} ({tr.tbDsTyped})</th><th>{tr.tbDsListed}</th><th>{tr.tbDsFee}</th><th>{tr.tbDsColBy}</th><th /></tr>
              </thead>
              <tbody>
                {sales.map((r) => (
                  <tr key={r.orderId} className={r.status === 'CANCELLED' ? 'dim' : undefined}>
                    <td>{(tr.lang === 'my' && r.event.titleMy) || r.event.title}</td>
                    <td>{r.buyer.name}<div className="muted small">{r.buyer.phone}</div></td>
                    <td>{r.tables > 0 ? `${nTables(r.tables, labels)} · ` : ''}{nPlaces(r.places, labels)}</td>
                    <td>
                      <strong>{fmtMmk(r.amountMmk, tr.lang)}</strong>
                      {r.aboveListed && <div><span className="badge REJECTED">{tr.tbAboveListed}</span></div>}
                    </td>
                    <td>{fmtMmk(r.listedPriceMmk, tr.lang)}</td>
                    <td>
                      {fmtMmk(r.feeMmk, tr.lang)} <span className="muted small">({(r.feeBp / 100).toString()}%)</span>
                      {r.status === 'CANCELLED' && r.feeMmk > 0 && <div className="muted small">{tr.tbDsFeeReturned.replace('{fee}', fmtMmk(r.feeMmk, tr.lang))}</div>}
                    </td>
                    <td>
                      {r.recordedBy.name ?? '—'}
                      <div className="muted small">{fmtDate(r.createdAt, tr.lang)}</div>
                      {r.status === 'CANCELLED' && <div className="small"><span className="badge CANCELLED">{tr.tbDsCancelledBadge}</span>{r.cancelledAt ? ` ${fmtDate(r.cancelledAt, tr.lang)}` : ''}</div>}
                    </td>
                    <td style={{ minWidth: 200 }}>
                      {r.status === 'CONFIRMED' && <CancelSaleControl orgId={id} eventId={r.event.id} orderId={r.orderId} labels={labels} holdOnly={holdOnly(r.event.id)} />}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </>
      )}

      <h2>{tr.members}</h2>
      <div className="table-card">
        <table>
          <tbody>
            {o.members.map((m) => (
              <tr key={m.user.id}>
                <td>{m.user.displayName ?? '—'}</td>
                <td>{m.user.email ?? m.user.phone}</td>
                <td>{tr.roles[m.role] ?? m.role}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {o.invitations.length > 0 && (
        <>
          <h2>{tr.pendingInvites}</h2>
          <div className="card">
            <ul className="fine-list">
              {o.invitations.map((i) => (
                <li key={i.id}>{i.email} — {tr.roles[i.orgRole]} ({fmtDate(i.expiresAt, tr.lang)})</li>
              ))}
            </ul>
          </div>
        </>
      )}

      <h2>{tr.inviteMember}</h2>
      <div className="card">
        <ActionForm
          action={adminInviteMemberAction}
          submitLabel={tr.inviteMember}
          variant="gold"
          inviteLabels={{ text: tr.inviteLink, copy: tr.copy }}
        >
          <input type="hidden" name="orgId" value={o.id} />
          <div className="grid">
            <div className="field"><label>{tr.email}</label><input name="email" type="email" required /></div>
            <div className="field">
              <label>{tr.role}</label>
              <select name="role" defaultValue="ORG_MANAGER">
                {['ORG_OWNER', 'ORG_MANAGER', 'ORG_FINANCE'].map((r) => <option key={r} value={r}>{tr.roles[r]}</option>)}
              </select>
            </div>
          </div>
        </ActionForm>
      </div>
    </>
  );
}
