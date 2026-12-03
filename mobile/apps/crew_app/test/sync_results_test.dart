import 'package:crew_app/app/checkin_controller.dart';
import 'package:crew_app/app/providers.dart';
import 'package:crew_app/main.dart';
import 'package:event360_core/event360_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'crew_test.dart';

const _tid = 'aaaaaaaa-0000-0000-0000-000000000001';

/// What the server answers to the queued scans of a sync: one result for every entry.
class SyncApi extends FakeCrewApi {
  SyncApi(super.store);
  String result = 'ACCEPTED';
  String? reason;
  @override
  Future<List<ScanOutcome>> crewSync(String eventId, List<Map<String, dynamic>> s) async {
    if (offline) throw ApiException(null, 'Network error');
    synced.addAll(s);
    return [
      for (final x in s)
        ScanOutcome.fromJson({
          'result': result,
          if (reason != null) 'reason': reason,
          'clientId': x['clientId'],
          'ticket': ticketJson(_tid, status: result == 'VOID' || result == 'REFUNDED' ? result : 'VALID'),
        })
    ];
  }
}

/// A device that accepted one scan offline and then reached the server, which answered [result] / [reason].
Future<(SyncApi, ProviderContainer)> syncedWith(WidgetTester tester, String result, {String? reason, String lang = 'en'}) async {
  final (qr, key) = await tester.runAsync(() => signedQr(_tid)) as (String, String);
  phoneScreen(tester);
  CheckinController.resetProcessState(); // a new device: nothing of an earlier test's run is in memory
  SharedPreferences.setMockInitialValues({'crew_lang': lang, ...readySession()});
  final sp = await SharedPreferences.getInstance();
  final api = SyncApi(MemoryTokenStore());
  await tester.pumpWidget(ProviderScope(
    overrides: [
      prefsProvider.overrideWithValue(sp),
      apiProvider.overrideWithValue(api),
      cameraEnabledProvider.overrideWithValue(false),
      autoSyncProvider.overrideWithValue(false),
      scanDebounceProvider.overrideWithValue(Duration.zero),
    ],
    child: const CrewApp(),
  ));
  await tester.pumpAndSettle();
  api.publicKey = key;
  final container = ProviderScope.containerOf(tester.element(find.byType(CrewApp)));
  await tester.runAsync(() => container.read(checkinProvider.notifier).refreshManifest());
  api.offline = true;
  await tester.runAsync(() => container.read(checkinProvider.notifier).scan(qr));
  await tester.pumpAndSettle();
  expect(container.read(checkinProvider).pending, hasLength(1));
  api
    ..offline = false
    ..result = result
    ..reason = reason;
  await tester.runAsync(() => container.read(checkinProvider.notifier).refresh());
  await tester.pumpAndSettle();
  expect(container.read(checkinProvider).pending, isEmpty, reason: 'the queue is uploaded and cleared as before');
  return (api, container);
}

Future<void> openActivity(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.history));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('my');
  });

  const cases = <(String result, String? reason, String text)>[
    ('INVALID', 'changed_hands', 'Not valid after sync — this place went to someone else'),
    ('INVALID', 'outdated_qr', 'Not valid after sync — the QR code was out of date'),
    ('INVALID', 'signature', 'Not valid after sync — the QR code was not genuine'),
    ('INVALID', 'unknown_ticket', 'Not valid after sync — the ticket was not found'),
    ('INVALID', null, 'Not valid after sync — the ticket was not valid'),
    ('VOID', null, 'Not valid after sync — the ticket was cancelled'),
    ('REFUNDED', null, 'Not valid after sync — the ticket was refunded'),
    ('ALREADY_CHECKED_IN', null, 'Not valid after sync — already checked in at another gate'),
  ];

  for (final c in cases) {
    testWidgets('a scan the device accepted and the server answers ${c.$1}${c.$2 == null ? '' : ' (${c.$2})'} is marked in the recent list', (tester) async {
      final (_, container) = await syncedWith(tester, c.$1, reason: c.$2);
      expect(container.read(checkinProvider).conflicts, hasLength(1));
      await openActivity(tester);
      expect(find.text(c.$3), findsOneWidget);
      expect(find.text('Aung Aung'), findsWidgets);
    });
  }

  testWidgets('an accepted answer raises nothing', (tester) async {
    final (_, container) = await syncedWith(tester, 'ACCEPTED');
    expect(container.read(checkinProvider).conflicts, isEmpty);
    await openActivity(tester);
    expect(find.textContaining('Not valid after sync'), findsNothing);
  });

  testWidgets('the door screen says some check-ins were not valid, and OK clears it', (tester) async {
    final (_, container) = await syncedWith(tester, 'INVALID', reason: 'changed_hands');
    expect(find.textContaining('Synced: some check-ins were not valid'), findsOneWidget);
    expect(find.textContaining('Aung Aung'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(container.read(checkinProvider).conflicts, isEmpty);
    expect(find.textContaining('Synced:'), findsNothing);
  });

  testWidgets('a duplicate keeps its own banner words', (tester) async {
    await syncedWith(tester, 'ALREADY_CHECKED_IN');
    expect(find.textContaining('Synced: was already checked in at another gate'), findsOneWidget);
  });

  testWidgets('in Myanmar the row is in Myanmar', (tester) async {
    await syncedWith(tester, 'VOID', lang: 'my');
    await openActivity(tester);
    expect(find.textContaining('Not valid after sync'), findsNothing);
    expect(find.byKey(const Key('syncProblems')), findsOneWidget);
    final rows = find.descendant(of: find.byKey(const Key('syncProblems')), matching: find.byType(ListTile));
    expect(rows, findsOneWidget);
    final subtitle = tester.widget<Text>(find.descendant(of: rows, matching: find.byType(Text)).last).data!;
    expect(subtitle, contains('—'));
    expect(RegExp(r'[က-႟]').hasMatch(subtitle), isTrue);
  });

  for (final lang in ['en', 'my']) {
    testWidgets('large text: the sync problems fit at 2x ($lang)', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final errors = <String>[];
      final previous = FlutterError.onError;
      FlutterError.onError = (d) => errors.add(d.toDiagnosticsNode().toStringDeep().split('\n').where((l) => l.contains('overflowed')).join(' / '));
      try {
        await syncedWith(tester, 'INVALID', reason: 'changed_hands', lang: lang);
        tester.view.physicalSize = const Size(390 * 3, 844 * 3);
        await tester.pumpAndSettle();
        expect(errors, isEmpty, reason: 'door screen');
        await openActivity(tester);
        expect(errors, isEmpty, reason: 'activity');
      } finally {
        FlutterError.onError = previous;
      }
    });
  }
}
