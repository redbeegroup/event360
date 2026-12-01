import { BadRequestException } from '@nestjs/common';
import { cleanContacts, isHttpUrl } from './profile.service';

describe('profile contact links', () => {
  const link = (value: string) => cleanContacts([{ kind: 'LINK', value, label: null, show: true }]);

  it('accepts plain http(s) links', () => {
    for (const v of ['https://example.com', 'http://example.com/a?b=c#d', 'https://ex.example:8443/path', 'https://medium.com/@name']) expect(link(v)[0].value).toBe(v);
  });

  it('refuses userinfo, whitespace and other schemes', () => {
    for (const v of [
      'https://user:pw@example.com',
      'https://good.com@evil.com',
      'https://user@example.com/',
      'https://:pw@example.com',
      'https://exa mple.com',
      'https://example.com/a b',
      'https://example.com/\u00a0x',
      'https://example.com/\u2003x',
      'https://example.com/\u3000x',
      'https://example.com/\nx',
      'https://exa\tmple.com',
      'https://example.com/\u2028x',
      'javascript:alert(1)',
      'ftp://example.com',
      'example.com',
    ]) {
      expect(() => link(v)).toThrow(BadRequestException);
      expect(isHttpUrl(v)).toBe(false);
    }
  });
});
