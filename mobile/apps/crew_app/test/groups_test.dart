import 'dart:convert';

import 'package:crew_app/app/checkin_controller.dart';
import 'package:crew_app/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'crew_test.dart';

Finder chip(String id) => find.byKey(Key('groupChip-$id'));

Future<void> openLookup(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Find guest'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const Key('lookupInput')), 'Aung');
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('my');
  });

  for (final lang in ['en', 'my']) {
    testWidgets('scan result shows the holder\'s groups ($lang)', (tester) async {
      final api = await pumpCrew(tester, prefs: {...readySession(), 'crew_lang': lang});
      api.withGroups = true;
      await typeScan(tester, 'good.qr');
      expect(chip('g-speakers'), findsOneWidget);
      expect(chip('g-press'), findsOneWidget);
      expect(find.text(lang == 'en' ? 'Speakers' : 'ဟောပြောသူများ'), findsOneWidget);
      expect(find.text('Press'), findsOneWidget); // no Myanmar name: falls back to English
      expect(find.descendant(of: find.byKey(const Key('resultGroups')), matching: chip('g-speakers')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('resultGroups')), matching: chip('g-press')), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });
  }

  testWidgets('lookup rows show groups', (tester) async {
    final api = await pumpCrew(tester, prefs: readySession());
    api.withGroups = true;
    await openLookup(tester);
    expect(find.descendant(of: find.byType(ListTile), matching: chip('g-speakers')), findsOneWidget);
    expect(find.descendant(of: find.byType(ListTile), matching: chip('g-press')), findsOneWidget);
  });

  testWidgets('offline scan shows groups from the saved manifest', (tester) async {
    final (qr, key) = await tester.runAsync(() => signedQr('aaaaaaaa-0000-0000-0000-000000000001')) as (String, String);
    final api = await pumpCrew(tester, prefs: readySession());
    api.publicKey = key;
    api.withGroups = true;
    final container = ProviderScope.containerOf(tester.element(find.byType(CrewApp)));
    await tester.runAsync(() => container.read(checkinProvider.notifier).refreshManifest());
    api.offline = true;
    await tester.runAsync(() => container.read(checkinProvider.notifier).scan(qr));
    await tester.pumpAndSettle();
    expect(find.text('Checked offline'), findsOneWidget);
    expect(chip('g-speakers'), findsOneWidget);
    expect(chip('g-press'), findsOneWidget);
    // Manifest order (Speakers, Press), not the ticket's id order
    expect(tester.getTopLeft(chip('g-speakers')).dx, lessThan(tester.getTopLeft(chip('g-press')).dx));
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('old saved manifest still loads and scans offline', (tester) async {
    final (qr, key) = await tester.runAsync(() => signedQr('aaaaaaaa-0000-0000-0000-000000000001')) as (String, String);
    // Exactly what the previous app version saved: no groups keys anywhere
    final old = jsonEncode({
      'eventId': eventId,
      'generatedAt': '2027-01-15T09:00:00.000Z',
      'publicKey': key,
      'ticketTypes': [
        {'id': ttId, 'name': 'General', 'nameMy': null},
      ],
      'tickets': [
        {'id': 'aaaaaaaa-0000-0000-0000-000000000001', 'code': 'AAAAAAAA', 'tt': ttId, 'v': 1, 'status': 'VALID', 'holderName': 'Su Su', 'phoneLast4': '5678', 'checkedInAt': null, 'seat': null, 'seatMy': null},
      ],
    });
    final api = await pumpCrew(tester, prefs: {...readySession(), 'crew_manifest_$eventId': old});
    final container = ProviderScope.containerOf(tester.element(find.byType(CrewApp)));
    expect(container.read(checkinProvider).manifest?.tickets, hasLength(1));
    api.offline = true;
    final out = await tester.runAsync(() => container.read(checkinProvider.notifier).scan(qr));
    await tester.pumpAndSettle();
    expect(out!.result, 'ACCEPTED');
    expect(out.offline, isTrue);
    expect(container.read(checkinProvider).pending, hasLength(1));
    expect(find.text('Su Su'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w.key.toString().contains('groupChip-')), findsNothing);

    // After a manifest refresh from a server that sends groups, the same ticket shows them
    api
      ..offline = false
      ..publicKey = key
      ..withGroups = true;
    await tester.runAsync(() => container.read(checkinProvider.notifier).refreshManifest());
    api.offline = true;
    final again = await tester.runAsync(() => container.read(checkinProvider.notifier).scan(qr));
    await tester.pumpAndSettle();
    expect(again!.result, 'ALREADY_CHECKED_IN');
    expect(find.text('Already checked in'), findsOneWidget);
    expect(chip('g-speakers'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('no groups: card and rows unchanged', (tester) async {
    await pumpCrew(tester, prefs: readySession());
    await typeScan(tester, 'good.qr');
    expect(find.text('Checked in'), findsOneWidget);
    expect(find.byType(Wrap), findsNothing);
    expect(find.byWidgetPredicate((w) => w.key.toString().contains('groupChip-')), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    await openLookup(tester);
    expect(find.byType(ListTile), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w.key.toString().contains('groupChip-')), findsNothing);
    expect(find.descendant(of: find.byType(ListTile), matching: find.byType(Wrap)), findsNothing);
  });

  testWidgets('offline manual lookup rows show groups from the saved manifest', (tester) async {
    final api = await pumpCrew(tester, prefs: readySession());
    api.withGroups = true;
    final container = ProviderScope.containerOf(tester.element(find.byType(CrewApp)));
    await tester.runAsync(() => container.read(checkinProvider.notifier).refreshManifest());
    api.offline = true;
    await tester.tap(find.byTooltip('Find guest'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('lookupInput')), 'Su Su');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(ListTile), matching: chip('g-speakers')), findsOneWidget);
    expect(find.descendant(of: find.byType(ListTile), matching: chip('g-press')), findsOneWidget);
  });

  testWidgets('a corrupt groups section in the saved manifest still loads and scans offline', (tester) async {
    final (qr, key) = await tester.runAsync(() => signedQr('aaaaaaaa-0000-0000-0000-000000000001')) as (String, String);
    final bad = jsonEncode({
      'eventId': eventId,
      'generatedAt': '2027-01-15T09:00:00.000Z',
      'publicKey': key,
      'ticketTypes': [
        {'id': ttId, 'name': 'General', 'nameMy': null},
      ],
      'groups': 'oops',
      'tickets': [
        {'id': 'aaaaaaaa-0000-0000-0000-000000000001', 'code': 'AAAAAAAA', 'tt': ttId, 'v': 1, 'status': 'VALID', 'holderName': 'Su Su', 'phoneLast4': null, 'checkedInAt': null, 'groupIds': {'x': 1}},
      ],
    });
    final api = await pumpCrew(tester, prefs: {...readySession(), 'crew_manifest_$eventId': bad});
    api.offline = true;
    final container = ProviderScope.containerOf(tester.element(find.byType(CrewApp)));
    final out = await tester.runAsync(() => container.read(checkinProvider.notifier).scan(qr));
    await tester.pumpAndSettle();
    expect(out!.result, 'ACCEPTED');
    expect(find.byWidgetPredicate((w) => w.key.toString().contains('groupChip-')), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  // The headline must stay on screen however much sits under it
  const longGroups = [
    {'id': 'l1', 'name': 'International speakers and panel moderators', 'nameMy': 'နိုင်ငံတကာ ဟောပြောသူများနှင့် ဆွေးနွေးပွဲ ဦးဆောင်သူများ', 'color': '#c0392b'},
    {'id': 'l2', 'name': 'Press and media accreditation', 'nameMy': 'သတင်းမီဒီယာ အသိအမှတ်ပြုလက်မှတ်ရှိသူများ', 'color': '#2e86c1'},
    {'id': 'l3', 'name': 'Sponsors and exhibitors', 'nameMy': 'စပွန်ဆာများနှင့် ပြခန်းပိုင်ရှင်များ', 'color': null},
    {'id': 'l4', 'name': 'Volunteers and crew', 'nameMy': 'sa-အလုပ်သမားနှင့် ကျွန်ုပ်တို့အဖွဲ့', 'color': 'bad'},
  ];

  for (final lang in ['en', 'my']) {
    for (final groups in [true, false]) {
      for (final where in ['scan', 'lookup']) {
        testWidgets('large text: result title stays on screen and visible ($where, ${groups ? 'four long groups' : 'no groups'}, $lang)', (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = 2.0;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final api = await pumpCrew(tester, prefs: {...readySession(), 'crew_lang': lang});
          tester.view.physicalSize = const Size(390 * 3, 844 * 3);
          api.longGroups = groups ? longGroups : null;
          if (where == 'scan') {
            await typeScan(tester, 'good.qr');
          } else {
            await tester.tap(find.byIcon(Icons.person_search));
            await tester.pumpAndSettle();
            await tester.enterText(find.byKey(const Key('lookupInput')), 'Aung');
            await tester.testTextInput.receiveAction(TextInputAction.search);
            await tester.pumpAndSettle();
            await tester.ensureVisible(find.byType(FilledButton).first);
            await tester.pumpAndSettle();
            await tester.tap(find.byType(FilledButton).first);
            await tester.pumpAndSettle();
            await tester.tap(find.byType(FilledButton).last);
            await tester.pumpAndSettle();
          }
          final title = find.byKey(const Key('resultTitle'));
          expect(title, findsOneWidget);
          final r = tester.getRect(title);
          final screen = Offset.zero & const Size(390, 844);
          expect(r.top, greaterThanOrEqualTo(0));
          expect(screen.contains(r.topLeft) && screen.contains(r.bottomRight - const Offset(0.1, 0.1)), isTrue, reason: 'title rect $r');
          final holder = tester.getRect(find.byKey(const Key('resultHolder')));
          expect(holder.top, greaterThanOrEqualTo(0));
          expect(holder.bottom, lessThanOrEqualTo(844));
          debugPrint('title top ($where, $lang, groups=$groups): ${r.top}');
          await tester.pump(const Duration(seconds: 6));
        });
      }
    }
  }
}
