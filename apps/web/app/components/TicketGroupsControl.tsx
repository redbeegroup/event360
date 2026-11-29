import { ActionForm } from './ActionForm';
import { resetTicketGroupsAction, setTicketGroupsAction } from '../organizer/actions';

export interface TicketGroupsLabels {
  edit: string;
  save: string;
  reset: string;
  byHand: string;
  none: string;
}

/** A guest's groups, and (for owners and managers) a control to set them by hand or go back to the ticket type's groups. */
export function TicketGroupsControl({
  orgId,
  eventId,
  ticketId,
  groups,
  overridden,
  allGroups,
  lang,
  canEdit,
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
  labels: TicketGroupsLabels;
  okText: Record<string, string>;
}) {
  const name = (g: { name: string; nameMy: string | null }) => (lang === 'my' && g.nameMy) || g.name;
  const hidden = (
    <>
      <input type="hidden" name="orgId" value={orgId} />
      <input type="hidden" name="eventId" value={eventId} />
      <input type="hidden" name="ticketId" value={ticketId} />
    </>
  );
  return (
    <div>
      <div className="row" style={{ gap: 6 }}>
        {groups.length === 0 ? <span className="muted">{labels.none}</span> : groups.map((g) => (
          <span key={g.id} className="badge" style={g.color ? { borderLeft: `6px solid ${g.color}` } : undefined}>{name(g)}</span>
        ))}
        {overridden && <span className="badge badge-gold">{labels.byHand}</span>}
      </div>
      {canEdit && allGroups.length > 0 && (
        <details style={{ marginTop: 6 }}>
          <summary>{labels.edit}</summary>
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
        </details>
      )}
    </div>
  );
}
