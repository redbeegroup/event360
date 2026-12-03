import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'crew_test.dart';

Future<void> _menu(WidgetTester tester, String item) async {
  await tester.tap(find.byType(PopupMenuButton<String>));
  await tester.pumpAndSettle();
  await tester.tap(find.text(item));
  await tester.pumpAndSettle();
}

String _fieldText(WidgetTester tester, int i) => tester.widget<TextField>(find.byType(TextField).at(i)).controller!.text;

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('my');
  });

  group('the device name typed with an event code is kept', () {
    testWidgets('changing the gate: the name field still holds it, and only the gate changes', (tester) async {
      await pumpCrew(tester, prefs: readySession());
      expect(find.text('Side door · Gate phone'), findsOneWidget);
      await _menu(tester, 'Change event or gate');
      expect(find.text('Gate setup'), findsOneWidget);
      expect(_fieldText(tester, 1), 'Gate phone', reason: 'the name typed with the code');
      await tester.enterText(find.byType(TextField).at(0), 'VIP entrance');
      await tester.tap(find.text('Start scanning'));
      await tester.pumpAndSettle();
      expect(find.text('VIP entrance · Gate phone'), findsOneWidget, reason: 'not "Crew device"');
    });

    testWidgets('signed out and in again with the code: the name field holds it', (tester) async {
      await pumpCrew(tester);
      await tester.tap(find.text('Event code'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'K7QM-4XRT');
      await tester.enterText(find.byType(TextField).at(1), 'Gate phone');
      await tester.tap(find.text('Start with this code'));
      await tester.pumpAndSettle();
      expect(find.text('Side door · Gate phone'), findsOneWidget);
      await _menu(tester, 'Sign out');
      await tester.tap(find.text('Event code'));
      await tester.pumpAndSettle();
      expect(_fieldText(tester, 1), 'Gate phone');
      await tester.enterText(find.byType(TextField).first, 'K7QM-4XRT');
      await tester.tap(find.text('Start with this code'));
      await tester.pumpAndSettle();
      expect(find.text('Side door · Gate phone'), findsOneWidget, reason: 'not "Crew device"');
    });

    testWidgets('a name never typed still falls back to "Crew device", which is never kept as the typed name', (tester) async {
      await pumpCrew(tester);
      await tester.tap(find.text('Event code'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'K7QM-4XRT');
      await tester.tap(find.text('Start with this code'));
      await tester.pumpAndSettle();
      expect(find.text('Side door · Crew device'), findsOneWidget);
      await _menu(tester, 'Change event or gate');
      expect(_fieldText(tester, 1), '', reason: 'the field stays empty and shows its hint');
      expect(find.text('e.g. Gate A phone'), findsOneWidget);
      await tester.tap(find.text('Start scanning'));
      await tester.pumpAndSettle();
      await _menu(tester, 'Sign out');
      await tester.tap(find.text('Event code'));
      await tester.pumpAndSettle();
      expect(_fieldText(tester, 1), '', reason: 'nor at sign-in');
    });

    testWidgets('only the trimmed typed text is kept; a name cleared by staff is not brought back', (tester) async {
      await pumpCrew(tester, prefs: readySession());
      await _menu(tester, 'Change event or gate');
      await tester.enterText(find.byType(TextField).at(1), '  Door 3 tablet  ');
      await tester.tap(find.text('Start scanning'));
      await tester.pumpAndSettle();
      expect(find.text('Side door · Door 3 tablet'), findsOneWidget);
      await _menu(tester, 'Change event or gate');
      expect(_fieldText(tester, 1), 'Door 3 tablet');
      await tester.enterText(find.byType(TextField).at(1), '');
      await tester.tap(find.text('Start scanning'));
      await tester.pumpAndSettle();
      expect(find.text('Side door · Crew device'), findsOneWidget);
      await _menu(tester, 'Change event or gate');
      expect(_fieldText(tester, 1), '', reason: 'staff emptied it; the hint shows');
    });
  });
}
