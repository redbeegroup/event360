import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:event360_core/event360_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'legacy/my_ticket_v2.dart';

/// A guest's ticket body as the server sends it for a place a host sent (`host: { name }`, no price for the table).
Map<String, dynamic> guestTicket({Map<String, dynamic> extra = const {}}) => {
      'id': 't9',
      'status': 'VALID',
      'seatKey': 'T:12:3',
      'seatLabel': 'Ballroom · Table 12 · Seat 3',
      'seatLabelMy': null,
      'isComplimentary': false,
      'canTransfer': false,
      'canCancel': false,
      'ticketType': {'id': 'tt1', 'name': 'Gold table', 'nameMy': null, 'priceMmk': 0},
      'event': {'id': 'e1', 'slug': 'gala', 'title': 'Gala', 'status': 'PUBLISHED', 'startsAt': '2027-01-15T10:30:00.000Z', 'endsAt': '2027-01-15T15:30:00.000Z', 'organization': 'Org'},
      'wholeTable': {'key': 'T:12', 'label': '12', 'labelMy': null, 'places': 10, 'priceMmk': null},
      'qr': 'x.y',
      'host': {'name': 'Daw Mya'},
      ...extra,
    };

Map<String, dynamic> place(String id, String state, {int? n, bool table = true, Map<String, dynamic> extra = const {}}) => {
      'ticketId': id,
      'seatLabel': table ? 'Ballroom · Table 12 · Seat $n' : null,
      'seatLabelMy': null,
      if (table) 'tableKey': 'T:12',
      if (table) 'place': n,
      'ticketType': {'id': 'tt1', 'name': 'Gold table', 'nameMy': 'ရွှေစားပွဲ'},
      'state': state,
      'name': state == 'NOT_SENT' ? null : 'Ko Aung',
      'phone': state == 'NOT_SENT' ? null : '0912•••123',
      'canSend': state == 'NOT_SENT',
      'canTakeBack': state == 'SENT' || state == 'OPENED',
      'canRelease': state == 'SENT',
      'releaseBlock': state == 'ARRIVED' ? 'ALREADY_CHECKED_IN' : null,
      'textsLeft': 1,
      'isComplimentary': false,
      ...extra,
    };

Map<String, dynamic> view() => {
      'event': {'id': 'e1', 'slug': 'gala', 'title': 'Gala', 'titleMy': null, 'startsAt': '2027-01-15T10:30:00.000Z', 'endsAt': '2027-01-15T15:30:00.000Z', 'status': 'PUBLISHED'},
      'places': [
        place('a', 'NOT_SENT', n: 1),
        place('b', 'SENT', n: 2),
        place('c', 'OPENED', n: 3),
        place('d', 'ARRIVED', n: 4),
        place('e', 'GIVEN_AWAY', n: 5),
        place('f', 'SOMETHING_NEW', n: 6),
        place('g', 'NOT_SENT', table: false),
      ],
      'tables': [
        {'key': 'T:12', 'sectionKey': 'T', 'label': '12', 'shape': 'ROUND', 'cx': 660, 'cy': 350, 'w': 48.4, 'h': 48.4, 'rotation': 0, 'places': 10},
      ],
      'textsPerPlace': 1,
      'textsLeftToday': 30,
    };

class _Adapter implements HttpClientAdapter {
  _Adapter(this.answer);
  final (int, String) Function(RequestOptions o) answer;
  final calls = <RequestOptions>[];
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    calls.add(options);
    final (status, body) = answer(options);
    return ResponseBody.fromString(body, status, headers: {Headers.contentTypeHeader: ['application/json']});
  }

  @override
  void close({bool force = false}) {}
}

(Event360Api, _Adapter) client((int, String) Function(RequestOptions o) answer) {
  final ad = _Adapter(answer);
  final api = Event360Api(const AppConfig(app: Event360App.user, apiBaseUrl: 'https://api.example'), MemoryTokenStore(), dio: Dio(BaseOptions(baseUrl: 'https://api.example/v1'))..httpClientAdapter = ad);
  return (api, ad);
}

void main() {
  group('MyTicket host', () {
    test("today's ticket parser reads a hosted ticket", () {
      final body = guestTicket();
      expect(() => LegacyTicketV2.fromApi(body), returnsNormally);
      expect(LegacyTicketV2.fromApi(body).id, 't9');
    });

    test('a ticket with a host knows its host', () {
      final t = MyTicket.fromApi(guestTicket());
      expect(t.hostName, 'Daw Mya');
      expect(t.isHosted, isTrue);
    });

    test('a ticket without a host is not hosted', () {
      final body = guestTicket()..remove('host');
      final t = MyTicket.fromApi(body);
      expect(t.hostName, isNull);
      expect(t.isHosted, isFalse);
      expect(MyTicket.fromApi(guestTicket(extra: {'host': null})).isHosted, isFalse);
    });

    test('the saved copy round trips the host', () {
      final t = MyTicket.fromApi(guestTicket());
      final json = jsonDecode(jsonEncode(t.toJson())) as Map<String, dynamic>;
      expect(json['host'], {'name': 'Daw Mya'});
      final back = MyTicket.fromJson(json);
      expect(back.hostName, 'Daw Mya');
      expect(back.isHosted, isTrue);
      // an older app can read a copy saved with the new key
      expect(() => LegacyTicketV2.fromJson(json), returnsNormally);
    });

    test('a saved copy written before this change loads with no host', () {
      final saved = MyTicket.fromApi(guestTicket()..remove('host')).toJson()..remove('host');
      expect(saved.containsKey('host'), isFalse);
      final legacy = LegacyTicketV2.fromJson(saved);
      final t = MyTicket.fromJson(saved);
      expect(t.hostName, isNull);
      expect(t.id, legacy.id);
      expect(t.seatLabel, legacy.seatLabel);
      expect(t.wholeTable?.key, 'T:12');
    });
  });

  group('PlacesView', () {
    test('reads a server body: every state, the place number, the tables', () {
      final v = PlacesView.fromJson(view());
      expect(v.eventId, 'e1');
      expect(v.eventSlug, 'gala');
      expect(v.eventTitle, 'Gala');
      expect(v.eventTitleMy, isNull);
      expect(v.eventStatus, 'PUBLISHED');
      expect(v.startsAt, DateTime.parse('2027-01-15T10:30:00.000Z'));
      expect(v.endsAt, DateTime.parse('2027-01-15T15:30:00.000Z'));
      expect(v.textsPerPlace, 1);
      expect(v.textsLeftToday, 30);
      expect(v.places.map((p) => p.state), [PlaceState.notSent, PlaceState.sent, PlaceState.opened, PlaceState.arrived, PlaceState.givenAway, PlaceState.sent, PlaceState.notSent]);
      final a = v.places.first;
      expect(a.ticketId, 'a');
      expect(a.place, 1);
      expect(a.tableKey, 'T:12');
      expect(a.seatLabel, 'Ballroom · Table 12 · Seat 1');
      expect(a.ticketTypeName, 'Gold table');
      expect(a.ticketTypeNameMy, 'ရွှေစားပွဲ');
      expect(a.canSend, isTrue);
      expect(a.canTakeBack, isFalse);
      expect(a.name, isNull);
      expect(a.phone, isNull);
      expect(a.textsLeft, 1);
      expect(a.isComplimentary, isFalse);
      final b = v.places[1];
      expect(b.name, 'Ko Aung');
      expect(b.phone, '0912•••123');
      expect(b.canTakeBack, isTrue);
      expect(b.canRelease, isTrue);
      expect(v.places[3].releaseBlock, 'ALREADY_CHECKED_IN');
      final seatless = v.places.last;
      expect(seatless.tableKey, isNull);
      expect(seatless.place, isNull);
      expect(v.tables.single.key, 'T:12');
      expect(v.tables.single.sectionKey, 'T');
      expect(v.tables.single.label, '12');
      expect(v.tables.single.shape, 'ROUND');
      expect(v.tables.single.cx, 660);
      expect(v.tables.single.w, closeTo(48.4, 1e-9));
      expect(v.tables.single.rotation, 0);
      expect(v.tables.single.places, 10);
    });

    test('counts: sent includes opened and arrived; given away is neither sent nor held', () {
      final v = PlacesView.fromJson(view());
      expect(v.total, 6);
      expect(v.sentCount, 4);
    });

    test('the host\'s own checked-in place is not a sent place', () {
      final b = view();
      (b['places'] as List).add(place('h', 'ARRIVED', n: 7, extra: {'phone': null, 'name': null}));
      final v = PlacesView.fromJson(b);
      expect(v.sentCount, 4);
      expect(v.total, 7);
    });

    test('an unknown state is sent', () {
      expect(PlaceItem.fromJson(place('x', 'SOMETHING_NEW', n: 1)).state, PlaceState.sent);
      expect(PlaceItem.fromJson(place('x', 'NOT_SENT', n: 1)..remove('state')).state, PlaceState.sent);
    });

    test('a body with no tables and no counters still reads', () {
      final b = view()
        ..remove('tables')
        ..remove('textsPerPlace')
        ..remove('textsLeftToday');
      final v = PlacesView.fromJson(b);
      expect(v.tables, isEmpty);
      expect(v.textsPerPlace, 0);
      expect(v.textsLeftToday, 0);
    });
  });

  group('PlacesEvent', () {
    test('reads the my-places list', () {
      final e = PlacesEvent.fromJson({
        'eventId': 'e1', 'slug': 'gala', 'title': 'Gala', 'titleMy': null, 'startsAt': '2027-01-15T10:30:00.000Z', 'endsAt': '2027-01-15T15:30:00.000Z',
        'status': 'PUBLISHED', 'coverImageUrl': null, 'places': 10, 'sent': 4,
      });
      expect(e.eventId, 'e1');
      expect(e.slug, 'gala');
      expect(e.title, 'Gala');
      expect(e.coverImageUrl, isNull);
      expect(e.places, 10);
      expect(e.sent, 4);
    });
  });

  group('places client', () {
    test('myPlaces and eventPlaces read the two lists', () async {
      final (api, ad) = client((o) => o.path == '/me/places'
          ? (200, jsonEncode([{'eventId': 'e1', 'slug': 'g', 'title': 'Gala', 'titleMy': null, 'startsAt': '2027-01-15T10:30:00.000Z', 'endsAt': '2027-01-15T15:30:00.000Z', 'status': 'PUBLISHED', 'coverImageUrl': null, 'places': 2, 'sent': 1}]))
          : (200, jsonEncode(view())));
      expect((await api.myPlaces()).single.sent, 1);
      expect((await api.eventPlaces('e1')).places, hasLength(7));
      expect(ad.calls.map((c) => '${c.method} ${c.path}'), ['GET /me/places', 'GET /me/events/e1/places']);
    });

    test('sendPlaces posts the places; alsoText only when true; name only when given', () async {
      final (api, ad) = client((o) => (200, '{"ok":true,"places":2}'));
      final n = await api.sendPlaces('e1', [(ticketId: 'a', phone: '0912345678', name: 'Ko Aung'), (ticketId: 'b', phone: '0912345678', name: null)]);
      expect(n, 2);
      expect(ad.calls.single.method, 'POST');
      expect(ad.calls.single.path, '/me/events/e1/places/send');
      expect(ad.calls.single.data, {
        'places': [
          {'ticketId': 'a', 'phone': '0912345678', 'name': 'Ko Aung'},
          {'ticketId': 'b', 'phone': '0912345678'},
        ],
      });
      await api.sendPlaces('e1', [(ticketId: 'a', phone: '0912345678', name: null)], alsoText: true);
      expect((ad.calls.last.data as Map)['alsoText'], true);
    });

    test('sendPlaces answers 0 when the answer has no count', () async {
      final (api, _) = client((o) => (200, '{"ok":true}'));
      expect(await api.sendPlaces('e1', [(ticketId: 'a', phone: '0912345678', name: null)]), 0);
    });

    test('a garbled answer is an ApiException, not a TypeError', () async {
      final noEvent = view()..remove('event');
      final (api, _) = client((o) => (200, jsonEncode(noEvent)));
      await expectLater(api.eventPlaces('e1'), throwsA(isA<ApiException>().having((e) => e.reasonCode, 'reasonCode', 'BAD_RESPONSE')));
      final badDate = view();
      (badDate['event'] as Map)['startsAt'] = 'not a date';
      final (api2, _) = client((o) => (200, jsonEncode(badDate)));
      await expectLater(api2.eventPlaces('e1'), throwsA(isA<ApiException>().having((e) => e.reasonCode, 'reasonCode', 'BAD_RESPONSE')));
      final (api3, _) = client((o) => (200, '[{"title":"x"}]'));
      await expectLater(api3.myPlaces(), throwsA(isA<ApiException>()));
    });

    test('take back, send to, release, opened', () async {
      final (api, ad) = client((o) => o.path.endsWith('/opened') ? (204, '') : (200, '{"ok":true}'));
      await api.takeBackPlace('e1', 't1');
      await api.sendPlaceTo('e1', 't1', '0912345678');
      await api.sendPlaceTo('e1', 't1', '0912345678', name: 'Ko Aung', alsoText: true);
      await api.releasePlace('e1', 't1');
      await api.ticketOpened('t1');
      expect(ad.calls.map((c) => '${c.method} ${c.path}'), [
        'POST /me/events/e1/places/t1/take-back',
        'POST /me/events/e1/places/t1/send-to',
        'POST /me/events/e1/places/t1/send-to',
        'POST /me/events/e1/places/t1/release',
        'POST /me/tickets/t1/opened',
      ]);
      expect(ad.calls[1].data, {'phone': '0912345678'});
      expect(ad.calls[2].data, {'phone': '0912345678', 'name': 'Ko Aung', 'alsoText': true});
    });

    test('a refusal surfaces its reason code and status', () async {
      final (api, _) = client((o) => (429, '{"message":"Too many places today","reasonCode":"DAILY_PLACES_LIMIT"}'));
      await expectLater(
        api.sendPlaces('e1', [(ticketId: 'a', phone: '0912345678', name: null)], alsoText: true),
        throwsA(isA<ApiException>().having((e) => e.reasonCode, 'reasonCode', 'DAILY_PLACES_LIMIT').having((e) => e.isRateLimited, '429', true)),
      );
      final (api2, _) = client((o) => (409, '{"message":"x","reasonCode":"PLACE_CHANGED"}'));
      await expectLater(api2.takeBackPlace('e1', 't1'), throwsA(isA<ApiException>().having((e) => e.reasonCode, 'reasonCode', 'PLACE_CHANGED')));
    });
  });

  group('door and organizer keys', () {
    Map<String, dynamic> crewTicket({Map<String, dynamic> extra = const {}}) => {
          'id': 't1', 'code': 'ABC', 'status': 'VALID', 'holderName': 'Ko Aung', 'phoneLast4': '1234',
          'ticketType': {'id': 'tt1', 'name': 'Gold table', 'nameMy': null}, ...extra,
        };

    test('a crew ticket with and without the table and host keys', () {
      final plain = CrewTicket.fromJson(crewTicket());
      expect(plain.table, isNull);
      expect(plain.hostName, isNull);
      final t = CrewTicket.fromJson(crewTicket(extra: {
        'table': {'key': 'T:12', 'label': '12', 'labelMy': '၁၂', 'arrived': 3, 'places': 10},
        'hostName': 'Daw Mya',
      }));
      expect(t.table!.key, 'T:12');
      expect(t.table!.label, '12');
      expect(t.table!.labelMy, '၁၂');
      expect(t.table!.arrived, 3);
      expect(t.table!.places, 10);
      expect(t.hostName, 'Daw Mya');
    });

    test('a manifest with table keys round trips; one saved before this change loads', () {
      final j = {
        'eventId': 'e1', 'generatedAt': '2027-01-15T10:30:00.000Z', 'publicKey': 'k',
        'ticketTypes': [{'id': 'tt1', 'name': 'Gold', 'nameMy': null}],
        'tickets': [
          {'id': 't1', 'code': 'A', 'tt': 'tt1', 'v': 1, 'status': 'VALID', 'holderName': 'Ko Aung', 'tableKey': 'T:12'},
          {'id': 't2', 'code': 'B', 'tt': 'tt1', 'v': 1, 'status': 'VALID', 'holderName': 'Ma Su'},
        ],
        'tables': [{'key': 'T:12', 'label': '12', 'labelMy': null, 'places': 10}],
      };
      final m = CrewManifest.fromJson(j);
      expect(m.tickets[0].tableKey, 'T:12');
      expect(m.tickets[1].tableKey, isNull);
      expect(m.tables['T:12']!.label, '12');
      expect(m.tables['T:12']!.places, 10);
      final back = CrewManifest.fromJson(jsonDecode(jsonEncode(m.toJson())) as Map<String, dynamic>);
      expect(back.tickets[0].tableKey, 'T:12');
      expect(back.tables['T:12']!.places, 10);
      expect(back.tables['T:12']!.labelMy, isNull);
      final old = (jsonDecode(jsonEncode(j)) as Map<String, dynamic>)..remove('tables');
      for (final t in old['tickets'] as List) {
        (t as Map).remove('tableKey');
      }
      final loaded = CrewManifest.fromJson(old);
      expect(loaded.tables, isEmpty);
      expect(loaded.tickets.first.tableKey, isNull);
    });

    test('a hosted guest\'s number: maskedPhone (new) or a masked phone (today), and a real phone stays real', () {
      Map<String, dynamic> row(Map<String, dynamic>? holder) => {'id': 'a', 'status': 'VALID', 'createdAt': '2027-01-01T00:00:00.000Z', 'ticketType': {'name': 'Gold'}, if (holder != null) 'holder': holder};
      // the new shape: phone null, the masked number in maskedPhone (it need not hold a bullet)
      final n = Attendee.fromJson(row({'displayName': null, 'phone': null, 'maskedPhone': '0912***123'}));
      expect(n.phoneMasked, isTrue);
      expect(n.phone, '0912***123', reason: 'the number to show');
      expect(n.displayName, '0912***123');
      // maskedPhone wins when both are there
      final both = Attendee.fromJson(row({'phone': '09123456789', 'maskedPhone': '0912•••789'}));
      expect(both.phoneMasked, isTrue);
      expect(both.phone, '0912•••789');
      // today's shape: the masked value is in phone
      final old = Attendee.fromJson(row({'phone': '0912•••123'}));
      expect(old.phoneMasked, isTrue);
      expect(old.phone, '0912•••123');
      // a real number, a null one and no holder
      final real = Attendee.fromJson(row({'phone': '09123456789', 'maskedPhone': null}));
      expect(real.phoneMasked, isFalse);
      expect(real.phone, '09123456789');
      final none = Attendee.fromJson(row({'phone': null, 'maskedPhone': null}));
      expect(none.phoneMasked, isFalse);
      expect(none.phone, isNull);
      expect(Attendee.fromJson(row({'phone': '09123456789', 'maskedPhone': ''})).phoneMasked, isFalse, reason: 'an empty maskedPhone is no masked number');
      expect(Attendee.fromJson(row(null)).phoneMasked, isFalse);
    });

    test('organizer attendee and guest ticket keys, absent means null', () {
      final a = Attendee.fromJson({'id': 'a', 'status': 'VALID', 'createdAt': '2027-01-01T00:00:00.000Z', 'ticketType': {'name': 'Gold'}, 'holder': {'displayName': null, 'phone': '0912•••123'}});
      expect(a.shareName, isNull);
      expect(a.guestOf, isNull);
      expect(a.phoneMasked, isTrue);
      final b = Attendee.fromJson({'id': 'a', 'status': 'VALID', 'createdAt': '2027-01-01T00:00:00.000Z', 'ticketType': {'name': 'Gold'}, 'holder': {'phone': '09123456789'}, 'shareName': 'Ko Aung', 'guestOf': 'Daw Mya'});
      expect(b.shareName, 'Ko Aung');
      expect(b.guestOf, 'Daw Mya');
      expect(b.phoneMasked, isFalse);
      expect(Attendee.fromJson({'id': 'a', 'status': 'VALID', 'createdAt': '2027-01-01T00:00:00.000Z'}).phoneMasked, isFalse);
      final g = GuestTicket.fromJson({'id': 'g', 'status': 'VALID', 'guestName': 'Ko Aung', 'phone': '0912•••123', 'hostName': 'Daw Mya'});
      expect(g.hostName, 'Daw Mya');
      expect(g.phoneMasked, isTrue);
      expect(GuestTicket.fromJson({'id': 'g', 'status': 'VALID'}).hostName, isNull);
    });
  });
}
