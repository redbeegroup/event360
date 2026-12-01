import { cleanDisplayName, isPhoneLike } from './names';

describe('names', () => {
  it('detects phone-like strings', () => {
    for (const s of ['09 123 456 789', '+95 9 ၁၂၃ ၄၅၆ ၇၈၉', '(09)-123.456', '+959123456', '၀၉၁၂၃၄၅၆၇']) expect(isPhoneLike(s)).toBe(true);
    for (const s of ['Ko Aung 2', 'Mg Mg', '12345', 'A 123456', '123 456 x', '']) expect(isPhoneLike(s)).toBe(false);
  });
  it('cleans display names', () => {
    expect(cleanDisplayName('  Ko Aung 2 ')).toBe('Ko Aung 2');
    expect(() => cleanDisplayName('   ')).toThrow();
    expect(() => cleanDisplayName('x'.repeat(61))).toThrow();
    expect(() => cleanDisplayName('09 123 456 789')).toThrow();
    expect(cleanDisplayName('x'.repeat(60))).toHaveLength(60);
  });
});
