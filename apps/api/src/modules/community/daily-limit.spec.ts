import { countToday, useForCounterCleanup } from './daily-limit';

describe('countToday', () => {
  afterEach(() => jest.restoreAllMocks());

  it('refuses to count by zero or less, before touching the database', async () => {
    const db = { $queryRaw: jest.fn(), $executeRaw: jest.fn() };
    for (const by of [0, -1, -100]) await expect(countToday(db as never, 'k', by)).rejects.toThrow();
    await expect(countToday(db as never, 'k', 1.5)).rejects.toThrow();
    expect(db.$queryRaw).not.toHaveBeenCalled();
  });

  /** A transaction client: no `$transaction` of its own. */
  const txLike = () => ({ $queryRaw: jest.fn().mockResolvedValue([{ count: 3 }]), $executeRaw: jest.fn().mockResolvedValue(0) });

  it('the occasional clean-up never runs inside the caller\'s transaction', async () => {
    jest.spyOn(Math, 'random').mockReturnValue(0);
    const root = { $queryRaw: jest.fn(), $executeRaw: jest.fn().mockResolvedValue(0), $transaction: jest.fn() };
    const stop = useForCounterCleanup(root as never);
    try {
      const tx = txLike();
      expect(await countToday(tx as never, 'k')).toBe(3);
      expect(tx.$queryRaw).toHaveBeenCalledTimes(1);
      expect(tx.$executeRaw).not.toHaveBeenCalled();
      // the clean-up goes to the root client, on its own connection
      await new Promise((r) => setImmediate(r));
      expect(root.$executeRaw).toHaveBeenCalledTimes(1);
    } finally {
      stop();
    }
  });

  it('the clean-up is best effort: a slow or failing delete never holds or fails the count', async () => {
    jest.spyOn(Math, 'random').mockReturnValue(0);
    const root = { $queryRaw: jest.fn().mockResolvedValue([{ count: 7 }]), $executeRaw: jest.fn().mockRejectedValue(new Error('down')), $transaction: jest.fn() };
    // the root client itself as the caller
    expect(await countToday(root as never, 'k')).toBe(7);
    await new Promise((r) => setImmediate(r));
    expect(root.$executeRaw).toHaveBeenCalledTimes(1);
    const hang = { $queryRaw: jest.fn().mockResolvedValue([{ count: 1 }]), $executeRaw: jest.fn(() => new Promise(() => undefined)), $transaction: jest.fn() };
    expect(await countToday(hang as never, 'k')).toBe(1);
  });

  it('inside a transaction with no root client known: no clean-up at all', async () => {
    jest.spyOn(Math, 'random').mockReturnValue(0);
    const tx = txLike();
    expect(await countToday(tx as never, 'k')).toBe(3);
    expect(tx.$executeRaw).not.toHaveBeenCalled();
  });

  it('most counts do no clean-up', async () => {
    jest.spyOn(Math, 'random').mockReturnValue(0.5);
    const root = { $queryRaw: jest.fn().mockResolvedValue([{ count: 1 }]), $executeRaw: jest.fn(), $transaction: jest.fn() };
    await countToday(root as never, 'k');
    expect(root.$executeRaw).not.toHaveBeenCalled();
  });
});
