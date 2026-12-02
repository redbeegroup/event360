import { ActionForm } from '../../components/ActionForm';
import { PageHeader } from '../../components/PageHeader';
import { api } from '../../lib/api';
import { fmtDate, fmtMmk, pick, t } from '../../lib/i18n';

type Tr = Awaited<ReturnType<typeof t>>;

/** English text, then the Myanmar text under it when there is one. */
function Both({ en, my }: { en?: string | null; my?: string | null }) {
  if (!en && !my) return null;
  return (
    <>
      {en && <span style={{ whiteSpace: 'pre-wrap' }}>{en}</span>}
      {my && <span lang="my" className={en ? 'muted' : undefined} style={{ whiteSpace: 'pre-wrap', display: 'block' }}>{my}</span>}
    </>
  );
}

/** Read-only look at the conference guide and community settings of an event under review. Platform admins only (this page). */
function GuideReview({ e, tr }: { e: EventDto; tr: Tr }) {
  const groupName = new Map((e.groups ?? []).map((g) => [g.id, pick(tr.lang, g.name, g.nameMy)]));
  const typeName = new Map(e.ticketTypes.map((x) => [x.id, pick(tr.lang, x.name, x.nameMy)]));
  const speakerName = new Map((e.performers ?? []).map((x) => [x.id, pick(tr.lang, x.name, x.nameMy)]));
  const extras = (e.sessions ?? []).filter((x) => x.kind || x.kindMy || x.dressCode || x.dressCodeMy || x.doorsAt || x.note || x.noteMy || x.groupIds?.length || x.performerIds?.length);
  return (
    <>
      {e.conferenceGuide && (
        <>
          <h3>{tr.rvGuide}</h3>
          <details>
            <summary>{tr.rvGroups} ({(e.groups ?? []).length})</summary>
            {(e.groups ?? []).length === 0 && <p className="muted">{tr.rvNone}</p>}
            {(e.groups ?? []).map((g) => (
              <p key={g.id}>
                <span className="badge" style={g.color ? { borderLeft: `6px solid ${g.color}` } : undefined}>{g.name}{g.nameMy ? ` · ${g.nameMy}` : ''}</span>{' '}
                {(g.ticketTypeIds ?? []).length === 0 ? <span className="muted">{tr.rvNoTickets}</span> : (g.ticketTypeIds ?? []).map((id) => <span key={id} className="badge">{typeName.get(id) ?? id}</span>)}
              </p>
            ))}
          </details>
          <details>
            <summary>{tr.rvSessions} ({extras.length})</summary>
            {extras.length === 0 && <p className="muted">{tr.rvNone}</p>}
            {extras.map((x) => (
              <div key={x.id} className="card inset">
                <strong>{pick(tr.lang, x.title, x.titleMy)}</strong>
                {(x.kind || x.kindMy) && <div><Both en={x.kind} my={x.kindMy} /></div>}
                {(x.dressCode || x.dressCodeMy) && <div><span className="muted">{tr.cgDress}: </span><Both en={x.dressCode} my={x.dressCodeMy} /></div>}
                {x.doorsAt && <div><span className="muted">{tr.cgDoors}: </span>{fmtDate(x.doorsAt, tr.lang)}</div>}
                {(x.note || x.noteMy) && <div><span className="muted">{tr.cgNote}: </span><Both en={x.note} my={x.noteMy} /></div>}
                {!!x.groupIds?.length && <div><span className="muted">{tr.rvSessionGroups}: </span>{x.groupIds.map((id) => groupName.get(id) ?? id).join(', ')}</div>}
                {!!x.performerIds?.length && <div><span className="muted">{tr.rvSessionSpeakers}: </span>{x.performerIds.map((id) => speakerName.get(id) ?? id).join(', ')}</div>}
              </div>
            ))}
          </details>
          <details>
            <summary>{tr.rvDays} ({(e.dayNotes ?? []).length})</summary>
            {(e.dayNotes ?? []).length === 0 && <p className="muted">{tr.rvNone}</p>}
            {(e.dayNotes ?? []).map((n) => (
              <div key={n.day} className="card inset">
                <strong>{n.day}</strong>{(n.title || n.titleMy) && <> · <Both en={n.title} my={n.titleMy} /></>}
                <div><Both en={n.body} my={n.bodyMy} /></div>
              </div>
            ))}
          </details>
          <details>
            <summary>{tr.rvCards} ({(e.infoCards ?? []).length})</summary>
            {(e.infoCards ?? []).length === 0 && <p className="muted">{tr.rvNone}</p>}
            {(e.infoCards ?? []).map((c) => (
              <div key={c.id} className="card inset">
                <span className={c.isPublic ? 'badge badge-gold' : 'badge'}>{c.isPublic ? tr.rvCardPublic : tr.rvCardHolders}</span>{' '}
                {c.kind === 'EMERGENCY' && <span className="badge">{tr.cgEmergencyTag}</span>}{' '}
                {c.kind === 'CONTACT' && <span className="badge">{tr.cgTeamTag}</span>}
                <div><strong><Both en={c.title} my={c.titleMy} /></strong></div>
                {(c.body || c.bodyMy) && <div><Both en={c.body} my={c.bodyMy} /></div>}
                {c.phones.length > 0 && <ul className="fine-list">{c.phones.map((p, i) => <li key={i}>{p.label}{p.labelMy ? ` · ${p.labelMy}` : ''}: {p.number}</li>)}</ul>}
              </div>
            ))}
          </details>
        </>
      )}
      {e.community && (
        <>
          <h3>{tr.rvCommunity}</h3>
          {e.attendeeListMode === 'DEFAULT_LISTED' && <div className="error"><strong>{tr.cmModeDefault}</strong>: {tr.rvDefaultHighlight}</div>}
          <details>
            <summary>{tr.rvListMode}</summary>
            {e.attendeeListMode !== 'DEFAULT_LISTED' && <p>{tr.cmModeOptIn}</p>}
            <p>{tr.rvNeedsLeads}: <strong>{e.needsLeads ? tr.rvOn : tr.rvOff}</strong></p>
            <p>{e.companiesPublic ? tr.rvCompaniesPublic : tr.rvCompaniesNotPublic}</p>
          </details>
          <details>
            <summary>{tr.rvCompanies} ({(e.companies ?? []).length})</summary>
            {(e.companies ?? []).length === 0 && <p className="muted">{tr.rvNone}</p>}
            {(e.companies ?? []).map((c) => (
              <div key={c.id} className="card inset">
                <strong><Both en={c.name} my={c.nameMy} /></strong>
                {(c.label || c.labelMy) && <div><Both en={c.label} my={c.labelMy} /></div>}
                {(c.description || c.descriptionMy) && <div><Both en={c.description} my={c.descriptionMy} /></div>}
                {c.website && <div className="muted">{c.website}</div>}
                {c.groupIds.length > 0 && <div className="muted">{c.groupIds.map((id) => groupName.get(id) ?? id).join(', ')}</div>}
                {!e.companiesPublic && <div className="muted small">{tr.rvNotPublicTag}</div>}
              </div>
            ))}
          </details>
        </>
      )}
    </>
  );
}
import type { EventDto } from '../../lib/types';
import { approveEventAction, rejectEventAction } from '../actions';

export default async function ModerationPage() {
  const tr = await t();
  const events = await api<EventDto[]>('/admin/events?status=SUBMITTED');
  return (
    <>
      <PageHeader title={tr.moderation} />
      {events.length === 0 && <p className="muted">{tr.noEventsToReview}</p>}
      {events.map((e) => (
        <div className="card" key={e.id}>
          {e.coverImageUrl && <img className="cover" src={e.coverImageUrl} alt="" />}
          <h2>{pick(tr.lang, e.title, e.titleMy)}</h2>
          <p className="muted">
            {e.organization.name} · {pick(tr.lang, e.category.nameEn, e.category.nameMy)} · {tr.formats[e.format]} ·{' '}
            {fmtDate(e.startsAt, tr.lang)}
            {e.venue && <> · {e.venue.name}, {e.venue.city}</>}
          </p>
          {e.titleMy && tr.lang === 'en' && <p>{e.titleMy}</p>}
          <p>{pick(tr.lang, e.summary, e.summaryMy)}</p>
          {e.description && <details><summary>{tr.descriptionEn}</summary><p style={{ whiteSpace: 'pre-wrap' }}>{e.description}</p></details>}
          {e.descriptionMy && <details><summary>{tr.descriptionMy}</summary><p style={{ whiteSpace: 'pre-wrap' }}>{e.descriptionMy}</p></details>}
          <div className="row">
            {e.ticketTypes.map((tt) => (
              <span key={tt.id} className="badge">
                {pick(tr.lang, tt.name, tt.nameMy)} · {tt.priceMmk === 0 ? tr.free : fmtMmk(tt.priceMmk, tr.lang)} · {tt.quota}
              </span>
            ))}
          </div>
          <GuideReview e={e} tr={tr} />
          <div className="row">
            <ActionForm action={approveEventAction} submitLabel={tr.approve}>
              <input type="hidden" name="id" value={e.id} />
            </ActionForm>
            <ActionForm action={rejectEventAction} submitLabel={tr.reject} variant="danger" className="row">
              <input type="hidden" name="id" value={e.id} />
              <input name="reason" placeholder={tr.reason} required minLength={3} style={{ width: 260 }} />
            </ActionForm>
          </div>
        </div>
      ))}
    </>
  );
}
