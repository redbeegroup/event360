/**
 * The one text Event 360 sends a guest who was sent a place, when the host asked for it (plan decision 12). Plain
 * English in GSM characters only, one SMS part (at most 160). Nothing anyone typed goes into it: no host name (a
 * profile name is free text and could carry a link, a handle or a number) and no event title (guest tickets and
 * sharing work on a draft event, whose title nobody has reviewed). One generic sentence with the link; without a
 * usable app address, the same sentence without a link. Sent in English only.
 */
export const PLACE_TEXT_MAX = 160;
/** Where the buyer app lives (as `apps/site/app/lib/config.ts`); env `APP_URL` overrides it per environment. */
export const DEFAULT_APP_URL = 'https://app.event360.app';

/** `APP_URL` without a trailing slash, else the default. */
export const appUrl = () => (process.env.APP_URL?.trim() || DEFAULT_APP_URL).replace(/\/+$/, '');

/** Plain printable ASCII without GSM-extended characters (each of those takes two septets). */
const oneGsmPart = (s: string) => s.length <= PLACE_TEXT_MAX && /^[\x20-\x7e]+$/.test(s) && !/[[\]{}\\^~|`]/.test(s);

export function placeText(appUrl: string): string {
  const text = `Event 360: You were sent a place. Open: ${appUrl}/#/tickets`;
  if (/^https?:\/\/\S+$/.test(appUrl) && oneGsmPart(text)) return text;
  // Only an unusable app address gets here
  return 'Event 360: You were sent a place. Open the Event 360 app to see it.';
}
