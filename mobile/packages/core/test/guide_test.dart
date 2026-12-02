import 'package:event360_core/event360_core.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime u(int d, int h, [int m = 0, int s = 0]) => DateTime.utc(2027, 1, d, h, m, s);

ScheduleItem sess(String title, DateTime a, DateTime b, {String? id, String? my, String? desc}) =>
    ScheduleItem(id: id ?? title, title: title, titleMy: my, description: desc, startsAt: a, endsAt: b);

void main() {
  group('guidePhase', () {
    final s = u(15, 12), e = u(15, 16);
    GuidePhase at(DateTime n, {String? status}) => guidePhase(startsAt: s, endsAt: e, status: status, now: n);
    test('boundaries', () {
      expect(at(s.subtract(const Duration(seconds: 1))), GuidePhase.before);
      expect(at(s), GuidePhase.onNow);
      expect(at(e.subtract(const Duration(seconds: 1))), GuidePhase.onNow);
      expect(at(e), GuidePhase.ended);
    });
    test('other statuses follow the times', () {
      expect(at(s.add(const Duration(hours: 1)), status: 'ONGOING'), GuidePhase.onNow);
      expect(at(e.add(const Duration(hours: 1)), status: 'COMPLETED'), GuidePhase.ended);
      expect(at(s.subtract(const Duration(hours: 1)), status: 'ONGOING'), GuidePhase.before);
    });
    test('cancelled wins', () {
      expect(at(s.add(const Duration(hours: 1)), status: 'CANCELLED'), GuidePhase.cancelled);
      expect(at(s, status: 'PUBLISHED'), GuidePhase.onNow);
    });
  });

  group('startsIn', () {
    final now = u(10, 0);
    test('units, rounded to the nearest', () {
      expect(startsIn(now.add(const Duration(days: 3, hours: 5)), now), (value: 3, unit: 'days'));
      expect(startsIn(now.add(const Duration(hours: 3, minutes: 40)), now), (value: 4, unit: 'hours'));
      expect(startsIn(now.add(const Duration(hours: 2, minutes: 40)), now), (value: 3, unit: 'hours'));
      expect(startsIn(now.add(const Duration(hours: 2, minutes: 20)), now), (value: 2, unit: 'hours'));
      expect(startsIn(now.add(const Duration(minutes: 20, seconds: 50)), now), (value: 21, unit: 'minutes'));
      expect(startsIn(now.add(const Duration(days: 2, hours: 13)), now), (value: 2, unit: 'days')); // 06:30 Yangon, 19:30 two days on
    });
    test('rounding table: minutes below 60, hours below 24, then days', () {
      expect(startsIn(now.add(const Duration(minutes: 59, seconds: 59)), now), (value: 1, unit: 'hours'));
      expect(startsIn(now.add(const Duration(minutes: 59, seconds: 20)), now), (value: 59, unit: 'minutes'));
      expect(startsIn(now.add(const Duration(minutes: 60)), now), (value: 1, unit: 'hours'));
      expect(startsIn(now.add(const Duration(hours: 23, minutes: 29)), now), (value: 23, unit: 'hours'));
      expect(startsIn(now.add(const Duration(hours: 23, minutes: 40)), now), (value: 1, unit: 'days'));
      expect(startsIn(now.add(const Duration(hours: 24)), now), (value: 1, unit: 'days'));
      // now is 06:30 in Yangon: 37 h later is 19:30 tomorrow, 42 h later is 00:30 the day after.
      expect(startsIn(now.add(const Duration(hours: 35)), now), (value: 1, unit: 'days'));
      expect(startsIn(now.add(const Duration(hours: 37)), now), (value: 1, unit: 'days'));
      expect(startsIn(now.add(const Duration(hours: 42)), now), (value: 2, unit: 'days'));
    });
    test('days are calendar days in Yangon time', () {
      // Mon 09:00 Yangon = 02:30Z
      final mon = DateTime.utc(2025, 1, 13, 2, 30);
      expect(startsIn(DateTime.utc(2025, 1, 14, 14, 30), mon), (value: 1, unit: 'days')); // Tue 21:00
      expect(startsIn(DateTime.utc(2025, 1, 15, 1, 30), mon), (value: 2, unit: 'days')); // Wed 08:00
      expect(startsIn(mon.add(const Duration(hours: 24)), mon), (value: 1, unit: 'days'));
      expect(startsIn(mon.add(const Duration(hours: 23, minutes: 40)), mon), (value: 1, unit: 'days'));
      expect(startsIn(mon.add(const Duration(hours: 36)), mon), (value: 1, unit: 'days'));
    });
    test('30 seconds is 1 minute', () {
      expect(startsIn(now.add(const Duration(seconds: 30)), now), (value: 1, unit: 'minutes'));
    });
  });

  group('isEventToday (Yangon is UTC+6:30)', () {
    // 19:00 Yangon on 15 Jan = 12:30Z; midnight Yangon = 14 Jan 17:30Z.
    final s = u(15, 12, 30), e = u(15, 16);
    bool at(DateTime n) => isEventToday(startsAt: s, endsAt: e, now: n);
    test('evening event opens at 00:00 Yangon', () {
      expect(at(u(14, 17, 29)), isFalse); // 23:59 the day before
      expect(at(u(14, 17, 30)), isTrue); // 00:00
      expect(at(u(15, 12, 30)), isTrue);
    });
    test('00:15 start: the six-hour branch opens earlier than midnight', () {
      final s0 = u(14, 17, 45); // 00:15 Yangon on 15 Jan
      bool at0(DateTime n) => isEventToday(startsAt: s0, endsAt: u(15, 2), now: n);
      expect(at0(u(14, 11, 44)), isFalse);
      expect(at0(u(14, 11, 45)), isTrue); // 18:15 Yangon on the 14th
    });
    test('closes at the end', () {
      expect(at(u(15, 15, 59)), isTrue);
      expect(at(e), isFalse);
      expect(at(u(16, 1)), isFalse);
    });
    test('early event opens six hours before the start', () {
      final s3 = u(14, 20, 30); // 03:00 Yangon on 15 Jan
      bool at3(DateTime n) => isEventToday(startsAt: s3, endsAt: u(15, 1), now: n);
      expect(at3(u(14, 14, 29)), isFalse); // 20:59 Yangon
      expect(at3(u(14, 14, 30)), isTrue); // 21:00 Yangon
    });
    test('multi-day event is true on day 2 and 3 only because the window runs to the end', () {
      final end = u(17, 16);
      bool atm(DateTime n) => isEventToday(startsAt: s, endsAt: end, now: n);
      expect(atm(u(16, 18, 30)), isTrue); // 16 Jan 01:00 Yangon, a start-date-only check says no
      expect(atm(u(17, 15, 59)), isTrue);
      expect(atm(end), isFalse);
      expect(atm(u(17, 17)), isFalse);
    });
  });

  test('guideLinkVisible until a week after the end', () {
    final e = u(15, 16);
    expect(guideLinkVisible(endsAt: e, now: e.add(const Duration(days: 7)).subtract(const Duration(seconds: 1))), isTrue);
    expect(guideLinkVisible(endsAt: e, now: e.add(const Duration(days: 7))), isFalse);
    expect(guideLinkVisible(endsAt: e, now: e.subtract(const Duration(days: 30))), isTrue);
  });

  group('nowAndNext', () {
    final a = sess('A', u(15, 10), u(15, 12));
    final b = sess('B', u(15, 11), u(15, 13)); // overlaps A
    final c = sess('C', u(15, 14), u(15, 15));
    final d = sess('D', u(15, 16), u(15, 17));
    final f = sess('F', u(15, 18), u(15, 19));
    final g = sess('G', u(16, 9), u(16, 10)); // next day
    final all = [g, f, d, c, b, a];
    List<String> names(List<ScheduleItem> l) => l.map((x) => x.title).toList();

    test('overlapping sessions both run, next is three in order', () {
      final r = nowAndNext(all, u(15, 11, 30));
      expect(names(r.now), ['A', 'B']);
      expect(names(r.next), ['C', 'D', 'F']);
    });
    test('none running', () {
      final r = nowAndNext(all, u(15, 13, 30));
      expect(r.now, isEmpty);
      expect(names(r.next), ['C', 'D', 'F']);
    });
    test('next day sessions count as next; fewer than three', () {
      final r = nowAndNext(all, u(15, 18, 30));
      expect(names(r.now), ['F']);
      expect(names(r.next), ['G']);
    });
    test('end is exclusive, start inclusive', () {
      expect(names(nowAndNext(all, u(15, 12)).now), ['B']);
      expect(names(nowAndNext(all, u(15, 14)).now), ['C']);
    });
    test('equal start times order by end then title', () {
      final x = sess('X', u(15, 20), u(15, 22));
      final y = sess('Y', u(15, 20), u(15, 21));
      final w = sess('W', u(15, 20), u(15, 21));
      expect(names(nowAndNext([x, y, w], u(15, 19)).next), ['W', 'Y', 'X']);
      expect(names(nowAndNext([w, x, y], u(15, 19)).next), ['W', 'Y', 'X']);
    });
    test('single session, and nextCount', () {
      expect(names(nowAndNext([a], u(15, 10)).now), ['A']);
      expect(nowAndNext([a], u(15, 10)).next, isEmpty);
      expect(names(nowAndNext(all, u(15, 9), nextCount: 1).next), ['A']);
    });
  });

  group('searchEvent', () {
    final event = EventSummary.fromJson({
      'id': 'e1',
      'slug': 'night',
      'status': 'PUBLISHED',
      'title': 'Night',
      'format': 'IN_PERSON',
      'isFree': false,
      'startsAt': '2027-01-15T12:30:00Z',
      'endsAt': '2027-01-15T16:00:00Z',
      'category': {'nameEn': 'Music'},
      'organization': {'name': 'Org', 'kycStatus': 'APPROVED'},
      'ticketTypes': [],
      'soldOut': false,
      'parking': 'Free parking behind the hall',
      'parkingMy': 'ကားပါကင်',
      'dressCode': 'Smart casual',
      'sessions': [
        {'id': 's1', 'title': 'Opening Ceremony', 'titleMy': 'ဖွင့်ပွဲ', 'description': 'Welcome speech', 'location': 'Main hall', 'startsAt': '2027-01-15T12:30:00Z', 'endsAt': '2027-01-15T13:30:00Z'},
        {'id': 's2', 'title': 'Hall tour', 'startsAt': '2027-01-15T13:30:00Z', 'endsAt': '2027-01-15T14:30:00Z'},
      ],
      'performers': [
        {'name': 'Aye Chan', 'nameMy': 'အေးချမ်း', 'role': 'Headline singer', 'roleMy': 'အဓိကအဆိုတော်'},
      ],
      'faqs': [
        {'question': 'Can I bring food?', 'questionMy': 'အစားအစာ ယူလာနိုင်သလား', 'answer': 'No outside food.', 'answerMy': 'အပြင်မှ အစားအစာ မရပါ'},
      ],
    });

    test('empty and blank query', () {
      expect(searchEvent(event, ''), isEmpty);
      expect(searchEvent(event, '   '), isEmpty);
    });
    test('English query is case-insensitive, trimmed, one hit per item', () {
      final h = searchEvent(event, '  HALL ');
      expect(h.map((x) => '${x.group}:${x.index}'), ['schedule:0', 'schedule:1', 'info:2']); // location "Main hall", title "Hall tour", parking text
      expect(searchEvent(event, 'opening').single.title, 'Opening Ceremony');
      expect(searchEvent(event, 'opening').single.id, 's1');
      expect(searchEvent(event, 'food').first.id, isNull);
    });
    test('hit with several matching fields is not duplicated', () {
      // "food" appears in the FAQ question and answer
      expect(searchEvent(event, 'food').where((x) => x.group == 'faq'), hasLength(1));
    });
    test('Myanmar query matches titleMy, FAQ answer, role, practical info', () {
      expect(searchEvent(event, 'ဖွင့်ပွဲ').single.group, 'schedule');
      expect(searchEvent(event, 'အပြင်မှ').single.group, 'faq');
      expect(searchEvent(event, 'အဓိက').single.group, 'lineup');
      final p = searchEvent(event, 'ကားပါကင်').single;
      expect((p.group, p.index, p.title), ('info', 2, 'Parking'));
    });
    test('English query finds practical info and performer role', () {
      expect(searchEvent(event, 'smart').single.group, 'info');
      expect(searchEvent(event, 'singer').single.group, 'lineup');
    });
    test('title follows the language', () {
      expect(searchEvent(event, 'ဖွင့်ပွဲ', lang: 'my').single.title, 'ဖွင့်ပွဲ');
      expect(searchEvent(event, 'ceremony').single.snippet, contains('Ceremony'));
    });
    test('no match', () => expect(searchEvent(event, 'zzz'), isEmpty));
  });

  group('searchEvent snippets follow the app language', () {
    EventSummary withText() => EventSummary.fromJson({
          'id': 'e1', 'slug': 's', 'status': 'PUBLISHED', 'title': 'T', 'format': 'IN_PERSON', 'isFree': true, 'minPriceMmk': 0,
          'startsAt': '2027-01-15T03:00:00Z', 'endsAt': '2027-01-15T10:00:00Z',
          'category': {'nameEn': 'Business'}, 'organization': {'name': 'Org', 'kycStatus': 'APPROVED'}, 'ticketTypes': [], 'soldOut': false,
          'sessions': [
            {'id': 's1', 'title': 'Opening', 'titleMy': 'ဖွင့်ပွဲ', 'description': 'Doors at the harbour', 'descriptionMy': 'ဆိပ်ကမ်းတွင် တံခါးဖွင့်',
             'startsAt': '2027-01-15T03:00:00Z', 'endsAt': '2027-01-15T04:00:00Z'},
          ],
          'performers': [
            {'name': 'Aye', 'bio': 'Sings about the harbour', 'bioMy': 'ဆိပ်ကမ်းအကြောင်း သီဆို'},
          ],
          'faqs': [
            {'question': 'Food?', 'questionMy': 'အစားအစာ?', 'answer': 'Bring your lunch to the harbour', 'answerMy': 'နေ့လည်စာ ယူလာပါ'},
          ],
        });

    test('found through English, shown in Myanmar for sessions, speakers and FAQ', () {
      final e = withText();
      final hits = searchEvent(e, 'harbour', lang: 'my');
      expect(hits.map((h) => h.group), ['schedule', 'lineup', 'faq']);
      expect(hits[0].snippet, 'ဆိပ်ကမ်းတွင် တံခါးဖွင့်');
      expect(hits[1].snippet, 'ဆိပ်ကမ်းအကြောင်း သီဆို');
      expect(hits[2].snippet, 'နေ့လည်စာ ယူလာပါ');
    });
    test('the same in English, and the other language when the text is missing', () {
      final e = withText();
      final en = searchEvent(e, 'harbour');
      expect(en[0].snippet, contains('harbour'));
      expect(en[1].snippet, contains('harbour'));
      expect(en[2].snippet, contains('harbour'));
      // Found through the Myanmar text, shown in English.
      expect(searchEvent(e, 'နေ့လည်စာ').single.snippet, 'Bring your lunch to the harbour');
    });
  });

  group('searchEvent conference fields', () {
    final conf = EventSummary.fromJson({
      'id': 'e1',
      'slug': 'conf',
      'status': 'PUBLISHED',
      'title': 'Conf',
      'format': 'IN_PERSON',
      'isFree': false,
      'startsAt': '2027-01-15T02:00:00Z',
      'endsAt': '2027-01-16T10:00:00Z',
      'category': {'nameEn': 'Business'},
      'organization': {'name': 'Org', 'kycStatus': 'APPROVED'},
      'ticketTypes': [],
      'soldOut': false,
      'conferenceGuide': true,
      'sessions': [
        {'id': 's1', 'title': 'Opening', 'startsAt': '2027-01-15T03:00:00Z', 'endsAt': '2027-01-15T04:00:00Z', 'kind': 'Workshop', 'kindMy': 'အလုပ်ရုံ'},
        {'id': 's2', 'title': 'Lunch', 'startsAt': '2027-01-15T05:00:00Z', 'endsAt': '2027-01-15T06:00:00Z', 'note': 'Vegetarian option', 'noteMy': 'သက်သတ်လွတ်', 'dressCode': 'Batik', 'dressCodeMy': 'ဘတ်တစ်'},
      ],
      'groups': [
        {'id': 'g1', 'name': 'Speakers', 'nameMy': 'ဆရာများ'}
      ],
      'dayNotes': [
        {'day': '2027-01-15', 'title': 'Opening day', 'titleMy': 'ပွင့်လင်းနေ့', 'body': 'Registration from 8', 'bodyMy': 'မှတ်ပုံတင်'}
      ],
      'infoCards': [
        {'id': 'c1', 'kind': 'CARD', 'icon': 'car', 'title': 'Shuttle', 'titleMy': 'ကား', 'body': 'Departs hourly', 'isPublic': true}
      ],
    });
    final holder = [
      InfoCard(
        id: 'c9',
        kind: 'CARD',
        icon: 'wifi',
        title: 'Wi-Fi',
        titleMy: 'ဝိုင်ဖိုင်',
        body: 'Password hunter2',
        bodyMy: 'စကားဝှက်',
        phones: [InfoPhone(label: 'Desk', labelMy: 'ကောင်တာ', number: '+95911')],
      ),
    ];

    GuideHit? one(String q, String group, {String lang = 'en', List<InfoCard>? cards}) {
      final h = searchEvent(conf, q, lang: lang, cards: cards).where((x) => x.group == group).toList();
      return h.isEmpty ? null : h.single;
    }

    test('sessions match kind, note and dress code in both languages', () {
      expect(one('workshop', 'schedule')!.id, 's1');
      expect(one('အလုပ်ရုံ', 'schedule')!.id, 's1');
      expect(one('vegetarian', 'schedule')!.id, 's2');
      expect(one('သက်သတ်လွတ်', 'schedule')!.id, 's2');
      expect(one('batik', 'schedule')!.id, 's2');
      expect(one('ဘတ်တစ်', 'schedule')!.id, 's2');
    });

    test('day notes match title and body, index into dayNotes', () {
      final h = one('registration', 'dayNote')!;
      expect(h.index, 0);
      expect(h.title, 'Opening day');
      expect(one('မှတ်ပုံတင်', 'dayNote', lang: 'my')!.title, 'ပွင့်လင်းနေ့');
      expect(one('opening day', 'dayNote'), isNotNull);
    });

    test('groups match name in both languages', () {
      expect(one('speak', 'group')!.index, 0);
      expect(one('ဆရာ', 'group', lang: 'my')!.title, 'ဆရာများ');
    });

    test('cards default to event.infoCards, or search the cards given', () {
      expect(one('shuttle', 'card')!.index, 0);
      expect(one('hunter2', 'card'), isNull);
      final h = one('hunter2', 'card', cards: holder)!;
      expect(h.index, 0);
      expect(h.title, 'Wi-Fi');
      expect(one('စကားဝှက်', 'card', cards: holder), isNotNull);
      expect(one('ကောင်တာ', 'card', cards: holder), isNotNull);
      expect(one('+95911', 'card', cards: holder), isNotNull);
      expect(one('shuttle', 'card', cards: holder), isNull);
    });

    test('the excerpt follows the app language when that text exists, else the other language', () {
      // Found through the English body; shown in Myanmar.
      final my = one('registration', 'dayNote', lang: 'my')!;
      expect(my.title, 'ပွင့်လင်းနေ့');
      expect(my.snippet, 'မှတ်ပုံတင်');
      expect(one('registration', 'dayNote')!.snippet, 'Registration from 8');
      // No Myanmar text for the card body: the English one is shown.
      final c = one('departs', 'card', lang: 'my')!;
      expect(c.snippet, 'Departs hourly');
      // The holder card has a Myanmar body: found through the English one, shown in Myanmar.
      expect(one('hunter2', 'card', lang: 'my', cards: holder)!.snippet, 'စကားဝှက်');
      expect(one('hunter2', 'card', cards: holder)!.snippet, 'Password hunter2');
      // A long English body found in a Myanmar app shows the start of the Myanmar one.
      final long = EventSummary.fromJson({
        ...{
          'id': 'e', 'slug': 's', 'status': 'PUBLISHED', 'title': 'T', 'format': 'IN_PERSON', 'isFree': true, 'minPriceMmk': 0,
          'startsAt': '2027-01-15T03:00:00Z', 'endsAt': '2027-01-15T10:00:00Z',
          'category': {'nameEn': 'Business'}, 'organization': {'name': 'Org', 'kycStatus': 'APPROVED'}, 'ticketTypes': [], 'soldOut': false,
        },
        'conferenceGuide': true,
        'dayNotes': [
          {'day': '2027-01-15', 'title': null, 'body': 'Join the closing gala in the main hall', 'bodyMy': 'ညစာစားပွဲသို့ လာရောက်ပါ'}
        ],
      });
      final h = searchEvent(long, 'gala', lang: 'my').single;
      expect(h.snippet, 'ညစာစားပွဲသို့ လာရောက်ပါ');
    });

    test('cards: [] finds no card, not even the public ones on the event', () {
      expect(one('shuttle', 'card', cards: const []), isNull);
      expect(one('hunter2', 'card', cards: const []), isNull);
    });
  });

  group('searchEvent companies', () {
    final event = EventSummary.fromJson({
      'id': 'e1',
      'slug': 'conf',
      'status': 'PUBLISHED',
      'title': 'Conf',
      'format': 'IN_PERSON',
      'isFree': false,
      'startsAt': '2027-01-15T02:00:00Z',
      'endsAt': '2027-01-16T10:00:00Z',
      'category': {'nameEn': 'Business'},
      'organization': {'name': 'Org'},
      'ticketTypes': [],
      'community': true,
      'companies': [
        {'id': 'c1', 'name': 'Acme Pumps', 'nameMy': 'အက်မီ', 'label': 'Gold sponsor', 'labelMy': 'ရွှေကျောက်ထောက်ပံ့', 'description': 'Water pumps and pipes', 'descriptionMy': 'ရေစုပ်စက်'},
        {'id': 'c2', 'name': 'Zeta'},
      ],
    });
    List<GuideHit> find(String q, {String lang = 'en', List<EventCompany>? companies}) =>
        searchEvent(event, q, lang: lang, companies: companies).where((h) => h.group == 'company').toList();

    test('by name, label and description, in both languages', () {
      for (final q in ['acme', 'gold', 'pipes', 'အက်မီ', 'ရွှေ', 'ရေစုပ်']) {
        final h = find(q);
        expect([q, h.length, h.isEmpty ? null : h.single.index], [q, 1, 0]);
      }
      expect(find('zeta').single.index, 1);
    });
    test('title follows the app language', () {
      expect(find('acme', lang: 'en').single.title, 'Acme Pumps');
      expect(find('acme', lang: 'my').single.title, 'အက်မီ');
    });
    test('a company with no Myanmar text still shows in English for a Myanmar user', () {
      expect(find('zeta', lang: 'my').single.title, 'Zeta');
    });
    test('an empty list finds none; an explicit list replaces the event\'s own', () {
      expect(find('acme', companies: const []), isEmpty);
      final only = find('zeta', companies: [event.companies[1]]);
      expect(only.single.index, 0);
      expect(find('acme', companies: [event.companies[1]]), isEmpty);
    });
    test('people and posts are never searched', () {
      expect(searchEvent(event, 'secret').where((h) => h.group == 'company'), isEmpty);
    });
  });

  test('an excerpt never starts or ends in the middle of a Myanmar syllable', () {
    // Thirty two-unit syllables (a letter and its vowel sign) and one more letter put the cut, 40 units before the match, on a sign.
    final body = '${List.filled(30, 'ကေ').join()}xzzz${List.filled(30, 'ကေ').join()}';
    final e = EventSummary.fromJson({
      'id': 'e', 'slug': 's', 'status': 'PUBLISHED', 'title': 'T', 'format': 'IN_PERSON', 'isFree': true, 'minPriceMmk': 0,
      'startsAt': '2027-01-15T03:00:00Z', 'endsAt': '2027-01-15T10:00:00Z',
      'category': {'nameEn': 'Business'}, 'organization': {'name': 'Org', 'kycStatus': 'APPROVED'}, 'ticketTypes': [], 'soldOut': false,
      'faqs': [{'question': 'Q', 'questionMy': 'မေး', 'answer': 'A', 'answerMy': body}],
    });
    final hits = searchEvent(e, 'zzz', lang: 'my');
    expect(hits, isNotEmpty);
    bool mark(int c) => (c >= 0x102B && c <= 0x103E) || (c >= 0x1056 && c <= 0x1059);
    for (final h in hits) {
      final sn = h.snippet!;
      final first = sn.startsWith('…') ? sn.substring(1) : sn;
      expect(mark(first.codeUnitAt(0)), isFalse, reason: 'starts on a mark: $sn');
    }
  });
}
