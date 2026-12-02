import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:organizer_app/app/errors.dart';
import 'package:organizer_app/app/format.dart';
import 'package:organizer_app/app/providers.dart';
import 'package:organizer_app/app/push.dart';
import 'package:organizer_app/app/retry.dart';
import 'package:organizer_app/l10n/app_localizations.dart';
import 'package:organizer_app/main.dart';
import 'package:organizer_app/screens/event/direct_sale_sheet.dart' show rateText;
import 'package:organizer_app/screens/event/direct_sales_view.dart' show compactSeatLines;
import 'package:organizer_app/screens/event/seats_tab.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'widget_test.dart' hide main;

/// Section A: one row of 3 seats (type t1). Section B: two round tables of 4; T1 is sold whole (type tt), T2 by the seat (t1).
Map<String, dynamic> tablesLayout() => {
      'width': 200,
      'height': 140,
      'sections': [
        {
          'key': 'A',
          'name': 'Stalls',
          'kind': 'SEATED',
          'x': 30,
          'y': 20,
          'rows': [
            {'label': '1', 'seats': [for (var n = 1; n <= 3; n++) {'n': n}]},
          ],
        },
        {
          'key': 'B',
          'name': 'Ballroom',
          'kind': 'TABLES',
          'x': 0,
          'y': 0,
          'tables': [
            {'label': 'T1', 'shape': 'ROUND', 'places': 4, 'x': 60, 'y': 90},
            {'label': 'T2', 'shape': 'ROUND', 'places': 4, 'x': 140, 'y': 90},
          ],
        },
      ],
    };

Map<String, dynamic> saleJson(String id, {String status = 'CONFIRMED', String? outcome, String name = 'Ko Aung Trading', int fee = 15000}) => {
      'orderId': id,
      'status': status,
      'buyer': {'name': name, 'phone': '0979•••123'},
      'seats': [
        for (var n = 1; n <= 4; n++) {'seatKey': 'B:T1:$n', 'label': 'Ballroom · Table T1 · Seat $n', 'labelMy': 'ဘောလ်ရူမ် · စားပွဲ T1 · ခုံ $n'},
      ],
      'places': 4,
      'tables': 1,
      'amountMmk': 450000,
      'amountTyped': true,
      'method': 'BANK_TRANSFER',
      'note': 'INV-7',
      'listedPriceMmk': 500000,
      'feeBp': 300,
      'feeMmk': fee,
      'recordedBy': {'id': 'u1', 'name': 'Daw Mya'},
      'createdAt': '2026-12-02T04:00:00.000Z',
      'cancelledAt': status == 'CANCELLED' ? '2026-12-03T04:00:00.000Z' : null,
      'cancelOutcome': outcome,
    };

class TableApi extends FakeApi {
  TableApi(super.store);

  final status = <String, String>{};
  List<Map<String, dynamic>> directRows = [saleJsonStatic];
  static final saleJsonStatic = saleJson('ord1');
  int currentFee = 15000;
  Object? cancelError, revokeError;
  List<Map<String, dynamic>> guestList = [];
  Map<String, dynamic>? dashboardJson;

  String _t(String key) => key.startsWith('B:T1') ? 'tt' : 't1';

  @override
  Future<OrgSeating> orgSeating(String orgId, String eventId) async {
    final keys = ['A:1:1', 'A:1:2', 'A:1:3', for (final t in ['T1', 'T2']) for (var n = 1; n <= 4; n++) 'B:$t:$n'];
    return OrgSeating.fromJson({
      'layout': tablesLayout(),
      'seats': [for (final k in keys) {'seatKey': k, 'status': status[k] ?? 'AVAILABLE', 'ticketTypeId': _t(k), 'holdLabel': null}],
      'colors': {'t1': '#2f6fed', 'tt': '#c0392b'},
      'counts': {
        't1': {'available': 7, 'held': 0, 'offered': 0, 'guest': 0, 'sold': 0, 'comp': 0},
        'tt': {'available': 4, 'held': 0, 'offered': 0, 'guest': 0, 'sold': 0, 'comp': 0, 'tables': {'available': 1, 'held': 0, 'guest': 0, 'sold': 0, 'comp': 0, 'total': 1}},
      },
    });
  }

  @override
  Future<List<GuestTicket>> guestTickets(String orgId, String eventId) async => guestList.map(GuestTicket.fromJson).toList();

  @override
  Future<void> revokeGuestTicket(String orgId, String eventId, String ticketId, {bool wholeTable = false}) async {
    calls.add('revoke:$ticketId:whole=$wholeTable');
    if (revokeError != null) throw revokeError!;
  }

  DirectSalePreview _preview(List<String> seats) {
    final tables = seats.any((s) => s.startsWith('B:T1')) ? 1 : 0;
    return DirectSalePreview(places: seats.length, tables: tables, listedPriceMmk: 500000, feeBp: 300, feeMmk: currentFee);
  }

  @override
  Future<DirectSalePreview> previewDirectSale(String orgId, String eventId,
      {required List<String> seats, required String phone, required String buyerName, required int amountMmk, required String method, String? note}) async {
    calls.add('preview:${seats.join(',')}:$phone:$buyerName:$amountMmk:$method');
    return _preview(seats);
  }

  @override
  Future<DirectSale> recordDirectSale(String orgId, String eventId,
      {required List<String> seats, required String phone, required String buyerName, required int amountMmk, required String method, String? note, required int expectedFeeMmk}) async {
    calls.add('record:${seats.join(',')}:$phone:$buyerName:$amountMmk:$method:${note ?? ''}:expected=$expectedFeeMmk');
    if (expectedFeeMmk != currentFee) throw FeeChanged('The fee changed', _preview(seats));
    for (final s in seats) {
      status[s] = 'SOLD';
    }
    directRows = [saleJson('ord2', name: buyerName, fee: currentFee), ...directRows];
    return DirectSale.fromJson(directRows.first);
  }

  int directSalesLoads = 0;

  @override
  Future<List<DirectSale>> directSales(String orgId, String eventId) async {
    directSalesLoads++;
    return directRows.map(DirectSale.fromJson).toList();
  }

  @override
  Future<DirectSale> cancelDirectSale(String orgId, String eventId, String orderId, String outcome) async {
    calls.add('cancel:$orderId:$outcome');
    if (cancelError != null) throw cancelError!;
    final i = directRows.indexWhere((s) => s['orderId'] == orderId);
    directRows[i] = saleJson(orderId, status: 'CANCELLED', outcome: outcome);
    for (var n = 1; n <= 4; n++) {
      status.remove('B:T1:$n');
    }
    return DirectSale.fromJson(directRows[i]);
  }

  @override
  Future<EventDashboard> eventDashboard(String orgId, String eventId) async => dashboardJson == null ? super.eventDashboard(orgId, eventId) : EventDashboard.fromJson(dashboardJson!);
}

Future<TableApi> pump(WidgetTester tester, {String role = 'ORG_OWNER', String lang = 'en', Size size = const Size(1236, 2745), bool eventOpen = false, void Function(TableApi)? setup}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({'org_lang': lang});
  final sp = await SharedPreferences.getInstance();
  final store = MemoryTokenStore();
  await store.save('a', 'r');
  final api = TableApi(store)
    ..role = role
    ..eventOpen = eventOpen;
  setup?.call(api);
  await tester.pumpWidget(ProviderScope(retry: appRetry, overrides: [
    prefsProvider.overrideWithValue(sp),
    apiProvider.overrideWithValue(api),
    pushProvider.overrideWithValue(const NoPush()),
  ], child: const OrganizerApp()));
  await tester.pumpAndSettle();
  return api;
}

Future<void> openEventTab(WidgetTester t, String tab) async {
  await t.tap(find.text('Inya Lake Live o1'));
  await t.pumpAndSettle();
  await t.ensureVisible(find.byKey(Key(tab)));
  await t.pumpAndSettle();
  await t.tap(find.byKey(Key(tab)));
  await t.pumpAndSettle();
}

Future<TableApi> openSeats(WidgetTester t, {String role = 'ORG_OWNER', String lang = 'en', Size size = const Size(1236, 2745), bool eventOpen = false, void Function(TableApi)? setup}) async {
  final api = await pump(t, role: role, lang: lang, size: size, eventOpen: eventOpen, setup: setup);
  await openEventTab(t, 'tabSeats');
  return api;
}

Finder key(String k) => find.byKey(Key(k));

({SeatLayout layout, Offset Function(Offset) toScreen, double scale}) _map(WidgetTester t) {
  final layout = SeatLayout.fromJson(tablesLayout());
  final map = key('seatMap');
  final tl = t.getTopLeft(map);
  final scale = (t.getBottomRight(map).dx - tl.dx) / 200;
  return (layout: layout, toScreen: (p) => tl + p * scale, scale: scale);
}

/// Taps a place where it is drawn (zooming in first when the map is zoomed out, as a user would).
Future<void> tapPlace(WidgetTester t, String seatKey) async {
  for (var attempt = 0; attempt < 2; attempt++) {
    final m = _map(t);
    await t.tapAt(m.toScreen(m.layout.seatByKey(seatKey)!.pos));
    await t.pumpAndSettle();
    if (m.scale >= kSeatTapScale) return;
  }
}

Future<void> tapTableBody(WidgetTester t, String tableKey) async {
  for (var attempt = 0; attempt < 2; attempt++) {
    final m = _map(t);
    await t.tapAt(m.toScreen(m.layout.tableByKey(tableKey)!.centre));
    await t.pumpAndSettle();
    if (m.scale >= kSeatTapScale) return;
  }
}

int gold(WidgetTester tester, {Finder? within}) => tester
    .widgetList<FilledButton>(within == null ? find.byType(FilledButton) : find.descendant(of: within, matching: find.byType(FilledButton)))
    .where((b) => b.style?.backgroundColor?.resolve({}) == E360Colors.gold)
    .length;

Future<void> openDirectView(WidgetTester t) async {
  await t.tap(key('seatsViewDirect'));
  await t.pumpAndSettle();
}

/// Scrolls the sheet to a control and taps it (at large text the sheet is taller than the screen).
Future<void> tapVisible(WidgetTester t, String k) async {
  await t.ensureVisible(key(k));
  await t.pumpAndSettle();
  await t.tap(key(k));
  await t.pumpAndSettle();
}

Future<void> fillSale(WidgetTester t) async {
  await t.enterText(key('dsPhone'), '09 979 123 456');
  await t.enterText(key('dsName'), 'Ko Aung Trading');
  await t.enterText(key('dsAmount'), '450,000');
  await tapVisible(t, 'dsMethod-CASH');
  await t.enterText(key('dsNote'), 'INV-7');
  await t.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('my');
  });

  testWidgets('whole table selected as one', (tester) async {
    await openSeats(tester);
    await tapPlace(tester, 'B:T1:2');
    expect(find.text('1 table · 4 places selected'), findsOneWidget);
    await tapPlace(tester, 'B:T1:3');
    expect(key('selectionBar'), findsNothing, reason: 'a second tap on any place of the table unselects all of it');
    await tapTableBody(tester, 'B:T1');
    expect(find.text('1 table · 4 places selected'), findsOneWidget, reason: 'the body of a whole-only table selects it too');
    await tester.tap(key('seatsClear'));
    await tester.pumpAndSettle();
    // A by-the-seat table and row seats go one at a time; the body of a by-the-seat table selects nothing
    await tapPlace(tester, 'B:T2:1');
    expect(find.text('1 seat selected'), findsOneWidget);
    await tapPlace(tester, 'A:1:1');
    expect(find.text('2 seats selected'), findsOneWidget);
    await tester.tap(key('seatsClear'));
    await tester.pumpAndSettle();
    await tapTableBody(tester, 'B:T2');
    expect(key('selectionBar'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('record a direct sale shows the fee first', (tester) async {
    final api = await openSeats(tester);
    await tapPlace(tester, 'B:T1:1');
    expect(gold(tester), 1, reason: 'the bar has one gold button');
    await tester.tap(key('seatsDirectSale'));
    await tester.pumpAndSettle();
    expect(gold(tester, within: key('directSaleSheet')), 0, reason: 'the form step has no gold button');
    await tester.tap(key('dsCheck'));
    await tester.pumpAndSettle();
    expect(find.text('Required'), findsNWidgets(3));
    expect(api.calls.where((c) => c.startsWith('preview')), isEmpty);
    await fillSale(tester);
    await tester.tap(key('dsCheck'));
    await tester.pumpAndSettle();
    // The check step: fee before saving, nothing saved yet
    expect(api.calls.where((c) => c.startsWith('preview')).single, 'preview:B:T1:1,B:T1:2,B:T1:3,B:T1:4:09 979 123 456:Ko Aung Trading:450000:CASH');
    expect(api.calls.where((c) => c.startsWith('record')), isEmpty);
    expect(tester.widget<Text>(key('dsListed')).data, '500,000 MMK');
    expect(tester.widget<Text>(key('dsRate')).data, '3% of the listed price');
    expect(tester.widget<Text>(key('dsFee')).data, '15,000 MMK');
    expect(tester.widget<Text>(key('dsAmountTyped')).data, '450,000 MMK');
    expect(gold(tester, within: key('directSaleSheet')), 1);
    await tester.tap(key('dsSave'));
    await tester.pumpAndSettle();
    expect(api.calls.last, 'record:B:T1:1,B:T1:2,B:T1:3,B:T1:4:09 979 123 456:Ko Aung Trading:450000:CASH:INV-7:expected=15000');
    expect(key('directSaleSheet'), findsNothing);
    expect(find.text('Direct sale saved'), findsOneWidget);
    expect(key('selectionBar'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a fee that changed shows the new fee and saves nothing', (tester) async {
    final api = await openSeats(tester);
    await tapPlace(tester, 'B:T1:1');
    await tester.tap(key('seatsDirectSale'));
    await tester.pumpAndSettle();
    await fillSale(tester);
    await tester.tap(key('dsCheck'));
    await tester.pumpAndSettle();
    api.currentFee = 20000; // the admin changed the rate meanwhile
    await tester.tap(key('dsSave'));
    await tester.pumpAndSettle();
    expect(api.directRows.length, 1, reason: 'nothing was saved');
    expect(key('dsFeeChanged'), findsOneWidget);
    expect(tester.widget<Text>(key('dsFee')).data, '20,000 MMK');
    expect(key('directSaleSheet'), findsOneWidget);
    await tester.tap(key('dsSave'));
    await tester.pumpAndSettle();
    expect(api.calls.last, endsWith('expected=20000'));
    expect(api.directRows.length, 2);
    expect(key('directSaleSheet'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('cancel asks back on sale or keep on hold', (tester) async {
    final api = await openSeats(tester);
    await openDirectView(tester);
    expect(find.text('Ko Aung Trading'), findsOneWidget);
    expect(tester.widget<Text>(key('directAmount-ord1')).data, 'Recorded amount 450,000 MMK · Bank transfer');
    expect(tester.widget<Text>(key('directFee-ord1')).data, 'Fee 15,000 MMK on a listed price of 500,000 MMK');
    await tester.tap(key('directCancel-ord1'));
    await tester.pumpAndSettle();
    expect(key('directCancelAsk'), findsOneWidget);
    expect(tester.widget<FilledButton>(key('directCancelConfirm')).onPressed, isNull, reason: 'the outcome must be chosen first');
    await tester.tap(key('directKeep'));
    await tester.pumpAndSettle();
    expect(api.calls.where((c) => c.startsWith('cancel')), isEmpty);
    await tester.tap(key('directCancel-ord1'));
    await tester.pumpAndSettle();
    await tester.tap(key('cancelOutcome-ON_HOLD'));
    await tester.pumpAndSettle();
    await tester.tap(key('directCancelConfirm'));
    await tester.pumpAndSettle();
    expect(api.calls.last, 'cancel:ord1:ON_HOLD');
    expect(find.text('Sale cancelled'), findsOneWidget);
    expect(key('directCancel-ord1'), findsNothing);
    expect(tester.widget<Text>(key('directOutcome-ord1')).data, 'Seats on hold');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('cancel is not offered once the event has started', (tester) async {
    await openSeats(tester, eventOpen: true);
    await openDirectView(tester);
    expect(find.text('Ko Aung Trading'), findsOneWidget);
    expect(key('directCancel-ord1'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a completed event hides Cancel; a cancelled event keeps it, with one neutral confirm that holds the seats', (tester) async {
    await openSeats(tester, eventOpen: true, setup: (a) => a.eventStatus = 'COMPLETED');
    await openDirectView(tester);
    expect(key('directCancel-ord1'), findsNothing);
    await tester.pumpWidget(const SizedBox());

    final api = await openSeats(tester, eventOpen: true, setup: (a) => a.eventStatus = 'CANCELLED');
    await openDirectView(tester);
    await tester.tap(key('directCancel-ord1'));
    await tester.pumpAndSettle();
    expect(find.text('Cancel this sale? Its tickets stop working.'), findsOneWidget);
    expect(key('cancelOutcome-ON_SALE'), findsNothing, reason: 'nothing can be sold at a cancelled event');
    expect(key('cancelOutcome-ON_HOLD'), findsNothing);
    await tester.tap(key('directCancelConfirm'));
    await tester.pumpAndSettle();
    expect(api.calls.last, 'cancel:ord1:ON_HOLD');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a whole table with a taken place says so; an initial selection expands to the whole table', (tester) async {
    await openSeats(tester, setup: (a) => a.status['B:T1:3'] = 'SOLD');
    await tapPlace(tester, 'B:T1:1');
    expect(find.text("This table isn't fully available"), findsOneWidget);
    expect(key('selectionBar'), findsNothing);
    await tester.pumpWidget(const SizedBox());

    SharedPreferences.setMockInitialValues({'org_lang': 'en'});
    final sp = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(1236, 2745);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [prefsProvider.overrideWithValue(sp), apiProvider.overrideWithValue(TableApi(MemoryTokenStore()))],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Scaffold(body: SeatsTab(k: (orgId: 'o1', eventId: 'e1'), canEdit: true, initialSelected: const {'B:T1:2'})),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('1 table · 4 places selected'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('recording a direct sale and cancelling one refresh the payout summary', (tester) async {
    final api = await openSeats(tester);
    final c = ProviderScope.containerOf(tester.element(find.byType(SeatsTab)));
    final sub = c.listen(payoutSummaryProvider('o1'), (_, __) {});
    addTearDown(sub.close);
    await tester.pumpAndSettle();
    final before = api.payoutCalls.length;
    await tapPlace(tester, 'B:T1:1');
    await tester.tap(key('seatsDirectSale'));
    await tester.pumpAndSettle();
    await fillSale(tester);
    await tapVisible(tester, 'dsCheck');
    await tapVisible(tester, 'dsSave');
    expect(api.payoutCalls.length, before + 1);
    await openDirectView(tester);
    await tester.tap(key('directCancel-ord2'));
    await tester.pumpAndSettle();
    await tester.tap(key('cancelOutcome-ON_SALE'));
    await tester.pumpAndSettle();
    await tester.tap(key('directCancelConfirm'));
    await tester.pumpAndSettle();
    expect(api.payoutCalls.length, before + 2);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('finance sees the list only', (tester) async {
    final api = await openSeats(tester, role: 'ORG_FINANCE');
    await tapPlace(tester, 'B:T1:1');
    expect(key('selectionBar'), findsNothing);
    expect(key('seatsDirectSale'), findsNothing);
    await openDirectView(tester);
    expect(find.text('Ko Aung Trading'), findsOneWidget);
    expect(key('directCancel-ord1'), findsNothing);
    expect(api.calls.where((c) => c.startsWith('cancel') || c.startsWith('record')), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  for (final lang in ['en', 'my']) {
    testWidgets('refusals in plain words: WHOLE_TABLE on a revoke, $lang', (tester) async {
      final t = lookupL10n(Locale(lang));
      await openSeats(tester, lang: lang, setup: (a) {
        a.status.addAll({for (var n = 1; n <= 4; n++) 'B:T1:$n': 'SOLD'});
        a.guestList = [
          for (var n = 1; n <= 4; n++)
            {'id': 'g$n', 'tableKey': 'B:T1', 'guestName': 'Sponsor', 'phone': '09•••567', 'seatKey': 'B:T1:$n', 'seatLabel': 'Ballroom · Table T1 · Seat $n', 'status': 'VALID', 'checkedIn': false},
        ];
        a.revokeError = ApiException(409, 'A whole table is sold as one', reasonCode: 'WHOLE_TABLE', tables: ['B:T1']);
      });
      await tester.tap(key('seatsViewGuests'));
      await tester.pumpAndSettle();
      // A table sold whole offers the whole-table revoke, and sends it as such
      expect(find.text(t.revokeWholeTable), findsNWidgets(4));
      await tester.tap(key('guestRevoke-g1'));
      await tester.pumpAndSettle();
      expect(find.text(t.revokeWholeConfirm(formatAmount(4, lang), t.tableName('T1'))), findsOneWidget);
      await tester.tap(key('revokeConfirm'));
      await tester.pumpAndSettle();
      expect(find.text(t.reasonWholeTable), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('refusals in plain words: ALREADY_CHECKED_IN and EVENT_STARTED on a cancel, $lang', (tester) async {
      final t = lookupL10n(Locale(lang));
      final api = await openSeats(tester, lang: lang, setup: (a) => a.cancelError = ApiException(409, 'x', reasonCode: 'ALREADY_CHECKED_IN'));
      await openDirectView(tester);
      await tester.tap(key('directCancel-ord1'));
      await tester.pumpAndSettle();
      await tester.tap(key('cancelOutcome-ON_SALE'));
      await tester.pumpAndSettle();
      await tester.tap(key('directCancelConfirm'));
      await tester.pumpAndSettle();
      expect(find.text(t.reasonAlreadyCheckedIn), findsOneWidget);
      api.cancelError = ApiException(409, 'x', reasonCode: 'EVENT_STARTED');
      ScaffoldMessenger.of(tester.element(key('directSaleList'))).clearSnackBars();
      await tester.pumpAndSettle();
      await tester.tap(key('directCancel-ord1'));
      await tester.pumpAndSettle();
      await tester.tap(key('cancelOutcome-ON_SALE'));
      await tester.pumpAndSettle();
      await tester.tap(key('directCancelConfirm'));
      await tester.pumpAndSettle();
      expect(find.text(t.reasonEventStarted), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('refusal texts: the fee not checked is not "the fee changed", the sale refusals have their own words, $lang', (tester) async {
      final t = lookupL10n(Locale(lang));
      String of(String code, [int status = 409]) => errorText(t, ApiException(status, 'English server text', reasonCode: code));
      expect(of('FEE_NOT_PREVIEWED'), t.reasonFeeNotPreviewed);
      expect(of('FEE_NOT_PREVIEWED'), isNot(of('FEE_CHANGED')));
      expect(of('DIRECT_SALE_CHANGED'), t.reasonDirectChanged);
      expect(of('DIRECT_SALE_NOT_FOUND', 404), t.reasonDirectNotFound);
      expect(of('UNKNOWN_SEAT', 400), t.reasonUnknownSeat);
      expect(of('EVENT_ENDED'), t.reasonEventEnded);
      if (lang == 'en') {
        expect(of('FEE_NOT_PREVIEWED'), 'Check the fee before saving');
        expect(of('DIRECT_SALE_CHANGED'), 'This sale was changed by someone else. Refresh and try again.');
        expect(of('EVENT_STARTED'), 'This event has started, so only Event 360 support can cancel this sale now.');
      }
    });

    testWidgets('leaving the Direct sales view drops the sales (buyer names and phones): opening it again asks the server again, $lang', (tester) async {
      final api = await openSeats(tester, lang: lang);
      await openDirectView(tester);
      expect(find.text('Ko Aung Trading'), findsOneWidget);
      expect(api.directSalesLoads, 1);
      await tester.tap(key('seatsViewMap'));
      await tester.pumpAndSettle();
      expect(find.text('Ko Aung Trading'), findsNothing);
      await openDirectView(tester);
      expect(api.directSalesLoads, 2, reason: 'nothing was kept from the first visit');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the sales tab prices a table type per table, $lang', (tester) async {
      final t = lookupL10n(Locale(lang));
      await pump(tester, lang: lang, setup: (a) => a.sales = {
            ...a.sales,
            'ticketTypes': [
              {'id': 'tt1', 'name': 'Table of 10', 'unit': 'TABLE', 'priceMmk': 500000, 'basePriceMmk': 500000, 'nextPrice': null, 'quota': 12, 'sold': 3, 'revenueMmk': 1500000},
              {'id': 't3', 'name': 'Standing', 'priceMmk': 15000, 'basePriceMmk': 15000, 'nextPrice': null, 'quota': 200, 'sold': 40, 'revenueMmk': 600000},
            ],
          });
      await openEventTab(tester, 'tabSales');
      expect(find.descendant(of: key('salesType-tt1'), matching: find.text(t.pricePerTable(formatMmk(500000, lang)))), findsOneWidget);
      expect(find.descendant(of: key('salesType-t3'), matching: find.text(formatMmk(15000, lang))), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('refusals in plain words: every code has its own sentence, $lang', (tester) async {
      final t = lookupL10n(Locale(lang));
      final seen = <String>{};
      for (final (code, status) in [('WHOLE_TABLE', 409), ('TABLE_IN_USE', 409), ('ALREADY_CHECKED_IN', 409), ('FEE_CHANGED', 409), ('EVENT_ENDED', 409), ('EVENT_STARTED', 409), ('FEE_NOT_PREVIEWED', 409), ('DIRECT_SALE_CHANGED', 409), ('DIRECT_SALE_NOT_FOUND', 404), ('UNKNOWN_SEAT', 400), (null, 403)]) {
        final text = errorText(t, ApiException(status, 'English server text', reasonCode: code));
        expect(text, isNot(contains('English server text')));
        expect(text, isNot(t.somethingWentWrong), reason: '$code');
        expect(seen.add(text), isTrue, reason: '$code reads differently from the others');
      }
      expect(errorText(t, ApiException(403, 'x')), t.noAccess, reason: 'not allowed');
    });
  }

  testWidgets('sales line and owes', (tester) async {
    final api = await pump(tester, setup: (a) {
      a.dashboardJson = {
        'totals': {'views': 1, 'orders': 1, 'ticketsSold': 14, 'capacity': 40, 'revenueMmk': 0, 'discountMmk': 0, 'checkedIn': 0},
        'ticketTypes': [
          {'name': 'Table of 10', 'unit': 'TABLE', 'sold': 3, 'quota': 12, 'priceMmk': 500000},
        ],
        'checkinsByGate': [],
        'daily': [],
        'directSales': {'count': 2, 'places': 14, 'amountMmk': 900000},
      };
      a.payoutData = {
        'earnedMmk': 10000,
        'paidOutMmk': 0,
        'owedMmk': -5000,
        'reconciled': true,
        'events': [],
        'payouts': [],
        'directSaleFeesMmk': 15000,
        'receivedMmk': 0,
        'directSales': {'count': 1, 'amountMmk': 450000, 'listedPriceMmk': 500000, 'feesMmk': 15000},
      };
    });
    // Overview: tables of the table type, and the line of its own
    await tester.tap(find.text('Inya Lake Live o1'));
    await tester.pumpAndSettle();
    expect(find.text('3 of 12 tables'), findsOneWidget);
    expect(find.text('Paid outside Event 360'), findsOneWidget);
    expect(find.text('2 sales · 14 places'), findsOneWidget);
    expect(find.text('900,000 MMK'), findsOneWidget);
    // Sales tab
    api.sales = {...api.sales, 'directSales': {'count': 2, 'places': 14, 'amountMmk': 900000}};
    await tester.ensureVisible(key('tabSales'));
    await tester.tap(key('tabSales'));
    await tester.pumpAndSettle();
    expect(key('directSalesCard'), findsOneWidget);
    expect(find.text('Paid outside Event 360'), findsOneWidget);
    expect(find.text('900,000 MMK'), findsOneWidget);
    expect(tester.widget<Text>(key('net')).data, isNot(contains('900,000')), reason: 'the typed amount is in no figure of online sales');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('payouts: fees and "Owes Event 360" when the balance is below zero', (tester) async {
    await pump(tester, setup: (a) {
      a.payoutData = {
        'earnedMmk': 10000,
        'paidOutMmk': 0,
        'owedMmk': -5000,
        'reconciled': true,
        'events': [],
        'payouts': [],
        'directSaleFeesMmk': 15000,
        'receivedMmk': 2000,
      };
    });
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(key('menuPayouts'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(key('payoutTile-owed')).data, 'You owe Event 360 5,000 MMK');
    expect(find.text('Later online sales pay this down automatically.'), findsOneWidget);
    expect(tester.widget<Text>(key('payoutTile-directFees')).data, '15,000 MMK');
    expect(tester.widget<Text>(key('payoutTile-received')).data, '2,000 MMK');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a sheet opened for one organization goes when another is chosen', (tester) async {
    await openSeats(tester);
    await tapPlace(tester, 'B:T1:1');
    await tester.tap(key('seatsDirectSale'));
    await tester.pumpAndSettle();
    await tester.enterText(key('dsName'), 'Ko Aung Trading');
    final c = ProviderScope.containerOf(tester.element(key('directSaleSheet')));
    await c.read(selectedOrgIdProvider.notifier).select('o2');
    await tester.pumpAndSettle();
    expect(key('directSaleSheet'), findsNothing);
    expect(find.text('Ko Aung Trading'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  // ───── More surfaces in the sweep: the cards, the payout tiles, the whole-table revoke ─────
  const dash = {
    'totals': {'views': 1, 'orders': 1, 'ticketsSold': 14, 'capacity': 40, 'revenueMmk': 0, 'discountMmk': 0, 'checkedIn': 0},
    'ticketTypes': [
      {'name': 'Table of 10', 'unit': 'TABLE', 'sold': 3, 'quota': 12, 'priceMmk': 500000},
    ],
    'checkinsByGate': [],
    'daily': [],
    'directSales': {'count': 2, 'places': 14, 'amountMmk': 900000},
  };
  void guests(TableApi a) {
    a.status.addAll({for (var n = 1; n <= 4; n++) 'B:T1:$n': 'SOLD'});
    a.guestList = [
      for (var n = 1; n <= 4; n++)
        {'id': 'g$n', 'tableKey': 'B:T1', 'guestName': 'Sponsor', 'phone': '09•••567', 'seatKey': 'B:T1:$n', 'seatLabel': 'Ballroom · Table T1 · Seat $n', 'status': 'VALID', 'checkedIn': false},
    ];
  }

  for (final lang in ['en', 'my']) {
    for (final (name, setup, then) in <(String, void Function(TableApi), Future<void> Function(WidgetTester))>[
      ('the overview card', (a) => a.dashboardJson = dash, (t) async {
        await t.tap(find.text('Inya Lake Live o1'));
        await t.pumpAndSettle();
      }),
      ('the sales card', (a) => a.sales = {...a.sales, 'directSales': {'count': 2, 'places': 14, 'amountMmk': 900000}}, (t) async {
        await openEventTab(t, 'tabSales');
      }),
      ('the sales tab with a table type priced per table', (a) => a.sales = {
            ...a.sales,
            'ticketTypes': [
              {'id': 'tt1', 'name': 'Table of 10', 'unit': 'TABLE', 'priceMmk': 500000, 'basePriceMmk': 500000, 'nextPrice': null, 'quota': 12, 'sold': 3, 'revenueMmk': 1500000},
            ],
          }, (t) async {
        await openEventTab(t, 'tabSales');
      }),
      ('the payout fee and received tiles and the note', (a) => a.payoutData = {'earnedMmk': 10000, 'paidOutMmk': 0, 'owedMmk': -5000, 'reconciled': true, 'events': [], 'payouts': [], 'directSaleFeesMmk': 15000, 'receivedMmk': 2000}, (t) async {
        await t.tap(find.byType(PopupMenuButton<String>));
        await t.pumpAndSettle();
        await t.tap(key('menuPayouts'));
        await t.pumpAndSettle();
      }),
      ('the guest list with Revoke whole table', guests, (t) async {
        await openEventTab(t, 'tabSeats');
        await t.tap(key('seatsViewGuests'));
        await t.pumpAndSettle();
      }),
      ('the whole-table revoke dialog', guests, (t) async {
        await openEventTab(t, 'tabSeats');
        await t.tap(key('seatsViewGuests'));
        await t.pumpAndSettle();
        await t.tap(key('guestRevoke-g1'));
        await t.pumpAndSettle();
      }),
      ('the cancel dialog', (a) {}, (t) async {
        await openEventTab(t, 'tabSeats');
        await openDirectView(t);
        await t.tap(key('directCancel-ord1'));
        await t.pumpAndSettle();
      }),
    ]) {
      testWidgets('large text: $name has no overflow at 390x844, scale 2.0, $lang', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final errors = <String>[];
        final previous = FlutterError.onError;
        await pump(tester, lang: lang, size: const Size(390 * 3, 844 * 3), setup: setup);
        FlutterError.onError = (d) => errors.add(d.toDiagnosticsNode().toStringDeep().split('\n').where((l) => l.contains('overflowed') || l.contains('file:///') && l.contains('/lib/')).take(6).join(' / '));
        try {
          await then(tester);
          expect(errors, isEmpty, reason: 'after action');
          for (final s in find.byType(Scrollable).evaluate().toList().reversed.take(3)) {
            await tester.drag(find.byWidget(s.widget), const Offset(0, -350), warnIfMissed: false);
            await tester.pump(const Duration(milliseconds: 100));
          }
          expect(errors, isEmpty, reason: 'scrolled');
        } finally {
          FlutterError.onError = previous;
        }
        await tester.pumpWidget(const SizedBox());
      });
    }
  }

  // ───── Large-text sweep (390x844, text scale 2.0, EN and MY) for the sheet, the check step and the list ─────
  for (final lang in ['en', 'my']) {
    for (final (name, then) in <(String, Future<void> Function(WidgetTester))>[
      ('the sheet', (t) async {
        await tapPlace(t, 'B:T1:1');
        await t.tap(key('seatsDirectSale'));
        await t.pumpAndSettle();
        await tapVisible(t, 'dsCheck');
        await t.pumpAndSettle();
      }),
      ('the check step', (t) async {
        await tapPlace(t, 'B:T1:1');
        await t.tap(key('seatsDirectSale'));
        await t.pumpAndSettle();
        await fillSale(t);
        await tapVisible(t, 'dsCheck');
        await t.pumpAndSettle();
        await tapVisible(t, 'dsSave');
        await t.pumpAndSettle();
      }),
      ('the selection bar and the three views', (t) async {
        await tapPlace(t, 'B:T1:1');
      }),
      ('the list', (t) async {
        await openDirectView(t);
      }),
    ]) {
      testWidgets('large text: $name has no overflow at 390x844, scale 2.0, $lang', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final errors = <String>[];
        final previous = FlutterError.onError;
        await openSeats(tester, lang: lang, size: const Size(390 * 3, 844 * 3), setup: (a) => a.currentFee = 15000);
        FlutterError.onError = (d) => errors.add(d.toDiagnosticsNode().toStringDeep().split('\n').where((l) => l.contains('overflowed') || l.contains('file:///') && l.contains('/lib/')).take(6).join(' / '));
        try {
          await then(tester);
          expect(errors, isEmpty, reason: 'after action');
          for (final s in find.byType(Scrollable).evaluate().toList().reversed.take(3)) {
            await tester.drag(find.byWidget(s.widget), const Offset(0, -350), warnIfMissed: false);
            await tester.pump(const Duration(milliseconds: 100));
          }
          expect(errors, isEmpty, reason: 'scrolled');
        } finally {
          FlutterError.onError = previous;
        }
        await tester.pumpWidget(const SizedBox());
      });
    }
  }

  testWidgets('the chosen payment method chip has readable white text on the fill', (tester) async {
    await openSeats(tester);
    await tapPlace(tester, 'B:T1:1');
    await tester.tap(key('seatsDirectSale'));
    await tester.pumpAndSettle();
    await tapVisible(tester, 'dsMethod-BANK_TRANSFER');
    final on = tester.widget<ChoiceChip>(key('dsMethod-BANK_TRANSFER'));
    expect(on.selected, isTrue);
    expect(on.labelStyle?.color, Colors.white);
    expect(tester.widget<ChoiceChip>(key('dsMethod-CASH')).labelStyle, isNull);
    await tester.pumpWidget(const SizedBox());
  });

  group('the list shows places compactly', () {
    DirectSale sale(List<(String, String)> seats, int tables) => DirectSale.fromJson({
          ...saleJson('x'),
          'tables': tables,
          'seats': [for (final (k, l) in seats) {'seatKey': k, 'label': l}],
        });
    final en = lookupL10n(const Locale('en'));

    test('a whole table is one short line, loose seats list their numbers', () {
      final s = sale([
        for (var n = 1; n <= 10; n++) ('B:12:$n', 'Ballroom · Table 12 · Seat $n'),
        ('S:A:3', 'Stalls · Row A · Seat 3'),
        ('S:A:4', 'Stalls · Row A · Seat 4'),
        ('S:B:9', 'Stalls · Row B · Seat 9'),
      ], 1);
      expect(compactSeatLines(en, s, 'en'), ['Ballroom · Table 12 (10 places)', 'Stalls · Row A · Seats 3, 4', 'Stalls · Row B · Seat 9']);
    });

    test('by-the-seat places of a table are not shown as a whole table', () {
      final s = sale([('B:12:1', 'Ballroom · Table 12 · Seat 1'), ('B:12:2', 'Ballroom · Table 12 · Seat 2')], 0);
      expect(compactSeatLines(en, s, 'en'), ['Ballroom · Table 12 · Seats 1, 2']);
    });

    testWidgets('a row is at most two lines; the full labels are in its detail', (tester) async {
      await openSeats(tester, setup: (a) {
        a.directRows = [
          {
            ...saleJson('big'),
            'tables': 3,
            'seats': [
              for (final t in [10, 11, 12]) for (var n = 1; n <= 10; n++) {'seatKey': 'B:$t:$n', 'label': 'Ballroom · Table $t · Seat $n'},
            ],
          }
        ];
      });
      await openDirectView(tester);
      final text = tester.widget<Text>(find.descendant(of: key('directSeats-big'), matching: find.byType(Text)));
      expect(text.maxLines, 2);
      expect(text.overflow, TextOverflow.ellipsis);
      expect(text.data, startsWith('Ballroom · Table 10 (10 places); '));
      expect(find.text('Ballroom · Table 10 · Seat 1'), findsNothing);
      await tester.tap(key('directSeats-big'));
      await tester.pumpAndSettle();
      expect(key('directSeatsDialog'), findsOneWidget);
      expect(find.textContaining('Ballroom · Table 10 · Seat 1\n'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  test('the fee rate is in the language digits', () {
    expect(rateText(250, 'en'), '2.5');
    expect(rateText(300, 'en'), '3');
    expect(rateText(250, 'my'), '၂.၅');
    expect(rateText(300, 'my'), '၃');
  });

  testWidgets('the fee check shows the rate in Myanmar digits', (tester) async {
    await openSeats(tester, lang: 'my', setup: (a) {});
    await tapPlace(tester, 'B:T1:1');
    await tester.tap(key('seatsDirectSale'));
    await tester.pumpAndSettle();
    await fillSale(tester);
    await tapVisible(tester, 'dsCheck');
    expect(tester.widget<Text>(key('dsRate')).data, 'သတ်မှတ်ဈေး၏ ၃%');
    await tester.pumpWidget(const SizedBox());
  });
}
