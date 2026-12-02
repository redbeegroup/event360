import 'package:dio/dio.dart';
import 'package:event360_core/event360_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'legacy/my_ticket_v1.dart';

Map<String, dynamic> ticket({Map<String, dynamic> extra = const {}, int price = 0}) => {
      'id': 't1',
      'status': 'VALID',
      'seatKey': 'B:12:3',
      'seatLabel': 'Ballroom · Table 12 · Seat 3',
      'seatLabelMy': 'ဘောလ်ရူမ် · စားပွဲ 12 · ခုံ 3',
      'isComplimentary': false,
      'canCancel': false,
      'ticketType': {'id': 'tt-table', 'name': 'Gold table', 'priceMmk': price},
      'event': {
        'id': 'e1',
        'title': 'Gala',
        'startsAt': '2027-01-15T10:30:00.000Z',
        'endsAt': '2027-01-15T15:30:00.000Z',
        'organization': 'Org',
      },
      'qr': 'x.y',
      ...extra,
    };

class _Spy implements HttpClientAdapter {
  final headers = <Map<String, dynamic>>[];
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    headers.add(Map.of(options.headers));
    return ResponseBody.fromString('[]', 200, headers: {Headers.contentTypeHeader: ['application/json']});
  }

  @override
  void close({bool force = false}) {}
}

const wholeTable = {'key': 'B:12', 'label': 'Table 12', 'labelMy': 'စားပွဲ 12', 'places': 10, 'priceMmk': 500000};

void main() {
  test("today's ticket parser reads table and direct-sale tickets", () {
    final bodies = [
      ticket(extra: {'wholeTable': wholeTable}),
      ticket(extra: {'wholeTable': {...wholeTable, 'priceMmk': null}, 'directSale': true}),
      ticket(extra: {'directSale': true}),
    ];
    for (final b in bodies) {
      final old = LegacyTicketV1.fromApi(b);
      expect(old.seatLabel, 'Ballroom · Table 12 · Seat 3');
      expect(old.status, 'VALID');
      // the same body in the current parser
      expect(() => MyTicket.fromApi(b), returnsNormally);
    }
  });

  test('every request says the app understands tables', () async {
    final spy = _Spy();
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example/v1'))..httpClientAdapter = spy;
    final api = Event360Api(const AppConfig(app: Event360App.user, apiBaseUrl: 'https://api.example'), MemoryTokenStore(), dio: dio);
    await api.categories();
    expect(spy.headers.single['X-E360-Caps'], 'tables');
  });

  group('MyTicket', () {
    test('reads the whole table and direct-sale keys', () {
      final t = MyTicket.fromApi(ticket(extra: {'wholeTable': wholeTable}));
      expect(t.wholeTable, isNotNull);
      expect(t.wholeTable!.key, 'B:12');
      expect(t.wholeTable!.label, 'Table 12');
      expect(t.wholeTable!.labelMy, 'စားပွဲ 12');
      expect(t.wholeTable!.places, 10);
      expect(t.wholeTable!.priceMmk, 500000);
      expect(t.directSale, isFalse);
      final d = MyTicket.fromApi(ticket(extra: {'wholeTable': {...wholeTable, 'priceMmk': null}, 'directSale': true}));
      expect(d.directSale, isTrue);
      expect(d.wholeTable!.priceMmk, isNull);
    });

    test('a ticket without the new keys has no whole table and is not a direct sale', () {
      final t = MyTicket.fromApi(ticket());
      expect(t.wholeTable, isNull);
      expect(t.directSale, isFalse);
      final json = t.toJson();
      expect(json.containsKey('wholeTable'), isTrue);
      expect(json['wholeTable'], isNull);
    });

    test('a saved ticket round trips with both, and a saved copy without them loads', () {
      final t = MyTicket.fromApi(ticket(extra: {'wholeTable': wholeTable, 'directSale': true}));
      final back = MyTicket.fromJson(t.toJson());
      expect(back.wholeTable!.key, 'B:12');
      expect(back.wholeTable!.labelMy, 'စားပွဲ 12');
      expect(back.wholeTable!.places, 10);
      expect(back.wholeTable!.priceMmk, 500000);
      expect(back.directSale, isTrue);
      final old = t.toJson()
        ..remove('wholeTable')
        ..remove('directSale');
      final loaded = MyTicket.fromJson(old);
      expect(loaded.wholeTable, isNull);
      expect(loaded.directSale, isFalse);
    });
  });

  group('seat types and ticket types', () {
    test('a seat type with no unit is by the seat', () {
      final t = SeatTypeInfo.fromJson({'id': 'a', 'name': 'Stalls', 'priceMmk': 100, 'color': '#112233'});
      expect(t.unit, 'SEAT');
      expect(t.places, isNull);
      expect(t.isTable, isFalse);
    });

    test('a table seat type carries unit and places', () {
      final t = SeatTypeInfo.fromJson({'id': 'a', 'name': 'Gold', 'priceMmk': 500000, 'color': '#112233', 'unit': 'TABLE', 'places': 10});
      expect(t.unit, 'TABLE');
      expect(t.places, 10);
      expect(t.isTable, isTrue);
    });

    test('seat map types list the table types after the row types', () {
      SeatTypeInfo.fromJson({'id': 'a', 'name': 'x', 'priceMmk': 1, 'color': '#000000'});
      final d = SeatMapData.fromJson({
        'versionId': 'v',
        'layout': <String, dynamic>{},
        'types': [
          {'id': 'row', 'name': 'Stalls', 'priceMmk': 100, 'color': '#111111'},
        ],
        'tableTypes': [
          {'id': 'tbl', 'name': 'Gold', 'priceMmk': 500000, 'color': '#222222', 'unit': 'TABLE', 'places': 10},
        ],
        'seatTypes': '01',
        'status': 'AA',
      });
      expect(d.types.map((t) => t.id), ['row', 'tbl']);
      expect(d.types[1].isTable, isTrue);
    });

    test('seat map without tableTypes is as before', () {
      final d = SeatMapData.fromJson({
        'versionId': 'v',
        'layout': <String, dynamic>{},
        'types': [
          {'id': 'row', 'name': 'Stalls', 'priceMmk': 100, 'color': '#111111'},
        ],
        'seatTypes': '0',
        'status': 'A',
      });
      expect(d.types, hasLength(1));
    });

    Map<String, dynamic> tt(Map<String, dynamic> extra) => {'id': 'x', 'name': 'T', 'priceMmk': 5, 'quota': 3, 'remaining': 3, 'maxPerOrder': 2, ...extra};

    test('ticket type unit defaults to SEAT', () {
      expect(TicketType.fromJson(tt({})).unit, 'SEAT');
      expect(TicketType.fromJson(tt({'unit': 'TABLE'})).unit, 'TABLE');
    });
  });

  group('orders', () {
    Map<String, dynamic> order(List<Map<String, dynamic>> items) => {
          'id': 'o1',
          'status': 'PENDING_PAYMENT',
          'event': {'id': 'e', 'title': 'Gala'},
          'items': items,
          'totalMmk': 1000000,
        };

    test('an order line with tables lists them', () {
      final o = Order.fromJson(order([
        {
          'ticketTypeId': 'tbl',
          'name': 'Gold table',
          'quantity': 2,
          'unitPriceMmk': 500000,
          'unit': 'TABLE',
          'tables': [
            {'key': 'B:12', 'label': 'Table 12', 'labelMy': 'စားပွဲ 12', 'places': 10},
            {'key': 'B:13', 'label': 'Table 13', 'labelMy': null, 'places': 8},
          ],
        },
      ]));
      final l = o.items.single;
      expect(l.unit, 'TABLE');
      expect(l.tables, hasLength(2));
      expect(l.tables[0].key, 'B:12');
      expect(l.tables[1].labelMy, isNull);
      expect(l.tablePlaces, 18);
      expect(l.isTables, isTrue);
    });

    test('an order line carries the names of its places', () {
      final o = Order.fromJson(order([
        {
          'ticketTypeId': 'a',
          'name': 'Stalls',
          'quantity': 2,
          'unitPriceMmk': 5000,
          'seats': [
            {'seatKey': 'A:1:1', 'label': 'Stalls · Row A · Seat 1', 'labelMy': 'x'},
            {'seatKey': 'A:1:2'},
          ],
        },
      ]));
      expect(o.items.single.seats.map((s) => s.label), ['Stalls · Row A · Seat 1', 'A:1:2']);
      expect(o.items.single.seats.first.labelMy, 'x');
    });

    test('a line without the keys is by the seat', () {
      final o = Order.fromJson(order([
        {'ticketTypeId': 'a', 'name': 'General', 'quantity': 2, 'unitPriceMmk': 5000},
      ]));
      expect(o.items.single.unit, 'SEAT');
      expect(o.items.single.tables, isEmpty);
      expect(o.items.single.seats, isEmpty);
      expect(o.items.single.isTables, isFalse);
    });
  });
}
