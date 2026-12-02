/**
 * The one text Event 360 sends a guest who was sent a place, when the host asked for it (plan decision 12). Plain
 * English in GSM characters only, one SMS part (at most 160): the host's first name and the event's title are put in
 * only when they are plain Latin letters, digits and `.,'&-` and the whole text still fits; the title is dropped
 * first, then the name, and the generic sentence always fits.
 */
export const PLACE_TEXT_MAX = 160;
/** Where the buyer app lives (as `apps/site/app/lib/config.ts`); env `APP_URL` overrides it per environment. */
export const DEFAULT_APP_URL = 'https://app.event360.app';

export const isPlainLatin = (s: string) => /^[A-Za-z0-9 .,'&-]+$/.test(s);

/** `APP_URL` without a trailing slash, else the default. */
export const appUrl = () => (process.env.APP_URL?.trim() || DEFAULT_APP_URL).replace(/\/+$/, '');

/** The first word of a profile name; null without one. */
export const firstName = (displayName: string | null | undefined): string | null => displayName?.trim().split(/\s+/)[0] || null;

/** Spaces collapsed, trimmed; a plain Latin value or null. */
const plain = (s: string | null | undefined, trailingDots = false): string | null => {
  let v = (s ?? '').replace(/[ \t]+/g, ' ').trim();
  if (trailingDots) v = v.replace(/[.\s]+$/, '');
  return v && isPlainLatin(v) ? v : null;
};

export function placeText(hostFirstName: string | null, eventTitle: string, appUrl: string): string {
  const name = plain(hostFirstName);
  const title = plain(eventTitle, true);
  const link = `${appUrl}/#/tickets`;
  const text = (n: string | null, t: string | null) => `Event 360: ${n ? `${n} sent you a place` : 'You were sent a place'}${t ? ` for ${t}` : ''}. Open: ${link}`;
  // Both, without the title, without the name, neither
  const candidates: [string | null, string | null][] = [
    [name, title],
    [name, null],
    [null, title],
    [null, null],
  ];
  for (const [n, t] of candidates) {
    const s = text(n, t);
    if (s.length <= PLACE_TEXT_MAX && /^[\x20-\x7e]+$/.test(s) && !/[[\]{}\\^~|`]/.test(s)) return s;
  }
  // Only an unusable app address gets here
  return 'Event 360: You were sent a place. Open the Event 360 app to see it.';
}
