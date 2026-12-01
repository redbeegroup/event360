import { assertPlainText, cleanDisplayName, isPhoneLike } from './names';

describe('names', () => {
  const PHONES = [
    '09 123 456 789',
    '+95 9 ၁၂၃ ၄၅၆ ၇၈၉',
    '(09)-123.456',
    '+959123456',
    '၀၉၁၂၃၄၅၆၇',
    'ဝ၉ ၁၂၃ ၄၅၆ ၇၈၉', // letter wa used as a zero
    '09\u200b123\u200b456\u200b789', // zero-width spaces
    '09/123/456/789',
    '09_123_456_789',
    '09–123–456–789',
    '09,123,456,789',
    '０９１２３４５６７８９', // full-width
    '0\ufe0f9123456789', // variation selector
    '09\u034f123456789', // combining grapheme joiner
    '09\u0301123\u0300456789', // combining accents
    '09\u2009123\u00a0456 789', // thin and no-break spaces
  ];
  const NAMES = ['Ko Aung 2', 'Aung 2', 'U Kyaw Zin', 'ဝင်းမြင့်', 'ဝင်းမြင့် 2', 'မောင်မောင် ၂', 'ကျော်ဇင်လတ်', 'José 2', 'Studio 54', 'Mg Mg', '12345', 'A 123456', '123 456 x', ''];

  it('detects phone-like strings', () => {
    for (const s of PHONES) expect([s, isPhoneLike(s)]).toEqual([s, true]);
  });
  it('lets ordinary names through', () => {
    for (const s of NAMES) expect([s, isPhoneLike(s)]).toEqual([s, false]);
  });
  it('cleans display names', () => {
    expect(cleanDisplayName('  Ko Aung 2 ')).toBe('Ko Aung 2');
    expect(cleanDisplayName('ဝင်းမြင့်')).toBe('ဝင်းမြင့်');
    expect(() => cleanDisplayName('   ')).toThrow();
    expect(() => cleanDisplayName('x'.repeat(61))).toThrow();
    for (const s of PHONES) expect(() => cleanDisplayName(s)).toThrow();
    expect(cleanDisplayName('x'.repeat(60))).toHaveLength(60);
  });
  it('refuses control and format characters, allows ZWJ/ZWNJ', () => {
    for (const s of ['a\u0000b', 'a\nb', 'a\tb', 'evil\u202egnp', 'a\u200bb', 'a\u2028b', 'a\u0007b']) {
      expect(() => assertPlainText(s, 'x')).toThrow();
      expect(() => cleanDisplayName(s)).toThrow();
    }
    expect(() => assertPlainText('က\u200dက\u200cက', 'x')).not.toThrow();
  });
  it('refuses invisible combining marks but accepts ordinary Myanmar and accented text as names', () => {
    for (const s of ['0\ufe0f9123456789', '09\u034f123456789', 'a\u{e0100}b', 'a\ufe00b']) expect(() => assertPlainText(s, 'x')).toThrow();
    for (const s of ['ဝင်းမြင့်', 'မောင်မောင် ၂', 'ကျော်ဇင်လတ်', 'Jose\u0301 Perez', 'ဦးကျော်စွာ']) {
      expect(() => assertPlainText(s, 'x')).not.toThrow();
      expect(cleanDisplayName(s)).toBe(s);
    }
    for (const s of ['0\ufe0f9123456789', '09\u034f123456789']) expect(() => cleanDisplayName(s)).toThrow();
  });
});
