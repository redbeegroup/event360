import 'dart:async';
import 'dart:convert';

import 'package:crew_app/app/checkin_controller.dart';
import 'package:crew_app/app/providers.dart';
import 'package:crew_app/l10n/app_localizations.dart';
import 'package:crew_app/main.dart';
import 'package:crew_app/widgets/qr_scanner_view.dart';
import 'package:event360_core/event360_core.dart';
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
    return [
      for (final x in s)
        ScanOutcome.fromJson({
          'result': result,
          if (reason != null) 'reason': reason,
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

/// Prefs that remember the order of writes, can fail a key (storage full) and can hold a write back.
class RecordingPrefs implements SharedPreferences {
  RecordingPrefs(this.inner);
  final SharedPreferences inner;
  final writes = <String>[];
  final failOn = <String>{};

  /// Keys whose writes report failure the way SharedPreferences mostly does: by returning false, not throwing.
  final falseOn = <String>{};
  Future<void> Function(String key)? beforeSet;
  @override
  String? getString(String key) => inner.getString(key);
  @override
  Set<String> getKeys() => inner.getKeys();
  @override
  Future<bool> setString(String key, String value) {
    writes.add(key);
    if (failOn.contains(key)) return Future.error(Exception('disk full'));
    if (falseOn.contains(key)) return Future.value(false);
    final hold = beforeSet;
    if (hold == null) return inner.setString(key, value);
    return hold(key).then((_) => inner.setString(key, value));
  }

  @override
  Future<bool> remove(String key) {
    writes.add('-$key');
    return inner.remove(key);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(invocation.memberName.toString());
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
        final why = switch ((r.$1, r.$2)) {
          ('VOID', _) => 'the ticket was cancelled',
          ('REFUNDED', _) => 'the ticket was refunded',
          ('TRANSFERRED', _) => 'this place was passed on to someone else',
          (_, 'changed_hands') => 'this place went to someone else',
          (_, 'outdated_qr') => 'the QR code was out of date',
          (_, 'signature') => 'the QR code was not genuine',
          _ => 'the ticket was not found',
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
    expect(find.text('the ticket was not found'), findsOneWidget);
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
  });
}
