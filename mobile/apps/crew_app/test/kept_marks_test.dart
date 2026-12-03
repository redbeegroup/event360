import 'dart:async';
import 'dart:convert';

import 'package:crew_app/app/checkin_controller.dart';
import 'package:crew_app/app/providers.dart';
import 'package:event360_core/event360_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'crew_test.dart';
import 'door_notice_test.dart';

const _x = 'aaaaaaaa-0000-0000-0000-000000000001';
const _localKey = 'crew_local_$eventId';
const _table = 'T:12';

/// A server that remembers which tickets it checked in: its list and counts follow, the list can be down while the
/// upload still answers (the connection dropped in between), and a list can be held after it was generated.
class _ServerApi extends NoticeApi {
  _ServerApi() : super(MemoryTokenStore()) {
    result = 'ACCEPTED';
    reason = null;
    holderNow = null;
  }

  /// Tickets checked in on the server (an accepted upload adds the ticket once it is committed, i.e. as it answers).
  final serverChecked = <String>{};

  /// Every list download fails like a dropped connection.
  bool listDown = false;

  /// When set, the next list (only that one) waits for it after it was generated, before it reaches the device.
  Completer<void>? listGate;
  int lists = 0;

  @override
  Future<List<ScanOutcome>> crewSync(String eventId, List<Map<String, dynamic>> s) async {
    final out = await super.crewSync(eventId, s);
    if (out.any((o) => o.result == 'ACCEPTED')) serverChecked.add(_x);
    return out;
  }

  @override
  Future<CrewManifest> crewManifest(String eventId) async {
    if (listDown || offline) throw ApiException(null, 'Network error');
    lists++;
    final j = (await super.crewManifest(eventId)).toJson(); // generated now
    j['tables'] = [
      {'key': _table, 'label': '12', 'labelMy': '12', 'places': 10},
    ];
    for (final t in (j['tickets'] as List).cast<Map<String, dynamic>>()) {
      t['tableKey'] = _table;
      if (serverChecked.contains(t['id'])) {
        t['status'] = 'CHECKED_IN';
        t['checkedInAt'] = DateTime.now().toUtc().toIso8601String();
      }
    }
    final m = CrewManifest.fromJson(jsonDecode(jsonEncode(j)) as Map<String, dynamic>);
    final gate = listGate;
    listGate = null;
    if (gate != null) await gate.future;
    return m;
  }

  /// The check-in is undone on the server.
  @override
  Future<CrewTicket> crewUndo(String eventId, String ticketId) async {
    final t = await super.crewUndo(eventId, ticketId);
    serverChecked.remove(ticketId);
    return t;
  }

  @override
  Future<CrewStats> crewStats(String eventId) async {
    if (offline) throw ApiException(null, 'Network error');
    return CrewStats.fromJson({'registered': 40, 'checkedIn': 12 + serverChecked.length, 'byTicketType': [], 'byGate': [], 'recent': []});
  }
}

CheckinController _ctrl(ProviderContainer c) => c.read(checkinProvider.notifier);

Future<ScanOutcome?> _offlineScan(WidgetTester tester, _ServerApi api, ProviderContainer c, String qr) async {
  api.offline = true;
  final out = await tester.runAsync(() => _ctrl(c).scan(qr));
  _ctrl(c).dismissResult();
  await tester.pumpAndSettle();
  return out;
}

/// The upload answers, but the connection drops before the list that follows it arrives.
Future<void> _uploadThenListFails(WidgetTester tester, _ServerApi api, ProviderContainer c) async {
  api.offline = false;
  api.listDown = true;
  await tester.runAsync(() async {
    await _ctrl(c).refresh();
    await pumpEventQueueFor();
  });
  await tester.pumpAndSettle();
  expect(api.syncs, 1, reason: 'the upload answered');
  expect(c.read(checkinProvider).pending, isEmpty, reason: 'the uploaded scan left the queue');
}

Future<void> _listComes(WidgetTester tester, _ServerApi api, ProviderContainer c) async {
  api.offline = false;
  api.listDown = false;
  await tester.runAsync(() => _ctrl(c).refreshManifest());
  await tester.pumpAndSettle();
}

Map<String, dynamic> _marksIn(SharedPreferences p) => jsonDecode(p.getString(_localKey) ?? '{}') as Map<String, dynamic>;

int _arrived(ProviderContainer c) {
  final st = c.read(checkinProvider);
  return offlineArrived(st.manifest!, st.localChecked, _table);
}

Future<(_ServerApi, ProviderContainer, String)> _device(WidgetTester tester, {SharedPreferences Function(SharedPreferences)? wrap}) async {
  final (_, c, qr) = await pumpDevice(tester, api: _ServerApi(), wrap: wrap);
  final api = c.read(apiProvider) as _ServerApi;
  await loadList(tester, c);
  await tester.runAsync(() => _ctrl(c).refresh()); // the counters
  await tester.pumpAndSettle();
  return (api, c, qr);
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('my');
  });

  group('marks stay until a newer list is saved', () {
    testWidgets('upload answered, list lost to a dropped connection: the same ticket is refused offline', (tester) async {
      final (api, c, qr) = await _device(tester);
      expect((await _offlineScan(tester, api, c, qr))!.result, 'ACCEPTED');
      await _uploadThenListFails(tester, api, c);
      final again = await _offlineScan(tester, api, c, qr);
      expect(again!.result, 'ALREADY_CHECKED_IN', reason: 'a second offline accept of one ticket');
      expect(c.read(checkinProvider).pending, isEmpty, reason: 'nothing new queued');
      expect(c.read(checkinProvider).localChecked.keys, [_x], reason: 'the mark is kept until a list after the upload is saved');
      expect(_marksIn(c.read(prefsProvider)).keys, [_x], reason: 'and in storage');
    });

    testWidgets('a list generated after the upload is saved: the mark goes from state and storage; the list says checked in', (tester) async {
      final (api, c, qr) = await _device(tester);
      await _offlineScan(tester, api, c, qr);
      await _uploadThenListFails(tester, api, c);
      await _listComes(tester, api, c);
      expect(c.read(checkinProvider).manifest!.tickets.single.status, 'CHECKED_IN');
      expect(c.read(checkinProvider).localChecked, isEmpty);
      expect(_marksIn(c.read(prefsProvider)), isEmpty);
      final again = await _offlineScan(tester, api, c, qr);
      expect(again!.result, 'ALREADY_CHECKED_IN', reason: 'from the list');
    });

    testWidgets('the arrived count and the attendance figure count the ticket once, before and after', (tester) async {
      final (api, c, qr) = await _device(tester);
      expect(c.read(checkinProvider).checkedIn, 12);
      expect(_arrived(c), 0);
      await _offlineScan(tester, api, c, qr);
      expect(c.read(checkinProvider).checkedIn, 13, reason: 'queued');
      expect(_arrived(c), 1);
      await _uploadThenListFails(tester, api, c);
      api.offline = false;
      await tester.runAsync(() => _ctrl(c).refresh()); // the counters after the upload
      expect(c.read(checkinProvider).checkedIn, 13, reason: 'uploaded, the kept mark is not counted as queued');
      expect(_arrived(c), 1, reason: 'old list + kept mark');
      await _listComes(tester, api, c);
      expect(c.read(checkinProvider).checkedIn, 13);
      expect(_arrived(c), 1, reason: 'from the new list');
      expect(find.text('13 / 40 checked in'), findsOneWidget);
    });

    testWidgets('a restart between the upload and the new list keeps the mark; a later list clears it', (tester) async {
      late RecordingPrefs rec;
      final (api, c, qr) = await _device(tester, wrap: (sp) => rec = RecordingPrefs(sp));
      await _offlineScan(tester, api, c, qr);
      await _uploadThenListFails(tester, api, c);
      expect((jsonDecode(rec.disk[_localKey] as String) as Map).keys, [_x], reason: 'the kept mark reached the disk');
      await tester.pumpWidget(const SizedBox.shrink());
      final sp = (await tester.runAsync(() => restartFromDisk(rec)))!;
      final api2 = _ServerApi()..serverChecked.addAll(api.serverChecked);
      final (_, c2, qr2) = await pumpDevice(tester, sp: sp, api: api2);
      expect(c2.read(checkinProvider).localChecked.keys, [_x]);
      final again = await _offlineScan(tester, api2, c2, qr);
      expect(again!.result, 'ALREADY_CHECKED_IN', reason: 'after a restart, before a new list');
      await _listComes(tester, api2, c2);
      expect(c2.read(checkinProvider).localChecked, isEmpty, reason: 'a list fetched after the restart follows the upload');
      expect(_marksIn(sp), isEmpty);
      expect((await _offlineScan(tester, api2, c2, qr2))!.result, 'ALREADY_CHECKED_IN', reason: 'from the list');
    });

    testWidgets('the shortened queue did not reach the disk before a restart: a list does not clear the mark of a scan still queued', (tester) async {
      late RecordingPrefs rec;
      final (api, c, qr) = await _device(tester, wrap: (sp) => rec = RecordingPrefs(sp));
      await _offlineScan(tester, api, c, qr);
      rec.falseOn.add('crew_pending_$eventId'); // the sync's queue write does not reach the disk
      await _uploadThenListFails(tester, api, c);
      await tester.pumpWidget(const SizedBox.shrink());
      final sp = (await tester.runAsync(() => restartFromDisk(rec)))!;
      final api2 = _ServerApi()..serverChecked.addAll(api.serverChecked);
      final (_, c2, _) = await pumpDevice(tester, sp: sp, api: api2);
      api2.publicKey = api.publicKey; // the same event key: the first QR still verifies against a new list
      expect(c2.read(checkinProvider).pending, hasLength(1), reason: 'the scan is still queued on the disk');
      await _listComes(tester, api2, c2);
      expect(c2.read(checkinProvider).localChecked.keys, [_x], reason: 'its mark stays while its scan is queued');
      expect((await _offlineScan(tester, api2, c2, qr))!.result, 'ALREADY_CHECKED_IN');
      // sent again and answered, the next list clears it
      api2.offline = false;
      await tester.runAsync(() async {
        await _ctrl(c2).refresh();
        await pumpEventQueueFor();
      });
      await tester.pumpAndSettle();
      expect(c2.read(checkinProvider).pending, isEmpty);
      expect(c2.read(checkinProvider).localChecked, isEmpty);
    });

    testWidgets('the check-in undone on the server: the newer list (VALID) clears the mark, so the guest can come back in', (tester) async {
      final (api, c, qr) = await _device(tester);
      await _offlineScan(tester, api, c, qr);
      await _uploadThenListFails(tester, api, c);
      api.serverChecked.clear(); // undone at another door
      await _listComes(tester, api, c);
      expect(c.read(checkinProvider).manifest!.tickets.single.status, 'VALID');
      expect(c.read(checkinProvider).localChecked, isEmpty);
      expect((await _offlineScan(tester, api, c, qr))!.result, 'ACCEPTED', reason: 're-entry is not refused by a stale mark');
    });

    testWidgets('switched away and back during the upload: a list whose fetch started before the answer does not clear the mark; a later one does', (tester) async {
      final (api, c, qr) = await _device(tester);
      await _offlineScan(tester, api, c, qr);
      api.offline = false;
      await tester.runAsync(() async {
        api.syncGate = Completer<void>();
        final upload = _ctrl(c).refresh();
        await pumpEventQueueFor();
        final s = c.read(sessionProvider.notifier);
        await s.chooseEvent(CrewEvent.fromJson({...eventJson(), 'id': '33333333-3333-3333-3333-333333333333'}));
        await pumpEventQueueFor();
        await s.chooseEvent(CrewEvent.fromJson(eventJson()));
        await pumpEventQueueFor();
        // the rebuilt controller fetches a list: generated before the server took the upload
        final early = api.listGate = Completer<void>();
        final list = _ctrl(c).refreshManifest();
        await pumpEventQueueFor();
        api.listDown = true; // the lists the upload triggers are lost
        api.syncGate!.complete();
        await upload;
        await pumpEventQueueFor();
        early.complete();
        await list;
        await pumpEventQueueFor();
      });
      await tester.pumpAndSettle();
      expect(c.read(checkinProvider).manifest!.tickets.single.status, 'VALID', reason: 'the early list was saved');
      expect(c.read(checkinProvider).localChecked.keys, [_x], reason: 'it was fetched before the upload answered');
      expect((await _offlineScan(tester, api, c, qr))!.result, 'ALREADY_CHECKED_IN');
      await _listComes(tester, api, c);
      expect(c.read(checkinProvider).localChecked, isEmpty);
      expect(_marksIn(c.read(prefsProvider)), isEmpty);
    });

    testWidgets('an undo on this device while a mark is kept: a list is fetched at once and the guest can come back in', (tester) async {
      final (api, c, qr) = await _device(tester);
      await _offlineScan(tester, api, c, qr);
      await _uploadThenListFails(tester, api, c);
      api.offline = false;
      api.listDown = false;
      final lists = api.lists;
      await tester.runAsync(() async {
        await _ctrl(c).undo(_x);
        await pumpEventQueueFor();
      });
      await tester.pumpAndSettle();
      expect(api.lists, greaterThan(lists), reason: 'a list fetched right after the undo');
      expect(c.read(checkinProvider).localChecked, isEmpty, reason: 'no "checked in offline" badge left by the kept mark');
      expect((await _offlineScan(tester, api, c, qr))!.result, 'ACCEPTED', reason: 're-entry after the undo');
    });

    testWidgets('another controller\'s slow, older list never overwrites a newer saved one', (tester) async {
      late RecordingPrefs rec;
      final (api, c, qr) = await _device(tester, wrap: (sp) => rec = RecordingPrefs(sp));
      await _offlineScan(tester, api, c, qr);
      api.offline = false;
      // a second controller for the same event on the same device storage (the one now open for the event)
      final other = ProviderContainer(overrides: [
        prefsProvider.overrideWithValue(rec),
        apiProvider.overrideWithValue(api),
        autoSyncProvider.overrideWithValue(false),
        scanDebounceProvider.overrideWithValue(Duration.zero),
      ]);
      addTearDown(other.dispose);
      await tester.runAsync(() async {
        // the first controller's list download: generated now (before the upload), slow to arrive
        final slow = api.listGate = Completer<void>();
        final old = _ctrl(c).refreshManifest();
        await pumpEventQueueFor();
        // the other controller uploads; the list after it is saved and clears the mark
        other.read(checkinProvider);
        await other.read(checkinProvider.notifier).refresh();
        await pumpEventQueueFor();
        await other.read(checkinProvider.notifier).refreshManifest();
        await pumpEventQueueFor();
        expect(other.read(checkinProvider).manifest!.tickets.single.status, 'CHECKED_IN');
        expect(other.read(checkinProvider).localChecked, isEmpty);
        slow.complete();
        await old;
        await pumpEventQueueFor();
      });
      await tester.pumpAndSettle();
      final onDisk = jsonDecode(rec.disk['crew_manifest_$eventId'] as String) as Map<String, dynamic>;
      expect(((onDisk['tickets'] as List).single as Map)['status'], 'CHECKED_IN', reason: 'the newer list stays saved');
      await tester.pumpWidget(const SizedBox.shrink());
      final sp = (await tester.runAsync(() => restartFromDisk(rec)))!;
      final (_, c2, _) = await pumpDevice(tester, sp: sp, api: _ServerApi());
      expect((await _offlineScan(tester, c2.read(apiProvider) as _ServerApi, c2, qr))!.result, 'ALREADY_CHECKED_IN', reason: 'never accepted twice after a restart');
    });

    testWidgets('a list that arrives after the session moved to another event is not saved (not under either event)', (tester) async {
      const otherId = '33333333-3333-3333-3333-333333333333';
      final (api, c, _) = await _device(tester);
      final p = c.read(prefsProvider);
      final before = p.getString('crew_manifest_$eventId');
      await tester.runAsync(() async {
        final slow = api.listGate = Completer<void>();
        final old = _ctrl(c).refreshManifest();
        await pumpEventQueueFor();
        await c.read(sessionProvider.notifier).chooseEvent(CrewEvent.fromJson({...eventJson(), 'id': otherId}));
        await pumpEventQueueFor();
        slow.complete();
        await old;
        await pumpEventQueueFor();
      });
      await tester.pumpAndSettle();
      expect(p.getString('crew_manifest_$otherId'), isNull, reason: 'this event\'s list never lands under the other event');
      expect(p.getString('crew_manifest_$eventId'), before);
    });

    testWidgets('the record of uploaded marks never reached the disk: after a restart the first list clears the mark', (tester) async {
      late RecordingPrefs rec;
      final (api, c, qr) = await _device(tester, wrap: (sp) => rec = RecordingPrefs(sp));
      await _offlineScan(tester, api, c, qr);
      rec.falseOn.add('crew_kept_$eventId');
      await _uploadThenListFails(tester, api, c);
      expect(rec.disk.containsKey('crew_kept_$eventId'), isFalse);
      expect(jsonDecode(rec.disk['crew_pending_$eventId'] as String), isEmpty, reason: 'the shortened queue is on the disk');
      await tester.pumpWidget(const SizedBox.shrink());
      final sp = (await tester.runAsync(() => restartFromDisk(rec)))!;
      final api2 = _ServerApi()..serverChecked.addAll(api.serverChecked);
      final (_, c2, _) = await pumpDevice(tester, sp: sp, api: api2);
      api2.publicKey = api.publicKey;
      expect(c2.read(checkinProvider).localChecked.keys, [_x]);
      expect((await _offlineScan(tester, api2, c2, qr))!.result, 'ALREADY_CHECKED_IN', reason: 'kept until a list');
      await _listComes(tester, api2, c2);
      expect(c2.read(checkinProvider).localChecked, isEmpty, reason: 'its scan is not queued: uploaded in an earlier run');
      expect(_marksIn(sp), isEmpty);
    });

    testWidgets('a restart with the scan still queued: a list leaves its mark alone', (tester) async {
      late RecordingPrefs rec;
      final (api, c, qr) = await _device(tester, wrap: (sp) => rec = RecordingPrefs(sp));
      await _offlineScan(tester, api, c, qr);
      await tester.pumpWidget(const SizedBox.shrink());
      final sp = (await tester.runAsync(() => restartFromDisk(rec)))!;
      final api2 = _ServerApi();
      final (_, c2, _) = await pumpDevice(tester, sp: sp, api: api2);
      api2.publicKey = api.publicKey;
      expect(c2.read(checkinProvider).pending, hasLength(1));
      await _listComes(tester, api2, c2);
      expect(c2.read(checkinProvider).localChecked.keys, [_x], reason: 'not uploaded yet');
      expect((await _offlineScan(tester, api2, c2, qr))!.result, 'ALREADY_CHECKED_IN');
    });
  });
}
