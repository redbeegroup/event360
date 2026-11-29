import Link from 'next/link';
import { ActionForm } from './ActionForm';
import { resetTicketGroupsAction, setTicketGroupsAction } from '../organizer/actions';

export interface TicketGroupsLabels {
  edit: string;
  save: string;
  reset: string;
  byHand: string;
  none: string;
  close: string;
}

/**
 * A guest's groups. Every row only shows labels and a "Change" link; the form (a client component with a checkbox
 * per group) is built for the one row that was opened (`?guest=<ticketId>`), so a long guest list hydrates nothing per row.
 */
export function TicketGroupsControl({
  orgId,
  eventId,
  ticketId,
  groups,
  overridden,
  allGroups,
  lang,
  canEdit,
  editing,
  labels,
  okText,
}: {
  orgId: string;
  eventId: string;
  ticketId: string;
  groups: { id: string; name: string; nameMy: string | null; color: string | null }[];
  overridden: boolean;
  allGroups: { id: string; name: string; nameMy: string | null; color: string | null }[];
  lang: 'en' | 'my';
  canEdit: boolean;
  editing: boolean;
  labels: TicketGroupsLabels;
  okText: Record<string, string>;
}) {
  const name = (g: { name: string; nameMy: string | null }) => (lang === 'my' && g.nameMy) || g.name;
  const base = `/organizer/${orgId}/events/${eventId}`;
  const hidden = (
    <>
      <input type="hidden" name="orgId" value={orgId} />
      <input type="hidden" name="eventId" value={eventId} />
      <input type="hidden" name="ticketId" value={ticketId} />
    </>
  );
  return (
    <div id={`guest-${ticketId}`}>
      <div className="row" style={{ gap: 6 }}>
        {groups.length === 0 ? <span className="muted">{labels.none}</span> : groups.map((g) => (
          <span key={g.id} className="badge" style={g.color ? { borderLeft: `6px solid ${g.color}` } : undefined}>{name(g)}</span>
        ))}
        {overridden && <span className="badge badge-gold">{labels.byHand}</span>}
      </div>
      {canEdit && allGroups.length > 0 && !editing && (
        <p style={{ margin: '6px 0 0' }}><Link href={`${base}?guest=${ticketId}#guest-${ticketId}`} scroll={false}>{labels.edit}</Link></p>
      )}
      {canEdit && editing && (
        <div style={{ marginTop: 6 }}>
          <ActionForm action={setTicketGroupsAction} submitLabel={labels.save} variant="secondary" okText={okText}>
            {hidden}
            {allGroups.map((g) => (
              <label key={g.id} className="check">
                <input type="checkbox" name="groupIds" value={g.id} defaultChecked={groups.some((x) => x.id === g.id)} /> {name(g)}
              </label>
            ))}
          </ActionForm>
          {overridden && (
            <ActionForm action={resetTicketGroupsAction} submitLabel={labels.reset} variant="secondary" okText={okText}>{hidden}</ActionForm>
          )}
          <p style={{ margin: '6px 0 0' }}><Link href={`${base}#guest-${ticketId}`} scroll={false}>{labels.close}</Link></p>
        </div>
      )}
    </div>
  );
}
