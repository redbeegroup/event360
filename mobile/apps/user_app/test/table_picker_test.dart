import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:user_app/app/format.dart' show formatClock;
import 'package:user_app/app/providers.dart';
import 'package:user_app/main.dart';
import 'package:user_app/app/push.dart';
import 'package:user_app/app/waitlist_text.dart';
import 'package:user_app/l10n/app_localizations_en.dart';
import 'package:user_app/l10n/app_localizations_my.dart';
import 'package:user_app/screens/checkout_screen.dart' show openPaymentUrlProvider;
import 'package:user_app/screens/seat_picker_screen.dart';
import 'package:user_app/screens/tickets_screen.dart' show orderedTickets;

import 'widget_test.dart' show FakeApi, openedUrls, phoneScreen;

/// A ballroom with three ten-place tables sold whole (Gold table) and a four-place table sold by the seat (Garden seat).
class TableApi extends FakeApi {
  TableApi(super.store);

  static final layoutJson = {
    'width': 260,
    'height': 230,
    'stage': {'x': 40, 'y': 5, 'w': 180, 'h': 24, 'label': 'Stage'},
    'sections': [
      {
        'key': 'T',
        'name': 'Ballroom',
        'nameMy': 'ခန်းမ',
        'kind': 'TABLES',
        'x': 0,
        'y': 40,
        'tables': [
          {'label': '1', 'shape': 'ROUND', 'places': 10, 'x': 50, 'y': 50},
          {'label': '2', 'shape': 'ROUND', 'places': 10, 'x': 150, 'y': 50},
          {'label': '3', 'shape': 'ROUND', 'places': 10, 'x': 100, 'y': 150},
          {'label': '4', 'shape': 'ROUND', 'places': 4, 'x': 205, 'y': 150},
        ],
      },
    ],
  };

  static final goldType = {'id': 'tt-table', 'name': 'Gold table', 'nameMy': 'ရွှေစားပွဲ', 'priceMmk': 500000, 'color': '#f2b632', 'unit': 'TABLE', 'places': 10};
  static final gardenType = {'id': 'tt-garden', 'name': 'Garden seat', 'nameMy': null, 'priceMmk': 20000, 'color': '#3b6fd8'};

  String status = 'A' * 34;
  String? typesNow; // overrides the per-place types (a poll can change them)
  final bestTableCalls = <String>[];
  ApiException? bestError;

  @override
  Future<SeatMapData> seatMap(String eventId) async => SeatMapData.fromJson({
        'versionId': 'v-tables',
        'layout': layoutJson,
        'types': <Object>[],
        'tableTypes': [goldType, gardenType],
        'seatTypes': typesNow ?? '0' * 30 + '1' * 4,
        'status': status,
      });

  @override
  Future<EventSummary> event(String idOrSlug) async {
    if (!idOrSlug.startsWith('tabled')) return super.event(idOrSlug);
    Map<String, dynamic> tt(String id, String name, String? my, int price, int maxPer, {bool table = false, bool seated = true, int left = 4}) => {
          'id': id, 'name': name, 'nameMy': my, 'priceMmk': price, 'quota': 4, 'remaining': left, 'maxPerOrder': maxPer, 'seated': seated, 'color': '#f2b632', if (table) 'unit': 'TABLE',
        };
    final types = switch (idOrSlug) {
      // a table type cheaper than the seats, and standing tickets: the seats-from figure must leave the table out
      'tabled-cheap' => [tt('tt-table', 'Gold table', 'ရွှေစားပွဲ', 10000, 2, table: true), tt('tt-garden', 'Garden seat', null, 20000, 3), tt('tt-stand', 'Standing', null, 8000, 4, seated: false)],
      'tabled-only' => [tt('tt-table', 'Gold table', 'ရွှေစားပွဲ', 500000, 2, table: true), tt('tt-stand', 'Standing', null, 8000, 4, seated: false)],
      // a sold-out table type alone: no waiting list is offered for tables
      'tabled-soldout' => [tt('tt-table', 'Gold table', 'ရွှေစားပွဲ', 500000, 2, table: true, left: 0)],
      // a sold-out table type beside a sold-out standing type: only the standing type can be waited for
      'tabled-soldout-mixed' => [tt('tt-table', 'Gold table', 'ရွှေစားပွဲ', 500000, 2, table: true, left: 0), tt('tt-stand', 'Standing', null, 8000, 4, seated: false, left: 0)],
      _ => [tt('tt-table', 'Gold table', 'ရွှေစားပွဲ', 500000, 2, table: true), tt('tt-garden', 'Garden seat', null, 20000, 3)],
    };
    return EventSummary.fromJson({
      ...FakeApi.eventJson('tabled', free: false),
      'id': idOrSlug,
      'seating': {'seatMapVersionId': 'v-tables', 'venueName': 'Grand Ballroom'},
      'groupDiscounts': groupTiers,
      'ticketTypes': types,
    });
  }

  @override
  Future<List<String>> bestSeats(String eventId, String ticketTypeId, int quantity, {String? waitlistEntryId}) async {
    final e = bestError;
    if (e != null) throw e;
    bestTableCalls.add('$ticketTypeId:$quantity');
    return [for (var t = 1; t <= quantity; t++) for (var n = 1; n <= 10; n++) 'T:$t:$n'];
  }
}

Future<TableApi> pumpTables(WidgetTester tester, {String lang = 'en', String route = '/event/tabled/seats', void Function(TableApi)? setup}) async {
  phoneScreen(tester);
  SharedPreferences.setMockInitialValues({'lang': lang});
  final sp = await SharedPreferences.getInstance();
  final store = MemoryTokenStore();
  await store.save('a', 'r');
  final api = TableApi(store);
  setup?.call(api);
  openedUrls.clear();
  await tester.pumpWidget(ProviderScope(overrides: [
    openPaymentUrlProvider.overrideWithValue((url) async => openedUrls.add(url)),
    pushProvider.overrideWithValue(const NoPush()),
    prefsProvider.overrideWithValue(sp),
    apiProvider.overrideWithValue(api),
  ], child: const UserApp()));
  await tester.pumpAndSettle();
  api.methods = [PaymentMethod(code: 'MOCK', label: 'Mock pay (test)')];
  GoRouter.of(tester.element(find.byType(Scaffold).first)).push(route);
  await tester.pumpAndSettle();
  return api;
}

final layout = SeatLayout.fromJson(TableApi.layoutJson);

/// Where a layout point is on screen right now.
Offset onScreen(WidgetTester tester, Offset p) {
  final rect = tester.getRect(find.byKey(const Key('seatMap')));
  return rect.topLeft + p * (rect.width / 260);
}

Future<void> zoomIn(WidgetTester tester) async {
  expect(find.byKey(const Key('zoomHint')), findsOneWidget);
  await tester.tapAt(onScreen(tester, layout.tables[0].centre));
  await tester.pumpAndSettle();
  expect(find.byKey(const Key('zoomHint')), findsNothing);
}

Future<void> tapPlace(WidgetTester tester, String key) async {
  await tester.tapAt(onScreen(tester, layout.seatByKey(key)!.pos));
  await tester.pump();
}

Future<void> tapTable(WidgetTester tester, int n) async {
  await tester.tapAt(onScreen(tester, layout.tableByKey('T:$n')!.centre));
  await tester.pump();
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('my');
  });

  final types = [SeatTypeInfo.fromJson(TableApi.goldType), SeatTypeInfo.fromJson(TableApi.gardenType)];
  final typeOf = <int?>[for (var i = 0; i < 34; i++) i < 30 ? 0 : 1];

  test('selectionFor: a place of a whole-table type is its table, any other place is itself', () {
    final t1 = layout.tableByKey('T:1')!;
    final inT1 = layout.seatByKey('T:1:7')!.index;
    expect(selectionFor(layout, types, typeOf, inT1), t1.places);
    expect(selectionFor(layout, types, typeOf, inT1), hasLength(10));
    final garden = layout.seatByKey('T:4:2')!.index;
    expect(selectionFor(layout, types, typeOf, garden), [garden]);
    // no type: itself
    expect(selectionFor(layout, types, [for (final _ in typeOf) null], inT1), [inT1]);
  });

  testWidgets('whole table select and unselect', (tester) async {
    await pumpTables(tester);
    expect(find.text('Gold table · 500,000 MMK · per table'), findsOneWidget); // legend
    await zoomIn(tester);
    await tapPlace(tester, 'T:1:3');
    expect(find.byKey(const Key('chip-T:1')), findsOneWidget);
    expect(find.text('Ballroom · Table 1 · 10 places · 500,000 MMK'), findsOneWidget);
    expect(find.byKey(const Key('chip-T:1:3')), findsNothing); // one line, not ten chips
    expect(find.text('1 table · Total'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('seatTotal'))).data, '500,000 MMK');
    await tapPlace(tester, 'T:1:8'); // another place of the same table: unselects the whole table
    expect(find.byKey(const Key('chip-T:1')), findsNothing);
    expect(find.text('Tap a seat to select it'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('tap on the table selects it', (tester) async {
    final api = await pumpTables(tester);
    await zoomIn(tester);
    await tapTable(tester, 2);
    expect(find.text('Ballroom · Table 2 · 10 places · 500,000 MMK'), findsOneWidget);
    await tapTable(tester, 2);
    expect(find.byKey(const Key('chip-T:2')), findsNothing);
    await tapTable(tester, 2);
    await tester.tap(find.byKey(const Key('seatContinue')));
    await tester.pumpAndSettle();
    // the order carries every place of the table, in place order
    expect(api.seatOrders.single, [for (var n = 1; n <= 10; n++) 'T:2:$n']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('by-the-seat table picks one place', (tester) async {
    await pumpTables(tester);
    await zoomIn(tester);
    await tapPlace(tester, 'T:4:2');
    expect(find.byKey(const Key('chip-T:4:2')), findsOneWidget);
    expect(find.text('Ballroom · Table 4 · Seat 2'), findsOneWidget);
    expect(find.text('1 seat · Total'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('seatTotal'))).data, '20,000 MMK');
    await tapTable(tester, 4); // the body of a by-the-seat table does nothing
    expect(find.byKey(const Key('chip-T:4:2')), findsOneWidget);
    expect(find.byKey(const Key('chip-T:4')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('table cap: a third table is refused with the limit', (tester) async {
    await pumpTables(tester);
    await zoomIn(tester);
    await tapTable(tester, 1);
    await tapTable(tester, 2);
    await tapTable(tester, 3);
    expect(find.text('You can choose up to 2 tables'), findsOneWidget);
    expect(find.byKey(const Key('chip-T:3')), findsNothing);
    expect(find.text('2 tables · Total'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('seatTotal'))).data, '1,000,000 MMK');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a table with a taken place cannot be picked', (tester) async {
    await pumpTables(tester, setup: (a) => a.status = 'A' * 29 + 'T' + 'A' * 4);
    await zoomIn(tester);
    await tapTable(tester, 3);
    expect(find.text("That seat isn't available"), findsOneWidget);
    expect(find.byKey(const Key('chip-T:3')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('group discount leaves tables out', (tester) async {
    await pumpTables(tester, setup: (a) => a.groupTiers = [
          {'minQuantity': 2, 'percentBp': 1000},
        ]);
    await zoomIn(tester);
    await tapTable(tester, 1); // ten places, none of them count toward the discount
    expect(find.textContaining('Group discount'), findsNothing);
    expect(tester.widget<Text>(find.byKey(const Key('seatTotal'))).data, '500,000 MMK');
    await tapPlace(tester, 'T:4:1');
    await tapPlace(tester, 'T:4:2');
    // 2 seats × 20,000 = 40,000, 10% off = 4,000; the table's 500,000 is untouched
    expect(find.text('Group discount −4,000 MMK'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('seatTotal'))).data, '536,000 MMK');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Best available for a table type asks for tables', (tester) async {
    final api = await pumpTables(tester);
    await tester.tap(find.byKey(const Key('bestAvailable')));
    await tester.pumpAndSettle();
    expect(find.text('Tables'), findsOneWidget);
    await tester.tap(find.byKey(const Key('best-type-0')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('bestFind')));
    await tester.pumpAndSettle();
    expect(api.bestTableCalls, ['tt-table:2']);
    expect(find.text('Ballroom · Table 1 · 10 places · 500,000 MMK'), findsOneWidget);
    expect(find.text('Ballroom · Table 2 · 10 places · 500,000 MMK'), findsOneWidget);
    expect(find.text('2 tables · Total'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a refusal of part of a table says the table is sold whole', (tester) async {
    await pumpTables(tester, setup: (a) => a.nextOrderError = ApiException(409, 'Tables are sold whole', reasonCode: 'WHOLE_TABLE'));
    await zoomIn(tester);
    await tapTable(tester, 1);
    await tester.tap(find.byKey(const Key('seatContinue')));
    await tester.pumpAndSettle();
    expect(find.text('A table is sold whole. Pick the whole table to continue.'), findsOneWidget);
    expect(find.byKey(const Key('promoResult')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a table someone else took leaves the selection whole', (tester) async {
    final api = await pumpTables(tester);
    await zoomIn(tester);
    await tapTable(tester, 1);
    await tapTable(tester, 2);
    api.status = 'A' * 12 + 'T' + 'A' * 21; // one place of table 2 taken
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chip-T:2')), findsNothing);
    expect(find.byKey(const Key('chip-T:1')), findsOneWidget);
    expect(find.text('Just taken: Ballroom · Table 2. They were removed from your choice. Pick others to continue.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  Map<String, dynamic> tableOrder({String status = 'PENDING_PAYMENT'}) => {
        ...FakeApi.orderJson('ord-1', status, total: 1000000, qty: 2),
        'items': [
          {
            'ticketTypeId': 'tt-table',
            'name': 'Gold table',
            'nameMy': 'ရွှေစားပွဲ',
            'quantity': 2,
            'unitPriceMmk': 500000,
            'unit': 'TABLE',
            'tables': [
              {'key': 'T:1', 'label': 'Ballroom · Table 1', 'labelMy': 'ခန်းမ · စားပွဲ 1', 'places': 10},
              {'key': 'T:2', 'label': 'Ballroom · Table 2', 'labelMy': 'ခန်းမ · စားပွဲ 2', 'places': 10},
            ],
          },
          {'ticketTypeId': 'tt-garden', 'name': 'Garden seat', 'nameMy': null, 'quantity': 2, 'unitPriceMmk': 20000},
        ],
        'totalMmk': 1040000,
      };

  testWidgets('summary shows one line per table type', (tester) async {
    await pumpTables(tester, route: '/checkout/ord-1', setup: (a) => a.orders['ord-1'] = tableOrder());
    expect(find.byKey(const Key('orderLine-tt-table')), findsOneWidget);
    expect(find.text('Gold table · 2 tables · 20 places'), findsOneWidget);
    expect(find.text('Ballroom · Table 1, Ballroom · Table 2'), findsOneWidget);
    expect(find.text('2 × Garden seat'), findsOneWidget); // by the seat lines are as before
    expect(find.text('20 × Gold table'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  Map<String, dynamic> tableTicket({int n = 3, bool directSale = false, int? price = 500000, String id = 'ticket-table-0001', int table = 12}) => {
        'id': id,
        'status': 'VALID',
        'ticketType': {'id': 'tt-table', 'name': 'Gold table', 'nameMy': 'ရွှေစားပွဲ', 'priceMmk': 0},
        'event': {
          'id': 'tabled',
          'title': 'Gala Dinner',
          'titleMy': null,
          'startsAt': '2099-01-15T10:30:00.000Z',
          'endsAt': '2099-01-15T15:30:00.000Z',
          'venue': {'name': 'Grand Ballroom', 'city': 'Yangon'},
          'coverImageUrl': null,
          'organization': 'Yangon Live',
        },
        'qr': 'eyJ0aWQiOiJ0In0.c2ln',
        'seatKey': 'T:$table:$n',
        'seatLabel': 'Ballroom · Table $table · Seat $n',
        'seatLabelMy': 'ခန်းမ · စားပွဲ $table · ခုံ $n',
        'isComplimentary': false,
        'canCancel': false,
        'canTransfer': false,
        'wholeTable': {'key': 'T:$table', 'label': 'Ballroom · Table $table', 'labelMy': 'ခန်းမ · စားပွဲ $table', 'places': 10, 'priceMmk': price},
        if (directSale) 'directSale': true,
      };

  testWidgets('ticket shows table and seat, whole table price; direct sale no price', (tester) async {
    await pumpTables(tester, route: '/tickets', setup: (a) => a.extraTickets = [
          tableTicket(),
          tableTicket(n: 4, directSale: true, price: null, id: 'ticket-table-0002', table: 13),
        ]);
    // the list
    expect(find.text('Ballroom · Table 12 · Seat 3'), findsOneWidget);
    expect(find.byKey(const Key('wholeTable-ticket-table-0001')), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('wholeTable-ticket-table-0001'))).data, 'Whole table · 500,000 MMK');
    expect(tester.widget<Text>(find.byKey(const Key('wholeTable-ticket-table-0002'))).data, 'Whole table');
    // the ticket
    await tester.tap(find.byKey(const Key('ticketRow-ticket-table-0001')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('ticketSeat'))).data, 'Ballroom · Table 12 · Seat 3');
    expect(tester.widget<Text>(find.byKey(const Key('ticketWholeTable'))).data, 'Whole table · 500,000 MMK');
    GoRouter.of(tester.element(find.byType(Scaffold).first)).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ticketRow-ticket-table-0002')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('ticketSeat'))).data, 'Ballroom · Table 13 · Seat 4');
    expect(tester.widget<Text>(find.byKey(const Key('ticketWholeTable'))).data, 'Whole table');
    expect(find.textContaining('MMK'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('ticket in Myanmar reads the table from its label', (tester) async {
    await pumpTables(tester, lang: 'my', route: '/ticket/ticket-table-0001', setup: (a) => a.extraTickets = [tableTicket()]);
    expect(tester.widget<Text>(find.byKey(const Key('ticketSeat'))).data, 'ခန်းမ · စားပွဲ 12 · ခုံ 3');
    expect(tester.widget<Text>(find.byKey(const Key('ticketWholeTable'))).data, 'စားပွဲတစ်လုံးလုံး · ၅၀၀,၀၀၀ ကျပ်');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('section name in the chip in Myanmar', (tester) async {
    await pumpTables(tester, lang: 'my');
    await zoomIn(tester);
    await tapTable(tester, 1);
    expect(find.text('ခန်းမ · စားပွဲ 1 · ခုံ 10 ခု · ၅၀၀,၀၀၀ ကျပ်'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a lone place whose type became TABLE expands to its whole table', (tester) async {
    final api = await pumpTables(tester);
    await zoomIn(tester);
    await tapPlace(tester, 'T:4:2');
    expect(find.byKey(const Key('chip-T:4:2')), findsOneWidget);
    api.typesNow = '0' * 34; // table 4 is now sold whole
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chip-T:4:2')), findsNothing);
    expect(find.text('Ballroom · Table 4 · 4 places · 500,000 MMK'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('seatTotal'))).data, '500,000 MMK');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a lone place whose table became whole but is not all free is dropped', (tester) async {
    final api = await pumpTables(tester);
    await zoomIn(tester);
    await tapPlace(tester, 'T:4:2');
    api.typesNow = '0' * 34;
    api.status = 'A' * 33 + 'T';
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chip-T:4')), findsNothing);
    expect(find.byKey(const Key('chip-T:4:2')), findsNothing);
    expect(find.text('Tap a seat to select it'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('after WHOLE_TABLE the map is reloaded and the selection healed, then the message shows', (tester) async {
    final api = await pumpTables(tester);
    await zoomIn(tester);
    await tapPlace(tester, 'T:4:2');
    api.typesNow = '0' * 34; // the server already sells table 4 whole; our map is out of date until the reload
    api.nextOrderError = ApiException(409, 'Tables are sold whole', reasonCode: 'WHOLE_TABLE');
    await tester.tap(find.byKey(const Key('seatContinue')));
    await tester.pumpAndSettle();
    expect(find.text('A table is sold whole. Pick the whole table to continue.'), findsOneWidget);
    expect(find.byKey(const Key('chip-T:4')), findsOneWidget);
    expect(find.byKey(const Key('chip-T:4:2')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('event page prices a table type per table and the seats-from figure leaves tables out', (tester) async {
    await pumpTables(tester, route: '/event/tabled-cheap');
    expect(find.text('500,000 MMK per table'), findsNothing);
    expect(find.text('10,000 MMK per table'), findsOneWidget);
    expect(find.text('20,000 MMK'), findsOneWidget);
    await tester.tap(find.byKey(const Key('getTickets')));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const Key('kindSeats')), matching: find.text('From 20,000 MMK')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('event page with only tables on the map says tables from', (tester) async {
    await pumpTables(tester, route: '/event/tabled-only');
    await tester.tap(find.byKey(const Key('getTickets')));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const Key('kindSeats')), matching: find.text('Tables from 500,000 MMK')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a sold-out table type is plain Sold out: no waitlist in the bar or under the type', (tester) async {
    await pumpTables(tester, route: '/event/tabled-soldout');
    expect(find.byKey(const Key('joinWaitlistBar')), findsNothing);
    expect(find.text('Join waitlist'), findsNothing);
    expect(find.text('Sold out'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a sold-out table type is plain Sold out in Myanmar too', (tester) async {
    await pumpTables(tester, lang: 'my', route: '/event/tabled-soldout');
    expect(find.byKey(const Key('joinWaitlistBar')), findsNothing);
    expect(find.text('စောင့်ဆိုင်းစာရင်း ဝင်ရန်'), findsNothing);
    expect(find.text('ကုန်သွားပါပြီ'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('beside a sold-out table type, a sold-out standing type still has its waitlist', (tester) async {
    await pumpTables(tester, route: '/event/tabled-soldout-mixed');
    expect(find.byKey(const Key('joinWaitlistBar')), findsOneWidget);
    expect(find.byKey(const Key('joinWaitlist-tt-stand')), findsOneWidget);
    expect(find.byKey(const Key('joinWaitlist-tt-table')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  test('the waitlist error for a table type reads in both languages', () {
    final e = ApiException(409, 'No waiting list for tables', reasonCode: 'NO_WAITLIST_FOR_TABLES');
    expect(waitlistErrorText(L10nEn(), e), 'Waiting lists are not offered for tables');
    expect(waitlistErrorText(L10nMy(), e), 'စားပွဲများအတွက် စောင့်ဆိုင်းစာရင်း မရှိပါ');
  });

  testWidgets('Best available prices a table type per table and counts its stock in tables', (tester) async {
    await pumpTables(tester);
    await tester.tap(find.byKey(const Key('bestAvailable')));
    await tester.pumpAndSettle();
    expect(find.text('500,000 MMK per table'), findsOneWidget);
    expect(find.text('3 tables left'), findsOneWidget);
    expect(find.text('20,000 MMK'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Best available in Myanmar reads per table and tables left', (tester) async {
    await pumpTables(tester, lang: 'my');
    await tester.tap(find.byKey(const Key('bestAvailable')));
    await tester.pumpAndSettle();
    expect(find.text('စားပွဲတစ်လုံးလျှင် ၅၀၀,၀၀၀ ကျပ်'), findsOneWidget);
    expect(find.text('စားပွဲ ၃ လုံး ကျန်'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the per-person table limit refusal reads in our own text, with the limit', (tester) async {
    await pumpTables(tester, setup: (a) => a.nextOrderError = ApiException(409, 'You can buy up to 3 tables', reasonCode: 'TABLE_LIMIT', details: {'limit': 3}));
    await zoomIn(tester);
    await tapTable(tester, 1);
    await tester.tap(find.byKey(const Key('seatContinue')));
    await tester.pumpAndSettle();
    expect(find.text('You can buy up to 3 tables for this event'), findsOneWidget);
    expect(find.text('You can buy up to 3 tables'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the table limit refusal in Myanmar', (tester) async {
    await pumpTables(tester, lang: 'my', setup: (a) => a.nextOrderError = ApiException(409, 'You can buy up to 3 tables', reasonCode: 'TABLE_LIMIT', details: {'limit': 3}));
    await zoomIn(tester);
    await tapTable(tester, 1);
    await tester.tap(find.byKey(const Key('seatContinue')));
    await tester.pumpAndSettle();
    expect(find.text('ဤပွဲအတွက် စားပွဲ ၃ လုံးအထိ ဝယ်နိုင်ပါသည်'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('event page in Myanmar prices a table type per table', (tester) async {
    await pumpTables(tester, lang: 'my', route: '/event/tabled-only');
    expect(find.text('စားပွဲတစ်လုံးလျှင် ၅၀၀,၀၀၀ ကျပ်'), findsOneWidget);
    await tester.tap(find.byKey(const Key('getTickets')));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const Key('kindSeats')), matching: find.text('စားပွဲ ၅၀၀,၀၀၀ ကျပ် မှ')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('checkout line without the table list shows the tables, not 0 places', (tester) async {
    await pumpTables(tester, route: '/checkout/ord-1', setup: (a) {
      final o = tableOrder();
      (o['items'] as List<Map<String, dynamic>>)[0].remove('tables');
      a.orders['ord-1'] = o;
    });
    expect(find.text('Gold table · 2 tables'), findsOneWidget);
    expect(find.textContaining('0 places'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  // ───── Large-text sweep: 390x844, text scale 2.0, EN and MY ─────

  Future<void> scrollThrough(WidgetTester tester) async {
    final count = find.byType(Scrollable).evaluate().length;
    for (var i = 0; i < count; i++) {
      if (i >= find.byType(Scrollable).evaluate().length) break;
      final f = find.byType(Scrollable).at(i);
      final horizontal = tester.state<ScrollableState>(f).axisDirection == AxisDirection.right;
      for (var k = 0; k < 6; k++) {
        await tester.drag(f, horizontal ? const Offset(-250, 0) : const Offset(0, -350), warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 100));
      }
    }
    await tester.pump(const Duration(milliseconds: 300));
  }

  final sweep = <String, ({String route, void Function(TableApi)? setup, Future<void> Function(WidgetTester)? then})>{
    'seat picker with a table selected': (route: '/event/tabled/seats', setup: null, then: (t) async {
      await zoomIn(t);
      await tapTable(t, 1);
      await tapTable(t, 2);
      await tapPlace(t, 'T:4:1');
      expect(find.byKey(const Key('chip-T:2')), findsOneWidget);
    }),
    'seat picker, best available for tables': (route: '/event/tabled/seats', setup: null, then: (t) async {
      await t.tap(find.byKey(const Key('bestAvailable')));
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const Key('best-type-0')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('best-type-0')));
      await t.pumpAndSettle();
    }),
    'event page, sold-out tables only': (route: '/event/tabled-soldout', setup: null, then: null),
    'event page with table types': (route: '/event/tabled-cheap', setup: null, then: null),
    'event page, kind sheet with tables only': (route: '/event/tabled-only', setup: null, then: (t) async {
      await t.tap(find.byKey(const Key('getTickets')));
      await t.pumpAndSettle();
    }),
    'checkout with a table line': (route: '/checkout/ord-1', setup: (a) => a.orders['ord-1'] = tableOrder(), then: null),
    'tickets list with whole-table tickets': (route: '/tickets', setup: (a) => a.extraTickets = [tableTicket(), tableTicket(n: 4, directSale: true, price: null, id: 'ticket-table-0002')], then: null),
    'ticket of a whole table': (route: '/ticket/ticket-table-0001', setup: (a) => a.extraTickets = [tableTicket()], then: null),
    'ticket of a direct sale': (route: '/ticket/ticket-table-0002', setup: (a) => a.extraTickets = [tableTicket(n: 4, directSale: true, price: null, id: 'ticket-table-0002')], then: null),
  };

  for (final lang in ['en', 'my']) {
    for (final entry in sweep.entries) {
      testWidgets('large text: ${entry.key} has no overflow at 390x844, scale 2.0, $lang', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final errors = <String>[];
        final previous = FlutterError.onError;
        try {
          await pumpTables(tester, lang: lang, route: '/', setup: entry.value.setup);
          tester.view.physicalSize = const Size(390 * 3, 844 * 3);
          FlutterError.onError = (d) => errors.add(d.toDiagnosticsNode().toStringDeep().split('\n').where((l) => l.contains('overflowed') || l.contains('/lib/') || l.contains('package:event360') || l.contains('package:user_app')).take(6).join(' / '));
          final router = GoRouter.of(tester.element(find.byType(Scaffold).first));
          if (entry.value.route == '/tickets') {
            router.go(entry.value.route);
          } else {
            router.push(entry.value.route);
          }
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 600));
          await tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5)).catchError((_) => 0);
          expect(errors, isEmpty, reason: 'opened');
          if (entry.value.then != null) {
            await entry.value.then!(tester);
            expect(errors, isEmpty, reason: 'after action');
          }
          await scrollThrough(tester);
          expect(errors, isEmpty, reason: 'scrolled');
        } finally {
          FlutterError.onError = previous;
        }
        await tester.pumpWidget(const SizedBox());
      });
    }
  }

  test('the picker summary counts in proper English', () {
    final t = L10nEn();
    expect(t.seatsChosen(1), '1 seat');
    expect(t.seatsChosen(2), '2 seats');
    expect(t.tablesChosen(1), '1 table');
    expect(t.tablesChosen(2), '2 tables');
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('three chips are not cut off by Add promo code at text scale $scale', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpTables(tester);
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      await tester.pumpAndSettle();
      await zoomIn(tester);
      await tapTable(tester, 1);
      await tapTable(tester, 2);
      await tapPlace(tester, 'T:4:1');
      await tester.pumpAndSettle();
      final tray = tester.getRect(find.byKey(const Key('selectionChips')));
      final promo = find.byKey(const Key('addPromo'));
      if (scale == 1.0) {
        expect(tester.getRect(promo).top, greaterThanOrEqualTo(tray.bottom), reason: 'the promo button is below the chips');
        for (final k in ['chip-T:1', 'chip-T:2', 'chip-T:4:1']) {
          final r = tester.getRect(find.byKey(Key(k)));
          expect(r.bottom, lessThanOrEqualTo(tray.bottom + 0.5), reason: '$k is whole inside the chip area');
          expect(r.top, greaterThanOrEqualTo(tray.top - 0.5));
        }
      } else {
        // Large text: the part above the buttons scrolls, the chips are never under the promo button
        await tester.ensureVisible(find.byKey(const Key('chip-T:4:1')));
        await tester.pumpAndSettle();
        final r = tester.getRect(find.byKey(const Key('chip-T:4:1')));
        expect(r.overlaps(tester.getRect(promo)), isFalse);
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('the zoom hint sits at the bottom of the map, clear of the section names, and goes once zoomed in', (tester) async {
    await pumpTables(tester);
    final map = tester.getRect(find.byKey(const Key('seatMap')));
    final mapBox = tester.getRect(find.byType(SeatMapView));
    final hint = tester.getRect(find.byKey(const Key('zoomHint')));
    expect(hint.top, greaterThan(mapBox.center.dy), reason: 'in the lower half, not over the section names along the top');
    expect(hint.bottom, lessThanOrEqualTo(mapBox.bottom));
    expect(map.isEmpty, isFalse);
    await zoomIn(tester);
    expect(find.byKey(const Key('zoomHint')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('checkout names the places of by-the-seat lines, a few then +N more', (tester) async {
    await pumpTables(tester, route: '/checkout/ord-1', setup: (a) {
      final o = tableOrder();
      (o['items'] as List<Map<String, dynamic>>)[1]['seats'] = [
        for (var n = 1; n <= 6; n++) {'seatKey': 'T:4:$n', 'label': 'Ballroom · Table 4 · Seat $n', 'labelMy': 'ခန်းမ · စားပွဲ 4 · ခုံ $n'},
      ];
      (o['items'] as List<Map<String, dynamic>>)[1]['quantity'] = 6;
      a.orders['ord-1'] = o;
    });
    expect(find.byKey(const Key('orderSeats-tt-garden')), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('orderSeats-tt-garden'))).data,
        'Ballroom · Table 4 · Seat 1, Ballroom · Table 4 · Seat 2, Ballroom · Table 4 · Seat 3, Ballroom · Table 4 · Seat 4, +2 more');
    expect(find.byKey(const Key('orderSeats-tt-table')), findsNothing, reason: 'whole tables are named as tables');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('checkout names the one place of a single seat', (tester) async {
    await pumpTables(tester, route: '/checkout/ord-1', setup: (a) {
      final o = tableOrder();
      (o['items'] as List<Map<String, dynamic>>)[1]['seats'] = [
        {'seatKey': 'T:4:2', 'label': 'Ballroom · Table 4 · Seat 2'},
      ];
      a.orders['ord-1'] = o;
    });
    expect(tester.widget<Text>(find.byKey(const Key('orderSeats-tt-garden'))).data, 'Ballroom · Table 4 · Seat 2');
    await tester.pumpWidget(const SizedBox());
  });

  test('orderedTickets: a table by table then place number, other tickets keep their place', () {
    MyTicket tk(int n, {int table = 12}) => MyTicket.fromApi(tableTicket(n: n, id: 'k$table-$n', table: table));
    final plain = MyTicket.fromApi({...tableTicket(id: 'plain')..remove('wholeTable'), 'seatKey': null, 'seatLabel': null});
    final out = orderedTickets([plain, tk(10), tk(2, table: 13), tk(1), tk(3, table: 2), tk(2)]);
    expect(out.map((x) => x.ticket.id), ['plain', 'k2-3', 'k12-1', 'k12-2', 'k12-10', 'k13-2']);
    expect(out.map((x) => x.startsTable), [false, true, true, false, false, true]);
    // The saved copy is the same tickets written and read back: same order
    final saved = [for (final x in [tk(10), tk(2), tk(1)]) MyTicket.fromJson(x.toJson())];
    expect(orderedTickets(saved).map((x) => x.ticket.id), ['k12-1', 'k12-2', 'k12-10']);
  });

  testWidgets('tickets list: places of a table in natural order, its Whole table line once above them', (tester) async {
    await pumpTables(tester, route: '/tickets', setup: (a) => a.extraTickets = [for (var n = 10; n >= 1; n--) tableTicket(n: n, id: 'tk-$n')]);
    expect(find.textContaining('Whole table'), findsOneWidget);
    expect(find.byKey(const Key('wholeTable-tk-1')), findsOneWidget, reason: 'above the first place');
    final header = tester.getTopLeft(find.byKey(const Key('wholeTable-tk-1'))).dy;
    final ys = [for (var n = 1; n <= 10; n++) tester.getTopLeft(find.byKey(Key('ticketRow-tk-$n'))).dy];
    expect(ys.first, greaterThan(header));
    for (var i = 1; i < ys.length; i++) {
      expect(ys[i], greaterThan(ys[i - 1]), reason: 'place ${i + 1} comes after place $i');
    }
    await tester.pumpWidget(const SizedBox());
  });

  test('clock text follows the language digits', () {
    expect(formatClock(596, 'en'), '9:56');
    expect(formatClock(596, 'my'), '၉:၅၆');
    expect(formatClock(596, 'en', padMinutes: true), '09:56');
    expect(formatClock(596, 'my', padMinutes: true), '၀၉:၅၆');
    expect(formatClock(-5, 'en'), '0:00');
  });

  testWidgets('the checkout hold timer is in Myanmar digits in Myanmar', (tester) async {
    await pumpTables(tester, lang: 'my', route: '/checkout/ord-1', setup: (a) => a.orders['ord-1'] = tableOrder());
    final text = tester.widget<Text>(find.byKey(const Key('countdown'))).data!;
    expect(RegExp('[0-9]').hasMatch(text), isFalse, reason: text);
    expect(RegExp('[၀-၉]').hasMatch(text), isTrue, reason: text);
    await tester.pumpWidget(const SizedBox());
  });
}
