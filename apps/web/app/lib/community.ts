import 'server-only';
import { cookies } from 'next/headers';
import { unstable_rethrow } from 'next/navigation';
import type { FormState } from '../actions';
import { ACCESS_COOKIE, API_URL, ApiError } from './api';
import { t } from './i18n';

export const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export const isUuid = (v: unknown): v is string => typeof v === 'string' && UUID.test(v);

/**
 * What the portal says when a community call fails. The API's own message (English, often a validation detail) is
 * never shown: the status and reason code pick a sentence in the portal's language.
 */
export async function cmFail(e: unknown): Promise<FormState> {
  unstable_rethrow(e); // a redirect to /login must not be swallowed
  const tr = await t();
  if (e instanceof ApiError) {
    if ((e.body as { reasonCode?: string } | null)?.reasonCode === 'COMMUNITY_OFF') return { error: tr.cmErrOff };
    if (e.status === 429) return { error: (e.body as { reasonCode?: string } | null)?.reasonCode === 'VIEW_LIMIT' ? tr.cmErrViewLimit : tr.cmErrBusy };
    if (e.status === 409) return { error: tr.cmErrLocked };
    if (e.status === 403) return { error: tr.cmErrNoAccess };
    if (e.status === 404) return { error: tr.cmErrNotFound };
    if (e.status === 400) return { error: tr.cmErrInvalid };
  }
  return { error: tr.cmErrGeneric };
}

/** Same rule as the API (`isHttpUrl`): http(s), a host, no user name or password, no whitespace. */
export function isHttpUrl(v: string): boolean {
  if (/[\s\u0085᠎​]/.test(v)) return false;
  try {
    const u = new URL(v);
    return (u.protocol === 'http:' || u.protocol === 'https:') && !!u.hostname && !u.username && !u.password;
  } catch {
    return false;
  }
}

/**
 * Streams one private profile photo from the API with the signed-in staff member's token. The browser cannot call the
 * API for it (it has no token), and the answer is never stored: `private, no-store`.
 */
export async function proxyStaffPhoto(apiPath: string): Promise<Response> {
  const noStore = { 'cache-control': 'private, no-store', 'x-content-type-options': 'nosniff' };
  const token = (await cookies()).get(ACCESS_COOKIE)?.value;
  if (!token) return new Response('Unauthorized', { status: 401, headers: noStore });
  let res: Response;
  try {
    res = await fetch(`${API_URL}/v1${apiPath}`, { headers: { authorization: `Bearer ${token}` }, cache: 'no-store' });
  } catch {
    return new Response('Unavailable', { status: 502, headers: noStore });
  }
  const type = res.headers.get('content-type') ?? '';
  if (!res.ok || !/^image\/(jpeg|png|webp)\b/.test(type)) return new Response('Not found', { status: res.ok ? 502 : res.status === 401 || res.status === 403 ? res.status : 404, headers: noStore });
  return new Response(await res.arrayBuffer(), { headers: { ...noStore, 'content-type': type } });
}
