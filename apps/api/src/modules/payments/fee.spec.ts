import { commission, directSaleFee, pickRule, FeeRuleLike } from './fee';

const r = (o: Partial<FeeRuleLike>): FeeRuleLike => ({ scope: 'GLOBAL', scopeId: null, percentBp: 500, fixedMmk: 0n, minMmk: null, maxMmk: null, isActive: true, ...o });

describe('fees', () => {
  it('percent with rounding, min, max and cap at subtotal', () => {
    expect(commission(r({}), 10_000n)).toBe(500n);
    expect(commission(r({ percentBp: 333 }), 1_000n)).toBe(33n);
    expect(commission(r({ percentBp: 250 }), 1_010n)).toBe(25n); // 25.25
    expect(commission(r({ minMmk: 1_000n }), 5_000n)).toBe(1_000n);
    expect(commission(r({ maxMmk: 2_000n }), 1_000_000n)).toBe(2_000n);
    expect(commission(r({ fixedMmk: 300n }), 10_000n)).toBe(800n);
    expect(commission(r({ minMmk: 9_000n }), 5_000n)).toBe(5_000n);
    expect(commission(null, 5_000n)).toBe(0n);
    expect(commission(r({}), 0n)).toBe(0n);
  });
  it('most specific active rule wins', () => {
    const rules = [
      r({ percentBp: 500 }),
      r({ scope: 'CATEGORY', scopeId: 'cat-parent', percentBp: 400 }),
      r({ scope: 'ORGANIZATION', scopeId: 'org', percentBp: 300 }),
      r({ scope: 'EVENT', scopeId: 'ev', percentBp: 200, isActive: false }),
    ];
    const ctx = { eventId: 'ev', organizationId: 'org', categoryId: 'cat', parentCategoryId: 'cat-parent' };
    expect(pickRule(rules, ctx)?.percentBp).toBe(300);
    expect(pickRule(rules, { ...ctx, organizationId: 'x' })?.percentBp).toBe(400);
    expect(pickRule(rules, { ...ctx, organizationId: 'x', parentCategoryId: null })?.percentBp).toBe(500);
    expect(pickRule([], ctx)).toBeNull();
  });
});

describe('direct-sale fee', () => {
  it('rate on the listed price, rounded half up, 0 for 0', () => {
    expect(directSaleFee(320_000n, 500)).toBe(16_000n);
    expect(directSaleFee(10_000n, 333)).toBe(333n);
    expect(directSaleFee(1_010n, 250)).toBe(25n); // 25.25
    expect(directSaleFee(30n, 250)).toBe(1n); // 0.75
    expect(directSaleFee(20n, 250)).toBe(1n); // 0.5 rounds up
    expect(directSaleFee(19n, 250)).toBe(0n); // 0.475
    expect(directSaleFee(0n, 500)).toBe(0n);
    expect(directSaleFee(300_000n, 0)).toBe(0n);
    expect(directSaleFee(300_000n, 10_000)).toBe(300_000n);
    expect(directSaleFee(1n, 10_000)).toBe(1n);
  });
});
