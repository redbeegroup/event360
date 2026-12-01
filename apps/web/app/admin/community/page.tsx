import Link from 'next/link';
import { unstable_rethrow } from 'next/navigation';
import { ActionForm } from '../../components/ActionForm';
import { PageHeader } from '../../components/PageHeader';
import { ApiError, api } from '../../lib/api';
import { isUuid } from '../../lib/community';
import { fmtDate, t } from '../../lib/i18n';
import type { AdminProfileDto, AdminReportDto } from '../../lib/types';
import { adminClearProfileAction, adminRemovePostAction } from '../actions';

export const dynamic = 'force-dynamic';

/** Reported posts across all events, one page at a time. A post or a profile opens in one panel (`?post=`, `?profile=`). */
export default async function CommunityReportsPage({ searchParams }: { searchParams: Promise<{ cursor?: string; post?: string; profile?: string; done?: string }> }) {
  const tr = await t();
  const { cursor, post, profile, done } = await searchParams;
  const okText = { saved: tr.saved };
  let page: { items: AdminReportDto[]; nextCursor: string | null } | null = null;
  let problem: string | null = null;
  try {
    page = await api(`/admin/community/reports${cursor ? `?${new URLSearchParams({ cursor })}` : ''}`);
  } catch (e) {
    unstable_rethrow(e);
    problem = e instanceof ApiError && e.status === 400 ? tr.cmErrInvalid : tr.cmErrGeneric;
  }
  let prof: AdminProfileDto | null = null;
  let profGone = false;
  if (isUuid(profile)) {
    try {
      prof = await api<AdminProfileDto>(`/admin/community/profiles/${profile}`);
    } catch (e) {
      unstable_rethrow(e);
      profGone = true;
    }
  }
  const openPost = isUuid(post) ? page?.items.find((x) => x.id === post) : undefined;
  const q = (extra: Record<string, string | undefined>) => {
    const sp = new URLSearchParams();
    const m = { cursor, ...extra };
    for (const [k, v] of Object.entries(m)) if (v) sp.set(k, v);
    return `/admin/community${sp.size ? `?${sp}` : ''}`;
  };
  return (
    <>
      <PageHeader title={tr.cmAdminTitle} />
      <p className="muted">{tr.cmAdminHint}</p>
      {done === 'post-removed' && <div className="ok">{tr.cmPostRemovedDone}</div>}
      {problem && <div className="error">{problem}</div>}
      {profGone && <div className="error">{tr.cmErrNotFound}</div>}
      {prof && (
        <div className="card" id="profile">
          <div className="row" style={{ alignItems: 'flex-start', gap: 12 }}>
            {prof.photoUrl && (
              // eslint-disable-next-line @next/next/no-img-element
              <img src={`/admin/community/photo/${prof.userId}`} alt="" className="thumb" width={72} height={72} />
            )}
            <div>
              {!prof.exists ? (
                <p className="muted">{tr.cmAdminNoProfile}</p>
              ) : (
                <>
                  <h3 style={{ margin: 0 }}>{prof.name || tr.cmNoName}</h3>
                  <p className="muted">{[prof.jobTitle, prof.company].filter(Boolean).join(' · ')}</p>
                  {prof.headline && <p>{prof.headline}</p>}
                  {prof.contacts.length > 0 && <ul className="fine-list">{prof.contacts.map((c, i) => <li key={i}>{c.label ? `${c.label}: ` : ''}{c.value}</li>)}</ul>}
                </>
              )}
            </div>
          </div>
          {prof.exists && (
            <div className="row">
              {prof.photoUrl && (
                <ActionForm action={adminClearProfileAction} submitLabel={tr.cmClearPhoto} variant="danger" confirm={tr.cmClearPhotoConfirm} okText={okText}>
                  <input type="hidden" name="userId" value={prof.userId} /><input type="hidden" name="photo" value="true" />
                </ActionForm>
              )}
              <ActionForm action={adminClearProfileAction} submitLabel={tr.cmClearText} variant="danger" confirm={tr.cmClearTextConfirm} okText={okText}>
                <input type="hidden" name="userId" value={prof.userId} /><input type="hidden" name="text" value="true" />
              </ActionForm>
            </div>
          )}
          <p style={{ margin: '8px 0 0' }}><Link href={q({ profile: undefined })}>{tr.cmClose}</Link></p>
        </div>
      )}
      {openPost && !openPost.removedAt && !openPost.deletedByAuthor && (
        <div className="card" id="post">
          <p style={{ whiteSpace: 'pre-wrap' }}>{openPost.body}</p>
          <ActionForm action={adminRemovePostAction} submitLabel={tr.cmRemovePost} variant="danger" confirm={tr.cmRemovePostConfirm} okText={okText}>
            <input type="hidden" name="postId" value={openPost.id} />
          </ActionForm>
          <p style={{ margin: '8px 0 0' }}><Link href={q({ post: undefined })}>{tr.cmClose}</Link></p>
        </div>
      )}
      {page && page.items.length === 0 && <p className="muted">{tr.cmAdminNone}</p>}
      {page?.items.map((p) => (
        <div key={p.id} className={`card${p.removedAt || p.deletedByAuthor ? ' dim' : ''}`}>
          <div className="row">
            <span className="badge">{p.kind === 'NEED' ? tr.cmPostNeed : tr.cmPostOffer}</span>
            <span className="badge badge-gold">{tr.cmReportsN(p.reports.count)}</span>
            {p.removedAt && <span className="badge CANCELLED">{tr.cmPostRemoved}</span>}
            {p.deletedByAuthor && <span className="badge">{tr.cmPostByAuthor}</span>}
            <span className="muted small">{fmtDate(p.createdAt, tr.lang)}</span>
          </div>
          <p className="muted small">
            <Link href={`/organizer/${p.event.organizationId}/events/${p.event.id}?community=posts`}>{p.event.title}</Link>
          </p>
          <p style={{ whiteSpace: 'pre-wrap' }}>{p.body}</p>
          <p className="muted small">{p.author.name || tr.cmNoName}{p.author.company ? ` · ${p.author.company}` : ''}</p>
          {p.reports.reasons.length > 0 && (
            <details><summary>{tr.cmReasons}</summary><ul className="fine-list">{p.reports.reasons.map((r, i) => <li key={i}>{r}</li>)}</ul></details>
          )}
          <div className="row">
            <Link href={q({ profile: p.author.userId })}>{tr.cmAdminProfile}</Link>
            {!p.removedAt && !p.deletedByAuthor && <Link href={q({ post: p.id })}>{tr.cmRemovePost}</Link>}
          </div>
        </div>
      ))}
      <div className="row">
        {cursor && <Link href="/admin/community">{tr.cmFirst}</Link>}
        {page?.nextCursor && <Link href={`/admin/community?${new URLSearchParams({ cursor: page.nextCursor })}`}>{tr.cmNext}</Link>}
      </div>
    </>
  );
}
