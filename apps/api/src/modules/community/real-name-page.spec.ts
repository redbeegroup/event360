import { MAX_BATCHES, realNamePage } from './community.service';

describe('realNamePage', () => {
  type Row = { display_name: string | null; id: string };
  const key = (r: Row): [string, string] => [r.display_name ?? '', r.id];

  it('stops after MAX_BATCHES reads of dropped rows and continues from the last row read', async () => {
    let reads = 0;
    const fetch = async (after: [string, string] | null, limit: number) => {
      reads++;
      const from = after ? Number(after[1]) + 1 : 0;
      return Array.from({ length: limit }, (_, i) => ({ display_name: '09 123 456 789', id: String(from + i) })); // all phone-like
    };
    const page = await realNamePage<Row>(5, null, fetch, key);
    expect(reads).toBe(MAX_BATCHES);
    expect(page.items).toEqual([]);
    expect(page.next).toEqual(['09 123 456 789', String(MAX_BATCHES * 6 - 1)]);
  });

  it('fills a page across batches and ends with no cursor', async () => {
    const rows: Row[] = Array.from({ length: 12 }, (_, i) => ({ display_name: i % 2 ? `Name ${i}` : '0912345678', id: String(i).padStart(2, '0') }));
    const fetch = async (after: [string, string] | null, limit: number) => rows.filter((r) => !after || r.id > after[1]).slice(0, limit);
    const page = await realNamePage<Row>(3, null, fetch, key);
    expect(page.items.map((r) => r.id)).toEqual(['01', '03', '05']);
    const next = await realNamePage<Row>(3, page.next, fetch, key);
    expect(next.items.map((r) => r.id)).toEqual(['07', '09', '11']);
    expect(next.next).toBeNull();
  });
});
