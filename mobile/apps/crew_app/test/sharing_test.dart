import 'dart:async';
import 'dart:convert';

import 'package:crew_app/app/checkin_controller.dart';
import 'package:crew_app/app/providers.dart';
import 'package:crew_app/l10n/app_localizations.dart';
import 'package:crew_app/main.dart';
import 'package:crew_app/widgets/result_card.dart';
import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'crew_test.dart';

const _t1 = 'aaaaaaaa-0000-0000-0000-000000000001';

/// The crew fake plus the keys of table sharing: a ticket at a table, hosted by someone.
class SharingApi extends FakeCrewApi {
  SharingApi(super.store);

  /// What the server sends as `table` / `hostName` with a ticket (null: key absent).
  Object? table = {'key': 'T:12', 'label': '12', 'labelMy': '12', 'arrived': 4, 'places': 10};
  Object? hostName = 'Daw Mya';
  int manifestFetches = 0;

  /// Replaces the manifest answer (to hold it back or age it); null: the canned one.
  Future<CrewManifest> Function(int call)? manifestHook;

  /// While set, a sync waits for it.
  Completer<void>? syncGate;

  @override
  Future<List<ScanOutcome>> crewSync(String eventId, List<Map<String, dynamic>> s) async {
    await syncGate?.future;
    return super.crewSync(eventId, s);
  }

  Map<String, dynamic> _ticket(String id, {String status = 'VALID'}) => {
        ...ticketJson(id, status: status),
        'holderName': 'Ko Typed',
        if (table != null) 'table': table,
        if (hostName != null) 'hostName': hostName,
      };

  @override
  Future<ScanOutcome> crewScan(String eventId, String qr, {String? gate, String? deviceId, DateTime? scannedAt}) async {
    if (qr == 'tbl.qr') {
      if (offline) throw ApiException(null, 'Network error');
      return ScanOutcome.fromJson({'result': 'ACCEPTED', 'ticket': _ticket('cccccccc-0000-0000-0000-000000000003', status: 'CHECKED_IN')});
    }
    return super.crewScan(eventId, qr, gate: gate, deviceId: deviceId, scannedAt: scannedAt);
  }

  @override
  Future<List<CrewTicket>> crewSearch(String eventId, String q) async {
    if (offline) throw ApiException(null, 'Network error');
    return [CrewTicket.fromJson(_ticket('dddddddd-0000-0000-0000-000000000004'))];
  }

  @override
  Future<ScanOutcome> crewManualCheckin(String eventId, String ticketId, {String? gate, String? deviceId}) async {
    if (offline) throw ApiException(null, 'Network error');
    return ScanOutcome.fromJson({'result': 'ACCEPTED', 'ticket': _ticket(ticketId, status: 'CHECKED_IN')});
  }

  @override
  Future<CrewManifest> crewManifest(String eventId) {
    manifestFetches++;
    final hook = manifestHook;
    return hook != null ? hook(manifestFetches) : super.crewManifest(eventId);
  }
}

Future<SharingApi> pumpSharing(WidgetTester tester, {Map<String, Object> prefs = const {}, bool autoSync = false}) async {
  phoneScreen(tester);
  CheckinController.resetProcessState(); // a new device: nothing of an earlier test's run is in memory
  SharedPreferences.setMockInitialValues({'crew_lang': 'en', ...prefs});
  final sp = await SharedPreferences.getInstance();
  final api = SharingApi(MemoryTokenStore());
  await tester.pumpWidget(ProviderScope(
    overrides: [
      prefsProvider.overrideWithValue(sp),
      apiProvider.overrideWithValue(api),
      cameraEnabledProvider.overrideWithValue(false),
      autoSyncProvider.overrideWithValue(autoSync),
      scanDebounceProvider.overrideWithValue(Duration.zero),
    ],
    child: const CrewApp(),
  ));
  await tester.pumpAndSettle();
  return api;
}

ManifestTicket _mt(String id, {String status = 'VALID', String? tableKey = 'T:12', int version = 1}) => ManifestTicket(
      id: id,
      code: id.substring(id.length - 4).toUpperCase(),
      ticketTypeId: ttId,
      version: version,
      status: status,
      holderName: 'Su Su',
      checkedInAt: status == 'CHECKED_IN' ? DateTime.utc(2027, 1, 15, 10) : null,
      tableKey: tableKey,
    );

/// A manifest as the server sends it for one table: three places already in, [_t1] and four more not.
String savedManifest(String key, {bool withTables = true, String? tableKey = 'T:12', int version = 1}) {
  final m = CrewManifest(
    eventId: eventId,
    generatedAt: DateTime.utc(2027, 1, 15, 9),
    publicKey: key,
    ticketTypes: {ttId: (name: 'General', nameMy: null)},
    tables: withTables ? {'T:12': (label: '12', labelMy: '12', places: 10)} : const {},
    tickets: [
      _mt(_t1, tableKey: tableKey, version: version),
      for (var i = 2; i <= 4; i++) _mt('aaaaaaaa-0000-0000-0000-00000000000$i', status: 'CHECKED_IN', tableKey: tableKey),
      for (var i = 5; i <= 6; i++) _mt('aaaaaaaa-0000-0000-0000-00000000000$i', tableKey: tableKey),
      _mt('bbbbbbbb-0000-0000-0000-000000000001', status: 'CHECKED_IN', tableKey: 'T:7'),
    ],
  );
  return jsonEncode(m.toJson());
}

Future<void> lookupAung(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.person_search));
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
    testWidgets('scan shows the table count and typed name ($lang)', (tester) async {
      await pumpSharing(tester, prefs: {...readySession(), 'crew_lang': lang});
      await typeScan(tester, 'tbl.qr');
      final table = lang == 'en' ? 'Table 12 · 4 of 10 here' : 'စားပွဲ ၁၂ · ၁၀ ဦးအနက် ၄ ဦး ရောက်ပြီး';
      final guest = lang == 'en' ? 'Guest of Daw Mya' : 'Daw Mya ၏ ဧည့်သည်';
      expect(find.text('Ko Typed'), findsOneWidget);
      expect(find.byKey(const Key('resultTable')), findsOneWidget);
      expect(find.text(table), findsOneWidget);
      expect(find.text(guest), findsOneWidget);
      // both lines sit in the scrolling body, the holder stays pinned above it
      expect(find.descendant(of: find.byKey(const Key('resultBody')), matching: find.byKey(const Key('resultTable'))), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('resultBody')), matching: find.byKey(const Key('resultGuestOf'))), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('resultBody')), matching: find.byKey(const Key('resultHolder'))), findsNothing);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('lookup row shows the table count and typed name ($lang)', (tester) async {
      await pumpSharing(tester, prefs: {...readySession(), 'crew_lang': lang});
      await lookupAung(tester);
      final table = lang == 'en' ? 'Table 12 · 4 of 10 here' : 'စားပွဲ ၁၂ · ၁၀ ဦးအနက် ၄ ဦး ရောက်ပြီး';
      final guest = lang == 'en' ? 'Guest of Daw Mya' : 'Daw Mya ၏ ဧည့်သည်';
      expect(find.descendant(of: find.byType(ListTile), matching: find.text('Ko Typed')), findsOneWidget);
      expect(find.descendant(of: find.byType(ListTile), matching: find.text(table)), findsOneWidget);
      expect(find.descendant(of: find.byType(ListTile), matching: find.text(guest)), findsOneWidget);
    });
  }

  testWidgets('a ticket at no table and not hosted: card and row show neither line', (tester) async {
    final api = await pumpSharing(tester, prefs: readySession());
    api
      ..table = null
      ..hostName = null;
    await typeScan(tester, 'tbl.qr');
    expect(find.byKey(const Key('resultTable')), findsNothing);
    expect(find.byKey(const Key('resultGuestOf')), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    await lookupAung(tester);
    expect(find.textContaining('Table'), findsNothing);
    expect(find.textContaining('Guest of'), findsNothing);
  });

  for (final bad in <Object?>['oops', 7, {'key': 5, 'label': 12}, {'label': '12'}, <String, dynamic>{}, [1]]) {
    testWidgets('bad table key $bad never breaks a scan or a lookup', (tester) async {
      final api = await pumpSharing(tester, prefs: readySession());
      api
        ..table = bad
        ..hostName = 7;
      await typeScan(tester, 'tbl.qr');
      expect(find.text('Checked in'), findsOneWidget);
      expect(find.text('Ko Typed'), findsOneWidget);
      expect(find.byKey(const Key('resultTable')), findsNothing);
      expect(find.byKey(const Key('resultGuestOf')), findsNothing);
      await tester.pump(const Duration(seconds: 5));
      await lookupAung(tester);
      expect(find.byType(ListTile), findsOneWidget);
      expect(find.textContaining('Table'), findsNothing);
    });
  }

  testWidgets('a table with no places counted shows no count line, never a failed scan', (tester) async {
    final api = await pumpSharing(tester, prefs: readySession());
    api.table = {'key': 'T:12', 'label': '12'};
    await typeScan(tester, 'tbl.qr');
    expect(find.text('Checked in'), findsOneWidget);
    expect(find.byKey(const Key('resultTable')), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('arrived is never shown above the places', (tester) async {
    final api = await pumpSharing(tester, prefs: readySession());
    api.table = {'key': 'T:12', 'label': '12', 'arrived': 12, 'places': 10};
    await typeScan(tester, 'tbl.qr');
    expect(find.text('Table 12 · 10 of 10 here'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  group('offline', () {
    test('offlineArrived counts the saved list and this device', () {
      final m = CrewManifest.fromJson(jsonDecode(savedManifest('k')) as Map<String, dynamic>);
      expect(offlineArrived(m, const {}, 'T:12'), 3);
      expect(offlineArrived(m, {_t1: DateTime.utc(2027)}, 'T:12'), 4);
      // a ticket both saved as in and scanned here counts once; another table's ticket never counts
      expect(offlineArrived(m, {'aaaaaaaa-0000-0000-0000-000000000002': DateTime.utc(2027), 'bbbbbbbb-0000-0000-0000-000000000009': DateTime.utc(2027)}, 'T:12'), 3);
      expect(offlineArrived(m, const {}, 'T:7'), 1);
      expect(offlineArrived(m, const {}, 'T:99'), 0);
    });

    testWidgets('offline scan counts from the saved list', (tester) async {
      final (qr, key) = await tester.runAsync(() => signedQr(_t1)) as (String, String);
      final api = await pumpSharing(tester, prefs: {...readySession(), 'crew_manifest_$eventId': savedManifest(key)});
      api.offline = true;
      final container = ProviderScope.containerOf(tester.element(find.byType(CrewApp)));
      final out = await tester.runAsync(() => container.read(checkinProvider.notifier).scan(qr));
      await tester.pumpAndSettle();
      expect(out!.result, 'ACCEPTED');
      expect(out.ticket!.table!.arrived, 4);
      expect(out.ticket!.table!.places, 10);
      // other doors may have let more in: the line never claims an exact count
      expect(find.text('Table 12 · at least 4 of 10 here'), findsOneWidget);
      expect(find.text('Checked offline'), findsOneWidget);
      // the same ticket again is already in; the count does not grow
      final again = await tester.runAsync(() => container.read(checkinProvider.notifier).scan(qr));
      await tester.pumpAndSettle();
      expect(again!.result, 'ALREADY_CHECKED_IN');
      expect(find.text('Table 12 · at least 4 of 10 here'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('offline scan, Myanmar', (tester) async {
      final (qr, key) = await tester.runAsync(() => signedQr(_t1)) as (String, String);
      final api = await pumpSharing(tester, prefs: {...readySession(), 'crew_lang': 'my', 'crew_manifest_$eventId': savedManifest(key)});
      api.offline = true;
      final container = ProviderScope.containerOf(tester.element(find.byType(CrewApp)));
      await tester.runAsync(() => container.read(checkinProvider.notifier).scan(qr));
      await tester.pumpAndSettle();
      expect(find.text('စားပွဲ ၁၂ · ၁၀ ဦးအနက် အနည်းဆုံး ၄ ဦး ရောက်ပြီး'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('offline lookup rows show the table from the saved list', (tester) async {
      final (_, key) = await tester.runAsync(() => signedQr(_t1)) as (String, String);
      final api = await pumpSharing(tester, prefs: {...readySession(), 'crew_manifest_$eventId': savedManifest(key)});
      api.offline = true;
      await tester.tap(find.byIcon(Icons.person_search));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('lookupInput')), 'Su Su');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.text('Table 12 · at least 3 of 10 here'), findsWidgets);
    });

    testWidgets('rows found offline keep "at least" after the connection returns', (tester) async {
      final (_, key) = await tester.runAsync(() => signedQr(_t1)) as (String, String);
      final api = await pumpSharing(tester, prefs: {...readySession(), 'crew_manifest_$eventId': savedManifest(key)});
      api.offline = true;
      await tester.tap(find.byIcon(Icons.person_search));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('lookupInput')), 'Su Su');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.text('Table 12 · at least 3 of 10 here'), findsWidgets);
      await tester.pump(const Duration(seconds: 1)); // the typing debounce has run its search
      await tester.pumpAndSettle();
      expect(find.text('Table 12 · at least 3 of 10 here'), findsWidgets);
      api.offline = false;
      final container = ProviderScope.containerOf(tester.element(find.byType(CrewApp)));
      await tester.runAsync(() => container.read(checkinProvider.notifier).refreshManifest());
      await tester.pumpAndSettle();
      expect(container.read(checkinProvider).online, isTrue);
      expect(find.text('Table 12 · at least 3 of 10 here'), findsWidgets);
    });

    testWidgets('a saved list from before this change loads and shows no table line', (tester) async {
      final (qr, key) = await tester.runAsync(() => signedQr(_t1)) as (String, String);
      final old = jsonEncode({
        'eventId': eventId,
        'generatedAt': '2027-01-15T09:00:00.000Z',
        'publicKey': key,
        'ticketTypes': [
          {'id': ttId, 'name': 'General', 'nameMy': null},
        ],
        'tickets': [
          {'id': _t1, 'code': 'AAAAAAAA', 'tt': ttId, 'v': 1, 'status': 'VALID', 'holderName': 'Su Su', 'phoneLast4': '5678', 'checkedInAt': null, 'seat': null, 'seatMy': null},
        ],
      });
      final api = await pumpSharing(tester, prefs: {...readySession(), 'crew_manifest_$eventId': old});
      api.offline = true;
      final container = ProviderScope.containerOf(tester.element(find.byType(CrewApp)));
      final out = await tester.runAsync(() => container.read(checkinProvider.notifier).scan(qr));
      await tester.pumpAndSettle();
      expect(out!.result, 'ACCEPTED');
      expect(find.text('Su Su'), findsOneWidget);
      expect(find.byKey(const Key('resultTable')), findsNothing);
    });

    testWidgets('a ticket key the saved tables do not list, or a mis-shaped tables section, shows no line and still scans', (tester) async {
      final (qr, key) = await tester.runAsync(() => signedQr(_t1)) as (String, String);
      for (final saved in [savedManifest(key, withTables: false), (jsonDecode(savedManifest(key)) as Map)..['tables'] = 'oops']) {
        final api = await pumpSharing(tester, prefs: {...readySession(), 'crew_manifest_$eventId': saved is String ? saved : jsonEncode(saved)});
        api.offline = true;
        final container = ProviderScope.containerOf(tester.element(find.byType(CrewApp)));
        final out = await tester.runAsync(() => container.read(checkinProvider.notifier).scan(qr));
        await tester.pumpAndSettle();
        expect(out!.result, 'ACCEPTED');
        expect(find.byKey(const Key('resultTable')), findsNothing);
        await tester.pump(const Duration(seconds: 5));
      }
    });

    testWidgets('offline check unchanged: a stale code is still refused, with no table line', (tester) async {
      final (qr, key) = await tester.runAsync(() => signedQr(_t1)) as (String, String);
      // the saved list says the place is on version 2 (it was taken back and re-sent); the QR is version 1
      final api = await pumpSharing(tester, prefs: {...readySession(), 'crew_manifest_$eventId': savedManifest(key, version: 2)});
      api.offline = true;
      final container = ProviderScope.containerOf(tester.element(find.byType(CrewApp)));
      final out = await tester.runAsync(() => container.read(checkinProvider.notifier).scan(qr));
      await tester.pumpAndSettle();
      expect(out!.result, 'INVALID');
      expect(out.reason, 'outdated_qr');
      expect(container.read(checkinProvider).pending, isEmpty);
      expect(find.byKey(const Key('resultTable')), findsNothing);
      await tester.pump(const Duration(seconds: 5));
    });
  });

  group('saved list refresh', () {
    CrewManifest manifestAt(DateTime at, {String holder = 'Su Su'}) => CrewManifest(
          eventId: eventId,
          generatedAt: at,
          publicKey: 'k',
          ticketTypes: {ttId: (name: 'General', nameMy: null)},
          tickets: [_mt(_t1)],
        );
    CheckinController ctl(WidgetTester t) => ProviderScope.containerOf(t.element(find.byType(CrewApp))).read(checkinProvider.notifier);
    CheckinState st(WidgetTester t) => ProviderScope.containerOf(t.element(find.byType(CrewApp))).read(checkinProvider);
    final saved = DateTime.utc(2027, 1, 15, 9);

    testWidgets('overlapping ticks make one fetch', (tester) async {
      final api = await pumpSharing(tester, prefs: {...readySession(), 'crew_manifest_$eventId': savedManifest('k')});
      final gate = Completer<CrewManifest>();
      api.manifestHook = (_) => gate.future;
      final a = ctl(tester).refreshManifest(), b = ctl(tester).refreshManifest();
      await tester.pump();
      expect(api.manifestFetches, 1);
      gate.complete(manifestAt(saved.add(const Duration(minutes: 5))));
      await Future.wait([a, b]);
      expect(st(tester).manifest!.generatedAt, saved.add(const Duration(minutes: 5)));
    });

    testWidgets('a response older than the list fetched before it is ignored', (tester) async {
      final api = await pumpSharing(tester, prefs: {...readySession(), 'crew_manifest_$eventId': savedManifest('k')});
      final newer = saved.add(const Duration(minutes: 5));
      api.manifestHook = (n) async => n == 1 ? manifestAt(newer) : manifestAt(saved.add(const Duration(minutes: 1)));
      await ctl(tester).refreshManifest();
      await ctl(tester).refreshManifest();
      expect(api.manifestFetches, 2);
      expect(st(tester).manifest!.generatedAt, newer);
      final sp = await SharedPreferences.getInstance();
      expect(jsonDecode(sp.getString('crew_manifest_$eventId')!)['generatedAt'], newer.toIso8601String());
    });

    testWidgets('a slow answer arriving after the timeout never replaces a newer list', (tester) async {
      final api = await pumpSharing(tester, prefs: {...readySession(), 'crew_manifest_$eventId': savedManifest('k')});
      final slow = Completer<CrewManifest>();
      api.manifestHook = (n) => n == 1 ? slow.future : Future.value(manifestAt(saved.add(const Duration(minutes: 9))));
      unawaited(ctl(tester).refreshManifest());
      await tester.pump(const Duration(seconds: 30));
      await ctl(tester).refreshManifest(); // the next tick fetches again
      expect(api.manifestFetches, 2);
      expect(st(tester).manifest!.generatedAt, saved.add(const Duration(minutes: 9)));
      slow.complete(manifestAt(saved.add(const Duration(minutes: 2))));
      await tester.pump();
      expect(st(tester).manifest!.generatedAt, saved.add(const Duration(minutes: 9)));
    });

    testWidgets('a hung fetch times out and the next tick fetches', (tester) async {
      final api = await pumpSharing(tester, prefs: {...readySession(), 'crew_manifest_$eventId': savedManifest('k')});
      api.manifestHook = (n) => n == 1 ? Completer<CrewManifest>().future : Future.value(manifestAt(saved.add(const Duration(minutes: 1))));
      unawaited(ctl(tester).refreshManifest());
      await tester.pump(const Duration(seconds: 30));
      await ctl(tester).refreshManifest();
      expect(api.manifestFetches, 2);
      expect(st(tester).manifest!.generatedAt, saved.add(const Duration(minutes: 1)));
    });

    testWidgets('no refresh while a sync runs; one right after it', (tester) async {
      final item = {'clientId': 'c1', 'qr': 'x', 'method': 'QR', 'scannedAt': '2027-01-15T10:00:00.000Z', '_accepted': true};
      final api = await pumpSharing(tester, prefs: {...readySession(), 'crew_manifest_$eventId': savedManifest('k'), 'crew_pending_$eventId': jsonEncode([item])});
      api.syncGate = Completer<void>();
      api.manifestHook = (_) async => manifestAt(saved.add(const Duration(minutes: 1)));
      final running = ctl(tester).refresh();
      await tester.pump();
      await ctl(tester).refreshManifest();
      expect(api.manifestFetches, 0, reason: 'skipped during the sync');
      api.syncGate!.complete();
      await running;
      await tester.pump();
      expect(api.manifestFetches, 1, reason: 'one refresh after the sync');
    });
  });

  testWidgets('the list refreshes every two minutes (a minute doubled the mobile data of a long shift)', (tester) async {
    final api = await pumpSharing(tester, prefs: readySession(), autoSync: true);
    await tester.pump(const Duration(milliseconds: 1)); // the first download, at start
    final atStart = api.manifestFetches;
    expect(atStart, 1);
    await tester.pump(const Duration(minutes: 1, seconds: 55));
    expect(api.manifestFetches - atStart, 0, reason: 'nothing at a minute');
    await tester.pump(const Duration(seconds: 10));
    expect(api.manifestFetches - atStart, 1, reason: 'one at two minutes');
    await tester.pump(const Duration(minutes: 2));
    expect(api.manifestFetches - atStart, 2);
    // stop the timers
    await tester.pumpWidget(const SizedBox());
  });

  // The result and the holder stay readable at 2x text with the new lines present, in both languages
  for (final lang in ['en', 'my']) {
    for (final where in ['scan', 'lookup']) {
      testWidgets('large text: result and holder stay on screen with a table line and a host ($where, $lang)', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final api = await pumpSharing(tester, prefs: {...readySession(), 'crew_lang': lang});
        tester.view.physicalSize = const Size(390 * 3, 844 * 3);
        api.hostName = 'Daw Khin Myat Thu Zar Chi Win Oo and family';
        if (where == 'scan') {
          await typeScan(tester, 'tbl.qr');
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
        final screen = Offset.zero & const Size(390, 844);
        for (final k in ['resultTitle', 'resultHolder']) {
          final r = tester.getRect(find.byKey(Key(k)));
          expect(r.top, greaterThanOrEqualTo(0), reason: k);
          expect(screen.contains(r.topLeft) && screen.contains(r.bottomRight - const Offset(0.1, 0.1)), isTrue, reason: '$k rect $r');
        }
        expect(find.byKey(const Key('resultTable')), findsOneWidget);
        expect(find.byKey(const Key('resultGuestOf')), findsOneWidget);
        await tester.pump(const Duration(seconds: 6));
      });
    }
  }
  group('an out-of-date code (D6)', () {
    Future<void> pumpCard(WidgetTester tester, String lang) async {
      final o = ScanOutcome.fromJson({
        'result': 'INVALID',
        'reason': 'outdated_qr',
        'ticket': {...ticketJson('cccccccc-0000-0000-0000-000000000009', status: 'VALID'), 'holderName': 'Ko Thant'},
      });
      final locale = Locale(lang);
      await tester.pumpWidget(MaterialApp(
        theme: Event360Theme.light(locale: locale),
        locale: locale,
        supportedLocales: L10n.supportedLocales,
        localizationsDelegates: const [L10n.delegate, GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
        home: Scaffold(body: SingleChildScrollView(child: ResultCard(outcome: o, lang: lang))),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('the words are true whether or not the person still has a ticket', (tester) async {
      await pumpCard(tester, 'en');
      expect(
          find.text("This code is no longer valid. Ask to see the ticket in the Event 360 app — if it isn't there, the place was given to someone else."), findsOneWidget);
      expect(find.textContaining('reopen'), findsNothing);
    });

    testWidgets("the card says who holds the place now, never the name as if it were the person at the door", (tester) async {
      await pumpCard(tester, 'en');
      expect(find.text('Now held by Ko Thant'), findsOneWidget);
      expect(find.text('Ko Thant'), findsNothing);
    });

    testWidgets('the same in Myanmar', (tester) async {
      await pumpCard(tester, 'my');
      final t = await L10n.delegate.load(const Locale('my'));
      expect(find.text(t.outdatedQr), findsOneWidget);
      expect(t.outdatedQr, isNot(contains('ပြန်ဖွင့်')));
      expect(find.text(t.nowHeldBy('Ko Thant')), findsOneWidget);
      expect(find.text('Ko Thant'), findsNothing);
    });
  });
}
