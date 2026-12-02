import { ConflictException } from '@nestjs/common';
import { Prisma } from '@prisma/client';
import { changeHands, COUNTED_FOR_SQL, COUNTED_OWNER_SQL, countedFor, DAILY_PLACE_TEXTS, DAILY_PLACES_SENT, heldOrHosted, PLACES_PER_REQUEST, placeState } from './hosting';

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
    const live = { status: { in: ['VALID', 'CHECKED_IN'] } };
    expect(countedFor('u')).toEqual({ ...live, OR: [{ holderUserId: 'u', hostUserId: null }, { hostUserId: 'u' }] });
    expect(heldOrHosted('u')).toEqual({ ...live, OR: [{ holderUserId: 'u' }, { hostUserId: 'u' }] });
    const sql = COUNTED_OWNER_SQL(Prisma.raw('t'));
    expect(sql.sql).toBe('COALESCE(t.host_user_id, t.holder_user_id)');
    const f = COUNTED_FOR_SQL(Prisma.raw('t'), 'u');
    expect(f.sql).toBe("(COALESCE(t.host_user_id, t.holder_user_id) = ?::uuid AND t.status IN ('VALID', 'CHECKED_IN'))");
    expect(f.values).toEqual(['u']);
  });

  it('a VOID ticket never grants access or counts', () => {
    for (const w of [countedFor('u'), heldOrHosted('u')]) expect((w.status as { in: string[] }).in).not.toContain('VOID');
  });

  describe('changeHands', () => {
    const read = { id: 't1', eventId: 'e1', holderUserId: 'g', hostUserId: 'h', qrVersion: 3 };
    const txWith = (count: number) => {
      const updateMany = jest.fn().mockResolvedValue({ count });
      return { tx: { ticket: { updateMany } } as unknown as Prisma.TransactionClient, updateMany };
    };

    it('updates only what was read, still VALID', async () => {
      const { tx, updateMany } = txWith(1);
      const now = await changeHands(tx, read, { holderUserId: 'h', hostUserId: null, bumpQr: true });
      expect(updateMany).toHaveBeenCalledWith({
        where: { id: 't1', status: 'VALID', holderUserId: 'g', hostUserId: 'h', qrVersion: 3, ticketType: { eventId: 'e1' } },
        data: { holderUserId: 'h', hostUserId: null, qrVersion: { increment: 1 } },
      });
      expect(now).toEqual({ ...read, holderUserId: 'h', hostUserId: null, qrVersion: 4 });
    });

    it('a pass counts without touching the code', async () => {
      const { tx, updateMany } = txWith(1);
      await changeHands(tx, read, { hostUserId: null, countPass: true });
      expect(updateMany.mock.calls[0][0].data).toEqual({ hostUserId: null, transferCount: { increment: 1 } });
    });

    it('zero rows: PLACE_CHANGED, or the caller\'s own answer', async () => {
      await expect(changeHands(txWith(0).tx, read, { hostUserId: null })).rejects.toMatchObject({ status: 409, response: { reasonCode: 'PLACE_CHANGED' } });
      const mine = new ConflictException({ reasonCode: 'ALREADY_CHECKED_IN' });
      await expect(changeHands(txWith(0).tx, read, { hostUserId: null }, async () => mine)).rejects.toBe(mine);
    });
  });
});
