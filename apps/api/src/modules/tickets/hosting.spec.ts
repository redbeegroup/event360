import { Prisma } from '@prisma/client';
import { COUNTED_OWNER_SQL, countedFor, DAILY_PLACE_TEXTS, DAILY_PLACES_SENT, heldOrHosted, PLACES_PER_REQUEST, placeState } from './hosting';

describe('hosting', () => {
  const opened = new Date('2026-12-01T10:00:00Z');

  it.each([
    ['VALID, held outright', { status: 'VALID', hostUserId: null, openedAt: null }, 'NOT_SENT'],
    ['VALID, hosted', { status: 'VALID', hostUserId: 'h', openedAt: null }, 'SENT'],
    ['VALID, hosted and opened', { status: 'VALID', hostUserId: 'h', openedAt: opened }, 'OPENED'],
    ['CHECKED_IN, hosted', { status: 'CHECKED_IN', hostUserId: 'h', openedAt: opened }, 'ARRIVED'],
    ['CHECKED_IN, held outright', { status: 'CHECKED_IN', hostUserId: null, openedAt: null }, 'ARRIVED'],
    ['VOID', { status: 'VOID', hostUserId: 'h', openedAt: null }, null],
    ['REFUNDED', { status: 'REFUNDED', hostUserId: null, openedAt: null }, null],
    ['TRANSFERRED', { status: 'TRANSFERRED', hostUserId: null, openedAt: null }, null],
  ])('placeState: %s', (_name, t, expected) => {
    expect(placeState(t)).toBe(expected);
  });

  it('limits', () => {
    expect(PLACES_PER_REQUEST).toBe(24);
    expect(DAILY_PLACES_SENT).toBe(100);
    expect(DAILY_PLACE_TEXTS).toBe(30);
  });

  it('counted owner and holder-or-host', () => {
    expect(countedFor('u')).toEqual({ OR: [{ holderUserId: 'u', hostUserId: null }, { hostUserId: 'u' }] });
    expect(heldOrHosted('u')).toEqual({ OR: [{ holderUserId: 'u' }, { hostUserId: 'u' }] });
    const sql = COUNTED_OWNER_SQL(Prisma.raw('t'));
    expect(sql.sql).toBe('COALESCE(t.host_user_id, t.holder_user_id)');
  });
});
