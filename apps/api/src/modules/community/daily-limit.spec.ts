import { countToday } from './daily-limit';

describe('countToday', () => {
  it('refuses to count by zero or less, before touching the database', async () => {
    const db = { $queryRaw: jest.fn(), $executeRaw: jest.fn() };
    for (const by of [0, -1, -100]) await expect(countToday(db as never, 'k', by)).rejects.toThrow();
    await expect(countToday(db as never, 'k', 1.5)).rejects.toThrow();
    expect(db.$queryRaw).not.toHaveBeenCalled();
  });
});
