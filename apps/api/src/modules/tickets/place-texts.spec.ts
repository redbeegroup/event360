import { appUrl, DEFAULT_APP_URL, isPlainTitle, PLACE_TEXT_MAX, placeText } from './place-texts';

/** GSM 03.38 basic character set (one septet each): what fits one SMS part of 160 characters. */
const GSM_BASIC = /^[A-Za-z0-9 @£$¥èéùìòÇ\nØø\rÅåΔ_ΦΓΛΩΠΨΣΘΞÆæßÉ!"#¤%&'()*+,\-./:;<=>?¡ÄÖÑÜ§¿äöñüà]*$/;
const URL = 'https://app.event360.app';
const LINK = `${URL}/#/tickets`;
const GENERIC = `Event 360: You were sent a place. Open: ${LINK}`;

describe('place texts', () => {
  it('English text with the title, one GSM part, no host name ever', () => {
    const t = placeText('Rotary Charity Gala 2026', URL);
    expect(t).toBe(`Event 360: You were sent a place for Rotary Charity Gala 2026. Open: ${LINK}`);
    expect(t.length).toBeLessThanOrEqual(160);
    expect(t).toMatch(GSM_BASIC);
    // the composer takes no name: there is nothing a host can type into the text
    expect(placeText.length).toBe(2);
  });

  it('the final templates and their lengths with the default address', () => {
    expect(GENERIC).toBe('Event 360: You were sent a place. Open: https://app.event360.app/#/tickets');
    expect(GENERIC).toHaveLength(74);
    expect(placeText('', URL)).toBe(GENERIC);
    // the fixed part around a title: 79 characters, so a title may be up to 81
    expect(`Event 360: You were sent a place for . Open: ${LINK}`).toHaveLength(79);
  });

  it('a Myanmar title is left out', () => {
    expect(placeText('နှစ်သစ်ကူး ပွဲတော်', URL)).toBe(GENERIC);
  });

  it('a title with anything but letters, digits and spaces is left out (links, handles, numbers with punctuation)', () => {
    for (const bad of ['claim-prize.xyz', 'Gala at bit.ly/x', '@winner', 'Call 09-450001234', 'Gala & Dinner', "Mya's Night", 'Gala, Night', 'Gala 🎉', 'Café Night', 'Gala\nNight', 'Gala_Night', 'Gala{x}', 'Vol. 2']) {
      expect(placeText(bad, URL)).toBe(GENERIC);
    }
  });

  it('a 150-character title is dropped', () => {
    expect(placeText('A'.repeat(150), URL)).toBe(GENERIC);
  });

  it('exactly 160 is kept; 161 drops the title', () => {
    const fixed = `Event 360: You were sent a place for . Open: ${LINK}`.length;
    const fits = 'T'.repeat(160 - fixed);
    const t = placeText(fits, URL);
    expect(t).toHaveLength(160);
    expect(t).toContain(fits);
    expect(placeText(`${fits}x`, URL)).toBe(GENERIC);
  });

  it('spaces are collapsed and trimmed', () => {
    expect(placeText('  Gala   Night  ', URL)).toBe(`Event 360: You were sent a place for Gala Night. Open: ${LINK}`);
  });

  it('never longer than 160, always plain GSM, for any input', () => {
    const titles = ['', 'Gala', 'T'.repeat(81), 'T'.repeat(82), 'T'.repeat(160), 'နှစ်သစ်', 'Gala 🎉', 'x'.repeat(1000), 'claim-prize.xyz'];
    for (const t of titles) for (const u of [URL, 'https://app.dev.event360.app', `https://${'x'.repeat(200)}.app`]) {
      const s = placeText(t, u);
      expect(s.length).toBeLessThanOrEqual(PLACE_TEXT_MAX);
      expect(s).toMatch(GSM_BASIC);
      expect(s.startsWith('Event 360: You were sent a place')).toBe(true);
    }
    // only an unusable address gets the text without a link
    expect(placeText('Gala', `https://${'x'.repeat(200)}.app`)).toBe('Event 360: You were sent a place. Open the Event 360 app to see it.');
  });

  it('isPlainTitle: letters, digits and spaces only', () => {
    expect(isPlainTitle('Gala Night 2026')).toBe(true);
    expect(isPlainTitle('')).toBe(false);
    expect(isPlainTitle('Gala.')).toBe(false);
    expect(isPlainTitle('a/b')).toBe(false);
    expect(isPlainTitle('အောင်')).toBe(false);
    expect(isPlainTitle('Zoë')).toBe(false);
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
