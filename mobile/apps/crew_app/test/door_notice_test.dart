import 'dart:async';
import 'dart:convert';

import 'package:crew_app/app/checkin_controller.dart';
import 'package:crew_app/app/format.dart';
import 'package:crew_app/app/providers.dart';
import 'package:crew_app/l10n/app_localizations.dart';
import 'package:crew_app/main.dart';
import 'package:crew_app/widgets/qr_scanner_view.dart';
import 'package:event360_core/event360_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'crew_test.dart';

const _tid = 'aaaaaaaa-0000-0000-0000-000000000001';
const _rejectedKey = 'crew_rejected_$eventId';
const _pendingKey = 'crew_pending_$eventId';
const _dismissedKey = 'crew_dismissed_$eventId';

/// Today's upload keys of one offline scan (a gate is set by [readySession]).
const _uploadKeys = {'clientId', 'qr', 'method', 'deviceId', 'scannedAt', 'gate'};

/// The server's answer to the queued scans of a sync, the way each test sets it.
class NoticeApi extends FakeCrewApi {
  NoticeApi(super.store);
  String result = 'INVALID';
  String? reason = 'changed_hands';

  /// The ticket the server's answer carries (null: none, as for an unknown ticket or a bad signature).
  String? holderNow = 'Ko New';
  int syncs = 0;

  /// Answers per clientId (else [result]).
  final resultById = <String, String>{};

  /// Like the server: an accepted scan sent again is answered "already checked in" (no dedupe by clientId).
  final acceptedIds = <String>{};

  /// When set, the sync's answer waits for it (the network await).
  Completer<void>? syncGate;

  /// The list the device holds names the guest "Aung Aung".
  @override
  Future<CrewManifest> crewManifest(String eventId) async {
    final j = (await super.crewManifest(eventId)).toJson();
    for (final t in j['tickets'] as List) {
      (t as Map<String, dynamic>)['holderName'] = 'Aung Aung';
    }
    return CrewManifest.fromJson(jsonDecode(jsonEncode(j)) as Map<String, dynamic>);
  }

  @override
  Future<List<ScanOutcome>> crewSync(String eventId, List<Map<String, dynamic>> s) async {
    if (offline) throw ApiException(null, 'Network error');
    syncs++;
    synced.addAll(s);
    if (syncGate != null) await syncGate!.future;
    String answer(String id) {
      final r = resultById[id] ?? result;
      if (r == 'ACCEPTED' && !acceptedIds.add(id)) return 'ALREADY_CHECKED_IN';
      return r;
    }

    return [
      for (final x in s)
        if (answer(x['clientId'] as String) case final r)
          ScanOutcome.fromJson({
            'result': r,
            if (reason != null && r != 'ACCEPTED' && r != 'ALREADY_CHECKED_IN') 'reason': reason,
            'clientId': x['clientId'],
            if (holderNow != null) 'ticket': {...ticketJson(_tid, status: 'VALID'), 'holderName': holderNow},
          })
    ];
  }
}

/// The manual check-in answers only when the test says so.
class _SlowManualApi extends NoticeApi {
  _SlowManualApi(super.store);
  final answer = Completer<void>();
  @override
  Future<ScanOutcome> crewManualCheckin(String eventId, String ticketId, {String? gate, String? deviceId}) async {
    final out = super.crewManualCheckin(eventId, ticketId, gate: gate, deviceId: deviceId);
    await answer.future;
    return out;
  }
}

/// Prefs that remember the order of writes, can fail a key (storage full) and can hold a write back. Like the real
/// plugin (2.5, legacy API), every write goes into the in-memory cache first, then to the platform store; [disk] is
/// what reached the store, so a failed write is still in the cache but not on [disk] (what a restart reads).
class RecordingPrefs implements SharedPreferences {
  RecordingPrefs(this.inner) : disk = {for (final k in inner.getKeys()) k: inner.get(k)!};
  final SharedPreferences inner;
  final Map<String, Object> disk;
  final writes = <String>[];

  /// Keys whose platform writes throw.
  final failOn = <String>{};

  /// Keys whose platform writes report failure the way SharedPreferences mostly does: by returning false, not throwing.
  final falseOn = <String>{};
  Future<void> Function(String key)? beforeSet;
  @override
  String? getString(String key) => inner.getString(key);
  @override
  Object? get(String key) => inner.get(key);
  @override
  Set<String> getKeys() => inner.getKeys();

  Future<bool> _platform(String key, void Function() land) async {
    final hold = beforeSet;
    if (hold != null) await hold(key);
    if (failOn.contains(key)) throw Exception('disk full');
    if (falseOn.contains(key)) return false;
    land();
    return true;
  }

  @override
  Future<bool> setString(String key, String value) {
    writes.add(key);
    unawaited(inner.setString(key, value)); // the cache takes it at once, whatever the store says
    return _platform(key, () => disk[key] = value);
  }

  @override
  Future<bool> remove(String key) {
    writes.add('-$key');
    unawaited(inner.remove(key));
    return _platform(key, () => disk.remove(key));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(invocation.memberName.toString());
}

/// A restart: fresh prefs holding only what reached [RecordingPrefs.disk].
Future<SharedPreferences> restartFromDisk(RecordingPrefs rec) {
  SharedPreferences.setMockInitialValues(Map.of(rec.disk));
  return SharedPreferences.getInstance();
}

String _stored(String clientId, {DateTime? at, String name = 'Aung Aung'}) => jsonEncode({
      'clientId': clientId,
      'result': 'INVALID',
      'reason': 'changed_hands',
      'shownName': name,
      'shownSeat': 'Balcony · Row C · Seat 12',
      'scannedAt': (at ?? DateTime.now().subtract(const Duration(hours: 2))).toUtc().toIso8601String(),
    });

Map<String, Object> _storedRejected(List<String> ids, {DateTime? at}) => {_rejectedKey: '[${ids.map((i) => _stored(i, at: at)).join(',')}]'};

Map<String, dynamic> _oldPending(String id) => {'clientId': id, 'qr': 'x.y', 'method': 'QR', 'deviceId': 'd', 'scannedAt': '2027-01-15T10:40:00.000Z', '_accepted': true};

Future<(NoticeApi, ProviderContainer, String qr)> pumpDevice(WidgetTester tester, {String lang = 'en', Map<String, Object> prefs = const {}, SharedPreferences? sp, NoticeApi? api, SharedPreferences Function(SharedPreferences)? wrap}) async {
  final (qr, key) = await tester.runAsync(() => signedQr(_tid)) as (String, String);
  phoneScreen(tester);
  CheckinController.resetProcessState(); // a new device, or a restart: nothing of the last run is in memory
  if (sp == null) {
    SharedPreferences.setMockInitialValues({'crew_lang': lang, ...readySession(), ...prefs});
    sp = await SharedPreferences.getInstance();
    if (wrap != null) sp = wrap(sp);
  }
  final a = api ?? NoticeApi(MemoryTokenStore());
  await tester.pumpWidget(ProviderScope(
    key: UniqueKey(),
    overrides: [
      prefsProvider.overrideWithValue(sp),
      apiProvider.overrideWithValue(a),
      cameraEnabledProvider.overrideWithValue(false),
      autoSyncProvider.overrideWithValue(false),
      scanDebounceProvider.overrideWithValue(Duration.zero),
    ],
    child: const CrewApp(),
  ));
  await tester.pumpAndSettle();
  a.publicKey = key;
  return (a, ProviderScope.containerOf(tester.element(find.byType(CrewApp))), qr);
}

Future<void> pumpEventQueueFor() => Future<void>.delayed(const Duration(milliseconds: 50));

Future<void> loadList(WidgetTester tester, ProviderContainer c) => tester.runAsync(() => c.read(checkinProvider.notifier).refreshManifest());

/// Accept one scan offline, close its card, then reach the server which answers as [api] says.
Future<void> acceptThenSync(WidgetTester tester, NoticeApi api, ProviderContainer c, String qr, {bool closeCard = true}) async {
  api.offline = true;
  await tester.runAsync(() => c.read(checkinProvider.notifier).scan(qr));
  api.offline = false;
  if (closeCard) c.read(checkinProvider.notifier).dismissResult();
  await tester.runAsync(() => c.read(checkinProvider.notifier).refresh());
  await tester.pumpAndSettle();
}

/// Restart over what reached the disk: the notice still holds [rejected] scans and nothing waits in the queue.
Future<void> _expectAfterRestart(WidgetTester tester, RecordingPrefs rec, {required int rejected, int pending = 0}) async {
  await tester.pumpWidget(const SizedBox.shrink());
  final sp = (await tester.runAsync(() => restartFromDisk(rec)))!;
  final (_, c, _) = await pumpDevice(tester, sp: sp, api: NoticeApi(MemoryTokenStore()));
  expect(c.read(checkinProvider).rejected, hasLength(rejected), reason: 'after a restart, from what reached the disk');
  expect(c.read(checkinProvider).pending, hasLength(pending), reason: 'the queue on disk after a restart');
  expect(_notice, rejected > 0 ? findsOneWidget : findsNothing);
}

Finder get _notice => find.byKey(const Key('doorNotice'));
Finder get _dismissAny => find.descendant(of: _notice, matching: find.byType(FilledButton));
Finder get _dismiss => find.widgetWithText(FilledButton, "I've seen this");

String _enSeat() => 'Balcony · Row C · Seat 12';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('my');
  });

  testWidgets('the upload is unchanged', (tester) async {
    final (api, c, qr) = await pumpDevice(tester);
    await loadList(tester, c);
    api.offline = true;
    await tester.runAsync(() => c.read(checkinProvider.notifier).scan(qr));
    await tester.pumpAndSettle();
    final sp = c.read(prefsProvider);
    final saved = (jsonDecode(sp.getString(_pendingKey)!) as List).single as Map<String, dynamic>;
    expect(saved.containsKey('_shown'), isTrue, reason: 'kept on the device');
    api.offline = false;
    api.result = 'ACCEPTED';
    await tester.runAsync(() => c.read(checkinProvider.notifier).refresh());
    expect(api.synced.single.keys.toSet(), _uploadKeys);
    expect(api.synced.single['method'], 'QR');
    expect(api.synced.single['qr'], qr);
    expect(api.synced.single['deviceId'], isNotEmpty);
    expect(api.synced.single['gate'], 'Side door');
    await tester.pumpAndSettle();
  });

  testWidgets('the offline decision is unchanged: valid, then a repeat', (tester) async {
    final (api, c, qr) = await pumpDevice(tester);
    await loadList(tester, c);
    api.offline = true;
    var out = await tester.runAsync(() => c.read(checkinProvider.notifier).scan(qr));
    expect((out!.result, out.reason, out.offline), ('ACCEPTED', null, true));
    out = await tester.runAsync(() => c.read(checkinProvider.notifier).scan(qr));
    expect((out!.result, out.offline), ('ALREADY_CHECKED_IN', true));
    expect(c.read(checkinProvider).pending, hasLength(1));
    await tester.pumpAndSettle();
  });

  testWidgets('the offline decision is unchanged: stale version, void, repeat, not in the list', (tester) async {
    // not in the list
    var (api, c, qr) = await pumpDevice(tester);
    await loadList(tester, c);
    api.offline = true;
    final (other, _) = await tester.runAsync(() => signedQr('bbbbbbbb-0000-0000-0000-00000000000b')) as (String, String);
    // another signing key: the device's list cannot verify it
    var out = await tester.runAsync(() => c.read(checkinProvider.notifier).scan(other));
    expect(out!.result, 'INVALID');
    expect(c.read(checkinProvider).pending, isEmpty);
    // stale version
    api.manifestVersion = 2;
    await tester.runAsync(() => c.read(checkinProvider.notifier).refreshManifest());
    api.offline = false;
    await tester.runAsync(() => c.read(checkinProvider.notifier).refreshManifest());
    api.offline = true;
    out = await tester.runAsync(() => c.read(checkinProvider.notifier).scan(qr));
    expect((out!.result, out.reason), ('INVALID', 'outdated_qr'));
    // void in the list
    api.manifestVersion = 1;
    api.manifestStatus = 'VOID';
    api.offline = false;
    await tester.runAsync(() => c.read(checkinProvider.notifier).refreshManifest());
    api.offline = true;
    c.read(checkinProvider.notifier).dismissResult();
    out = await tester.runAsync(() => c.read(checkinProvider.notifier).scan(qr));
    expect(out!.result, 'VOID');
    expect(c.read(checkinProvider).pending, isEmpty);
    await tester.pumpAndSettle();
  });

  testWidgets('a saved scan keeps what was shown', (tester) async {
    final (api, c, qr) = await pumpDevice(tester);
    await loadList(tester, c);
    api.offline = true;
    await tester.runAsync(() => c.read(checkinProvider.notifier).scan(qr));
    final item = c.read(checkinProvider).pending.single;
    expect(item['_shown'], {'name': 'Aung Aung', 'seat': _enSeat(), 'seatMy': 'ဝရန်တာ · အတန်း C · ခုံ 12'});
    final saved = (jsonDecode(c.read(prefsProvider).getString(_pendingKey)!) as List).single as Map<String, dynamic>;
    expect((saved['_shown'] as Map)['name'], 'Aung Aung');
    expect(saved['_accepted'], isTrue);
    await tester.pumpAndSettle();
  });

  group('which answers raise the notice', () {
    for (final r in const [('INVALID', 'changed_hands'), ('INVALID', 'outdated_qr'), ('INVALID', 'unknown_ticket'), ('INVALID', 'signature'), ('VOID', null), ('REFUNDED', null), ('TRANSFERRED', null)]) {
      testWidgets('${r.$1} ${r.$2 ?? ''} raises it', (tester) async {
        final (api, c, qr) = await pumpDevice(tester);
        await loadList(tester, c);
        api
          ..result = r.$1
          ..reason = r.$2;
        await acceptThenSync(tester, api, c, qr);
        expect(_notice, findsOneWidget);
        expect(find.text('Check-ins that turned out not valid'), findsOneWidget);
        expect(find.textContaining(_enSeat()), findsOneWidget);
        expect(find.text('Shown: Aung Aung'), findsOneWidget);
        // its own line in the notice: it starts with a capital
        final why = switch ((r.$1, r.$2)) {
          ('VOID', _) => 'The ticket was cancelled',
          ('REFUNDED', _) => 'The ticket was refunded',
          ('TRANSFERRED', _) => 'This place was passed on to someone else',
          (_, 'changed_hands') => 'This place went to someone else',
          (_, 'outdated_qr') => 'The QR code was out of date',
          (_, 'signature') => 'The QR code was not genuine',
          _ => 'The ticket was not found',
        };
        expect(find.text(why), findsOneWidget);
        final moved = r.$2 == 'changed_hands' || r.$2 == 'outdated_qr' || r.$1 == 'TRANSFERRED';
        expect(find.text('Now with Ko New'), moved ? findsOneWidget : findsNothing);
        expect(_dismiss, findsOneWidget);
        expect(find.descendant(of: _notice, matching: find.byType(FilledButton)), findsOneWidget, reason: 'one gold button');
      });
    }

    testWidgets('no notice for already checked in; today\'s banner is shown', (tester) async {
      final (api, c, qr) = await pumpDevice(tester);
      await loadList(tester, c);
      api
        ..result = 'ALREADY_CHECKED_IN'
        ..reason = null;
      await acceptThenSync(tester, api, c, qr);
      expect(_notice, findsNothing);
      expect(c.read(checkinProvider).rejected, isEmpty);
      expect(find.textContaining('Synced: was already checked in at another gate'), findsOneWidget);
      expect(c.read(prefsProvider).getString(_rejectedKey), isNull);
    });

    testWidgets('an accepted answer raises no notice', (tester) async {
      final (api, c, qr) = await pumpDevice(tester);
      await loadList(tester, c);
      api.result = 'ACCEPTED';
      await acceptThenSync(tester, api, c, qr);
      expect(_notice, findsNothing);
      expect(c.read(checkinProvider).rejected, isEmpty);
    });

    test('the answers that raise it', () {
      expect(noticeAfterSync, {'INVALID', 'VOID', 'REFUNDED', 'TRANSFERRED'});
      expect(noticeAfterSync.contains('ALREADY_CHECKED_IN'), isFalse);
    });
  });

  testWidgets('the recent list and the banner keep their marks beside the notice', (tester) async {
    final (api, c, qr) = await pumpDevice(tester);
    await loadList(tester, c);
    await acceptThenSync(tester, api, c, qr);
    expect(c.read(checkinProvider).conflicts, hasLength(1));
    await tester.tap(_dismiss);
    await tester.pumpAndSettle();
    expect(_notice, findsNothing);
    expect(find.textContaining('Synced: some check-ins were not valid'), findsOneWidget);
    expect(c.read(checkinProvider).conflicts, hasLength(1), reason: 'the dismiss leaves the banner alone');
  });

  testWidgets('the name shown is the saved one, not the server\'s holder', (tester) async {
    final (api, c, qr) = await pumpDevice(tester);
    await loadList(tester, c);
    api.holderNow = 'Ko New';
    await acceptThenSync(tester, api, c, qr);
    expect(find.text('Shown: Aung Aung'), findsOneWidget);
    expect(find.text('Shown: Ko New'), findsNothing);
  });

  testWidgets('a holder equal to the shown name is not "now with"', (tester) async {
    final (api, c, qr) = await pumpDevice(tester);
    await loadList(tester, c);
    api.holderNow = 'Aung Aung';
    await acceptThenSync(tester, api, c, qr);
    expect(_notice, findsOneWidget);
    expect(find.textContaining('Now with'), findsNothing);
  });

  testWidgets('an answer without a ticket uses the device\'s own name and place', (tester) async {
    final (api, c, qr) = await pumpDevice(tester);
    await loadList(tester, c);
    api
      ..reason = 'unknown_ticket'
      ..holderNow = null;
    await acceptThenSync(tester, api, c, qr);
    expect(find.text('Shown: Aung Aung'), findsOneWidget);
    expect(find.textContaining(_enSeat()), findsOneWidget);
    expect(find.text('The ticket was not found'), findsOneWidget);
    expect(find.textContaining('Now with'), findsNothing);
  });

  testWidgets('an older saved scan without what was shown', (tester) async {
    final old = {'clientId': 'old-1', 'qr': 'x.y', 'method': 'QR', 'deviceId': 'd', 'scannedAt': '2027-01-15T10:40:00.000Z', '_accepted': true};
    final (api, c, _) = await pumpDevice(tester, prefs: {_pendingKey: jsonEncode([old])});
    api.holderNow = 'Ko New';
    await tester.runAsync(() => c.read(checkinProvider.notifier).refresh());
    await tester.pumpAndSettle();
    expect(_notice, findsOneWidget);
    expect(find.text('Name not saved'), findsOneWidget);
    expect(find.textContaining('Shown:'), findsNothing);
    expect(find.text('Ko New'), findsNothing, reason: 'the server\'s holder is never presented as the person let in');
  });

  group('when it appears', () {
    testWidgets('the notice waits for the result card', (tester) async {
      final (api, c, qr) = await pumpDevice(tester);
      await loadList(tester, c);
      await acceptThenSync(tester, api, c, qr, closeCard: false);
      expect(c.read(checkinProvider).last, isNotNull);
      expect(c.read(checkinProvider).rejected, hasLength(1));
      expect(_notice, findsNothing);
      expect(find.byKey(const Key('result')), findsOneWidget, reason: 'the card is not covered or replaced');
      c.read(checkinProvider.notifier).dismissResult();
      await tester.pumpAndSettle();
      expect(_notice, findsOneWidget);
      expect(find.byKey(const Key('result')), findsNothing);
    });

    testWidgets('a non-accepted card open also holds it back', (tester) async {
      final (api, c, qr) = await pumpDevice(tester);
      await loadList(tester, c);
      await acceptThenSync(tester, api, c, qr);
      await tester.tap(_dismiss);
      await tester.pumpAndSettle();
      // a new rejection, while a refusing card is open
      api.offline = true;
      await tester.runAsync(() => c.read(checkinProvider.notifier).scan(qr));
      api.offline = false;
      c.read(checkinProvider.notifier).dismissResult();
      await tester.runAsync(() => c.read(checkinProvider.notifier).scan('void.qr')); // answered online: a VOID card
      await tester.pumpAndSettle();
      expect(c.read(checkinProvider).last?.result, 'VOID');
      await tester.runAsync(() => c.read(checkinProvider.notifier).refresh());
      await tester.pumpAndSettle();
      expect(c.read(checkinProvider).rejected, hasLength(1));
      expect(_notice, findsNothing);
      expect(find.byKey(const Key('result')), findsOneWidget);
      c.read(checkinProvider.notifier).dismissResult();
      await tester.pumpAndSettle();
      expect(_notice, findsOneWidget);
    });

    testWidgets('the lookup card dialog holds it until it closes, then it shows on the lookup screen', (tester) async {
      final (api, c, _) = await pumpDevice(tester, prefs: {_pendingKey: jsonEncode([_oldPending('old-1')])});
      await tester.tap(find.byTooltip('Find guest'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('lookupInput')), 'Aung');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Check in'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Check in').last);
      await tester.pumpAndSettle();
      expect(find.text('Checked in'), findsOneWidget);
      await tester.runAsync(() => c.read(checkinProvider.notifier).refresh());
      await tester.pumpAndSettle();
      expect(c.read(checkinProvider).rejected, hasLength(1));
      expect(find.text('Checked in'), findsOneWidget);
      expect(_notice, findsNothing, reason: 'the card is open');
      await tester.tapAt(const Offset(5, 5)); // close the card, as staff do
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('lookupInput')), findsOneWidget, reason: 'still on the lookup screen');
      expect(_notice, findsOneWidget, reason: 'no card is on screen any more');
      expect(c.read(checkinProvider).noticeHolds, 0);
      expect(api.syncs, greaterThan(0));
    });
  });

  testWidgets('leaving the lookup screen while a check-in is still answering: the result shows on the scan screen', (tester) async {
    final api = _SlowManualApi(MemoryTokenStore());
    final (_, c, _) = await pumpDevice(tester, api: api);
    await tester.tap(find.byTooltip('Find guest'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('lookupInput')), 'Aung');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Check in'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Check in').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(api.manual, hasLength(1), reason: 'the check-in is on its way');
    await tester.pageBack(); // staff leave before the answer comes
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('lookupInput')), findsNothing);
    api.answer.complete();
    await tester.pumpAndSettle();
    expect(c.read(checkinProvider).last?.result, 'ACCEPTED', reason: 'the result is not thrown away');
    expect(find.byKey(const Key('result')), findsOneWidget, reason: 'shown on the scan screen, as before');
    expect(c.read(checkinProvider).noticeHolds, 1, reason: 'only the scan screen card holds the notice now');
  });

  testWidgets('leaving the lookup screen mid check-in: no flash of the notice, and the card hides itself like a scanned one', (tester) async {
    final api = _SlowManualApi(MemoryTokenStore());
    final (_, c, _) = await pumpDevice(tester, api: api, prefs: {_pendingKey: jsonEncode([_oldPending('old-1')])});
    final due = <bool>[];
    c.listen(checkinProvider.select((s) => s.noticeDue), (_, v) => due.add(v));
    await tester.tap(find.byTooltip('Find guest'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('lookupInput')), 'Aung');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Check in'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Check in').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    // a rejection comes in meanwhile: held by the check-in in progress
    await tester.runAsync(() => c.read(checkinProvider.notifier).refresh());
    await tester.pump();
    expect(c.read(checkinProvider).rejected, hasLength(1));
    await tester.pageBack();
    await tester.pumpAndSettle();
    api.answer.complete();
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('result')), findsOneWidget);
    expect(due, isNot(contains(true)), reason: 'the notice did not flash between the two holds');
    expect(_notice, findsNothing);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('result')), findsNothing, reason: 'an accepted card clears itself after 4 seconds');
    expect(_notice, findsOneWidget);
  });

  testWidgets('the notice collects everything not yet dismissed', (tester) async {
    final (api, c, qr) = await pumpDevice(tester);
    await loadList(tester, c);
    await acceptThenSync(tester, api, c, qr, closeCard: false);
    c.read(checkinProvider.notifier).dismissResult();
    await tester.runAsync(() => c.read(checkinProvider.notifier).refreshManifest());
    api.holderNow = 'Ma New';
    await acceptThenSync(tester, api, c, qr);
    expect(c.read(checkinProvider).rejected, hasLength(2));
    expect(find.text('Shown: Aung Aung'), findsNWidgets(2));
    expect(find.text('Now with Ko New'), findsOneWidget);
    expect(find.text('Now with Ma New'), findsOneWidget);
    await tester.tap(_dismiss);
    await tester.pumpAndSettle();
    expect(_notice, findsNothing);
    expect(c.read(checkinProvider).rejected, isEmpty);
    expect(c.read(prefsProvider).getString(_rejectedKey), anyOf(isNull, '[]'));
  });

  testWidgets('a scan answered twice is listed once', (tester) async {
    final (api, c, qr) = await pumpDevice(tester);
    await loadList(tester, c);
    await acceptThenSync(tester, api, c, qr);
    final one = c.read(checkinProvider).rejected.single;
    // the same entry sent again (a resend after a dropped connection)
    final item = {'clientId': one.clientId, 'qr': qr, 'method': 'QR', 'deviceId': 'd', 'scannedAt': '2027-01-15T10:40:00.000Z', '_accepted': true};
    await c.read(prefsProvider).setString(_pendingKey, jsonEncode([item]));
    c.invalidate(checkinProvider);
    await tester.runAsync(() => c.read(checkinProvider.notifier).refresh());
    await tester.pumpAndSettle();
    expect(c.read(checkinProvider).rejected, hasLength(1));
    expect(find.text('Shown: Aung Aung'), findsOneWidget);
  });

  group('the notice can only be dismissed with its button', () {
    testWidgets('no tap outside, no back gesture; then scanning continues', (tester) async {
      final (api, c, qr) = await pumpDevice(tester);
      await loadList(tester, c);
      await acceptThenSync(tester, api, c, qr);
      expect(_notice, findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(_notice, findsOneWidget);
      expect(await tester.binding.handlePopRoute(), isTrue, reason: 'back is taken by the notice');
      await tester.pumpAndSettle();
      expect(_notice, findsOneWidget);
      expect(find.byKey(const Key('manualInput')).hitTestable(), findsNothing, reason: 'the scan screen is covered');
      await tester.tap(_dismiss);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('manualInput')).hitTestable(), findsOneWidget);
    });
  });

  group('the keyboard scanner after the notice', () {
    bool manualFocused(WidgetTester tester) =>
        tester.widget<EditableText>(find.descendant(of: find.byKey(const Key('manualInput')), matching: find.byType(EditableText))).focusNode.hasFocus;

    testWidgets('the manual input gets its focus back once the notice is dismissed', (tester) async {
      final (api, c, qr) = await pumpDevice(tester);
      await loadList(tester, c);
      await tester.tap(find.byKey(const Key('manualInput')));
      await tester.pumpAndSettle();
      expect(manualFocused(tester), isTrue);
      await acceptThenSync(tester, api, c, qr);
      expect(_notice, findsOneWidget);
      expect(manualFocused(tester), isFalse, reason: 'nothing under the notice takes keys');
      await tester.tap(_dismissAny);
      await tester.pumpAndSettle();
      expect(manualFocused(tester), isTrue, reason: 'a keyboard scanner types into it again');
      // and it scans
      await tester.enterText(find.byKey(const Key('manualInput')), 'void.qr');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.runAsync(pumpEventQueueFor);
      await tester.pumpAndSettle();
      expect(api.scans, isNotEmpty);
    });

    /// A typed scan as a keyboard-wedge scanner sends it: text into the focused input, then Enter.
    Future<void> wedgeScan(WidgetTester tester, String code) async {
      tester.testTextInput.enterText(code);
      await tester.runAsync(() async {
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await pumpEventQueueFor();
      });
      await tester.pumpAndSettle();
    }

    testWidgets('a result card closed with a mouse click (which unfocuses the field) gives the scanner its input back', (tester) async {
      final (api, c, qr) = await pumpDevice(tester);
      await loadList(tester, c);
      await tester.tap(find.byKey(const Key('manualInput')));
      await tester.pumpAndSettle();
      api.offline = true;
      await wedgeScan(tester, qr);
      expect(find.byKey(const Key('result')), findsOneWidget);
      expect(manualFocused(tester), isTrue);
      await tester.tap(find.byKey(const Key('result')), kind: PointerDeviceKind.mouse); // staff close the card
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('result')), findsNothing);
      expect(manualFocused(tester), isTrue, reason: 'the next scan must reach the input');
    });

    testWidgets('the input was in use but lost focus before the notice came: focus comes back after dismissing', (tester) async {
      final (api, c, qr) = await pumpDevice(tester);
      await loadList(tester, c);
      await tester.tap(find.byKey(const Key('manualInput')));
      await tester.pumpAndSettle();
      api.offline = true;
      await wedgeScan(tester, qr);
      c.read(checkinProvider.notifier).dismissResult(); // the card hides itself
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('attendance')), kind: PointerDeviceKind.mouse); // a click elsewhere on the screen
      await tester.pumpAndSettle();
      expect(manualFocused(tester), isTrue, reason: 'a click outside the input no longer takes its focus while it is in use');
      FocusManager.instance.primaryFocus!.unfocus(); // focus dropped without staff choosing another control (as a browser can)
      await tester.pumpAndSettle();
      expect(manualFocused(tester), isFalse);
      api.offline = false;
      await tester.runAsync(() => c.read(checkinProvider.notifier).refresh());
      await tester.pumpAndSettle();
      expect(_notice, findsOneWidget);
      await tester.tap(_dismissAny, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(manualFocused(tester), isTrue, reason: 'the scanner types into the input again');
    });

    testWidgets('a field used elsewhere since (the lookup screen): the scan input does not take the focus after the notice', (tester) async {
      final (api, c, qr) = await pumpDevice(tester);
      await loadList(tester, c);
      await tester.tap(find.byKey(const Key('manualInput')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Find guest'));
      await tester.pumpAndSettle();
      bool lookupFocused() =>
          tester.widget<EditableText>(find.descendant(of: find.byKey(const Key('lookupInput')), matching: find.byType(EditableText))).focusNode.hasFocus;
      expect(lookupFocused(), isTrue);
      await acceptThenSync(tester, api, c, qr);
      expect(_notice, findsOneWidget);
      await tester.tap(_dismissAny);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('lookupInput')), findsOneWidget);
      final owner = FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<TextField>();
      expect(owner?.key, isNot(const Key('manualInput')), reason: 'staff were in the lookup; the scan input does not take the focus');
    });

    testWidgets('focus is not forced onto the input when it did not have it', (tester) async {
      final (api, c, qr) = await pumpDevice(tester);
      await loadList(tester, c);
      expect(manualFocused(tester), isFalse);
      await acceptThenSync(tester, api, c, qr);
      await tester.tap(_dismissAny);
      await tester.pumpAndSettle();
      expect(manualFocused(tester), isFalse);
    });
  });

  group('it survives a restart', () {
    testWidgets('shown again after a restart; gone once dismissed', (tester) async {
      final (api, c, qr) = await pumpDevice(tester);
      await loadList(tester, c);
      await acceptThenSync(tester, api, c, qr);
      expect(_notice, findsOneWidget);
      final sp = c.read(prefsProvider);
      final stored = jsonDecode(sp.getString(_rejectedKey)!) as List;
      expect(stored, hasLength(1));
      expect((stored.single as Map)['shownName'], 'Aung Aung');
      // restart: nothing is held in memory
      await tester.pumpWidget(const SizedBox.shrink());
      final (_, c2, _) = await pumpDevice(tester, sp: sp, api: NoticeApi(MemoryTokenStore()));
      expect(c2.read(checkinProvider).rejected, hasLength(1));
      expect(_notice, findsOneWidget);
      expect(find.text('Shown: Aung Aung'), findsOneWidget);
      expect(find.text('Now with Ko New'), findsOneWidget);
      await tester.tap(_dismiss);
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      final (_, c3, _) = await pumpDevice(tester, sp: sp, api: NoticeApi(MemoryTokenStore()));
      expect(c3.read(checkinProvider).rejected, isEmpty);
      expect(_notice, findsNothing);
    });

    testWidgets('it is written before the queue is shortened', (tester) async {
      late RecordingPrefs rec;
      final (api, c, qr) = await pumpDevice(tester, wrap: (sp) => rec = RecordingPrefs(sp));
      await loadList(tester, c);
      api.offline = true;
      await tester.runAsync(() => c.read(checkinProvider.notifier).scan(qr));
      api.offline = false;
      rec.writes.clear();
      await tester.runAsync(() => c.read(checkinProvider.notifier).refresh());
      final r = rec.writes.indexOf(_rejectedKey), q = rec.writes.indexOf(_pendingKey);
      expect(r, isNonNegative);
      expect(q, isNonNegative);
      expect(r, lessThan(q), reason: 'writes were ${rec.writes}');
      await tester.pumpAndSettle();
    });

    testWidgets('another event opened: the old event\'s notice stays stored', (tester) async {
      final (_, c, _) = await pumpDevice(tester, prefs: _storedRejected(['r1']));
      expect(_notice, findsOneWidget);
      await c.read(sessionProvider.notifier).chooseEvent(CrewEvent.fromJson({...eventJson(), 'id': '33333333-3333-3333-3333-333333333333'}));
      await tester.pumpAndSettle();
      expect(c.read(prefsProvider).getString(_rejectedKey), isNotNull);
      expect(_notice, findsNothing);
      await c.read(sessionProvider.notifier).chooseEvent(CrewEvent.fromJson(eventJson()));
      await tester.pumpAndSettle();
      expect(_notice, findsOneWidget, reason: 'back on that event, the notice is still due');
    });

    testWidgets('an automatic sign-out keeps them; the next session on that event shows the notice first', (tester) async {
      final (_, c, _) = await pumpDevice(tester, prefs: _storedRejected(['r1']));
      await c.read(sessionProvider.notifier).signOut(); // what a 401 does
      await tester.pumpAndSettle();
      expect(c.read(sessionProvider), isNull);
      expect(c.read(prefsProvider).getString(_rejectedKey), isNotNull);
      expect(_notice, findsNothing);
      await c.read(sessionProvider.notifier).redeemCode('K7QM-4XRT', 'Gate phone');
      await tester.pumpAndSettle();
      expect(_notice, findsOneWidget);
      expect(find.text('Shown: Aung Aung'), findsOneWidget);
      expect(find.byKey(const Key('manualInput')).hitTestable(), findsNothing);
    });

    for (final action in ['Change event or gate', 'Sign out']) {
      testWidgets('manual "$action" waits for the notice to be dismissed', (tester) async {
        final (api, c, _) = await pumpDevice(tester, prefs: {_pendingKey: jsonEncode([_oldPending('old-1')])});
        api.holderNow = null;
        // a result card is open (and a rejected scan came in meanwhile), so the notice is held and the menu can be reached
        await tester.runAsync(() => c.read(checkinProvider.notifier).scan('void.qr'));
        await tester.pumpAndSettle();
        await tester.runAsync(() => c.read(checkinProvider.notifier).refresh());
        await tester.pumpAndSettle();
        expect(c.read(checkinProvider).rejected, hasLength(1));
        expect(_notice, findsNothing);
        await tester.tap(find.byType(PopupMenuButton<String>));
        await tester.pumpAndSettle();
        await tester.tap(find.text(action));
        await tester.pumpAndSettle();
        expect(c.read(sessionProvider), isNotNull, reason: 'not yet');
        expect(c.read(sessionProvider)!.deviceName, 'Gate phone');
        c.read(checkinProvider.notifier).dismissResult();
        await tester.pumpAndSettle();
        expect(_notice, findsOneWidget, reason: 'shown first');
        expect(c.read(sessionProvider)?.deviceName, 'Gate phone');
        await tester.tap(_dismiss);
        await tester.pumpAndSettle();
        if (action == 'Sign out') {
          expect(c.read(sessionProvider), isNull);
        } else {
          expect(c.read(sessionProvider)!.deviceName, isEmpty);
        }
        expect(c.read(prefsProvider).getString(_rejectedKey), isNull);
      });
    }

    testWidgets('a held sign-out is let go when the session resets (401); it never runs in a later session', (tester) async {
      final (api, c, _) = await pumpDevice(tester, prefs: {_pendingKey: jsonEncode([_oldPending('old-1')])});
      api.holderNow = null;
      // a result card holds the notice back, so the menu can be reached
      await tester.runAsync(() => c.read(checkinProvider.notifier).scan('void.qr'));
      await tester.pumpAndSettle();
      await tester.runAsync(() => c.read(checkinProvider.notifier).refresh());
      await tester.pumpAndSettle();
      expect(c.read(checkinProvider).rejected, hasLength(1));
      // the waiter the menu's sign-out is held on, seen from here
      bool? released;
      unawaited(c.read(checkinProvider.notifier).whenNoticeDismissed().then((v) => released = v));
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      expect(c.read(sessionProvider), isNotNull, reason: 'held');
      await c.read(sessionProvider.notifier).signOut(); // what a 401 does
      await tester.pumpAndSettle();
      expect(released, isFalse, reason: 'the waiter is let go without running its action');
      await c.read(sessionProvider.notifier).redeemCode('K7QM-4XRT', 'Gate phone');
      await tester.pumpAndSettle();
      expect(_notice, findsOneWidget);
      await tester.tap(_dismissAny);
      await tester.pumpAndSettle();
      expect(c.read(sessionProvider), isNotNull, reason: 'the old sign-out does not run in the new session');
    });

    testWidgets('entries older than 7 days are dropped at start-up, in every event', (tester) async {
      final old = DateTime.now().subtract(const Duration(days: 8));
      const other = 'crew_rejected_33333333-3333-3333-3333-333333333333';
      final (_, c, _) = await pumpDevice(tester, prefs: {
        _rejectedKey: '[${_stored('fresh')},${_stored('stale', at: old)}]',
        other: '[${_stored('stale-other', at: old)}]',
      });
      expect(c.read(checkinProvider).rejected.map((r) => r.clientId), ['fresh']);
      expect((jsonDecode(c.read(prefsProvider).getString(_rejectedKey)!) as List), hasLength(1));
      expect(c.read(prefsProvider).getString(other), isNull);
      expect(_notice, findsOneWidget);
      expect(find.text('Shown: Aung Aung'), findsOneWidget);
    });
  });

  for (final lang in ['en', 'my']) {
    testWidgets('large text: the notice with two scans scrolls and the button stays reachable ($lang)', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final errors = <String>[];
      final previous = FlutterError.onError;
      FlutterError.onError = (d) => errors.add(d.toDiagnosticsNode().toStringDeep().split('\n').where((l) => l.contains('overflowed')).join(' / '));
      try {
        final (api, c, qr) = await pumpDevice(tester, lang: lang);
        tester.view.physicalSize = const Size(390 * 3, 844 * 3);
        await loadList(tester, c);
        await acceptThenSync(tester, api, c, qr);
        c.read(checkinProvider.notifier).dismissResult();
        await tester.runAsync(() => c.read(checkinProvider.notifier).refreshManifest());
        await acceptThenSync(tester, api, c, qr);
        expect(c.read(checkinProvider).rejected, hasLength(2));
        expect(_notice, findsOneWidget);
        expect(errors, isEmpty, reason: 'overflow');
        expect(find.descendant(of: _notice, matching: find.byType(FilledButton)), findsOneWidget, reason: 'one gold button');
        final button = find.descendant(of: _notice, matching: find.byType(FilledButton));
        expect(button.hitTestable(), findsOneWidget);
        final r = tester.getRect(button);
        expect(r.bottom, lessThanOrEqualTo(844 + 0.5));
        expect(r.top, greaterThanOrEqualTo(0));
        // the list scrolls
        expect(find.descendant(of: _notice, matching: find.byType(Scrollable)), findsWidgets);
        await tester.drag(find.descendant(of: _notice, matching: find.byType(SingleChildScrollView)).first, const Offset(0, -600));
        await tester.pumpAndSettle();
        expect(button.hitTestable(), findsOneWidget);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(_notice, findsNothing);
        expect(errors, isEmpty);
      } finally {
        FlutterError.onError = previous;
      }
    });
  }

  testWidgets('in Myanmar the notice is in Myanmar with the Myanmar place', (tester) async {
    final (api, c, qr) = await pumpDevice(tester, lang: 'my');
    await loadList(tester, c);
    await acceptThenSync(tester, api, c, qr);
    expect(_notice, findsOneWidget);
    expect(find.textContaining('Check-ins'), findsNothing);
    expect(find.textContaining("I've seen"), findsNothing);
    expect(find.descendant(of: _notice, matching: find.textContaining('စင့်ခ်')), findsNothing, reason: 'the notice does not talk about syncing');
    expect(find.textContaining('Shown:'), findsNothing);
    expect(find.textContaining('Now with'), findsNothing);
    expect(find.textContaining('ဝရန်တာ · အတန်း C · ခုံ 12'), findsOneWidget);
    expect(find.textContaining('Aung Aung'), findsWidgets);
    expect(find.text('မြင်ပြီးပါပြီ'), findsOneWidget);
    expect(find.text('ဤနေရာကို အခြားသူထံ ပေးလိုက်ပြီး'), findsOneWidget);
    expect(find.descendant(of: _notice, matching: find.textContaining('Ko New')), findsOneWidget);
    await tester.tap(_dismissAny);
    await tester.pumpAndSettle();
    expect(_notice, findsNothing);
  });

  test('the notice wording: no "sync", and a passed-on ticket says "this place" like a place that changed hands', () {
    final en = lookupL10n(const Locale('en')), my = lookupL10n(const Locale('my'));
    expect(en.tcNoticeTitle.toLowerCase(), isNot(contains('sync')));
    expect(my.tcNoticeTitle, isNot(contains('စင့်ခ်')));
    expect(en.tcWhyTransferred, startsWith('this place'));
    expect(en.syncWhyChangedHands, startsWith('this place'));
    expect(my.tcWhyTransferred, startsWith('ဤနေရာကို'));
    expect(my.syncWhyChangedHands, startsWith('ဤနေရာကို'));
  });

  testWidgets('a QR presented while the notice is up produces no check-in and no card', (tester) async {
    final (api, c, qr) = await pumpDevice(tester, prefs: _storedRejected(['r1']));
    expect(_notice, findsOneWidget);
    final scanner = tester.widget<QrScannerView>(find.byType(QrScannerView, skipOffstage: false));
    expect(scanner.paused, isTrue, reason: 'the camera is paused under the notice');
    scanner.onCode(qr);
    await tester.pumpAndSettle();
    expect(api.scans, isEmpty);
    expect(c.read(checkinProvider).last, isNull);
    expect(c.read(checkinProvider).pending, isEmpty);
    expect(find.byKey(const Key('result')), findsNothing);
  });

  testWidgets('a dismissed scan never returns and a new one is never lost (dismiss during a sync)', (tester) async {
    late RecordingPrefs rec;
    final (api, c, _) = await pumpDevice(tester,
        prefs: {..._storedRejected(['r1']), _pendingKey: jsonEncode([_oldPending('new-1')])}, wrap: (sp) => rec = RecordingPrefs(sp));
    expect(_notice, findsOneWidget);
    api.holderNow = null;
    await tester.runAsync(() async {
      // created in the real-async zone, where the sync runs
      final release = Completer<void>();
      rec.beforeSet = (key) => key == _pendingKey ? release.future : Future<void>.value();
      final f = c.read(checkinProvider.notifier).refresh();
      await pumpEventQueueFor();
      c.read(checkinProvider.notifier).dismissNotice(); // staff tap while the sync is still writing
      release.complete();
      await f;
    });
    await tester.pumpAndSettle();
    expect(c.read(checkinProvider).rejected.map((r) => r.clientId), ['new-1']);
    final stored = jsonDecode(rec.getString(_rejectedKey)!) as List;
    expect(stored.map((j) => (j as Map)['clientId']), ['new-1']);
    expect(_notice, findsOneWidget, reason: 'the newly rejected scan is shown');
  });

  group('a dismissed scan never comes back', () {
    testWidgets('the app died between the rejection write and the queue write; dismissed, restarted, resent', (tester) async {
      // what the device holds after the crash: the rejection was saved, the queue was not shortened
      final (_, c, _) = await pumpDevice(tester, prefs: {..._storedRejected(['A']), _pendingKey: jsonEncode([_oldPending('A')])});
      expect(_notice, findsOneWidget);
      await tester.tap(_dismissAny);
      await tester.pumpAndSettle();
      expect(_notice, findsNothing);
      final sp = c.read(prefsProvider);
      // restart, then the queue is sent again and the server says no again
      await tester.pumpWidget(const SizedBox.shrink());
      final (api, c2, _) = await pumpDevice(tester, sp: sp, api: NoticeApi(MemoryTokenStore()));
      await tester.runAsync(() => c2.read(checkinProvider.notifier).refresh());
      await tester.pumpAndSettle();
      expect(api.syncs, 1);
      expect(c2.read(checkinProvider).pending, isEmpty);
      expect(c2.read(checkinProvider).rejected, isEmpty);
      expect(_notice, findsNothing);
      expect(sp.getString(_rejectedKey), isNull);
    });

    testWidgets('a new rejection beside a dismissed one is still shown', (tester) async {
      final (_, c, _) = await pumpDevice(tester, prefs: {
        ..._storedRejected(['A']),
        _pendingKey: jsonEncode([_oldPending('A'), _oldPending('B')]),
      });
      await tester.tap(_dismissAny);
      await tester.pumpAndSettle();
      await tester.runAsync(() => c.read(checkinProvider.notifier).refresh());
      await tester.pumpAndSettle();
      expect(c.read(checkinProvider).rejected.map((r) => r.clientId), ['B']);
      expect(_notice, findsOneWidget);
    });

    testWidgets('dismissed ids are dropped after 7 days, in every event', (tester) async {
      final old = DateTime.now().subtract(const Duration(days: 8)).toUtc().toIso8601String();
      final recent = DateTime.now().subtract(const Duration(days: 1)).toUtc().toIso8601String();
      const other = 'crew_dismissed_33333333-3333-3333-3333-333333333333';
      final (_, c, _) = await pumpDevice(tester, prefs: {
        _dismissedKey: jsonEncode({'old': old, 'recent': recent}),
        other: jsonEncode({'old-other': old}),
      });
      final sp = c.read(prefsProvider);
      expect((jsonDecode(sp.getString(_dismissedKey)!) as Map).keys, ['recent']);
      expect(sp.getString(other), isNull);
    });
  });

  testWidgets('a failed save keeps only the rejected scans queued: fine ones are not resent', (tester) async {
    late RecordingPrefs rec;
    final (api, c, _) = await pumpDevice(tester,
        prefs: {_pendingKey: jsonEncode([_oldPending('fine'), _oldPending('bad')])}, wrap: (sp) => rec = RecordingPrefs(sp));
    api.resultById['fine'] = 'ACCEPTED';
    rec.falseOn.add(_rejectedKey);
    await tester.runAsync(() => c.read(checkinProvider.notifier).refresh());
    await tester.pumpAndSettle();
    expect(c.read(checkinProvider).pending.map((p) => p['clientId']), ['bad'], reason: 'the fine scan reached the server: it leaves the queue');
    expect((jsonDecode(rec.disk[_pendingKey] as String) as List).map((p) => (p as Map)['clientId']), ['bad']);
    expect(c.read(checkinProvider).syncFailing, isTrue);
    expect(c.read(checkinProvider).rejected.map((r) => r.clientId), ['bad']);
    rec.falseOn.clear();
    await tester.runAsync(() => c.read(checkinProvider.notifier).refresh());
    await tester.pumpAndSettle();
    expect(api.synced.where((x) => x['clientId'] == 'fine'), hasLength(1), reason: 'sent once');
    expect(c.read(checkinProvider).conflicts.where((x) => x.clientId == 'fine'), isEmpty, reason: 'no false "already checked in"');
    expect(c.read(checkinProvider).pending, isEmpty);
    expect(c.read(checkinProvider).checkedIn, 12, reason: 'the server count, nothing added twice');
    expect(c.read(checkinProvider).rejected.map((r) => r.clientId), ['bad']);
    expect(c.read(checkinProvider).syncFailing, isFalse);
    expect(find.text('Shown: Aung Aung'), findsNothing); // the old saved scan has no name
    expect(find.text('Name not saved'), findsOneWidget, reason: 'the notice lists the rejected scan once');
    await _expectAfterRestart(tester, rec, rejected: 1);
  });

  testWidgets('a queue write that reports false keeps the failing banner until the queue reaches the disk', (tester) async {
    late RecordingPrefs rec;
    final (api, c, _) = await pumpDevice(tester, prefs: {_pendingKey: jsonEncode([_oldPending('fine')])}, wrap: (sp) => rec = RecordingPrefs(sp));
    api.result = 'ACCEPTED';
    rec.falseOn.add(_pendingKey);
    await tester.runAsync(() => c.read(checkinProvider.notifier).refresh());
    await tester.pumpAndSettle();
    expect(c.read(checkinProvider).syncFailing, isTrue);
    expect(find.textContaining('Could not save the sync results'), findsOneWidget);
    // the next tick, with nothing left to upload, still sees it through
    await tester.runAsync(() => c.read(checkinProvider.notifier).refresh());
    await tester.pumpAndSettle();
    expect(c.read(checkinProvider).syncFailing, isTrue, reason: 'still nothing on the disk');
    rec.falseOn.clear();
    await tester.runAsync(() => c.read(checkinProvider.notifier).refresh());
    await tester.pumpAndSettle();
    expect(c.read(checkinProvider).syncFailing, isFalse);
    expect(find.textContaining('Could not save the sync results'), findsNothing);
    expect(api.syncs, 1, reason: 'nothing uploaded twice');
    await _expectAfterRestart(tester, rec, rejected: 0);
  });

  testWidgets('a dismissed id still in the stored list (its write failed) is never shown or saved again', (tester) async {
    final (_, c, _) = await pumpDevice(tester, prefs: {
      ..._storedRejected(['A']),
      _dismissedKey: jsonEncode({'A': DateTime.now().toUtc().toIso8601String()}),
      _pendingKey: jsonEncode([_oldPending('B')]),
    });
    expect(c.read(checkinProvider).rejected, isEmpty);
    expect(_notice, findsNothing);
    await tester.runAsync(() => c.read(checkinProvider.notifier).refresh());
    await tester.pumpAndSettle();
    expect(c.read(checkinProvider).rejected.map((r) => r.clientId), ['B']);
    final stored = jsonDecode(c.read(prefsProvider).getString(_rejectedKey)!) as List;
    expect(stored.map((j) => (j as Map)['clientId']), ['B']);
  });

  testWidgets('an event switched while a sync is on the network: each event keeps its own queue and notice', (tester) async {
    const otherId = '33333333-3333-3333-3333-333333333333';
    final bItem = {'clientId': 'b-1', 'qr': 'b.q', 'method': 'QR', 'deviceId': 'd', 'scannedAt': '2027-01-15T10:40:00.000Z', '_accepted': true};
    final (api, c, _) = await pumpDevice(tester, prefs: {
      _pendingKey: jsonEncode([_oldPending('a-1')]),
      'crew_pending_$otherId': jsonEncode([bItem]),
    });
    api.holderNow = null;
    await tester.runAsync(() async {
      api.syncGate = Completer<void>();
      final f = c.read(checkinProvider.notifier).refresh();
      await pumpEventQueueFor();
      expect(api.syncs, 1);
      await c.read(sessionProvider.notifier).chooseEvent(CrewEvent.fromJson({...eventJson(), 'id': otherId}));
      await pumpEventQueueFor();
      api.syncGate!.complete();
      await f;
      await pumpEventQueueFor();
    });
    await tester.pumpAndSettle();
    final sp = c.read(prefsProvider);
    expect(jsonDecode(sp.getString('crew_pending_$otherId')!), [bItem], reason: 'the other event\'s queue is untouched');
    expect(sp.getString('crew_rejected_$otherId'), isNull);
    expect(jsonDecode(sp.getString(_pendingKey)!), isEmpty, reason: 'the first event\'s queue reached the server');
    expect((jsonDecode(sp.getString(_rejectedKey)!) as List).map((j) => (j as Map)['clientId']), ['a-1']);
    expect(c.read(checkinProvider).rejected, isEmpty);
    expect(c.read(checkinProvider).pending.map((p) => p['clientId']), ['b-1']);
    expect(_notice, findsNothing);
  });

  testWidgets('if the rejected scans cannot be saved, the queue stays and staff are told', (tester) async {
    late RecordingPrefs rec;
    final (api, c, qr) = await pumpDevice(tester, wrap: (sp) => rec = RecordingPrefs(sp));
    await loadList(tester, c);
    api.offline = true;
    await tester.runAsync(() => c.read(checkinProvider.notifier).scan(qr));
    api.offline = false;
    c.read(checkinProvider.notifier).dismissResult();
    rec.failOn.add(_rejectedKey);
    await tester.runAsync(() => c.read(checkinProvider.notifier).refresh());
    await tester.pumpAndSettle();
    expect(c.read(checkinProvider).pending, hasLength(1), reason: 'the queue is kept, as now');
    expect(c.read(checkinProvider).pending.single.containsKey('_shown'), isTrue);
    expect(find.textContaining('Could not save the sync results'), findsOneWidget);
    // staff still see the rejected scan now, and once it can be saved the banner goes
    rec.failOn.clear();
    await tester.runAsync(() => c.read(checkinProvider.notifier).refresh());
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not save the sync results'), findsNothing);
    expect(c.read(checkinProvider).pending, isEmpty);
    expect(c.read(checkinProvider).rejected, hasLength(1), reason: 'the rejection held only in memory is not lost');
    expect(jsonDecode(rec.getString(_rejectedKey)!) as List, hasLength(1), reason: 'and it is now stored');
    expect(_notice, findsOneWidget);
    await _expectAfterRestart(tester, rec, rejected: 1);
  });

  testWidgets('a save that reports false counts as failed: the queue stays and the rejection is kept', (tester) async {
    late RecordingPrefs rec;
    final (api, c, qr) = await pumpDevice(tester, wrap: (sp) => rec = RecordingPrefs(sp));
    await loadList(tester, c);
    api.offline = true;
    await tester.runAsync(() => c.read(checkinProvider.notifier).scan(qr));
    api.offline = false;
    c.read(checkinProvider.notifier).dismissResult();
    rec.falseOn.add(_rejectedKey);
    await tester.runAsync(() => c.read(checkinProvider.notifier).refresh());
    await tester.pumpAndSettle();
    expect(c.read(checkinProvider).pending, hasLength(1), reason: 'the queue is kept');
    expect(c.read(checkinProvider).syncFailing, isTrue);
    expect(c.read(checkinProvider).rejected, hasLength(1));
    expect(find.textContaining('Could not save the sync results'), findsOneWidget);
    rec.falseOn.clear();
    await tester.runAsync(() => c.read(checkinProvider.notifier).refresh());
    await tester.pumpAndSettle();
    expect(c.read(checkinProvider).pending, isEmpty);
    expect(c.read(checkinProvider).rejected, hasLength(1));
    expect(jsonDecode(rec.getString(_rejectedKey)!) as List, hasLength(1));
    await _expectAfterRestart(tester, rec, rejected: 1);
  });

  group('round 3', () {
    testWidgets('an offline check-in whose queue write reports false: banner, retried, and on the disk after a restart', (tester) async {
      late RecordingPrefs rec;
      final (api, c, qr) = await pumpDevice(tester, wrap: (sp) => rec = RecordingPrefs(sp));
      await loadList(tester, c);
      api.offline = true;
      rec.falseOn.add(_pendingKey);
      final out = await tester.runAsync(() => c.read(checkinProvider.notifier).scan(qr));
      await tester.pumpAndSettle();
      expect(out!.result, 'ACCEPTED', reason: 'the door decision is unchanged');
      expect(c.read(checkinProvider).syncFailing, isTrue, reason: 'the queue did not reach the disk');
      expect(find.textContaining('Could not save the sync results'), findsOneWidget);
      // still offline: the next tick writes it again
      rec.falseOn.clear();
      await tester.runAsync(() => c.read(checkinProvider.notifier).refresh());
      await tester.pumpAndSettle();
      expect(c.read(checkinProvider).syncFailing, isFalse);
      await _expectAfterRestart(tester, rec, rejected: 0, pending: 1);
    });

    testWidgets('a dismissal whose write failed is written again; after a restart the resent scan stays dismissed', (tester) async {
      late RecordingPrefs rec;
      final (api, c, _) = await pumpDevice(tester,
          prefs: {..._storedRejected(['A']), _pendingKey: jsonEncode([_oldPending('A')])}, wrap: (sp) => rec = RecordingPrefs(sp));
      rec.falseOn.add(_dismissedKey);
      await tester.tap(_dismissAny);
      await tester.pumpAndSettle();
      expect(rec.disk.containsKey(_dismissedKey), isFalse);
      rec.falseOn.clear();
      api.offline = true; // a tick with no network: the write is still retried
      await tester.runAsync(() => c.read(checkinProvider.notifier).refresh());
      await tester.pumpAndSettle();
      expect(rec.disk.containsKey(_dismissedKey), isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      final sp = (await tester.runAsync(() => restartFromDisk(rec)))!;
      final (_, c2, _) = await pumpDevice(tester, sp: sp, api: NoticeApi(MemoryTokenStore()));
      await tester.runAsync(() => c2.read(checkinProvider.notifier).refresh());
      await tester.pumpAndSettle();
      expect(c2.read(checkinProvider).rejected, isEmpty);
      expect(_notice, findsNothing);
    });

    for (final how in ['gate', 'event']) {
      testWidgets('switched away and back ($how) during an upload: each scan is uploaded once', (tester) async {
        const otherId = '33333333-3333-3333-3333-333333333333';
        final (api, c, _) = await pumpDevice(tester, prefs: {_pendingKey: jsonEncode([_oldPending('a-1'), _oldPending('a-2')])});
        api.result = 'ACCEPTED';
        await tester.runAsync(() async {
          api.syncGate = Completer<void>();
          final f = c.read(checkinProvider.notifier).refresh();
          await pumpEventQueueFor();
          final s = c.read(sessionProvider.notifier);
          if (how == 'gate') {
            await s.changeEventOrGate();
            await pumpEventQueueFor();
            await s.setGate('Side door', 'Gate phone');
          } else {
            await s.chooseEvent(CrewEvent.fromJson({...eventJson(), 'id': otherId}));
            await pumpEventQueueFor();
            await s.chooseEvent(CrewEvent.fromJson(eventJson()));
          }
          await pumpEventQueueFor();
          // the controller for the event again: its start-up refresh
          final g = c.read(checkinProvider.notifier).refresh();
          await pumpEventQueueFor();
          api.syncGate!.complete();
          await f;
          await g;
          await pumpEventQueueFor();
          await c.read(checkinProvider.notifier).refresh();
          await pumpEventQueueFor();
        });
        await tester.pumpAndSettle();
        final ids = api.synced.map((x) => x['clientId']).toList();
        expect(ids.where((i) => i == 'a-1'), hasLength(1), reason: 'uploaded $ids');
        expect(ids.where((i) => i == 'a-2'), hasLength(1), reason: 'uploaded $ids');
        expect(c.read(checkinProvider).conflicts, isEmpty, reason: 'no false "already checked in"');
        expect(c.read(checkinProvider).pending, isEmpty);
        expect(jsonDecode(c.read(prefsProvider).getString(_pendingKey)!), isEmpty);
      });
    }

    /// Holds the [n]-th write of [key] from now (1-based) until the returned completer completes.
    Completer<void> holdWrite(RecordingPrefs rec, String key, int n) {
      final gate = Completer<void>();
      var seen = 0;
      rec.beforeSet = (k) {
        if (k != key) return Future<void>.value();
        seen++;
        return seen == n ? gate.future : Future<void>.value();
      };
      return gate;
    }

    Future<void> expectQueuedThenSentOnce(WidgetTester tester, NoticeApi api, ProviderContainer c, RecordingPrefs rec) async {
      final st = c.read(checkinProvider);
      expect(st.pending.map((p) => p['qr']).toList(), [isNot('x.y')], reason: 'only the new offline scan is queued: ${st.pending}');
      expect(st.localChecked.containsKey(_tid), isTrue, reason: 'its mark is kept');
      final onDisk = jsonDecode(rec.getString(_pendingKey)!) as List;
      expect(onDisk.map((p) => (p as Map)['clientId']), st.pending.map((p) => p['clientId']));
      api.offline = false;
      await tester.runAsync(() => c.read(checkinProvider.notifier).refresh());
      await tester.pumpAndSettle();
      final ids = api.synced.map((x) => x['clientId']).toList();
      expect(ids.where((i) => i == 'old-1'), hasLength(1), reason: 'the uploaded batch is not resent: $ids');
      expect(ids.toSet(), hasLength(ids.length), reason: 'every scan uploaded once: $ids');
      expect(ids, hasLength(2));
      expect(c.read(checkinProvider).pending, isEmpty);
      expect(c.read(checkinProvider).conflicts, isEmpty);
    }

    testWidgets('an offline scan accepted while the sync writes the queue is kept (accept lands first)', (tester) async {
      late RecordingPrefs rec;
      final (api, c, qr) = await pumpDevice(tester, prefs: {_pendingKey: jsonEncode([_oldPending('old-1')])}, wrap: (sp) => rec = RecordingPrefs(sp));
      await loadList(tester, c);
      api.result = 'ACCEPTED';
      await tester.runAsync(() async {
        final gate = holdWrite(rec, _pendingKey, 1); // the sync's queue write
        final f = c.read(checkinProvider.notifier).refresh();
        await pumpEventQueueFor();
        api.offline = true;
        await c.read(checkinProvider.notifier).scan(qr);
        gate.complete();
        await f;
        await pumpEventQueueFor();
        rec.beforeSet = null;
      });
      await tester.pumpAndSettle();
      await expectQueuedThenSentOnce(tester, api, c, rec);
    });

    testWidgets('an offline scan accepted while the sync is on the network is kept and the batch not re-added (sync lands first)', (tester) async {
      late RecordingPrefs rec;
      final (api, c, qr) = await pumpDevice(tester, prefs: {_pendingKey: jsonEncode([_oldPending('old-1')])}, wrap: (sp) => rec = RecordingPrefs(sp));
      await loadList(tester, c);
      api.result = 'ACCEPTED';
      await tester.runAsync(() async {
        api.syncGate = Completer<void>();
        final gate = holdWrite(rec, _pendingKey, 1); // the offline accept's queue write
        final f = c.read(checkinProvider.notifier).refresh();
        await pumpEventQueueFor();
        api.offline = true;
        final scan = c.read(checkinProvider.notifier).scan(qr);
        await pumpEventQueueFor();
        api.syncGate!.complete();
        api.syncGate = null;
        await f;
        await pumpEventQueueFor();
        gate.complete();
        await scan;
        await pumpEventQueueFor();
        rec.beforeSet = null;
      });
      await tester.pumpAndSettle();
      await expectQueuedThenSentOnce(tester, api, c, rec);
    });
  });

  group('round 4', () {
    testWidgets('the banner row keeps the reason mid-sentence in lowercase', (tester) async {
      final (api, c, qr) = await pumpDevice(tester);
      await loadList(tester, c);
      await acceptThenSync(tester, api, c, qr);
      final t = lookupL10n(const Locale('en'));
      expect(syncProblemText(t, c.read(checkinProvider).conflicts.single), 'Not valid after sync — this place went to someone else');
    });

    testWidgets('a session change while an offline check-in is being saved: its local mark still reaches its own event', (tester) async {
      late RecordingPrefs rec;
      final (api, c, qr) = await pumpDevice(tester, wrap: (sp) => rec = RecordingPrefs(sp));
      await loadList(tester, c);
      api.offline = true;
      await tester.runAsync(() async {
        final gate = Completer<void>();
        rec.beforeSet = (k) => k == _pendingKey ? gate.future : Future<void>.value();
        final scan = c.read(checkinProvider.notifier).scan(qr).then((_) {}, onError: (_) {});
        await pumpEventQueueFor();
        await c.read(sessionProvider.notifier).chooseEvent(CrewEvent.fromJson({...eventJson(), 'id': '33333333-3333-3333-3333-333333333333'}));
        await pumpEventQueueFor();
        gate.complete();
        await scan;
        await pumpEventQueueFor();
        rec.beforeSet = null;
      });
      await tester.pumpAndSettle();
      final local = jsonDecode(rec.disk['crew_local_$eventId'] as String) as Map;
      expect(local.keys, [_tid], reason: 'the same ticket cannot be let in offline twice');
      expect((jsonDecode(rec.disk[_pendingKey] as String) as List), hasLength(1));
    });

    testWidgets('a stalled upload gives up after 60 seconds like a network error; the queue is kept and sent later', (tester) async {
      final (api, c, _) = await pumpDevice(tester, prefs: {_pendingKey: jsonEncode([_oldPending('old-1')])});
      api.result = 'ACCEPTED';
      api.syncGate = Completer<void>(); // never answers
      var finished = false;
      unawaited(c.read(checkinProvider.notifier).refresh().then((_) => finished = true));
      await tester.pump(const Duration(seconds: 59));
      expect(finished, isFalse);
      await tester.pump(const Duration(seconds: 2));
      expect(finished, isTrue, reason: 'the upload gave up');
      expect(c.read(checkinProvider).online, isFalse);
      expect(c.read(checkinProvider).pending.map((p) => p['clientId']), ['old-1'], reason: 'kept, sent later');
      api.syncGate = null;
      await tester.runAsync(() => c.read(checkinProvider.notifier).refresh());
      await tester.pumpAndSettle();
      expect(api.syncs, 2, reason: 'the event is not blocked by the stalled upload');
      expect(c.read(checkinProvider).pending, isEmpty);
      expect(c.read(checkinProvider).online, isTrue);
    });

    for (final how in ['gate', 'event']) {
      testWidgets('switched away and back ($how) during an upload of rejected scans: each listed once in the banner', (tester) async {
        final (api, c, _) = await pumpDevice(tester, prefs: {_pendingKey: jsonEncode([_oldPending('a-1'), _oldPending('a-2')])});
        api.holderNow = null;
        await tester.runAsync(() async {
          api.syncGate = Completer<void>();
          final f = c.read(checkinProvider.notifier).refresh();
          await pumpEventQueueFor();
          final s = c.read(sessionProvider.notifier);
          if (how == 'gate') {
            await s.changeEventOrGate();
            await pumpEventQueueFor();
            await s.setGate('Side door', 'Gate phone');
          } else {
            await s.chooseEvent(CrewEvent.fromJson({...eventJson(), 'id': '33333333-3333-3333-3333-333333333333'}));
            await pumpEventQueueFor();
            await s.chooseEvent(CrewEvent.fromJson(eventJson()));
          }
          await pumpEventQueueFor();
          final g = c.read(checkinProvider.notifier).refresh();
          await pumpEventQueueFor();
          api.syncGate!.complete();
          await f;
          await g;
          await c.read(checkinProvider.notifier).refresh();
          await pumpEventQueueFor();
        });
        await tester.pumpAndSettle();
        expect(c.read(checkinProvider).conflicts.map((x) => x.clientId), unorderedEquals(['a-1', 'a-2']));
        expect(c.read(checkinProvider).rejected.map((x) => x.clientId), unorderedEquals(['a-1', 'a-2']));
      });
    }
  });
}
