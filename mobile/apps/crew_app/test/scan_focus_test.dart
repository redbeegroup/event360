import 'package:crew_app/app/checkin_controller.dart';
import 'package:crew_app/widgets/qr_scanner_view.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'door_notice_test.dart';

bool _focused(WidgetTester tester, String key) =>
    tester.widget<EditableText>(find.descendant(of: find.byKey(Key(key)), matching: find.byType(EditableText))).focusNode.hasFocus;

bool _manualFocused(WidgetTester tester) => _focused(tester, 'manualInput');

/// A typed scan as a keyboard-wedge scanner sends it: text into the focused input, then Enter.
Future<void> _wedgeScan(WidgetTester tester, String code) async {
  tester.testTextInput.enterText(code);
  await tester.runAsync(() async {
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await pumpEventQueueFor();
  });
  await tester.pumpAndSettle();
}

/// A point on the camera area well above the result card (which sits at its bottom).
Offset _cameraSpot(WidgetTester tester) => tester.getTopLeft(find.byType(QrScannerView)) + const Offset(40, 40);

String _resultText(WidgetTester tester) =>
    tester.widgetList<Text>(find.descendant(of: find.byKey(const Key('result')), matching: find.byType(Text))).map((t) => t.data ?? '').join(' | ');

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('my');
  });

  group('typed codes are never lost', () {
    testWidgets('input in use: a mouse click on the camera while an accepted card shows keeps the focus; the next typed code is handled', (tester) async {
      final (api, _, _) = await pumpDevice(tester);
      await tester.tap(find.byKey(const Key('manualInput')));
      await tester.pumpAndSettle();
      await _wedgeScan(tester, 'first.qr');
      expect(find.byKey(const Key('result')), findsOneWidget);
      expect(_resultText(tester), contains('Checked in'), reason: 'an accepted card: ${_resultText(tester)}');
      await tester.tapAt(_cameraSpot(tester), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(_manualFocused(tester), isTrue, reason: 'a click outside the field must not take its focus while staff use it');
      // the scanner types the next code while the card still shows: it is handled, and its card replaces the first
      await _wedgeScan(tester, 'void.qr');
      expect(api.scans, ['first.qr', 'void.qr'], reason: 'the typed code reached the door, not lost');
      expect(find.byKey(const Key('result')), findsOneWidget);
      expect(_resultText(tester), isNot(contains('Checked in')), reason: 'the new card replaced the accepted one: ${_resultText(tester)}');
      expect(_manualFocused(tester), isTrue);
    });

    testWidgets('input in use: a mouse click elsewhere on the screen keeps the focus', (tester) async {
      await pumpDevice(tester);
      await tester.tap(find.byKey(const Key('manualInput')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('attendance')), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(_manualFocused(tester), isTrue, reason: 'mouse on the attendance row');
      await tester.tapAt(_cameraSpot(tester), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(_manualFocused(tester), isTrue, reason: 'mouse on the camera');
    });

    testWidgets('input in use: a finger tap elsewhere puts the keyboard away, and a closing card does not bring it back', (tester) async {
      final (_, c, qr) = await pumpDevice(tester);
      await loadList(tester, c);
      await tester.tap(find.byKey(const Key('manualInput')));
      await tester.pumpAndSettle();
      expect(_manualFocused(tester), isTrue);
      await tester.tapAt(_cameraSpot(tester), kind: PointerDeviceKind.touch);
      await tester.pumpAndSettle();
      expect(_manualFocused(tester), isFalse, reason: 'a finger tap outside closes the keyboard');
      // a camera scan and its card closing leave the keyboard away
      await tester.runAsync(() => c.read(checkinProvider.notifier).scan(qr));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('result')), kind: PointerDeviceKind.touch);
      await tester.pumpAndSettle();
      expect(_manualFocused(tester), isFalse);
      // tapping the input again makes it ready as before
      await tester.tap(find.byKey(const Key('manualInput')));
      await tester.pumpAndSettle();
      expect(_manualFocused(tester), isTrue);
    });

    testWidgets('input in use: a finger tap while a result card shows keeps the input ready for the next typed code', (tester) async {
      final (api, _, _) = await pumpDevice(tester);
      await tester.tap(find.byKey(const Key('manualInput')));
      await tester.pumpAndSettle();
      await _wedgeScan(tester, 'first.qr');
      expect(find.byKey(const Key('result')), findsOneWidget);
      await tester.tapAt(_cameraSpot(tester), kind: PointerDeviceKind.touch);
      await tester.pumpAndSettle();
      expect(_manualFocused(tester), isTrue);
      await _wedgeScan(tester, 'void.qr');
      expect(api.scans, ['first.qr', 'void.qr']);
    });

    testWidgets('input never used: no tap anywhere gives it the focus (no keyboard for camera-only staff)', (tester) async {
      final (_, c, qr) = await pumpDevice(tester);
      await loadList(tester, c);
      for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
        await tester.tapAt(_cameraSpot(tester), kind: kind);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('attendance')), kind: kind);
        await tester.pumpAndSettle();
        expect(_manualFocused(tester), isFalse, reason: '$kind');
      }
      // a scan and its card closing do not focus it either
      await tester.runAsync(() => c.read(checkinProvider.notifier).scan(qr));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('result')), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(_manualFocused(tester), isFalse);
      expect(FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<TextField>(), isNull, reason: 'no text field has focus');
    });

    for (final used in [true, false]) {
      testWidgets('lookup screen on top: its field keeps the focus; back, the scan input is focused only if it was in use (used: $used)', (tester) async {
        await pumpDevice(tester);
        if (used) {
          await tester.tap(find.byKey(const Key('manualInput')));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.byTooltip('Find guest'), kind: PointerDeviceKind.mouse); // a finger tap would put the keyboard away for good
        await tester.pumpAndSettle();
        expect(_focused(tester, 'lookupInput'), isTrue);
        await tester.tapAt(const Offset(200, 600), kind: PointerDeviceKind.mouse); // a click on the lookup screen's empty space
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('manualInput')), findsNothing, reason: 'still on the lookup screen');
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('lookupInput')), findsNothing);
        expect(_manualFocused(tester), used);
        if (used) {
          await tester.tapAt(_cameraSpot(tester), kind: PointerDeviceKind.mouse);
          await tester.pumpAndSettle();
          expect(_manualFocused(tester), isTrue, reason: 'in use again: a click does not take it');
        }
      });
    }
  });
}
