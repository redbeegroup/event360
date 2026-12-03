import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:organizer_app/app/format.dart';

import 'payouts_screen_test.dart' hide main;
import 'widget_test.dart' hide main;

Finder key(String k) => find.byKey(Key(k));

Map<String, dynamic> withReceived(FakeApi a, List<Map<String, dynamic>>? received) => {
      ...a.payoutsFor('o1'),
      if (received != null) 'received': received,
    };

final twoPayments = [
  {'id': 'rc2', 'receivedAt': '2026-11-20T04:00:00.000Z', 'amountMmk': 120000, 'reference': 'TRX-2002'},
  {'id': 'rc1', 'receivedAt': '2026-11-12T04:00:00.000Z', 'amountMmk': 80000, 'reference': 'TRX-2001'},
];

/// A tall screen: every line of the history is built.
Future<FakeApi> open(WidgetTester tester, {String lang = 'en', double height = 7200, required void Function(FakeApi) setup}) async {
  final api = await pumpApp(tester, lang: lang, size: Size(1236, height), configure: setup);
  await openMenu(tester);
  await tester.tap(key('menuPayouts'));
  await tester.pumpAndSettle();
  return api;
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('my');
  });

  for (final lang in ['en', 'my']) {
    testWidgets('payment lines in the history ($lang)', (tester) async {
      await open(tester, lang: lang, setup: (a) => a.payoutData = withReceived(a, twoPayments));
      final label = lang == 'en' ? 'Payment to Event 360' : 'Event 360 သို့ ပေးချေသော ငွေ';
      // Payouts are Nov 10, 15 and 18; payments Nov 12 and 20: one history, newest first
      final ids = ['payoutReceived-rc2', 'payoutRow-pp3', 'payoutRow-pp2', 'payoutReceived-rc1', 'payoutRow-pp1'];
      final y = [for (final id in ids) tester.getTopLeft(key(id)).dy];
      expect(ids.map((id) => key(id).evaluate().length), everyElement(1));
      final order = [...ids]..sort((a, b) => tester.getTopLeft(key(a)).dy.compareTo(tester.getTopLeft(key(b)).dy));
      expect(y.length, 5);
      expect(order, ids);
      final rc2 = key('payoutReceived-rc2');
      expect(find.descendant(of: rc2, matching: find.textContaining(label)), findsOneWidget);
      expect(find.descendant(of: rc2, matching: find.textContaining('TRX-2002')), findsOneWidget);
      expect(find.descendant(of: rc2, matching: find.textContaining(lang == 'en' ? '120,000' : '၁၂၀,၀၀၀')), findsOneWidget);
      expect(find.descendant(of: rc2, matching: find.textContaining(formatDate(DateTime.utc(2026, 11, 20, 4), lang))), findsOneWidget);
      expect(find.descendant(of: key('payoutReceived-rc1'), matching: find.textContaining('TRX-2001')), findsOneWidget);
      // The total tile stays
      expect(key('payoutTile-received'), findsNothing, reason: 'the fixture has no received total');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the total tile stays beside the lines', (tester) async {
    await open(tester, setup: (a) => a.payoutData = {...withReceived(a, twoPayments), 'receivedMmk': 200000});
    expect(tester.widget<Text>(key('payoutTile-received')).data, '200,000 MMK');
    expect(key('payoutReceived-rc1'), findsOneWidget);
  });

  testWidgets("no payments: today's history", (tester) async {
    await open(tester, setup: (a) => a.payoutData = withReceived(a, []));
    expect(key('payoutRow-pp1'), findsOneWidget);
    expect(find.textContaining('Payment to Event 360'), findsNothing);
    expect(find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.startsWith('payoutReceived-')), findsNothing);
    // Payouts keep the order the server sent
    final order = [for (final id in ['pp1', 'pp2', 'pp3']) tester.getTopLeft(key('payoutRow-$id')).dy];
    expect(order, [...order]..sort());
  });

  testWidgets('an older API without the lines: today\'s screen', (tester) async {
    await open(tester, setup: (a) => a.payoutData = withReceived(a, null));
    expect(key('payoutRow-pp3'), findsOneWidget);
    expect(find.textContaining('Payment to Event 360'), findsNothing);
  });

  testWidgets('only payments: the history shows them, not the empty line', (tester) async {
    await open(tester, setup: (a) => a.payoutData = {...withReceived(a, twoPayments), 'payouts': []});
    expect(key('noPayouts'), findsNothing);
    expect(key('payoutReceived-rc1'), findsOneWidget);
  });

  testWidgets('entries on the same timestamp keep a fixed order: payouts first, then payments, then by id', (tester) async {
    // More than 32 entries: Dart's sort is not stable beyond its insertion-sort size, so equal timestamps used to swap
    const at = '2026-11-20T04:00:00.000Z';
    final ids = [for (var n = 0; n < 24; n++) n.toString().padLeft(2, '0')];
    final shuffled = [...ids.reversed.where((i) => int.parse(i).isEven), ...ids.where((i) => int.parse(i).isOdd)];
    await open(tester, height: 30000, setup: (a) {
      a.payoutData = {
        ...a.payoutsFor('o1'),
        'payouts': [for (final i in shuffled) {'id': 'p$i', 'method': 'BANK', 'amountMmk': 1000, 'paidAt': at, 'reference': null, 'note': null, 'voidedAt': null, 'voidReason': null}],
        'received': [for (final i in shuffled) {'id': 'r$i', 'receivedAt': at, 'amountMmk': 2000, 'reference': null}],
      };
    });
    final expected = [for (final i in ids) 'payoutRow-p$i', for (final i in ids) 'payoutReceived-r$i'];
    for (final k in expected) {
      expect(key(k), findsOneWidget, reason: k);
    }
    final order = [...expected]..sort((a, b) => tester.getTopLeft(key(a)).dy.compareTo(tester.getTopLeft(key(b)).dy));
    expect(order, expected);
  });
}
