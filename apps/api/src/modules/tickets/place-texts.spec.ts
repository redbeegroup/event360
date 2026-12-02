import { appUrl, DEFAULT_APP_URL, firstName, isPlainLatin, PLACE_TEXT_MAX, placeText } from './place-texts';

/** GSM 03.38 basic character set (one septet each): what fits one SMS part of 160 characters. */
const GSM_BASIC = /^[A-Za-z0-9 @£$¥èéùìòÇ\nØø\rÅåΔ_ΦΓΛΩΠΨΣΘΞÆæßÉ!"#¤%&'()*+,\-./:;<=>?¡ÄÖÑÜ§¿äöñüà]*$/;
const URL = 'https://app.event360.app';
const LINK = `${URL}/#/tickets`;

describe('place texts', () => {
  it('English text with name and title, one GSM part', () => {
    const t = placeText('Aung', 'Rotary Charity Gala 2026', URL);
    expect(t).toBe(`Event 360: Aung sent you a place for Rotary Charity Gala 2026. Open: ${LINK}`);
    expect(t.length).toBeLessThanOrEqual(160);
    expect(t).toMatch(GSM_BASIC);
  });

  it('a Myanmar title is left out, the name stays', () => {
    expect(placeText('Aung', 'နှစ်သစ်ကူး ပွဲတော်', URL)).toBe(`Event 360: Aung sent you a place. Open: ${LINK}`);
  });

  it('a Myanmar name is left out, the title stays', () => {
    expect(placeText('အောင်', 'New Year Gala', URL)).toBe(`Event 360: You were sent a place for New Year Gala. Open: ${LINK}`);
  });

  it('both Myanmar, or neither given: the generic sentence', () => {
    const generic = `Event 360: You were sent a place. Open: ${LINK}`;
    expect(placeText('အောင်', 'နှစ်သစ်ကူး', URL)).toBe(generic);
    expect(placeText(null, '', URL)).toBe(generic);
    expect(placeText('  ', '   ', URL)).toBe(generic);
  });

  it('a 150-character title is dropped', () => {
    const title = 'A'.repeat(150);
    expect(placeText('Aung', title, URL)).toBe(`Event 360: Aung sent you a place. Open: ${LINK}`);
  });

  it('exactly 160 is kept; 161 drops the title', () => {
    const fixed = `Event 360: Aung sent you a place for . Open: ${LINK}`.length;
    const fits = 'T'.repeat(160 - fixed);
    const t = placeText('Aung', fits, URL);
    expect(t).toHaveLength(160);
    expect(t).toContain(fits);
    expect(placeText('Aung', `${fits}x`, URL)).toBe(`Event 360: Aung sent you a place. Open: ${LINK}`);
  });

  it('too long: the title goes first, then the name', () => {
    const title = 'T'.repeat(60);
    expect(placeText('N'.repeat(60), title, URL)).toBe(`Event 360: ${'N'.repeat(60)} sent you a place. Open: ${LINK}`);
    // a name that does not fit even alone: the title comes back without it
    expect(placeText('N'.repeat(130), title, URL)).toBe(`Event 360: You were sent a place for ${title}. Open: ${LINK}`);
  });

  it('other characters outside plain Latin drop the part (emoji, accents, quotes, newlines)', () => {
    for (const bad of ['Gala 🎉', 'Café Night', 'Gala "2026"', 'Gala\nNight', 'Gala_Night', 'Gala{x}']) {
      expect(placeText('Aung', bad, URL)).toBe(`Event 360: Aung sent you a place. Open: ${LINK}`);
    }
    expect(placeText('Ko Aung', "Mya's Q&A - Part 1, Vol. 2", URL)).toBe(`Event 360: Ko Aung sent you a place for Mya's Q&A - Part 1, Vol. 2. Open: ${LINK}`);
  });

  it('a trailing full stop of the title is not doubled; spaces are collapsed', () => {
    expect(placeText('Aung', '  Gala   Night. ', URL)).toBe(`Event 360: Aung sent you a place for Gala Night. Open: ${LINK}`);
  });

  it('never longer than 160, always plain GSM, for any input', () => {
    const parts = [null, '', 'Aung', 'အောင်', 'N'.repeat(200), "O'Brien", 'Ma-Hla'];
    const titles = ['', 'Gala', 'T'.repeat(100), 'T'.repeat(160), 'နှစ်သစ်', 'Gala 🎉', 'x'.repeat(1000)];
    for (const n of parts) for (const t of titles) for (const u of [URL, 'https://app.dev.event360.app', `https://${'x'.repeat(200)}.app`]) {
      const s = placeText(n, t, u);
      expect(s.length).toBeLessThanOrEqual(PLACE_TEXT_MAX);
      expect(s).toMatch(GSM_BASIC);
      expect(s.startsWith('Event 360: ')).toBe(true);
    }
  });

  it('isPlainLatin', () => {
    expect(isPlainLatin("Ko Aung & Ma Hla, Jr.-'1'")).toBe(true);
    expect(isPlainLatin('')).toBe(false);
    expect(isPlainLatin('အောင်')).toBe(false);
    expect(isPlainLatin('Zoë')).toBe(false);
  });

  it('firstName: the first word of the profile name, null without one', () => {
    expect(firstName('Aung Kyaw Moe')).toBe('Aung');
    expect(firstName('  Mya  ')).toBe('Mya');
    expect(firstName(null)).toBeNull();
    expect(firstName('   ')).toBeNull();
  });

  it('appUrl: APP_URL without a trailing slash, else the default', () => {
    const was = process.env.APP_URL;
    try {
      delete process.env.APP_URL;
      expect(appUrl()).toBe(DEFAULT_APP_URL);
      expect(DEFAULT_APP_URL).toBe('https://app.event360.app');
      process.env.APP_URL = 'https://app.dev.event360.app/';
      expect(appUrl()).toBe('https://app.dev.event360.app');
    } finally {
      if (was === undefined) delete process.env.APP_URL;
      else process.env.APP_URL = was;
    }
  });
});
