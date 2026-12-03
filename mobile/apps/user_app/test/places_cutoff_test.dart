import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart' show tidyWholeTables;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:user_app/app/format.dart';
import 'package:user_app/app/places_text.dart';
import 'package:user_app/l10n/app_localizations_en.dart';
import 'package:user_app/l10n/app_localizations_my.dart';

import 'event_guide_test.dart' hide main;
import 'places_test.dart' hide main;
import 'table_picker_test.dart' as picker show tapPlace, zoomIn, pumpTables, layout;

/// 2026-12-12 14:30 in Yangon (the test clock is 2026-12-10 08:00 UTC, so the cut-off is still ahead).
final closeAt = DateTime.utc(2026, 12, 12, 8);

Map<String, dynamic> withCutoff(Map<String, dynamic> view, {DateTime? at, Map<String, Map<String, dynamic>> perPlace = const {}}) => {
      ...view,
      'changesCloseAt': (at ?? closeAt).toIso8601String(),
      'places': [
        for (final p in view['places'] as List) {...(p as Map<String, dynamic>), ...?perPlace[p['ticketId']]},
      ],
    };

const closedPlace = {'canTakeBack': false, 'canRename': true, 'takeBackBlock': 'PLACE_CHANGES_CLOSED'};
const openPlace = {'canRename': true, 'takeBackBlock': null};

Future<Harness> openWith(WidgetTester tester, Map<String, dynamic> Function(Map<String, dynamic>) change, {String lang = 'en', DateTime? now, void Function(PlacesApi)? more}) {
  return open(tester, lang: lang, now: now, more: (a) {
    a.view = change(a.view!);
    more?.call(a);
  });
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('my');
  });

  testWidgets("no cut-off: today's screen", (tester) async {
    final h = await open(tester);
    expect(find.textContaining('Changes close'), findsNothing);
    expect(find.textContaining('closed'), findsNothing);
    for (final id in ['p2', 'p3']) {
      expect(find.byKey(k('placeTakeBack-$id')), findsOneWidget);
      expect(find.byKey(k('placeRename-$id')), findsOneWidget);
      expect(find.byKey(k('placeSendElse-$id')), findsOneWidget);
    }
    await h.finish();
  });

  test('changesCloseText: Yangon time of the instant, in both languages', () {
    expect(changesCloseText(L10nEn(), closeAt, 'en'), 'Changes close ${formatDay(closeAt, 'en')} · ${formatTime(closeAt, 'en')}');
    expect(changesCloseText(L10nEn(), closeAt, 'en'), contains('Sat, 12 Dec'));
    expect(changesCloseText(L10nEn(), closeAt, 'en'), contains('2:30'));
    final my = changesCloseText(L10nMy(), closeAt, 'my');
    expect(my, contains(formatTime(closeAt, 'my')));
    expect(my, isNot(contains('Changes')));
    expect(RegExp(r'[0-9]').hasMatch(my), isFalse, reason: 'Myanmar digits in Myanmar mode');
  });

  testWidgets('changes close line (en)', (tester) async {
    final h = await openWith(tester, (v) => withCutoff(v, perPlace: {'p2': openPlace, 'p3': openPlace}));
    expect(find.text(changesCloseText(L10nEn(), closeAt, 'en')), findsOneWidget);
    expect(find.byKey(k('placesChangesClose')), findsOneWidget);
    expect(find.byKey(k('placeTakeBack-p2')), findsOneWidget);
    expect(find.textContaining('are closed'), findsNothing);
    await h.finish();
  });

  testWidgets('changes close line (my)', (tester) async {
    final h = await openWith(tester, (v) => withCutoff(v, perPlace: {'p2': openPlace, 'p3': openPlace}), lang: 'my');
    expect(find.text(changesCloseText(L10nMy(), closeAt, 'my')), findsOneWidget);
    await h.finish();
  });

  testWidgets('after the cut-off rename stays', (tester) async {
    final h = await openWith(tester, (v) => withCutoff(v, perPlace: {'p2': closedPlace, 'p3': closedPlace}), now: closeAt.add(const Duration(hours: 1)));
    final api = h.api as PlacesApi;
    expect(find.byKey(k('placesChangesClose')), findsOneWidget);
    expect(find.textContaining('Changes close'), findsNothing);
    expect(find.text(L10nEn().tcChangesClosed), findsOneWidget);
    for (final id in ['p2', 'p3']) {
      expect(find.byKey(k('placeTakeBack-$id')), findsNothing);
      expect(find.byKey(k('placeSendElse-$id')), findsNothing);
      expect(find.byKey(k('placeRename-$id')), findsOneWidget);
      expect(find.byKey(k('placeBlocked-$id')), findsOneWidget);
    }
    expect(find.text(L10nEn().tcErrChangesClosed), findsNWidgets(2));
    // giving away stays
    expect(find.byKey(k('placeGiveAway-p2')), findsOneWidget);
    await tester.tap(find.byKey(k('placeRename-p3')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(k('sendElsePhone')), '09722222222');
    await tester.enterText(find.byKey(k('sendElseName')), 'Bo Bo Aung');
    await tester.tap(find.byKey(k('sendElseConfirm')));
    await tester.pumpAndSettle();
    expect(api.sentTo.single.name, 'Bo Bo Aung');
    await h.finish();
  });

  testWidgets('phone clock ahead but the server still allows take-back: shows when changes close, with the buttons', (tester) async {
    final h = await openWith(tester, (v) => withCutoff(v, perPlace: {'p2': {'canTakeBack': true, ...openPlace}, 'p3': {'canTakeBack': true, ...openPlace}}), now: closeAt.add(const Duration(hours: 1)));
    expect(find.text(changesCloseText(L10nEn(), closeAt, 'en')), findsOneWidget);
    expect(find.text(L10nEn().tcChangesClosed), findsNothing);
    for (final id in ['p2', 'p3']) {
      expect(find.byKey(k('placeTakeBack-$id')), findsOneWidget);
      expect(find.byKey(k('placeSendElse-$id')), findsOneWidget);
    }
    await h.finish();
  });

  testWidgets('phone clock behind but the server blocks with the cut-off reason: closed sentence, rename stays', (tester) async {
    final h = await openWith(tester, (v) => withCutoff(v, perPlace: {'p2': closedPlace, 'p3': closedPlace}), now: closeAt.subtract(const Duration(days: 1)));
    expect(find.text(L10nEn().tcChangesClosed), findsOneWidget);
    expect(find.textContaining('Changes close'), findsNothing);
    for (final id in ['p2', 'p3']) {
      expect(find.byKey(k('placeTakeBack-$id')), findsNothing);
      expect(find.byKey(k('placeSendElse-$id')), findsNothing);
      expect(find.byKey(k('placeRename-$id')), findsOneWidget);
    }
    await h.finish();
  });

  testWidgets('the server says nothing about taking back: the phone clock decides', (tester) async {
    const silent = {'canTakeBack': false, 'canRename': true, 'takeBackBlock': null};
    final h = await openWith(tester, (v) => withCutoff(v, perPlace: {'p2': silent, 'p3': silent}), now: closeAt.add(const Duration(hours: 1)));
    expect(find.text(L10nEn().tcChangesClosed), findsOneWidget);
    await h.finish();
  });

  testWidgets('after the cut-off, a guest who has not been sent a place can still be sent one', (tester) async {
    final h = await openWith(tester, (v) => withCutoff(v, perPlace: {'p2': closedPlace, 'p3': closedPlace}), now: closeAt.add(const Duration(hours: 1)));
    expect(find.byKey(k('sendPlaces')), findsOneWidget);
    await h.finish();
  });

  testWidgets('an older API without canRename: canTakeBack shows rename', (tester) async {
    final h = await open(tester);
    expect(find.byKey(k('placeRename-p2')), findsOneWidget);
    await h.finish();
    // a closed place without canRename reads as canTakeBack (false): no rename
    final h2 = await openWith(tester, (v) => withCutoff(v, perPlace: {'p2': {'canTakeBack': false, 'takeBackBlock': 'PLACE_CHANGES_CLOSED'}}));
    expect(find.byKey(k('placeRename-p2')), findsNothing);
    await h2.finish();
  });

  for (final lang in ['en', 'my']) {
    testWidgets('PLACE_CHANGES_CLOSED has its own sentence and reloads ($lang)', (tester) async {
      final t = lang == 'my' ? L10nMy() : L10nEn();
      final h = await openWith(tester, (v) => withCutoff(v, perPlace: {'p2': openPlace, 'p3': openPlace}), lang: lang, more: (a) => a.takeBackError = ApiException(409, 'x', reasonCode: 'PLACE_CHANGES_CLOSED'));
      final api = h.api as PlacesApi;
      final before = api.viewCalls;
      await tester.tap(find.byKey(k('placeTakeBack-p2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(k('takeBackConfirm')));
      await tester.pumpAndSettle();
      expect(find.text(t.tcErrChangesClosed), findsOneWidget);
      expect(t.tcErrChangesClosed, isNot(t.shErrFailed));
      expect(api.viewCalls, greaterThan(before));
      await h.finish();
    });
  }

  testWidgets('PLACE_CHANGES_CLOSED from send to someone else shows its sentence in the dialog and reloads', (tester) async {
    final h = await openWith(tester, (v) => withCutoff(v, perPlace: {'p2': openPlace, 'p3': openPlace}), more: (a) => a.sendError = ApiException(409, 'x', reasonCode: 'PLACE_CHANGES_CLOSED'));
    final api = h.api as PlacesApi;
    final before = api.viewCalls;
    await tester.tap(find.byKey(k('placeSendElse-p3')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(k('sendElsePhone')), '09733333333');
    await tester.tap(find.byKey(k('sendElseConfirm')));
    await tester.pumpAndSettle();
    expect(find.text(L10nEn().tcErrChangesClosed), findsOneWidget);
    expect(api.viewCalls, greaterThan(before));
    await h.finish();
  });

  testWidgets('the picker follows the shared rule: a per-table table that became unavailable is tidied as tidyWholeTables says', (tester) async {
    final api = await picker.pumpTables(tester);
    await picker.zoomIn(tester);
    await picker.tapPlace(tester, 'T:2:5'); // priced per table: the whole table
    await picker.tapPlace(tester, 'T:4:3'); // by the seat: itself
    expect(find.byKey(const Key('chip-T:2')), findsOneWidget);
    expect(find.byKey(const Key('chip-T:4:3')), findsOneWidget);

    // What the shared rule says for the same selection once one place of table 2 is taken
    final lay = picker.layout;
    final selected = [lay.seatByKey('T:2:5')!.index, lay.seatByKey('T:4:3')!.index];
    final table2 = lay.tableByKey('T:2')!;
    final taken = lay.seatByKey('T:2:1')!.index;
    bool soldWhole(int i) => i < 30; // tables 1-3 are sold whole, table 4 by the seat
    final expected = tidyWholeTables(lay, selected, soldWhole, (i) => i != taken);
    expect(table2.places.length, 10);
    expect(expected.lost, [selected[0]]);
    expect(expected.kept, [selected[1]]);

    api.status = 'A' * 10 + 'T' + 'A' * 23; // place 1 of table 2 taken
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chip-T:2')), findsNothing, reason: 'the whole table is lost as a whole');
    expect(find.byKey(const Key('chip-T:4:3')), findsOneWidget, reason: 'a by-the-seat place stays');
    expect(find.textContaining('Just taken: Ballroom · Table 2'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  final sweep = <String, ({List<Map<String, dynamic>> places, Map<String, Map<String, dynamic>> per, bool past})>{
    'places with the cut-off line': (places: fiveStates, per: {'p2': openPlace, 'p3': openPlace}, past: false),
    'places after the cut-off': (places: fiveStates, per: {'p2': closedPlace, 'p3': closedPlace}, past: true),
  };
  for (final lang in ['en', 'my']) {
    for (final e in sweep.entries) {
      testWidgets('large text: ${e.key} has no overflow at 390x844, scale 2.0, $lang', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final errors = <String>[];
        final previous = FlutterError.onError;
        final h = await openWith(tester, (v) => withCutoff(v, perPlace: e.value.per), lang: lang, now: e.value.past ? closeAt.add(const Duration(hours: 1)) : null);
        tester.view.physicalSize = const Size(390 * 3, 844 * 3);
        FlutterError.onError = (d) => errors.add(d.toDiagnosticsNode().toStringDeep().split('\n').where((l) => l.contains('overflowed') || l.contains('package:user_app')).take(6).join(' / '));
        try {
          await tester.pump(const Duration(milliseconds: 600));
          for (var n = 0; n < 6; n++) {
            await tester.drag(find.byType(Scrollable).first, const Offset(0, -350), warnIfMissed: false);
            await tester.pump(const Duration(milliseconds: 100));
          }
          expect(errors, isEmpty);
        } finally {
          FlutterError.onError = previous;
        }
        await h.finish();
      });
    }
  }
}
