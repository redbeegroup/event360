import { appUrl, DEFAULT_APP_URL, PLACE_TEXT_MAX, placeText } from './place-texts';

/** GSM 03.38 basic character set (one septet each): what fits one SMS part of 160 characters. */
const GSM_BASIC = /^[A-Za-z0-9 @£$¥èéùìòÇ\nØø\rÅåΔ_ΦΓΛΩΠΨΣΘΞÆæßÉ!"#¤%&'()*+,\-./:;<=>?¡ÄÖÑÜ§¿äöñüà]*$/;
const URL = 'https://app.event360.app';
const TEXT = 'Event 360: You were sent a place. Open: https://app.event360.app/#/tickets';
const NO_LINK = 'Event 360: You were sent a place. Open the Event 360 app to see it.';

describe('place texts', () => {
  it('one generic sentence with the link: no event title, no host name, nothing anyone typed', () => {
    expect(placeText(URL)).toBe(TEXT);
    expect(TEXT).toHaveLength(74);
    expect(TEXT).toMatch(GSM_BASIC);
    // the composer takes only the app address: there is nothing an organizer or a host can put into the text
    expect(placeText.length).toBe(1);
  });

  it('another environment\'s address', () => {
    expect(placeText('https://app.dev.event360.app')).toBe('Event 360: You were sent a place. Open: https://app.dev.event360.app/#/tickets');
  });

  it('an address that would not fit one part (or is not plain ASCII): the sentence without a link', () => {
    expect(placeText(`https://${'x'.repeat(200)}.app`)).toBe(NO_LINK);
    expect(placeText('https://app.event360.app/{x}')).toBe(NO_LINK);
    expect(placeText('https://ပွဲ.app')).toBe(NO_LINK);
  });

  it('never longer than 160, always plain GSM', () => {
    for (const u of [URL, 'https://app.dev.event360.app', `https://${'x'.repeat(200)}.app`, `https://${'x'.repeat(100)}.app`, '']) {
      const s = placeText(u);
      expect(s.length).toBeLessThanOrEqual(PLACE_TEXT_MAX);
      expect(s).toMatch(GSM_BASIC);
      expect(s.startsWith('Event 360: You were sent a place.')).toBe(true);
    }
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
