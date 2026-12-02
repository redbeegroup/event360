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
  groupFilter,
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
  /** The guest list's `?group=` filter, kept in the links so changing one guest does not drop it. */
  groupFilter?: string | null;
}) {
  const name = (g: { name: string; nameMy: string | null }) => (lang === 'my' && g.nameMy) || g.name;
  const base = `/organizer/${orgId}/events/${eventId}`;
  const keep = groupFilter ? `group=${groupFilter}` : '';
  const openHref = `${base}?${keep ? `${keep}&` : ''}guest=${ticketId}#guest-${ticketId}`;
  const closeHref = `${base}${keep ? `?${keep}` : ''}#guest-${ticketId}`;
  // The checkbox list is rebuilt when the saved groups change (so it shows them after a reset), the form around it is not:
  // remounting the form would drop its "Saved" message
  const groupsKey = `${groups.map((g) => g.id).join(',')}:${overridden ? 1 : 0}`;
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
        <p style={{ margin: '6px 0 0' }}><Link href={openHref} scroll={false}>{labels.edit}</Link></p>
      )}
      {canEdit && editing && (
        <div style={{ marginTop: 6 }}>
          <ActionForm action={setTicketGroupsAction} submitLabel={labels.save} variant="secondary" okText={okText}>
            {hidden}
            <div key={groupsKey}>
              {allGroups.map((g) => (
                <label key={g.id} className="check">
                  <input type="checkbox" name="groupIds" value={g.id} defaultChecked={groups.some((x) => x.id === g.id)} /> {name(g)}
                </label>
              ))}
            </div>
          </ActionForm>
          {/* Stays mounted after it has reset (button gone) so its "Saved" message is not lost with it */}
          <ActionForm action={resetTicketGroupsAction} submitLabel={labels.reset} variant="secondary" okText={okText} submitHidden={!overridden}>{hidden}</ActionForm>
          <p style={{ margin: '6px 0 0' }}><Link href={closeHref} scroll={false}>{labels.close}</Link></p>
        </div>
      )}
    </div>
  );
}
