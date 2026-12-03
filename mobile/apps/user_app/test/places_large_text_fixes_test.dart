import 'package:event360_core/event360_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'event_guide_test.dart' hide main;
import 'places_fixes_test.dart' show tapSend, tick;
import 'places_test.dart' hide main;

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('my');
  });

  void bigText(WidgetTester tester) {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  Future<void> openRename(WidgetTester tester, Harness h) async {
    await tester.tap(find.byKey(k('placeRename-p2')));
    await tester.pumpAndSettle();
  }

  group('large text on My places (D1, D2, D3)', () {
    testWidgets('D1: the state label never breaks inside a word at 2x', (tester) async {
      bigText(tester);
      final h = await open(tester);
      tester.view.physicalSize = const Size(360 * 3, 2400 * 3);
      await tester.pumpAndSettle();
      final opened = find.descendant(of: find.byKey(k('placeState-p3')), matching: find.text('Opened'));
      final sent = find.descendant(of: find.byKey(k('placeState-p2')), matching: find.text('Sent'));
      expect(tester.getSize(opened).height, tester.getSize(sent).height, reason: '"Opened" is one line, like "Sent"');
      await h.finish();
    });

    testWidgets('D2: stacked action buttons keep a gap at 2x', (tester) async {
      bigText(tester);
      final h = await open(tester);
      final a = tester.getRect(find.byKey(k('placeTakeBack-p3')));
      final b = tester.getRect(find.byKey(k('placeRename-p3')));
      expect(b.top, greaterThan(a.bottom), reason: 'stacked');
      expect(b.top - a.bottom, greaterThanOrEqualTo(8));
      await h.finish();
    });

    testWidgets('D3: dialog buttons stack full width at 2x', (tester) async {
      bigText(tester);
      final h = await open(tester);
      await tester.tap(find.byKey(k('placeTakeBack-p2')));
      await tester.pumpAndSettle();
      final confirm = tester.getRect(find.byKey(k('takeBackConfirm')));
      final cancel = tester.getRect(find.widgetWithText(TextButton, 'Cancel'));
      expect(confirm.width, cancel.width, reason: 'same full width');
      expect(confirm.top >= cancel.bottom || cancel.top >= confirm.bottom, isTrue, reason: 'stacked');
      final dialog = tester.getRect(find.byType(AlertDialog));
      expect(confirm.width, greaterThan(dialog.width * 0.6));
      await h.finish();
    });
  });

  group('Change name sheet (D5, D6, D7)', () {
    testWidgets('D5: the masked number has room above the Name label', (tester) async {
      final h = await open(tester);
      await openRename(tester, h);
      final helper = tester.getRect(find.descendant(of: find.byType(AlertDialog), matching: find.text('•••• 1111')));
      final name = tester.getRect(find.byKey(k('sendElseName')));
      expect(name.top - helper.bottom, greaterThanOrEqualTo(12));
      await h.finish();
    });

    testWidgets('D6: a refused number stops showing its error as soon as it is edited', (tester) async {
      final h = await open(tester);
      await openRename(tester, h);
      await tester.enterText(find.byKey(k('sendElsePhone')), '09711112222');
      await tester.tap(find.byKey(k('sendElseConfirm')));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byKey(k('sendElsePhone'))).decoration!.errorText, isNotNull);
      await tester.enterText(find.byKey(k('sendElsePhone')), '0971111222');
      await tester.pump();
      expect(tester.widget<TextField>(find.byKey(k('sendElsePhone'))).decoration!.errorText, isNull);
      await h.finish();
    });

    testWidgets('D6: a refused name stops showing its error as soon as it is edited', (tester) async {
      final h = await open(tester);
      await openRename(tester, h);
      await tester.enterText(find.byKey(k('sendElsePhone')), '09711111111');
      await tester.enterText(find.byKey(k('sendElseName')), 'Ko 09 7812 3456');
      await tester.tap(find.byKey(k('sendElseConfirm')));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byKey(k('sendElseName'))).decoration!.errorText, isNotNull);
      await tester.enterText(find.byKey(k('sendElseName')), 'Ko Aung');
      await tester.pump();
      expect(tester.widget<TextField>(find.byKey(k('sendElseName'))).decoration!.errorText, isNull);
      await h.finish();
    });

    testWidgets('D7: saving an unchanged name closes the sheet without calling the server or showing an error', (tester) async {
      final h = await open(tester);
      final api = h.api as PlacesApi;
      await openRename(tester, h);
      await tester.enterText(find.byKey(k('sendElsePhone')), '09711111111');
      await tester.tap(find.byKey(k('sendElseConfirm')));
      await tester.pumpAndSettle();
      expect(api.sentTo, isEmpty);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('This place is already with that number'), findsNothing);
      expect(find.text('Name changed'), findsNothing);
      await h.finish();
    });

    testWidgets('D7: send-to with the same guest still shows the SAME_GUEST sentence', (tester) async {
      final h = await open(tester, more: (a) => a.sendError = ApiException(409, 'x', reasonCode: 'SAME_GUEST'));
      await tester.tap(find.byKey(k('placeSendElse-p3')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(k('sendElsePhone')), '09722222222');
      await tester.tap(find.byKey(k('sendElseConfirm')));
      await tester.pumpAndSettle();
      expect(find.text('This place is already with that number'), findsOneWidget);
      await h.finish();
    });
  });

  for (final lang in ['en', 'my']) {
    testWidgets('D3: the Send anyway button is a full-width rectangle, not a squeezed pill, at 2x, $lang', (tester) async {
      bigText(tester);
      final h = await open(tester, lang: lang, places: threeToSend, route: '/event/e1/places/send');
      for (final id in ['s1', 's2', 's3']) {
        await tick(tester, id);
        await tester.enterText(find.byKey(k('sendPhone-$id')), '0971111111${id.substring(1)}');
      }
      await tapSend(tester);
      final button = find.byKey(k('sendAnyway'));
      expect(button, findsOneWidget);
      final style = tester.widget<FilledButton>(button).style!;
      final shape = style.shape!.resolve(<WidgetState>{});
      expect(shape, isNot(isA<StadiumBorder>()), reason: 'a wrapped label in a pill looks squeezed');
      final padding = style.padding!.resolve(<WidgetState>{})! as EdgeInsets;
      expect(padding.horizontal, lessThanOrEqualTo(32), reason: 'room for the label');
      expect(padding.vertical, greaterThanOrEqualTo(16), reason: 'comfortable when the label wraps');
      final dialog = tester.getRect(find.byType(AlertDialog));
      expect(tester.getRect(button).width, greaterThan(dialog.width * 0.6));
      await h.finish();
    });
  }
}
