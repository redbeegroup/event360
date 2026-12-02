import { EventHeader } from '../../../../../components/EventHeader';
import { SeatsManager, type Counts, type GuestRow, type SeatRow, type TypeRow } from '../../../../../components/SeatsManager';
import { api } from '../../../../../lib/api';
import { fmtDate, fmtMmk, t } from '../../../../../lib/i18n';
import type { DirectSaleRowView } from '../../../../../components/DirectSales';
import type { Layout } from '../../../../../lib/seat-layout';
import type { EventDto } from '../../../../../lib/types';
import type { DirectSaleRow, SeatRule } from '../../../../actions';

export const dynamic = 'force-dynamic';

/** The server's rule: an organizer cancels a direct sale before the event starts, or when the event was cancelled before its start. */
function organizerMayCancel(e: EventDto): boolean {
  const starts = new Date(e.startsAt).getTime();
  if (e.status !== 'COMPLETED' && starts > Date.now()) return true;
  return e.status === 'CANCELLED' && !!e.cancelledAt && new Date(e.cancelledAt).getTime() < starts;
}

interface Overview {
  layout: Layout | null;
  versionId: string | null;
  rules: { sectionKey: string; rowLabel: string | null; ticketTypeId: string }[];
  counts: Record<string, Counts>;
  colors?: Record<string, string>;
  seats: SeatRow[];
}

export default async function SeatsPage({ params, searchParams }: { params: Promise<{ orgId: string; id: string }>; searchParams: Promise<{ pdf?: string }> }) {
  const { orgId, id } = await params;
  const { pdf } = await searchParams;
  const base = `/organizations/${orgId}/events/${id}`;
  const [tr, e, ov, guests, sales, codes] = await Promise.all([
    t(),
    api<EventDto>(base),
    api<Overview>(`${base}/seating`),
    api<GuestRow[]>(`${base}/seating/guests`).catch(() => [] as GuestRow[]),
    api<DirectSaleRow[]>(`${base}/seating/direct-sales`).catch(() => null), // null = may not read them
    api<unknown>(`${base}/crew-codes`).catch(() => null), // null = not an editor (same check as the event page)
  ]);
  const labels = Object.fromEntries(
    Object.entries(tr).filter(([k, v]) => typeof v === 'string' && (/^(st|sm|tb|sh)[A-Z]/.test(k) || ['name', 'phone', 'status', 'note'].includes(k))),
  ) as Record<string, string>;
  const types: TypeRow[] = e.ticketTypes.map((x) => ({ id: x.id, name: x.name, nameMy: x.nameMy, ...(x.unit === 'TABLE' ? { unit: 'TABLE' as const } : {}) }));
  const rules: SeatRule[] = ov.rules.map((r) => ({ sectionKey: r.sectionKey, ...(r.rowLabel != null ? { rowLabel: r.rowLabel } : {}), ticketTypeId: r.ticketTypeId }));

  return (
    <>
      <EventHeader orgId={orgId} event={e} active="seats" seats />
      {pdf === 'failed' && <div className="error" role="alert">{tr.stPdfFailed}</div>}
      {!ov.layout ? (
        <div className="card"><p className="muted">{tr.stNoMap}</p></div>
      ) : types.length === 0 ? (
        <div className="card"><p className="muted">{tr.stNoTypes}</p></div>
      ) : (
        <SeatsManager
          orgId={orgId}
          eventId={id}
          lang={tr.lang}
          labels={labels}
          layout={ov.layout}
          types={types}
          rules={rules}
          seats={ov.seats}
          counts={ov.counts}
          colors={ov.colors ?? {}}
          guests={guests}
          directSales={(sales ?? []).map((r): DirectSaleRowView => ({
            ...r,
            text: { amount: fmtMmk(r.amountMmk, tr.lang), fee: fmtMmk(r.feeMmk, tr.lang), listed: fmtMmk(r.listedPriceMmk, tr.lang), created: fmtDate(r.createdAt, tr.lang), cancelled: r.cancelledAt ? fmtDate(r.cancelledAt, tr.lang) : null },
          }))}
          canSeeSales={sales !== null}
          canCancel={organizerMayCancel(e)}
          holdOnly={e.status === 'CANCELLED'}
          canEdit={codes !== null}
        />
      )}
    </>
  );
}
