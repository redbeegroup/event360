// Words for the refusals of the seats, holds, guest tickets and direct-sale routes. Shared by the seats page and the
// direct-sale form; `L` is the portal's label map (tb* and st* keys). Not server-only: it runs in the browser.

export interface SeatFailure {
  error: string;
  code?: string;
  tables?: string[];
  status?: number;
}

const tableNames = (tables?: string[]) => (tables ?? []).map((k) => k.split(':').slice(1).join(':')).join(', ');

export function seatError(r: SeatFailure, L: Record<string, string>): string {
  const names = tableNames(r.tables);
  switch (r.code) {
    case 'WHOLE_TABLE': return `${L.tbErrWholeTable}${names ? ` (${names})` : ''}`;
    case 'TABLE_IN_USE': return `${L.tbErrTableInUse}${names ? ` (${names})` : ''}`;
    case 'TABLE_TYPE_NEEDS_TABLES': return L.tbErrNeedsTables;
    case 'UNIT_LOCKED': return L.tbErrUnitLocked;
    case 'SEATS_NOT_AVAILABLE': return L.tbDsErrTaken;
    case 'SEAT_HAS_NO_TYPE': return L.tbDsErrNoType;
    case 'UNKNOWN_SEAT': return L.tbErrUnknownSeat;
    case 'EVENT_ENDED': return L.tbDsErrEnded;
    case 'EVENT_STARTED': return L.tbDsErrStarted;
    case 'NO_SEAT_MAP': return L.stNoMap;
    case 'ALREADY_CHECKED_IN': return L.tbDsErrCheckedIn;
    case 'GUEST_ALREADY_CHECKED_IN': return L.tbErrGuestCheckedIn;
    case 'GUEST_TICKET_CHANGED': return L.tbErrGuestChanged;
    case 'DIRECT_SALE_CANCELLED': return L.tbDsErrCancelled;
    case 'DIRECT_SALE_NOT_FOUND': return L.tbErrSaleNotFound;
    case 'DIRECT_SALE_CHANGED': return L.tbErrSaleChanged;
    case 'FEE_CHANGED': return L.tbDsFeeChanged;
    case 'FEE_NOT_PREVIEWED': return L.tbErrNotPreviewed;
    default: return r.status === 403 ? L.tbErrForbidden : r.error;
  }
}

const MY_DIGITS = '၀၁၂၃၄၅၆၇၈၉';
/** A phone as typed (Myanmar digits, spaces, dashes allowed) turned into the Latin-digit form the API reads. */
export function cleanPhone(raw: string): string {
  return raw
    .replace(/[၀-၉]/g, (d) => String(MY_DIGITS.indexOf(d)))
    .replace(/[\s\-()]/g, '');
}
/** Myanmar mobile: 09…, 959… or +959… with 7 to 9 more digits. */
export const validPhone = (clean: string) => /^(\+?95|0)9\d{7,9}$/.test(clean);
