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
    test('phone becomes tel without spacing', () {
      expect(contactUri(c('PHONE', '+95 9 123-456 (7)'))!.toString(), 'tel:+9591234567');
    });
    test('link keeps http and https', () {
      expect(contactUri(c('LINK', 'https://x.example/a?b=1'))!.toString(), 'https://x.example/a?b=1');
      expect(contactUri(c('LINK', 'HTTP://x.example'))!.scheme, 'http');
    });
    test('anything else is null', () {
      for (final v in ['javascript:alert(1)', 'JavaScript:alert(1)', ' javascript:alert(1)', 'data:text/html,x', 'file:///etc/passwd', 'intent://x', 'ftp://x.example', 'x.example', 'https://', '']) {
        expect([v, contactUri(c('LINK', v))], [v, null]);
      }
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
