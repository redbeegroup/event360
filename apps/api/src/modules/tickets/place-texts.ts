/**
 * The one text Event 360 sends a guest who was sent a place, when the host asked for it (plan decision 12). Plain
 * English in GSM characters only, one SMS part (at most 160). Nothing a host types goes into it: no host name (a
 * profile name is free text and could carry a link, a handle or a number). The event's title is put in only when it
 * is letters, digits and spaces alone (nothing that can form a link or a handle) and the whole text still fits;
 * otherwise the generic sentence, which always fits.
 */
export const PLACE_TEXT_MAX = 160;
/** Where the buyer app lives (as `apps/site/app/lib/config.ts`); env `APP_URL` overrides it per environment. */
export const DEFAULT_APP_URL = 'https://app.event360.app';

/** Letters, digits and spaces only. */
export const isPlainTitle = (s: string) => /^[A-Za-z0-9 ]+$/.test(s);

/** `APP_URL` without a trailing slash, else the default. */
export const appUrl = () => (process.env.APP_URL?.trim() || DEFAULT_APP_URL).replace(/\/+$/, '');

/** Plain printable ASCII without GSM-extended characters (each of those takes two septets). */
const oneGsmPart = (s: string) => s.length <= PLACE_TEXT_MAX && /^[\x20-\x7e]+$/.test(s) && !/[[\]{}\\^~|`]/.test(s);

export function placeText(eventTitle: string, appUrl: string): string {
  const title = (eventTitle ?? '').replace(/[ \t]+/g, ' ').trim();
  const link = `${appUrl}/#/tickets`;
  const withTitle = `Event 360: You were sent a place for ${title}. Open: ${link}`;
  if (title && isPlainTitle(title) && oneGsmPart(withTitle)) return withTitle;
  const generic = `Event 360: You were sent a place. Open: ${link}`;
  if (oneGsmPart(generic)) return generic;
  // Only an unusable app address gets here
  return 'Event 360: You were sent a place. Open the Event 360 app to see it.';
}
