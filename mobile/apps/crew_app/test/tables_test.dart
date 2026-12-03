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

const seatEn = 'Ballroom · Table 12 · Seat 3';
const seatMy = 'ဘောလ်ရူမ် · စားပွဲ 12 · ခုံ 3';

/// The server's table label on the scan result, the search rows and the saved manifest.
class TableCrewApi extends FakeCrewApi {
  TableCrewApi(super.store);

  @override
  Future<ScanOutcome> crewScan(String eventId, String qr, {String? gate, String? deviceId, DateTime? scannedAt}) async {
    _gate();
    return ScanOutcome.fromJson({
      'result': 'ACCEPTED',
      'ticket': {...ticketJson('cccccccc-0000-0000-0000-000000000003'), 'seat': seatEn, 'seatMy': seatMy},
    });
  }

  @override
  Future<List<CrewTicket>> crewSearch(String eventId, String q) async {
    _gate();
    return [CrewTicket.fromJson({...ticketJson('dddddddd-0000-0000-0000-000000000004', status: 'VALID'), 'seat': seatEn, 'seatMy': seatMy})];
  }

  @override
  Future<CrewManifest> crewManifest(String eventId) async {
    _gate();
    return CrewManifest.fromJson({
      'eventId': eventId,
      'generatedAt': DateTime.now().toUtc().toIso8601String(),
      'publicKey': publicKey,
      'ticketTypes': [
        {'id': ttId, 'name': 'General', 'nameMy': null},
      ],
      'tickets': [
        {'id': 'aaaaaaaa-0000-0000-0000-000000000001', 'code': 'AAAAAAAA', 'tt': ttId, 'v': 1, 'status': 'VALID', 'holderName': 'Su Su', 'phoneLast4': '5678', 'checkedInAt': null, 'seat': seatEn, 'seatMy': seatMy},
      ],
    });
  }

  void _gate() {
    if (offline) throw ApiException(null, 'Network error');
  }
}

Future<TableCrewApi> pumpTables(WidgetTester tester, String lang) async {
  phoneScreen(tester);
  CheckinController.resetProcessState(); // a new device: nothing of an earlier test's run is in memory
  SharedPreferences.setMockInitialValues({...readySession(), 'crew_lang': lang});
  final sp = await SharedPreferences.getInstance();
  final api = TableCrewApi(MemoryTokenStore());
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
  return api;
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('my');
  });

  for (final lang in ['en', 'my']) {
    final want = lang == 'en' ? seatEn : seatMy;

    testWidgets('scan shows the table label whole on the result card ($lang)', (tester) async {
      await pumpTables(tester, lang);
      await typeScan(tester, 'good.qr');
      expect(find.byKey(const Key('resultSeat')), findsOneWidget);
      expect(find.text(want), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('lookup row shows the table label whole ($lang)', (tester) async {
      await pumpTables(tester, lang);
      await tester.tap(find.byIcon(Icons.person_search));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('lookupInput')), 'Aung');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.textContaining(want), findsOneWidget);
    });

    testWidgets('offline scan shows the table label from the saved manifest ($lang)', (tester) async {
      final (qr, key) = await tester.runAsync(() => signedQr('aaaaaaaa-0000-0000-0000-000000000001')) as (String, String);
      final api = await pumpTables(tester, lang);
      api.publicKey = key;
      final container = ProviderScope.containerOf(tester.element(find.byType(CrewApp)));
      await tester.runAsync(() => container.read(checkinProvider.notifier).refreshManifest());
      api.offline = true;
      await tester.runAsync(() => container.read(checkinProvider.notifier).scan(qr));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('resultSeat')), findsOneWidget);
      expect(find.text(want), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('offline lookup row shows the table label from the saved manifest ($lang)', (tester) async {
      final api = await pumpTables(tester, lang);
      final container = ProviderScope.containerOf(tester.element(find.byType(CrewApp)));
      await tester.runAsync(() => container.read(checkinProvider.notifier).refreshManifest());
      api.offline = true;
      await tester.tap(find.byIcon(Icons.person_search));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('lookupInput')), 'Su Su');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.textContaining(want), findsOneWidget);
    });

    testWidgets('at 2x text the table label is whole and can be scrolled into view ($lang)', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpTables(tester, lang);
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      await typeScan(tester, 'good.qr');
      // result and holder stay pinned on screen
      expect(tester.getRect(find.byKey(const Key('resultTitle'))).top, greaterThanOrEqualTo(0));
      expect(tester.getRect(find.byKey(const Key('resultHolder'))).bottom, lessThanOrEqualTo(844));
      // the label is the full string (no cut to "Seat 3") and reachable
      final seat = find.byKey(const Key('resultSeat'));
      expect((tester.widget<Text>(seat)).data, want);
      // the card scrolls the rest: the label starts inside the body, and scrolling to the end shows all of it
      final body = find.byKey(const Key('resultBody'));
      expect(tester.getRect(seat).top, greaterThanOrEqualTo(tester.getRect(body).top));
      expect(tester.getRect(seat).width, lessThanOrEqualTo(390));
      await tester.drag(body, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(tester.getRect(seat).bottom, lessThanOrEqualTo(tester.getRect(body).bottom + 0.5));
      expect(tester.getRect(seat).bottom, lessThanOrEqualTo(844));
      await tester.pump(const Duration(seconds: 6));
    });
  }
}
