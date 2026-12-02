import { normalizeMyanmarPhone, toLatinDigits } from './phone';

describe('toLatinDigits', () => {
  it('turns Myanmar digits into Latin ones', () => {
    expect(toLatinDigits('၀၉၇၈၁၂၃၄၅၆၇')).toBe('09781234567');
    expect(normalizeMyanmarPhone(toLatinDigits('၀၉၇၈၁၂၃၄၅၆၇'))).toBe('+959781234567');
  });

  it('leaves Latin text as it is', () => {
    expect(toLatinDigits('+959 781-234 567 abc')).toBe('+959 781-234 567 abc');
    expect(toLatinDigits('')).toBe('');
  });
});

describe('normalizeMyanmarPhone', () => {
  it.each([
    ['09123456789', '+959123456789'],
    ['09 123 456 789', '+959123456789'],
    ['959123456789', '+959123456789'],
    ['+959-1234-5678', '+95912345678'],
  ])('%s → %s', (input, expected) => {
    expect(normalizeMyanmarPhone(input)).toBe(expected);
  });

  it.each(['12345', '+6591234567', '09123', 'abc', '0912345678901'])('rejects %s', (input) => {
    expect(normalizeMyanmarPhone(input)).toBeNull();
  });
});
