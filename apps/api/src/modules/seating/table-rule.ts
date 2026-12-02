import { ConflictException } from '@nestjs/common';
import { Prisma } from '@prisma/client';
import { UnitSeat, wholeTableViolations } from './tables';

/**
 * The whole-table rule on the server: one check, used by every route that changes the status of seats it was
 * given (checkout, guest hold / release / issue, ticket cancel, late payment re-claim). Routes that move only an
 * order's own seats (hold expiry and cancel, refund) or a type's whole reserve (the waiting list) are whole by
 * construction; the waiting list never reserves or offers places of a TABLE type (waitlist-stock.ts, decision 20).
 *
 * Runs inside the caller's transaction, after its event row lock (FOR SHARE for checkouts, FOR UPDATE for the
 * organizer's guest paths): that lock excludes assignment changes, so the seats' types read here are the ones the
 * caller's seat update will see. Reads only (no row locks), so it adds nothing to the lock order (seat-claims.ts).
 */
type Tx = Prisma.TransactionClient;

export const wholeTableRefusal = (tables: string[]) => new ConflictException({ message: 'A whole table is sold as one', reasonCode: 'WHOLE_TABLE', tables });

/** The whole tables `seatKeys` would split (their current types), with the places left out; [] when none. */
export async function wholeTableGaps(tx: Tx, eventId: string, seatKeys: string[]): Promise<{ table: string; missing: string[] }[]> {
  if (!seatKeys.length) return [];
  // Every place of each table the keys touch whose type is sold by the table
  const places = await tx.$queryRaw<{ seat_key: string; section_key: string; row_label: string; unit: 'SEAT' | 'TABLE' | null }[]>`
    SELECT s.seat_key, s.section_key, s.row_label, tt.unit::text AS unit
    FROM event_seats s LEFT JOIN ticket_types tt ON tt.id = s.ticket_type_id
    WHERE s.event_id = ${eventId}::uuid AND (s.section_key, s.row_label) IN (
      SELECT x.section_key, x.row_label FROM event_seats x JOIN ticket_types xt ON xt.id = x.ticket_type_id
      WHERE x.event_id = ${eventId}::uuid AND x.seat_key = ANY(${seatKeys}::text[]) AND xt.unit = 'TABLE'
    )`;
  if (!places.length) return [];
  const seats: UnitSeat[] = places.map((p) => ({ seatKey: p.seat_key, sectionKey: p.section_key, rowLabel: p.row_label, unit: p.unit }));
  return wholeTableViolations(seatKeys, seats);
}

/** Throws 409 WHOLE_TABLE (naming the tables) when `seatKeys` holds part of a whole table. */
export async function assertWholeTables(tx: Tx, eventId: string, seatKeys: string[]): Promise<void> {
  const gaps = await wholeTableGaps(tx, eventId, seatKeys);
  if (gaps.length) throw wholeTableRefusal(gaps.map((g) => g.table));
}
