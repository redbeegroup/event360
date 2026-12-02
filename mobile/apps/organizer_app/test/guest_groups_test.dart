import 'dart:async';

import 'package:event360_core/event360_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'widget_test.dart' hide main;

/// Opens the Guests tab of the one event, with the conference guide on unless [guide] is false.
Future<FakeApi> open(WidgetTester tester, {String role = 'ORG_OWNER', String lang = 'en', bool guide = true, String status = 'PUBLISHED', void Function(FakeApi)? setup}) async {
  final api = await pumpApp(tester, role: role, lang: lang, eventOpen: true, configure: (a) {
    a.eventStatus = status;
    if (guide) a.useGuide();
    setup?.call(a);
  });
  await tester.tap(find.text('Inya Lake Live o1'));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('tabGuests')));
  await tester.pumpAndSettle();
  return api;
}

Future<void> openRow(WidgetTester tester, String id) async {
  await tester.tap(find.byKey(Key('guestRow-$id')));
  await tester.pumpAndSettle();
}

Finder inRow(String id, String text) => find.descendant(of: find.byKey(Key('guestGroups-$id')), matching: find.text(text));
Finder inSheet(String text) => find.descendant(of: find.byKey(const Key('sheetGroups')), matching: find.text(text));

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('my');
  });

  testWidgets('guide off: no labels, filter or group controls', (tester) async {
    final api = await open(tester, guide: false);
    expect(find.byKey(const Key('guestRow-a1')), findsOneWidget);
    expect(find.byKey(const Key('groupFilterAll')), findsNothing);
    expect(find.byKey(const Key('guestGroups-a1')), findsNothing);
    expect(find.textContaining('Speakers'), findsNothing);
    await openRow(tester, 'a2');
    expect(find.byKey(const Key('sheetGroups')), findsNothing);
    expect(find.byKey(const Key('groupsChange')), findsNothing);
    expect(find.byKey(const Key('groupsReset')), findsNothing);
    expect(api.calls.where((c) => c.startsWith('group:')), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('detail failing keeps the tab as it is today: no labels, filter or controls', (tester) async {
    await open(tester, setup: (a) => a.detailError = ApiException(500, 'down'));
    expect(find.byKey(const Key('guestRow-a1')), findsOneWidget);
    expect(find.byKey(const Key('groupFilterAll')), findsNothing);
    expect(find.byKey(const Key('guestGroups-a1')), findsNothing);
    expect(find.byKey(const Key('guestsDetailFailed')), findsOneWidget, reason: 'not mistaken for "no groups"');
    await openRow(tester, 'a1');
    expect(find.byKey(const Key('groupsChange')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('labels on rows and in the sheet, set by hand marked', (tester) async {
    await open(tester);
    expect(inRow('a1', 'Speakers'), findsOneWidget);
    expect(inRow('a2', 'Press'), findsOneWidget);
    expect(inRow('a4', 'Speakers'), findsOneWidget);
    expect(inRow('a4', 'Press'), findsOneWidget);
    expect(find.byKey(const Key('guestByHand-a2')), findsOneWidget);
    expect(find.byKey(const Key('guestByHand-a1')), findsNothing);
    expect(find.byKey(const Key('guestByHand-a4')), findsNothing);
    await openRow(tester, 'a2');
    expect(inSheet('Press'), findsOneWidget);
    expect(find.byKey(const Key('sheetByHand')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('labels read in Myanmar where the group has a Myanmar name', (tester) async {
    await open(tester, lang: 'my');
    expect(inRow('a1', 'ဟောပြောသူများ'), findsOneWidget);
    expect(inRow('a2', 'Press'), findsOneWidget, reason: 'no Myanmar name: the English one');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('filter uses the server: id sent, All restores, counts follow, search and Not checked in combine', (tester) async {
    final api = await open(tester);
    expect(find.text('2 of 5 checked in'), findsOneWidget);
    expect(find.byKey(const Key('groupFilter-g1')), findsOneWidget);
    expect(find.byKey(const Key('groupFilter-g2')), findsOneWidget);
    await tester.tap(find.byKey(const Key('groupFilter-g1')));
    await tester.pumpAndSettle();
    expect(api.calls, contains('group:g1'));
    expect(find.byKey(const Key('guestRow-a1')), findsOneWidget);
    expect(find.byKey(const Key('guestRow-a4')), findsOneWidget);
    expect(find.byKey(const Key('guestRow-a2')), findsNothing, reason: 'Press only');
    expect(find.byKey(const Key('guestRow-a3')), findsNothing);
    expect(find.text('Speakers: 1 of 2 checked in'), findsOneWidget, reason: 'the header follows the list shown (a4 is in, a1 is not) and names the group');
    // The two existing filters work on the group's list.
    await tester.tap(find.byKey(const Key('guestFilterNotIn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('guestRow-a1')), findsOneWidget);
    expect(find.byKey(const Key('guestRow-a4')), findsNothing);
    expect(find.text('Speakers: 1 of 2 checked in'), findsOneWidget);
    await tester.tap(find.byKey(const Key('guestFilterNotIn')));
    await tester.enterText(find.byKey(const Key('guestSearch')), 'bo bo');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('guestRow-a4')), findsOneWidget);
    expect(find.byKey(const Key('guestRow-a1')), findsNothing);
    await tester.enterText(find.byKey(const Key('guestSearch')), '');
    await tester.tap(find.byKey(const Key('groupFilter-g2')));
    await tester.pumpAndSettle();
    expect(api.calls, contains('group:g2'));
    expect(find.byKey(const Key('guestRow-a2')), findsOneWidget);
    expect(find.byKey(const Key('guestRow-a1')), findsNothing);
    await tester.tap(find.byKey(const Key('groupFilterAll')));
    await tester.pumpAndSettle();
    for (final id in ['a1', 'a2', 'a3', 'a4', 'a5', 'a6']) {
      expect(find.byKey(Key('guestRow-$id')), findsOneWidget);
    }
    expect(find.text('2 of 5 checked in'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a group list that fails to load keeps the filter row, so All is still one tap away', (tester) async {
    final api = await open(tester);
    api.groupListError = ApiException(500, 'down');
    await tester.tap(find.byKey(const Key('groupFilter-g2')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('groupFilterAll')), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    await tester.tap(find.byKey(const Key('groupFilterAll')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('guestRow-a1')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('change groups: ticks, Save, labels update in the sheet and the row', (tester) async {
    final api = await open(tester);
    await openRow(tester, 'a1');
    expect(find.byKey(const Key('groupsChange')), findsOneWidget);
    await tester.tap(find.byKey(const Key('groupsChange')));
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(find.byKey(const Key('groupTick-g1'))).value, isTrue);
    expect(tester.widget<CheckboxListTile>(find.byKey(const Key('groupTick-g2'))).value, isFalse);
    await tester.tap(find.byKey(const Key('groupTick-g2')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('groupTick-g1')));
    await tester.pump();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('groupsSave')));
    await tester.pumpAndSettle();
    expect(api.calls.where((c) => c.startsWith('setGroups')), ['setGroups:a1:g2']);
    expect(find.byKey(const Key('groupsSave')), findsNothing, reason: 'the picker closed');
    expect(inSheet('Press'), findsOneWidget);
    expect(inSheet('Speakers'), findsNothing);
    expect(find.byKey(const Key('sheetByHand')), findsOneWidget);
    expect(inRow('a1', 'Press'), findsOneWidget);
    expect(find.byKey(const Key('guestByHand-a1')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('saving shows a busy state and cannot be sent twice', (tester) async {
    final api = await open(tester, setup: (a) => a.groupsGate = Completer<void>());
    await openRow(tester, 'a1');
    await tester.tap(find.byKey(const Key('groupsChange')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('groupTick-g2')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('groupsSave')));
    await tester.pump();
    expect(find.byKey(const Key('groupsSaving')), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const Key('groupsSave'))).onPressed, isNull);
    await tester.tap(find.byKey(const Key('groupsSave')), warnIfMissed: false);
    await tester.pump();
    await tester.binding.handlePopRoute(); // the back button does not close it either
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('groupsSave')), findsOneWidget);
    api.groupsGate!.complete();
    await tester.pumpAndSettle();
    expect(api.calls.where((c) => c.startsWith('setGroups')).length, 1);
    expect(find.byKey(const Key('groupsSave')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('reset to ticket type: only when set by hand; labels go back and the mark goes', (tester) async {
    final api = await open(tester);
    await openRow(tester, 'a1');
    expect(find.byKey(const Key('groupsReset')), findsNothing);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await openRow(tester, 'a2');
    expect(find.byKey(const Key('groupsReset')), findsOneWidget);
    await tester.tap(find.byKey(const Key('groupsReset')));
    await tester.pumpAndSettle();
    expect(api.calls.where((c) => c.startsWith('resetGroups')), ['resetGroups:a2']);
    expect(inSheet('Speakers'), findsOneWidget);
    expect(inSheet('Press'), findsNothing);
    expect(find.byKey(const Key('sheetByHand')), findsNothing);
    expect(find.byKey(const Key('groupsReset')), findsNothing);
    expect(inRow('a2', 'Speakers'), findsOneWidget);
    expect(find.byKey(const Key('guestByHand-a2')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('finance sees labels only (the filter works, no change or reset)', (tester) async {
    await open(tester, role: 'ORG_FINANCE');
    expect(inRow('a2', 'Press'), findsOneWidget);
    expect(find.byKey(const Key('groupFilter-g1')), findsOneWidget);
    await tester.tap(find.byKey(const Key('groupFilter-g1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('guestRow-a1')), findsOneWidget);
    await tester.tap(find.byKey(const Key('groupFilterAll')));
    await tester.pumpAndSettle();
    await openRow(tester, 'a2');
    expect(inSheet('Press'), findsOneWidget);
    expect(find.byKey(const Key('sheetByHand')), findsOneWidget);
    expect(find.byKey(const Key('groupsChange')), findsNothing);
    expect(find.byKey(const Key('groupsReset')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  for (final status in ['COMPLETED', 'CANCELLED', 'ONGOING']) {
    testWidgets('$status event: labels stay, no change controls', (tester) async {
      await open(tester, status: status);
      expect(inRow('a2', 'Press'), findsOneWidget);
      await openRow(tester, 'a2');
      expect(inSheet('Press'), findsOneWidget);
      expect(find.byKey(const Key('groupsChange')), findsNothing);
      expect(find.byKey(const Key('groupsReset')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final lang in ['en', 'my']) {
    testWidgets('a refused change says so in plain words ($lang), never the server text, and the list is reloaded', (tester) async {
      final api = await open(tester, lang: lang, setup: (a) => a.groupsError = ApiException(409, 'Cannot edit an event that is COMPLETED'));
      final before = api.attendeesCalls;
      await openRow(tester, 'a1');
      await tester.tap(find.byKey(const Key('groupsChange')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('groupTick-g2')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('groupsSave')));
      await tester.pumpAndSettle();
      final t = lang == 'en' ? 'Groups can no longer be changed for this event.' : 'ဤပွဲအတွက် အုပ်စုများကို ပြောင်း၍ မရတော့ပါ။';
      expect(find.text(t), findsOneWidget);
      expect(find.textContaining('COMPLETED'), findsNothing);
      expect(find.textContaining('Cannot edit'), findsNothing);
      expect(api.attendeesCalls, greaterThan(before), reason: 'the list was refreshed');
      // free to try again
      expect(tester.widget<FilledButton>(find.byKey(const Key('groupsSave'))).onPressed, isNotNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('another failure reads as the app says it everywhere else; a refused reset shows in the sheet', (tester) async {
    final api = await open(tester, setup: (a) => a.groupsError = ApiException(500, 'boom: internal'));
    await openRow(tester, 'a2');
    await tester.tap(find.byKey(const Key('groupsReset')));
    await tester.pumpAndSettle();
    expect(find.text('Something went wrong. Try again.'), findsOneWidget);
    expect(find.textContaining('boom'), findsNothing);
    api.groupsError = ApiException(409, 'Cannot edit an event that is COMPLETED');
    await tester.tap(find.byKey(const Key('groupsReset')));
    await tester.pumpAndSettle();
    expect(find.text('Groups can no longer be changed for this event.'), findsOneWidget);
    expect(inSheet('Press'), findsOneWidget, reason: 'nothing changed');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('both lists are invalidated after a change (the filtered list too)', (tester) async {
    final api = await open(tester);
    await tester.tap(find.byKey(const Key('groupFilter-g1')));
    await tester.pumpAndSettle();
    await openRow(tester, 'a1');
    await tester.tap(find.byKey(const Key('groupsChange')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('groupTick-g1'))); // off
    await tester.pump();
    await tester.tap(find.byKey(const Key('groupsSave')));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(api.calls.where((c) => c == 'group:g1').length, 2, reason: 'the filtered list was fetched again');
    expect(find.byKey(const Key('guestRow-a1')), findsNothing, reason: 'a1 left the group');
    await tester.tap(find.byKey(const Key('groupFilterAll')));
    await tester.pumpAndSettle();
    expect(inRow('a1', 'Speakers'), findsNothing);
    expect(api.attendeesCalls, greaterThan(1));
    await tester.pumpWidget(const SizedBox());
  });

  double contrast(Color a, Color b) {
    final la = a.computeLuminance(), lb = b.computeLuminance();
    return (la > lb ? la + 0.05 : lb + 0.05) / ((la > lb ? lb : la) + 0.05);
  }

  for (final dark in [false, true]) {
    testWidgets('the selected group chip is readable (${dark ? 'dark' : 'light'} theme)', (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = dark ? Brightness.dark : Brightness.light;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await open(tester);
      await tester.tap(find.byKey(const Key('groupFilter-g1')));
      await tester.pumpAndSettle();
      final chip = tester.widget<ChoiceChip>(find.byKey(const Key('groupFilter-g1')));
      final fill = Theme.of(tester.element(find.byKey(const Key('groupFilter-g1')))).chipTheme.selectedColor!;
      expect(contrast(chip.labelStyle!.color!, fill), greaterThanOrEqualTo(4.5));
      await tester.pumpWidget(const SizedBox());
    });
  }

  Future<void> pullToRefresh(WidgetTester tester) async {
    await tester.fling(find.byType(ListView).first, const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
  }

  testWidgets('a group deleted in the portal while its filter is on: the list falls back to All and the chip goes', (tester) async {
    final api = await open(tester);
    await tester.tap(find.byKey(const Key('groupFilter-g2')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('guestRow-a2')), findsOneWidget);
    final before = api.detailCalls;
    api.eventGroups.removeWhere((g) => g['id'] == 'g2');
    await pullToRefresh(tester);
    expect(api.detailCalls, greaterThan(before), reason: 'pull to refresh fetches the event again');
    expect(find.byKey(const Key('groupFilter-g2')), findsNothing);
    expect(find.byKey(const Key('groupFilter-g1')), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    expect(find.byKey(const Key('guestRow-a1')), findsOneWidget);
    expect(find.byKey(const Key('guestRow-a3')), findsOneWidget, reason: 'All again');
    expect(find.text('2 of 5 checked in'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('saving with a group that was deleted says so, fetches the event again and stops offering it', (tester) async {
    final api = await open(tester);
    await openRow(tester, 'a1');
    await tester.tap(find.byKey(const Key('groupsChange')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('groupTick-g2')));
    await tester.pump();
    await tester.pumpAndSettle();
    final before = api.detailCalls;
    api.eventGroups.removeWhere((g) => g['id'] == 'g2');
    await tester.tap(find.byKey(const Key('groupsSave')));
    await tester.pumpAndSettle();
    expect(find.text('That group no longer exists. The list has been refreshed.'), findsOneWidget);
    expect(find.text('Something went wrong. Try again.'), findsNothing);
    expect(api.detailCalls, greaterThan(before));
    expect(find.byKey(const Key('groupTick-g2')), findsNothing);
    expect(find.byKey(const Key('groupTick-g1')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  for (final filtered in [false, true]) {
    testWidgets('the guide switched off in the portal (${filtered ? 'filter on' : 'no filter'}): after a refresh no labels, filter or controls', (tester) async {
      final api = await open(tester);
      if (filtered) {
        await tester.tap(find.byKey(const Key('groupFilter-g1')));
        await tester.pumpAndSettle();
      }
      api.guide = false;
      await pullToRefresh(tester);
      expect(find.byKey(const Key('groupFilterAll')), findsNothing);
      expect(find.byKey(const Key('guestGroups-a1')), findsNothing);
      expect(find.byKey(const Key('guestRow-a1')), findsOneWidget);
      expect(find.byKey(const Key('guestRow-a3')), findsOneWidget, reason: 'everyone again');
      expect(find.text('Retry'), findsNothing);
      await openRow(tester, 'a2');
      expect(find.byKey(const Key('sheetGroups')), findsNothing);
      expect(find.byKey(const Key('groupsChange')), findsNothing);
      expect(find.byKey(const Key('groupsReset')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('a change that takes the guest out of the filtered group says so', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('groupFilter-g1')));
    await tester.pumpAndSettle();
    await openRow(tester, 'a1');
    await tester.tap(find.byKey(const Key('groupsChange')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('groupTick-g1')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('groupTick-g2')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('groupsSave')));
    await tester.pumpAndSettle();
    expect(find.text('Moved out of Speakers'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Save waits for a change; ticking back to what it was disables it again', (tester) async {
    final api = await open(tester);
    await openRow(tester, 'a1');
    await tester.tap(find.byKey(const Key('groupsChange')));
    await tester.pumpAndSettle();
    bool enabled() => tester.widget<FilledButton>(find.byKey(const Key('groupsSave'))).onPressed != null;
    expect(enabled(), isFalse);
    await tester.tap(find.byKey(const Key('groupTick-g2')));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(enabled(), isTrue);
    await tester.tap(find.byKey(const Key('groupTick-g2')));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(enabled(), isFalse);
    expect(api.calls.where((c) => c.startsWith('setGroups')), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });
}
