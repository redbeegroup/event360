import Link from 'next/link';
import { ApiError, api } from '../lib/api';
import { isUuid } from '../lib/community';
import { fmtDate } from '../lib/i18n';
import type { ContactDto, ModerationPostDto, StaffPersonDto } from '../lib/types';
import { removeAttendeeAction, removePostAction, restoreAttendeeAction } from '../organizer/actions';
import { ActionForm } from './ActionForm';

type Tr = Awaited<ReturnType<typeof import('../lib/i18n').t>>;

export interface ModerationQuery {
  view: 'people' | 'posts';
  q?: string;
  state?: string;
  cursor?: string;
  person?: string;
  post?: string;
  done?: string;
}

const initial = (name: string) => Array.from(name.trim())[0]?.toUpperCase() ?? '—';

/**
 * Attendee list and posts for the organizer's staff. One page at a time from the API, on demand (`?community=people|posts`);
 * there is no export, and no form is built per row: a person or post opens in one panel (`?person=` / `?post=`).
 */
export async function CommunityModeration({ orgId, eventId, query, tr, canRemove, okText }: {
  orgId: string; eventId: string; query: ModerationQuery; tr: Tr; canRemove: boolean; okText: Record<string, string>;
}) {
  const base = `/organizer/${orgId}/events/${eventId}`;
  const state = query.state === 'LISTED' || query.state === 'REMOVED' ? query.state : '';
  const q = (query.q ?? '').slice(0, 60);
  const href = (p: Partial<ModerationQuery>, hash: string) => {
    const sp = new URLSearchParams({ community: query.view });
    const m = { q, state, cursor: query.cursor, ...p };
    for (const k of ['q', 'state', 'cursor', 'person', 'post'] as const) if (m[k]) sp.set(k, m[k]!);
    return `${base}?${sp.toString()}#${hash}`;
  };
  const hidden = (
    <>
      <input type="hidden" name="orgId" value={orgId} />
      <input type="hidden" name="eventId" value={eventId} />
    </>
  );
  const fail = (e: unknown) => {
    if (e instanceof ApiError) return <div className="error">{e.status === 404 ? tr.cmErrNotFound : e.status === 400 ? tr.cmErrInvalid : tr.cmErrGeneric}</div>;
    throw e; // keeps Next's redirect to /login working
  };
  const tabs = (
    <div className="row" style={{ marginBottom: 12 }}>
      <Link className={`btn ${query.view === 'people' ? '' : 'btn-outline'}`} href={`${base}?community=people#community-view`}>{tr.cmModeTitle}</Link>
      <Link className={`btn ${query.view === 'posts' ? '' : 'btn-outline'}`} href={`${base}?community=posts#community-view`}>{tr.cmPostsTitle}</Link>
      <Link href={`${base}#community`}>{tr.cmClose}</Link>
    </div>
  );

  if (query.view === 'people') {
    const sp = new URLSearchParams();
    if (q) sp.set('q', q);
    if (state) sp.set('state', state);
    if (query.cursor) sp.set('cursor', query.cursor);
    let page: { items: StaffPersonDto[]; nextCursor: string | null } | null = null;
    let problem: React.ReactNode = null;
    try {
      page = await api(`/organizations/${orgId}/events/${eventId}/community/attendees${sp.size ? `?${sp}` : ''}`);
    } catch (e) {
      problem = fail(e);
    }
    // The opened person: from the page when it is there; a listed person's page (shown contacts) otherwise
    const personId = isUuid(query.person) ? query.person : null;
    let opened: (StaffPersonDto & { contacts?: ContactDto[] }) | null = null;
    let openedGone = false;
    if (personId) {
      const row = page?.items.find((x) => x.userId === personId);
      if (row?.state === 'REMOVED') opened = row;
      else {
        try {
          opened = await api(`/organizations/${orgId}/events/${eventId}/community/attendees/${personId}`);
        } catch (e) {
          if (e instanceof ApiError && e.status === 404) openedGone = true;
          else problem = fail(e);
        }
      }
    }
    return (
      <div id="community-view">
        {tabs}
        <p className="muted">{tr.cmModHint}</p>
        <form method="get" action={`${base}#community-view`} className="row" style={{ marginBottom: 12 }}>
          <input type="hidden" name="community" value="people" />
          <input name="q" defaultValue={q} maxLength={60} aria-label={tr.cmSearchLabel} placeholder={tr.cmSearchLabel} style={{ maxWidth: 260 }} />
          <select name="state" defaultValue={state} aria-label={tr.cmStateLabel} style={{ maxWidth: 180 }}>
            <option value="">{tr.cmStateAll}</option>
            <option value="LISTED">{tr.cmStateListed}</option>
            <option value="REMOVED">{tr.cmStateRemoved}</option>
          </select>
          <button type="submit" className="secondary">{tr.search}</button>
        </form>
        {problem}
        {query.done === 'restored' && <div className="ok">{tr.cmRestored}</div>}
        {openedGone && <p className="muted">{tr.cmPersonGone}</p>}
        {opened && (
          <div className="card inset" id="community-person">
            <div className="row" style={{ gap: 12, alignItems: 'flex-start' }}>
              {opened.state === 'LISTED' && opened.photoUrl ? (
                // eslint-disable-next-line @next/next/no-img-element
                <img src={`${base}/community/photo/${opened.userId}`} alt="" className="thumb" width={72} height={72} />
              ) : (
                <span className="badge" aria-hidden>{initial(opened.name)}</span>
              )}
              <div>
                <h3 style={{ margin: 0 }}>{opened.name || tr.cmNoName}</h3>
                {opened.state === 'REMOVED' ? (
                  <p><span className="badge CANCELLED">{tr.cmRemovedTag}</span></p>
                ) : (
                  <>
                    <p className="muted">{[opened.jobTitle, opened.company].filter(Boolean).join(' · ')}</p>
                    {opened.headline && <p>{opened.headline}</p>}
                    <h4>{tr.cmContacts}</h4>
                    {opened.contacts?.length ? (
                      <ul className="fine-list">{opened.contacts.map((c, i) => <li key={i}>{c.label ? `${c.label}: ` : ''}{c.value}</li>)}</ul>
                    ) : (
                      <p className="muted">{tr.cmNoContacts}</p>
                    )}
                  </>
                )}
              </div>
            </div>
            {canRemove && (
              // One form for both states, so its "Saved" message survives the re-fetch that swaps Remove for Restore
              <>
                <p className="muted small">{opened.state === 'LISTED' ? tr.cmRemoveHint : tr.cmRestoreHint}</p>
                <ActionForm
                  action={opened.state === 'LISTED' ? removeAttendeeAction : restoreAttendeeAction}
                  submitLabel={opened.state === 'LISTED' ? tr.cmRemovePerson : tr.cmRestore}
                  variant={opened.state === 'LISTED' ? 'danger' : 'secondary'}
                  confirm={opened.state === 'LISTED' ? tr.cmRemoveConfirm : undefined}
                  okText={okText}
                >
                  {hidden}<input type="hidden" name="userId" value={opened.userId} />
                </ActionForm>
              </>
            )}
            <p style={{ margin: '8px 0 0' }}><Link href={href({ person: undefined }, 'community-view')}>{tr.cmClose}</Link></p>
          </div>
        )}
        {page && (page.items.length === 0 ? (
          <p className="muted">{page.nextCursor ? tr.cmEmptyPage : tr.cmNoPeople}</p>
        ) : (
          <div className="table-card">
            <table>
              <tbody>
                {page.items.map((p) => (
                  <tr key={p.userId} className={p.state === 'REMOVED' ? 'dim' : undefined}>
                    <td style={{ width: 40 }}><span className="badge" aria-hidden>{initial(p.name)}</span></td>
                    <td>
                      <strong>{p.name || tr.cmNoName}</strong>
                      {p.state === 'LISTED' && (p.company || p.jobTitle) && <div className="muted small">{[p.jobTitle, p.company].filter(Boolean).join(' · ')}</div>}
                    </td>
                    <td>
                      {p.state === 'REMOVED' ? <span className="badge CANCELLED">{tr.cmRemovedTag}</span> : p.source === 'DEFAULT' || p.listedByDefault ? <span className="badge badge-gold">{tr.cmByDefault}</span> : <span className="badge">{tr.cmJoined}</span>}
                    </td>
                    <td><Link href={href({ person: p.userId }, 'community-person')}>{p.state === 'REMOVED' ? tr.cmRestore : tr.cmOpen}</Link></td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        ))}
        <div className="row">
          {query.cursor && <Link href={href({ cursor: undefined, person: undefined }, 'community-view')}>{tr.cmFirst}</Link>}
          {page?.nextCursor && <Link href={href({ cursor: page.nextCursor, person: undefined }, 'community-view')}>{tr.cmNext}</Link>}
        </div>
      </div>
    );
  }

  // Posts: reported first, 30 per page
  let posts: { items: ModerationPostDto[]; nextCursor: string | null } | null = null;
  let problem: React.ReactNode = null;
  try {
    posts = await api(`/organizations/${orgId}/events/${eventId}/community/posts${query.cursor ? `?${new URLSearchParams({ cursor: query.cursor })}` : ''}`);
  } catch (e) {
    problem = fail(e);
  }
  const openPost = isUuid(query.post) ? posts?.items.find((x) => x.id === query.post) : undefined;
  return (
    <div id="community-view">
      {tabs}
      <p className="muted">{tr.cmPostsHint}</p>
      {query.done === 'post-removed' && <div className="ok">{tr.cmPostRemovedDone}</div>}
      {problem}
      {openPost && !openPost.removedAt && !openPost.deletedByAuthor && canRemove && (
        <div className="card inset" id="community-post">
          <p style={{ whiteSpace: 'pre-wrap' }}>{openPost.body}</p>
          <ActionForm action={removePostAction} submitLabel={tr.cmRemovePost} variant="danger" confirm={tr.cmRemovePostConfirm} okText={okText}>
            {hidden}<input type="hidden" name="postId" value={openPost.id} />
          </ActionForm>
          <p style={{ margin: '8px 0 0' }}><Link href={href({ post: undefined }, 'community-view')}>{tr.cmClose}</Link></p>
        </div>
      )}
      {posts && (posts.items.length === 0 ? (
        <p className="muted">{posts.nextCursor ? tr.cmEmptyPage : tr.cmNoPosts}</p>
      ) : (
        posts.items.map((p) => (
          <div key={p.id} className={`card inset${p.removedAt || p.deletedByAuthor ? ' dim' : ''}`}>
            <div className="row">
              <span className="badge">{p.kind === 'NEED' ? tr.cmPostNeed : tr.cmPostOffer}</span>
              {p.reports.count > 0 && <span className="badge badge-gold">{tr.cmReportsN(p.reports.count)}</span>}
              {p.removedAt && <span className="badge CANCELLED">{tr.cmPostRemoved}</span>}
              {p.deletedByAuthor && <span className="badge">{tr.cmPostByAuthor}</span>}
              <span className="muted small">{fmtDate(p.createdAt, tr.lang)}</span>
            </div>
            <p style={{ whiteSpace: 'pre-wrap' }}>{p.body}</p>
            <p className="muted small">
              {p.author.name || tr.cmNoName}{p.author.company ? ` · ${p.author.company}` : ''}
              {p.author.state === 'REMOVED' && <> · {tr.cmRemovedTag}</>}
              {(p.author.state === 'HIDDEN' || p.author.state === 'NONE') && <> · {tr.cmNotListed}</>}
            </p>
            {p.reports.reasons.length > 0 && (
              <details>
                <summary>{tr.cmReasons}</summary>
                <ul className="fine-list">{p.reports.reasons.map((r, i) => <li key={i}>{r}</li>)}</ul>
              </details>
            )}
            <div className="row">
              {canRemove && !p.removedAt && !p.deletedByAuthor && <Link href={href({ post: p.id }, 'community-post')}>{tr.cmRemovePost}</Link>}
              {p.author.state === 'LISTED' && <Link href={`${base}?community=people&person=${p.author.userId}#community-person`}>{tr.cmOpenAuthor}</Link>}
            </div>
          </div>
        ))
      ))}
      <div className="row">
        {query.cursor && <Link href={href({ cursor: undefined, post: undefined }, 'community-view')}>{tr.cmFirst}</Link>}
        {posts?.nextCursor && <Link href={href({ cursor: posts.nextCursor, post: undefined }, 'community-view')}>{tr.cmNext}</Link>}
      </div>
    </div>
  );
}
