import 'dart:convert';

import 'package:event360_core/event360_core.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> eventJson({Map<String, dynamic> extra = const {}}) => {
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
      ...extra,
    };

Map<String, dynamic> ticketJson({Map<String, dynamic> extra = const {}}) => {
      'id': 't1',
      'status': 'VALID',
      'ticketType': {'id': 'tt', 'name': 'GA'},
      'event': {
        'id': 'e1',
        'title': 'Big Night',
        'startsAt': '2027-01-15T10:30:00.000Z',
        'endsAt': '2027-01-15T15:30:00.000Z',
        'organization': 'Org',
      },
      ...extra,
    };

void main() {
  test('EventGroup, InfoPhone, InfoCard and DayNote round trip', () {
    final g = EventGroup.fromJson({'id': 'g1', 'name': 'VIP', 'nameMy': 'ဗီအိုင်ပီ', 'color': '#B8860B'});
    expect(EventGroup.fromJson(g.toJson()).toJson(), g.toJson());
    expect(g.nameMy, 'ဗီအိုင်ပီ');
    final bare = EventGroup.fromJson({'id': 'g2', 'name': 'Staff'});
    expect(bare.nameMy, isNull);
    expect(bare.color, isNull);

    final c = InfoCard.fromJson({
      'id': 'c1',
      'kind': 'EMERGENCY',
      'icon': 'phone',
      'title': 'Help',
      'titleMy': 'အကူအညီ',
      'body': 'Call us',
      'bodyMy': 'ဖုန်းဆက်ပါ',
      'phones': [
        {'label': 'Medic', 'labelMy': 'ဆရာဝန်', 'number': '+95911'},
        {'label': 'Desk', 'number': '+95922'},
      ],
      'isPublic': true,
    });
    expect(c.phones.length, 2);
    expect(c.phones[1].labelMy, isNull);
    expect(c.isPublic, isTrue);
    final back = InfoCard.fromJson(jsonDecode(jsonEncode(c.toJson())) as Map<String, dynamic>);
    expect(back.toJson(), c.toJson());

    final minimal = InfoCard.fromJson({'id': 'c2', 'kind': 'CARD', 'icon': 'wifi', 'title': 'Wi-Fi'});
    expect(minimal.phones, isEmpty);
    expect(minimal.isPublic, isFalse);
    expect(minimal.body, isNull);

    final n = DayNote.fromJson({'day': '2027-01-15', 'title': 'Day 1', 'titleMy': 'နေ့ ၁', 'body': 'Welcome', 'bodyMy': 'ကြိုဆို'});
    expect(DayNote.fromJson(n.toJson()).toJson(), n.toJson());
    final nb = DayNote.fromJson({'day': '2027-01-16', 'body': 'x'});
    expect(nb.title, isNull);
    expect(nb.titleMy, isNull);
    expect(nb.bodyMy, isNull);
  });

  test('ScheduleItem and Performer read the new keys, absent keys are null or empty', () {
    final s = ScheduleItem.fromJson({
      'id': 's1',
      'title': 'Keynote',
      'startsAt': '2027-01-15T03:00:00Z',
      'endsAt': '2027-01-15T04:00:00Z',
      'kind': 'Workshop',
      'kindMy': 'အလုပ်ရုံ',
      'dressCode': 'Smart',
      'dressCodeMy': 'သပ်ရပ်',
      'note': 'Bring a laptop',
      'noteMy': 'လက်ပ်တော့',
      'doorsAt': '2027-01-15T02:30:00Z',
      'groupIds': ['g1', 'g2'],
      'performerIds': ['p1'],
    });
    expect(s.kind, 'Workshop');
    expect(s.kindMy, 'အလုပ်ရုံ');
    expect(s.dressCode, 'Smart');
    expect(s.dressCodeMy, 'သပ်ရပ်');
    expect(s.note, 'Bring a laptop');
    expect(s.noteMy, 'လက်ပ်တော့');
    expect(s.doorsAt, DateTime.utc(2027, 1, 15, 2, 30));
    expect(s.groupIds, ['g1', 'g2']);
    expect(s.performerIds, ['p1']);

    final old = ScheduleItem.fromJson({'title': 'Old', 'startsAt': '2027-01-15T03:00:00Z', 'endsAt': '2027-01-15T04:00:00Z'});
    expect(old.kind, isNull);
    expect(old.doorsAt, isNull);
    expect(old.groupIds, isEmpty);
    expect(old.performerIds, isEmpty);

    expect(Performer.fromJson({'id': 'p1', 'name': 'Aye'}).id, 'p1');
    expect(Performer.fromJson({'name': 'Aye'}).id, isNull);
  });

  test('EventSummary reads conferenceGuide, groups, dayNotes and infoCards; absent means off', () {
    final e = EventSummary.fromJson(eventJson(extra: {
      'conferenceGuide': true,
      'groups': [
        {'id': 'g1', 'name': 'VIP'}
      ],
      'dayNotes': [
        {'day': '2027-01-15', 'body': 'Hi'}
      ],
      'infoCards': [
        {'id': 'c1', 'kind': 'CARD', 'icon': 'wifi', 'title': 'Parking', 'isPublic': true}
      ],
    }));
    expect(e.conferenceGuide, isTrue);
    expect(e.groups.single.id, 'g1');
    expect(e.dayNotes.single.day, '2027-01-15');
    expect(e.infoCards.single.title, 'Parking');

    for (final plain in [EventSummary.fromJson(eventJson()), EventSummary.fromJson(eventJson(extra: {'conferenceGuide': false}))]) {
      expect(plain.conferenceGuide, isFalse);
      expect(plain.groups, isEmpty);
      expect(plain.dayNotes, isEmpty);
      expect(plain.infoCards, isEmpty);
    }
  });

  test('MyTicket groups: fromApi, toJson, fromJson', () {
    final t = MyTicket.fromApi(ticketJson(extra: {
      'groups': [
        {'id': 'g1', 'name': 'VIP', 'nameMy': 'ဗီအိုင်ပီ', 'color': '#fff'},
        {'id': 'g2', 'name': 'Staff'},
      ]
    }));
    expect(t.groups.map((g) => g.id), ['g1', 'g2']);
    final back = MyTicket.fromJson(jsonDecode(jsonEncode(t.toJson())) as Map<String, dynamic>);
    expect(back.groups.map((g) => g.name), ['VIP', 'Staff']);
    expect(back.groups.first.nameMy, 'ဗီအိုင်ပီ');
  });

  test('round-1 saved copy and ticket cache load', () {
    // A ticket JSON saved by an older build has no groups key.
    final oldTicket = MyTicket.fromApi(ticketJson()).toJson()..remove('groups');
    expect(MyTicket.fromJson(oldTicket).groups, isEmpty);
    expect(MyTicket.fromApi(ticketJson()).groups, isEmpty);
    // An event saved by an older build has no conference keys.
    final e = EventSummary.fromJson(eventJson());
    expect(e.conferenceGuide, isFalse);
    expect(e.groups, isEmpty);
    expect(e.schedule, isEmpty);
  });
}
