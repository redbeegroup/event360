import 'package:event360_core/event360_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:organizer_app/app/providers.dart';
import 'package:organizer_app/app/push.dart';
import 'package:organizer_app/app/retry.dart';
import 'package:organizer_app/l10n/app_localizations.dart';
import 'package:organizer_app/main.dart';
import 'package:organizer_app/screens/event/seats_tab.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'direct_sales_test.dart' show openEventTab, tablesLayout, tapPlace;
import 'widget_test.dart' hide main;

/// The tables map of the direct sales tests, with the ticket type and status of each place set by the test.
class RuleApi extends FakeApi {
  RuleApi(super.store);

  /// A place's type (default: by the seat, `t1`); `tt` is priced per table.
  final types = <String, String>{};
  final status = <String, String>{};

  @override
  Future<OrgSeating> orgSeating(String orgId, String eventId) async {
    final keys = ['A:1:1', 'A:1:2', 'A:1:3', for (final t in ['T1', 'T2']) for (var n = 1; n <= 4; n++) 'B:$t:$n'];
    return OrgSeating.fromJson({
      'layout': tablesLayout(),
      'seats': [for (final k in keys) {'seatKey': k, 'status': status[k] ?? 'AVAILABLE', 'ticketTypeId': types[k] ?? 't1', 'holdLabel': null}],
      'colors': {'t1': '#2f6fed', 'tt': '#c0392b'},
      'counts': {
        't1': {'available': 7, 'held': 0, 'offered': 0, 'guest': 0, 'sold': 0, 'comp': 0},
        'tt': {'available': 4, 'held': 0, 'offered': 0, 'guest': 0, 'sold': 0, 'comp': 0, 'tables': {'available': 1, 'held': 0, 'guest': 0, 'sold': 0, 'comp': 0, 'total': 1}},
      },
    });
  }
}

Future<RuleApi> open(WidgetTester tester, void Function(RuleApi) setup) async {
  tester.view.physicalSize = const Size(1236, 2745);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({'org_lang': 'en'});
  final sp = await SharedPreferences.getInstance();
  final store = MemoryTokenStore();
  await store.save('a', 'r');
  final api = RuleApi(store)..role = 'ORG_OWNER';
  setup(api);
  await tester.pumpWidget(ProviderScope(retry: appRetry, overrides: [
    prefsProvider.overrideWithValue(sp),
    apiProvider.overrideWithValue(api),
    pushProvider.overrideWithValue(const NoPush()),
  ], child: const OrganizerApp()));
  await tester.pumpAndSettle();
  await openEventTab(tester, 'tabSeats');
  return api;
}

Future<void> refresh(WidgetTester tester) async {
  ProviderScope.containerOf(tester.element(find.byType(SeatsTab))).invalidate(orgSeatingProvider((orgId: 'o1', eventId: 'e1')));
  await tester.pumpAndSettle();
}

final bar = find.byKey(const Key('selectionBar'));

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('my');
  });

  group('the Seats tab follows the shared rule', () {
    testWidgets('a place priced per table selects its whole table, and a second tap clears it', (tester) async {
      await open(tester, (a) => a.types.addAll({for (var n = 1; n <= 4; n++) 'B:T1:$n': 'tt'}));
      await tapPlace(tester, 'B:T1:3');
      expect(find.text('1 table · 4 places selected'), findsOneWidget);
      await tapPlace(tester, 'B:T1:1');
      expect(bar, findsNothing);
    });

    testWidgets("a by-seat place of a mixed table selects itself, a per-table place selects the table", (tester) async {
      await open(tester, (a) => a.types['B:T2:1'] = 'tt');
      await tapPlace(tester, 'B:T2:3');
      expect(find.text('1 seat selected'), findsOneWidget);
      await tapPlace(tester, 'B:T2:3');
      expect(bar, findsNothing);
      await tapPlace(tester, 'B:T2:1');
      expect(find.text('1 table · 4 places selected'), findsOneWidget);
    });

    testWidgets('a whole table keeps only while all of it is free after a refresh', (tester) async {
      final api = await open(tester, (a) => a.types.addAll({for (var n = 1; n <= 4; n++) 'B:T1:$n': 'tt'}));
      await tapPlace(tester, 'B:T1:2');
      await refresh(tester);
      expect(find.text('1 table · 4 places selected'), findsOneWidget, reason: 'nothing changed: it stays');
      api.status['B:T1:3'] = 'SOLD';
      await refresh(tester);
      expect(bar, findsNothing, reason: 'one place is gone: no part of the table stays');
    });

    testWidgets('a lone place of a table that becomes whole on a refresh grows to the table only when all of it is free', (tester) async {
      final api = await open(tester, (_) {});
      await tapPlace(tester, 'B:T2:1');
      expect(find.text('1 seat selected'), findsOneWidget);
      api.types.addAll({for (var n = 1; n <= 4; n++) 'B:T2:$n': 'tt'});
      await refresh(tester);
      expect(find.text('1 table · 4 places selected'), findsOneWidget);
      // The table is whole already; one place goes and the whole group goes with it
      api.status['B:T2:4'] = 'SOLD';
      await refresh(tester);
      expect(bar, findsNothing);
    });

    testWidgets('a table with a place on the own hold can still be chosen, a sold place drops it', (tester) async {
      final api = await open(tester, (_) {});
      await tapPlace(tester, 'B:T2:1');
      api.types.addAll({for (var n = 1; n <= 4; n++) 'B:T2:$n': 'tt'});
      api.status['B:T2:4'] = 'GUEST_HOLD';
      await refresh(tester);
      // A place on the organizer's own hold counts as available: the table can still be chosen
      expect(find.text('1 table · 4 places selected'), findsOneWidget);
      api.status['B:T2:4'] = 'SOLD';
      await refresh(tester);
      expect(bar, findsNothing);
    });

    testWidgets("a table that isn't fully available says so and selects nothing", (tester) async {
      await open(tester, (a) {
        a.types.addAll({for (var n = 1; n <= 4; n++) 'B:T1:$n': 'tt'});
        a.status['B:T1:3'] = 'SOLD';
      });
      await tapPlace(tester, 'B:T1:1');
      expect(find.text("This table isn't fully available"), findsOneWidget);
      expect(bar, findsNothing);
    });
  });
}
