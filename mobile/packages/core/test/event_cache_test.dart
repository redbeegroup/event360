import 'dart:convert';

import 'package:event360_core/event360_core.dart';
import 'package:flutter_test/flutter_test.dart';

class MemStore implements KeyValueStore {
  final m = <String, String>{};
  @override
  String? getString(String key) => m[key];
  @override
  Future<void> setString(String key, String value) async => m[key] = value;
  @override
  Future<void> remove(String key) async => m.remove(key);
  @override
  Iterable<String> keys() => m.keys.toList();
}

void main() {
  final now = DateTime.utc(2027, 2, 1, 12);
  late MemStore store;
  late DateTime clock;
  late EventCache cache;
  setUp(() {
    store = MemStore();
    clock = now;
    cache = EventCache(store, now: () => clock);
  });

  Map<String, dynamic> ev(DateTime ends) => {'id': 'x', 'endsAt': ends.toIso8601String()};

  test('write then read round trip', () async {
    final a = EventAnnouncement(id: 'a', title: 'T', body: 'B', createdAt: DateTime.utc(2027, 1, 1));
    await cache.write('e1', ev(now), [a]);
    final s = cache.read('e1')!;
    expect(s.event['id'], 'x');
    expect(s.announcements.single.title, 'T');
    expect(s.savedAt, now);
  });

  test('missing and unreadable entries read as null', () {
    expect(cache.read('nope'), isNull);
    store.m['${EventCache.prefix}bad'] = '{not json';
    expect(cache.read('bad'), isNull);
    store.m['${EventCache.prefix}wrong'] = jsonEncode([1, 2]);
    expect(cache.read('wrong'), isNull);
  });

  test('clearAll removes only prefixed keys', () async {
    await cache.write('e1', ev(now), []);
    await cache.write('e2', ev(now), []);
    store.m['my_tickets_cache_v1'] = 'keep';
    await cache.clearAll();
    expect(store.m.keys, ['my_tickets_cache_v1']);
  });

  test('prune drops events ended more than 7 days ago, keeps 6 days', () async {
    await cache.write('old', ev(now.subtract(const Duration(days: 8))), []);
    await cache.write('recent', ev(now.subtract(const Duration(days: 6))), []);
    await cache.prune(keepEventIds: {'old', 'recent'});
    expect(cache.read('old'), isNull);
    expect(cache.read('recent'), isNotNull);
  });

  test('prune keeps only the given ids and drops unreadable entries', () async {
    await cache.write('a', ev(now.add(const Duration(days: 1))), []);
    await cache.write('b', ev(now.add(const Duration(days: 1))), []);
    store.m['${EventCache.prefix}bad'] = 'zzz';
    await cache.prune(keepEventIds: {'a', 'bad'});
    expect(cache.read('a'), isNotNull);
    expect(cache.read('b'), isNull);
    expect(store.m.containsKey('${EventCache.prefix}bad'), isFalse);
  });

  test('prune keeps an event with no parsable endsAt (subject to keep set)', () async {
    await cache.write('noend', {'id': 'x'}, []);
    await cache.write('badend', {'endsAt': 'soon'}, []);
    await cache.write('dropped', {'id': 'x'}, []);
    await cache.prune(keepEventIds: {'noend', 'badend'});
    expect(cache.read('noend'), isNotNull);
    expect(cache.read('badend'), isNotNull);
    expect(cache.read('dropped'), isNull);
  });

  test('prune cap with equal savedAt is deterministic (drops lowest ids)', () async {
    final ids = [for (var i = 0; i < 12; i++) 'e${i.toString().padLeft(2, '0')}'];
    for (final id in ids.reversed) {
      await cache.write(id, ev(now.add(const Duration(days: 1))), []);
    }
    await cache.prune(keepEventIds: ids.toSet());
    expect(cache.read('e00'), isNull);
    expect(cache.read('e01'), isNull);
    expect(cache.read('e02'), isNotNull);
    expect(cache.read('e11'), isNotNull);
  });

  test('prune caps at 10 by most recent save', () async {
    final ids = [for (var i = 0; i < 12; i++) 'e$i'];
    for (var i = 0; i < ids.length; i++) {
      clock = now.add(Duration(minutes: i));
      await cache.write(ids[i], ev(now.add(const Duration(days: 1))), []);
    }
    await cache.prune(keepEventIds: ids.toSet());
    expect(cache.read('e0'), isNull);
    expect(cache.read('e1'), isNull);
    for (var i = 2; i < 12; i++) {
      expect(cache.read('e$i'), isNotNull, reason: 'e$i');
    }
  });

  test('info cards round trip and clearAll drops them', () async {
    final card = InfoCard(id: 'c1', kind: 'CARD', icon: 'wifi', title: 'Wi-Fi', body: 'code 1234', phones: [InfoPhone(label: 'Desk', number: '+95911')]);
    await cache.write('e1', ev(now), const [], infoCards: [card]);
    final saved = cache.read('e1')!;
    expect(saved.infoCards.single.body, 'code 1234');
    expect(saved.infoCards.single.phones.single.number, '+95911');
    await cache.clearAll();
    expect(cache.read('e1'), isNull);
    expect(store.m.values.any((v) => v.contains('code 1234')), isFalse);
  });

  test('a copy saved without cards loads with none', () async {
    await cache.write('e1', ev(now), const []);
    expect(cache.read('e1')!.infoCards, isEmpty);
    store.m['${EventCache.prefix}old'] = jsonEncode({'savedAt': now.toIso8601String(), 'event': {'id': 'o'}, 'announcements': []});
    expect(cache.read('old')!.infoCards, isEmpty);
  });

  test('one malformed saved card leaves the event readable, with no cards', () async {
    await cache.write('e1', ev(now), const []);
    final j = jsonDecode(store.m['${EventCache.prefix}e1']!) as Map<String, dynamic>;
    j['infoCards'] = [
      {'id': 'ok', 'kind': 'CARD', 'icon': 'wifi', 'title': 'Wi-Fi'},
      {'kind': 'CARD'}, // no id, no title
    ];
    store.m['${EventCache.prefix}e1'] = jsonEncode(j);
    final saved = cache.read('e1');
    expect(saved, isNotNull);
    expect(saved!.event['id'], isNotNull);
    expect(saved.infoCards, isEmpty);
  });

  group('community', () {
    const acme = EventCompany(id: 'c1', name: 'Acme', label: 'Sponsor', groupIds: ['g1'], description: 'Pumps');

    test('companies are saved and read back', () async {
      await cache.write('e1', ev(now), const [], companies: const [acme]);
      final c = cache.read('e1')!.companies.single;
      expect([c.id, c.name, c.label, c.description, c.groupIds], ['c1', 'Acme', 'Sponsor', 'Pumps', ['g1']]);
    });

    test('round-2 saved copy loads (no companies key)', () async {
      store.m['${EventCache.prefix}old'] = jsonEncode({
        'savedAt': now.toIso8601String(),
        'event': {'id': 'o'},
        'announcements': [],
        'infoCards': [],
      });
      final s = cache.read('old')!;
      expect(s.companies, isEmpty);
      expect(s.event['id'], 'o');
      await cache.write('e2', ev(now), const []);
      expect(cache.read('e2')!.companies, isEmpty);
    });

    test('one malformed saved company leaves the event readable, with no companies', () async {
      await cache.write('e1', ev(now), const [], companies: const [acme]);
      final j = jsonDecode(store.m['${EventCache.prefix}e1']!) as Map<String, dynamic>;
      j['companies'] = [
        {'id': 'ok', 'name': 'Fine'},
        {'oops': 1},
      ];
      store.m['${EventCache.prefix}e1'] = jsonEncode(j);
      final s = cache.read('e1');
      expect(s, isNotNull);
      expect(s!.companies, isEmpty);
    });

    test('saved copy holds companies only (no person, post or community state)', () async {
      // Whatever a caller hands over, nothing about people or posts reaches the store.
      final hostile = {
        ...ev(now),
        'community': true,
        'attendeeListMode': 'DEFAULT_LISTED',
        'companies': [acme.toJson()],
        'attendees': [
          {'userId': 'u1', 'name': 'Secret Person', 'company': 'Secret Co'},
        ],
        'people': [
          {'name': 'Secret Person'},
        ],
        'posts': [
          {'id': 'p1', 'body': 'Secret post'},
        ],
        'listing': {'state': 'JOINED-ZZ'},
        'counts': {'people': 9},
        'contacts': [
          {'kind': 'PHONE', 'value': '09123456789'},
        ],
      };
      await cache.write('e1', hostile, const [], companies: const [acme]);
      final raw = store.m['${EventCache.prefix}e1']!;
      for (final leak in ['Secret Person', 'Secret Co', 'Secret post', '09123456789', 'JOINED-ZZ', 'attendees', '"people"', '"posts"', '"listing"', '"counts"', '"contacts"']) {
        expect([leak, raw.contains(leak)], [leak, false]);
      }
      final j = jsonDecode(raw) as Map<String, dynamic>;
      expect(j.keys.toSet(), {'savedAt', 'event', 'announcements', 'infoCards', 'companies'});
      expect((j['event'] as Map).keys.toSet(), {'id', 'endsAt', 'community', 'attendeeListMode', 'companies'});
      expect(raw.contains('Acme'), isTrue);
      expect(cache.read('e1')!.companies.single.name, 'Acme');
    });

    test('unknown keys are dropped, at the top level and nested under an unknown key', () async {
      final ev1 = {
        ...ev(now),
        'title': 'Conf',
        'members': [
          {'name': 'Secret Member'},
        ],
        'extra': {
          'nested': {'who': 'Secret Nested'},
        },
        'venue': {'name': 'Hall'},
      };
      await cache.write('e1', ev1, const []);
      final raw = store.m['${EventCache.prefix}e1']!;
      expect(raw.contains('Secret'), isFalse);
      final saved = cache.read('e1')!.event;
      expect(saved.keys.toSet(), {'id', 'endsAt', 'title', 'venue'});
      expect(saved['venue'], {'name': 'Hall'});
    });

    test('a full round-2 event survives write and read, every field', () async {
      final full = <String, dynamic>{
        'id': 'e1',
        'slug': 'conf',
        'status': 'PUBLISHED',
        'title': 'Conf',
        'titleMy': 'ညီလာခံ',
        'summary': 's',
        'summaryMy': 'sm',
        'description': 'd',
        'descriptionMy': 'dm',
        'coverImageUrl': 'https://cdn/c.png',
        'format': 'IN_PERSON',
        'isFree': false,
        'minPriceMmk': 5000,
        'startsAt': '2027-01-15T02:00:00.000Z',
        'endsAt': '2027-01-16T10:00:00.000Z',
        'category': {'nameEn': 'Business', 'nameMy': 'စီးပွားရေး'},
        'venue': {'name': 'Hall', 'city': 'Yangon', 'directions': 'Left', 'directionsMy': 'ဘယ်'},
        'organization': {'name': 'Org', 'slug': 'org', 'kycStatus': 'APPROVED', 'logoUrl': 'https://cdn/l.png'},
        'ticketTypes': [],
        'soldOut': false,
        'seating': null,
        'ageMin': 18,
        'dressCode': 'Smart',
        'dressCodeMy': 'x',
        'languages': 'en',
        'languagesMy': 'x',
        'parking': 'p',
        'parkingMy': 'x',
        'accessibility': 'a',
        'accessibilityMy': 'x',
        'whatToBring': 'w',
        'whatToBringMy': 'x',
        'terms': 't',
        'termsMy': 'x',
        'refundPolicy': 'r',
        'refundPolicyMy': 'x',
        'sessions': [
          {'id': 's1', 'title': 'Keynote', 'startsAt': '2027-01-15T03:00:00.000Z', 'endsAt': '2027-01-15T04:00:00.000Z'},
        ],
        'performers': [
          {'id': 'p1', 'name': 'Speaker'},
        ],
        'media': [
          {'id': 'm1', 'url': 'https://cdn/m.png'},
        ],
        'faqs': [
          {'id': 'f1', 'question': 'Q', 'answer': 'A'},
        ],
        'groupDiscounts': [],
        'conferenceGuide': true,
        'groups': [
          {'id': 'g1', 'name': 'VIP', 'nameMy': null, 'color': '#B8860B'},
        ],
        'dayNotes': [
          {'day': '2027-01-15', 'title': 'Day one', 'body': 'b'},
        ],
        'infoCards': [
          {'id': 'i1', 'kind': 'CARD', 'icon': 'wifi', 'title': 'Wi-Fi', 'isPublic': true},
        ],
        'community': true,
        'attendeeListMode': 'DEFAULT_LISTED',
        'needsLeads': true,
        'companiesPublic': true,
      };
      await cache.write('e1', full, const [], companies: const [acme]);
      final back = cache.read('e1')!.event;
      for (final e in full.entries) {
        expect([e.key, back[e.key]], [e.key, e.value]);
      }
      expect(back.keys.toSet(), {...full.keys, 'companies'});
      final parsed = EventSummary.fromJson(back);
      expect(parsed.schedule.single.title, 'Keynote');
      expect(parsed.groups.single.name, 'VIP');
      expect(parsed.dayNotes.single.title, 'Day one');
      expect(parsed.infoCards.single.title, 'Wi-Fi');
      expect(parsed.faqs.single.question, 'Q');
      expect(parsed.venue!.name, 'Hall');
      expect(parsed.ageMin, 18);
      expect(parsed.companies.single.name, 'Acme');
    });

    test('clearAll removes companies too', () async {
      await cache.write('e1', ev(now), const [], companies: const [acme]);
      await cache.clearAll();
      expect(cache.read('e1'), isNull);
      expect(store.m.values.any((v) => v.contains('Acme')), isFalse);
    });
  });
}
