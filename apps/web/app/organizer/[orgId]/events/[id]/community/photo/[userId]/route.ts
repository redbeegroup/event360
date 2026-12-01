import { isUuid, proxyStaffPhoto } from '../../../../../../../lib/community';

export const dynamic = 'force-dynamic';

/**
 * A listed person's profile photo for the organizer's attendee view. Only the staff photo endpoint of the API is used;
 * it answers 404 unless the person is in the attendee view and chose to show a photo.
 */
export async function GET(_: Request, { params }: { params: Promise<{ orgId: string; id: string; userId: string }> }) {
  const { orgId, id, userId } = await params;
  if (!isUuid(orgId) || !isUuid(id) || !isUuid(userId)) return new Response('Not found', { status: 404, headers: { 'cache-control': 'private, no-store' } });
  return proxyStaffPhoto(`/organizations/${orgId}/events/${id}/community/attendees/${userId}/photo`);
}
