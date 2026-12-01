import { isUuid, proxyStaffPhoto } from '../../../../lib/community';

export const dynamic = 'force-dynamic';

/** A reported person's profile photo for the platform admin: only what they chose to show, never stored. */
export async function GET(_: Request, { params }: { params: Promise<{ userId: string }> }) {
  const { userId } = await params;
  if (!isUuid(userId)) return new Response('Not found', { status: 404, headers: { 'cache-control': 'private, no-store' } });
  return proxyStaffPhoto(`/admin/community/profiles/${userId}/photo`);
}
