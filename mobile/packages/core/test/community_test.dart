import 'package:event360_core/event360_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('isPhoneLike (the API rule)', () {
    const phones = [
      '09 123 456 789',
      '+95 9 ၁၂၃ ၄၅၆ ၇၈၉',
      '(09)-123.456',
      '+959123456',
      '၀၉၁၂၃၄၅၆၇',
      'ဝ၉ ၁၂၃ ၄၅၆ ၇၈၉',
      '09​123​456​789',
      '09/123/456/789',
      '09_123_456_789',
      '09–123–456–789',
      '09,123,456,789',
      '０９１２３４５６７８９',
      '0️9123456789',
      '09͏123456789',
      '09́123̀456789',
      '09 123 456 789',
    ];
    const names = ['Ko Aung 2', 'Aung 2', 'U Kyaw Zin', 'ဝင်းမြင့်', 'ဝင်းမြင့် 2', 'မောင်မောင် ၂', 'ကျော်ဇင်လတ်', 'José 2', 'Studio 54', 'Mg Mg', '12345', 'A 123456', '123 456 x', ''];
    test('phone numbers are phone-like', () {
      for (final s in phones) {
        expect([s, isPhoneLike(s)], [s, true]);
      }
    });
    test('names are not', () {
      for (final s in names) {
        expect([s, isPhoneLike(s)], [s, false]);
      }
    });
  });

  group('contactUri', () {
    ProfileContact c(String kind, String value) => ProfileContact(kind: kind, value: value);
    test('email becomes mailto', () {
      expect(contactUri(c('EMAIL', 'a@b.co'))!.toString(), 'mailto:a@b.co');
    });
    test('email must be one plain address', () {
      for (final v in ['a@b.co,c@d.e', 'a@b.co;c@d.e', 'x', 'a@b', 'a b@c.de', 'a@b.co?cc=x@y.zz', 'a@b.co&bcc=x', 'a%40b.co@c.de', '<a@b.co>', '@b.co', 'a@.co']) {
        expect([v, contactUri(c('EMAIL', v))], [v, null]);
      }
    });
    test('phone becomes tel without separators', () {
      expect(contactUri(c('PHONE', '+95 9 123-456 (7)'))!.toString(), 'tel:+9591234567');
    });
    test('phone typed in Myanmar digits becomes a Latin tel link', () {
      expect(contactUri(c('PHONE', '၀၉ ၁၂၃-၄၅၆ ၇၈၉'))!.toString(), 'tel:09123456789');
      expect(contactUri(c('PHONE', '+၉၅ ၉ ၁၂၃၄၅၆'))!.toString(), 'tel:+959123456');
      expect(latinDigits('၀၁၂၃၄၅၆၇၈၉ a'), '0123456789 a');
    });
    test('phone allows only digits, spaces, + - ( )', () {
      for (final v in ['09123abc', '0912;ext=1', '09.123.456', '+', '--', '09123#', 'tel:0912345', '0912*1', '09123,4', '+95+9123']) {
        expect([v, contactUri(c('PHONE', v))], [v, null]);
      }
    });
    test('link keeps http and https', () {
      expect(contactUri(c('LINK', 'https://x.example/a?b=1'))!.toString(), 'https://x.example/a?b=1');
      expect(contactUri(c('LINK', 'HTTP://x.example'))!.scheme, 'http');
    });
    test('a link with credentials, whitespace, no host, a long value or another scheme is null', () {
      final tooLong = 'https://x.example/${'a' * 190}';
      for (final v in [
        'https://user:pw@evil.com/',
        'https://google.com@evil.com',
        'https://a b',
        'https://x.example/a b',
        'https://x.example/\tx',
        tooLong,
        'javascript:alert(1)',
        'JavaScript:alert(1)',
        ' javascript:alert(1)',
        'data:text/html,x',
        'file:///etc/passwd',
        'intent://x',
        'ftp://x.example',
        'x.example',
        'https://',
        'https:///path',
        '',
      ]) {
        expect([v, contactUri(c('LINK', v))], [v, null]);
      }
      expect(contactUri(c('LINK', 'https://x.example/${'a' * 150}')), isNotNull);
      expect(contactUri(c('PHONE', '')), isNull);
      expect(contactUri(c('EMAIL', '')), isNull);
      expect(contactUri(c('FAX', '123')), isNull);
    });
  });

  group('companyLabels', () {
    EventCompany co(String id, {String? label, String? labelMy}) => EventCompany(id: id, name: id, label: label, labelMy: labelMy);
    test('distinct, in first-seen order, in the language', () {
      final cs = [co('a', label: 'Sponsor', labelMy: 'ပံ့ပိုးသူ'), co('b', label: 'Exhibitor'), co('c', label: 'Sponsor', labelMy: 'ပံ့ပိုးသူ'), co('d'), co('e', label: '')];
      expect(companyLabels(cs, 'en'), ['Sponsor', 'Exhibitor']);
      expect(companyLabels(cs, 'my'), ['ပံ့ပိုးသူ', 'Exhibitor']);
      expect(companyLabels(const [], 'en'), isEmpty);
    });
  });
}
