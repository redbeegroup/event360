import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:event360_core/event360_core.dart';
import 'package:event360_ticketing/event360_ticketing.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'providers.dart';

/// Periodic sync/refresh timers (off in widget tests).
final autoSyncProvider = Provider<bool>((ref) => true);

/// The camera reports the same QR many times a second; repeats within this window are ignored.
final scanDebounceProvider = Provider<Duration>((ref) => const Duration(seconds: 3));

/// How long to wait for the server before deciding on the device.
const scanTimeout = Duration(seconds: 4);

/// A hung list download gives up, so later ticks can fetch.
const manifestTimeout = Duration(seconds: 20);

/// A stalled upload of the queue gives up (like a network error: the queue is kept and sent later), so it cannot block
/// the event's uploads for the rest of the run.
const uploadTimeout = Duration(seconds: 60);

/// What the server may answer to a scan the device accepted offline that makes it a problem to show the door (the check-in stands on the
/// device, but the server does not honour it).
const notValidAfterSync = {'ALREADY_CHECKED_IN', 'INVALID', 'VOID', 'REFUNDED'};

/// How many places of a table this device knows have arrived: the saved list's checked-in marks, plus tickets this
/// device checked in since (each counted once). It cannot see other doors' scans since the list was saved, so it is a
/// floor, never the exact count.
int offlineArrived(CrewManifest m, Map<String, DateTime> localChecked, String tableKey) =>
    m.tickets.where((t) => t.tableKey == tableKey && (t.status == 'CHECKED_IN' || (t.status == 'VALID' && localChecked.containsKey(t.id)))).length;

/// What the server may answer to a scan the device accepted offline that raises the full-screen door notice. Never
/// ALREADY_CHECKED_IN: two doors scanning one ticket, or a resend after a dropped connection, are harmless.
const noticeAfterSync = {'INVALID', 'VOID', 'REFUNDED', 'TRANSFERRED'};

/// One scan this device let in offline that the server did not accept, kept on the device until door staff dismiss it.
@immutable
class RejectedScan {
  const RejectedScan({
    required this.clientId,
    required this.result,
    this.reason,
    this.shownName,
    this.shownSeat,
    this.shownSeatMy,
    this.holderNow,
    required this.scannedAt,
  });

  final String clientId, result;
  final String? reason;

  /// The name and place the card showed when the device accepted the scan (from the saved scan, never the server's holder).
  final String? shownName, shownSeat, shownSeatMy;

  /// Who holds the place now, when the server's answer says so.
  final String? holderNow;
  final DateTime scannedAt;

  Map<String, dynamic> toJson() => {
        'clientId': clientId,
        'result': result,
        if (reason != null) 'reason': reason,
        if (shownName != null) 'shownName': shownName,
        if (shownSeat != null) 'shownSeat': shownSeat,
        if (shownSeatMy != null) 'shownSeatMy': shownSeatMy,
        if (holderNow != null) 'holderNow': holderNow,
        'scannedAt': scannedAt.toUtc().toIso8601String(),
      };

  factory RejectedScan.fromJson(Map<String, dynamic> j) => RejectedScan(
        clientId: j['clientId'] as String,
        result: j['result'] as String,
        reason: j['reason'] as String?,
        shownName: j['shownName'] as String?,
        shownSeat: j['shownSeat'] as String?,
        shownSeatMy: j['shownSeatMy'] as String?,
        holderNow: j['holderNow'] as String?,
        scannedAt: DateTime.parse(j['scannedAt'] as String),
      );
}

@immutable
class CheckinState {
  const CheckinState({
    this.online = true,
    this.pending = const [],
    this.last,
    this.stats,
    this.manifest,
    this.localChecked = const {},
    this.conflicts = const [],
    this.busy = false,
    this.rejected = const [],
    this.noticeHolds = 0,
    this.syncFailing = false,
  });

  final bool online;

  /// Scans decided offline, waiting for /sync (maps as sent to the API).
  final List<Map<String, dynamic>> pending;
  final ScanOutcome? last;
  final CrewStats? stats;
  final CrewManifest? manifest;

  /// Ticket ids checked in on this device while offline (id → time). A mark stays after its scan is uploaded, until a
  /// ticket list fetched after that upload answered has been saved (the connection can drop before it comes).
  final Map<String, DateTime> localChecked;

  /// Offline check-ins the server did not accept after all: already checked in elsewhere, invalid (any reason, such as a place that
  /// changed hands), cancelled or refunded.
  final List<ScanOutcome> conflicts;
  final bool busy;

  /// Rejected scans not yet dismissed (stored on the device, so the notice comes back after a restart).
  final List<RejectedScan> rejected;

  /// Result cards or dialogs actually on screen right now (the notice waits for them): the scan screen while its
  /// card is shown, the lookup screen while its card dialog is open.
  final int noticeHolds;

  /// Saving the results of a sync failed (storage full): the queue is kept and syncing keeps failing until it is fixed.
  final bool syncFailing;

  /// The full-screen notice is due: something to say, and no result card or dialog on screen. A result waiting in
  /// [last] is the scan screen's card: it holds the notice at once, with no gap while that screen takes its own hold
  /// (as when staff leave the lookup screen before its check-in answers).
  bool get noticeDue => rejected.isNotEmpty && noticeHolds == 0 && last == null;

  int get checkedIn => (stats?.checkedIn ?? 0) + pending.where((p) => p['_accepted'] == true).length;
  int get registered => stats?.registered ?? manifest?.tickets.where((t) => t.status == 'VALID' || t.status == 'CHECKED_IN').length ?? 0;

  CheckinState copyWith({
    bool? online,
    List<Map<String, dynamic>>? pending,
    ScanOutcome? last,
    bool clearLast = false,
    CrewStats? stats,
    CrewManifest? manifest,
    Map<String, DateTime>? localChecked,
    List<ScanOutcome>? conflicts,
    bool? busy,
    List<RejectedScan>? rejected,
    int? noticeHolds,
    bool? syncFailing,
  }) =>
      CheckinState(
        online: online ?? this.online,
        pending: pending ?? this.pending,
        last: clearLast ? null : (last ?? this.last),
        stats: stats ?? this.stats,
        manifest: manifest ?? this.manifest,
        localChecked: localChecked ?? this.localChecked,
        conflicts: conflicts ?? this.conflicts,
        busy: busy ?? this.busy,
        rejected: rejected ?? this.rejected,
        noticeHolds: noticeHolds ?? this.noticeHolds,
        syncFailing: syncFailing ?? this.syncFailing,
      );
}

/// An event's storage keys of what a sync changes.
typedef _Keys = ({String pending, String local, String rejected, String dismissed, String kept});

/// Online-first check-in with an offline fallback for the event the device is set up for.
class CheckinController extends Notifier<CheckinState> {
  final _timers = <Timer>[];
  String? _lastQr;
  DateTime? _lastQrAt;

  String get _eventId => ref.read(sessionProvider)!.event!.id;
  String get _pendingKey => 'crew_pending_$_eventId';
  String get _manifestKey => 'crew_manifest_$_eventId';
  String get _localKey => 'crew_local_$_eventId';
  String get _rejectedKey => 'crew_rejected_$_eventId';

  /// Client ids of dismissed scans (id → when dismissed): a resend the server rejects again is never shown again.
  String get _dismissedKey => 'crew_dismissed_$_eventId';

  @override
  CheckinState build() {
    final session = ref.watch(sessionProvider);
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
    // A new session (a 401, another event): anything held for the old one is let go and never runs
    _releaseWaiters(false);
    ref.onDispose(() => _releaseWaiters(false));
    final p = ref.read(prefsProvider);
    _dropOldRejected(p);
    if (session?.event == null) return const CheckinState();
    final rawManifest = p.getString(_manifestKey);
    final rawLocal = p.getString(_localKey);
    final eventId = session!.event!.id;
    _current[eventId] = this;
    ref.onDispose(() {
      if (identical(_current[eventId], this)) _current.remove(eventId);
    });
    final answered = _answeredOf(eventId);
    final initial = CheckinState(
      rejected: _storedRejected(p, _keysOf(eventId)),
      syncFailing: _failing(_keysOf(eventId)),
      // scans the server has already answered (the cache can still hold them while an older upload finishes) are not queued again
      pending: [
        for (final s in (jsonDecode(p.getString(_pendingKey) ?? '[]') as List))
          if (!answered.contains((s as Map)['clientId'])) s.cast<String, dynamic>(),
      ],
      manifest: rawManifest == null ? null : CrewManifest.fromJson(jsonDecode(rawManifest) as Map<String, dynamic>),
      localChecked: rawLocal == null
          ? const {}
          : (jsonDecode(rawLocal) as Map<String, dynamic>).map((k, v) => MapEntry(k, DateTime.parse(v as String))),
    );
    _recordUnqueuedMarks(p, eventId, initial);
    if (ref.read(autoSyncProvider)) {
      _timers.add(Timer.periodic(const Duration(seconds: 20), (_) => refresh()));
      _timers.add(Timer.periodic(const Duration(minutes: 2), (_) => refreshManifest()));
      Future.microtask(() async {
        await refreshManifest();
        await refresh();
      });
    }
    ref.onDispose(() {
      for (final t in _timers) {
        t.cancel();
      }
    });
    return initial;
  }

  /// A mark whose scan is not in the queue and that is not recorded as uploaded (its record never reached the disk, or
  /// cannot be read) was uploaded in an earlier run: it is recorded as such, so the first list fetched in this run
  /// clears it. A mark whose scan is still queued is left alone (a mark's time is its scan's time).
  static void _recordUnqueuedMarks(SharedPreferences p, String eventId, CheckinState st) {
    final queued = {for (final s in st.pending) s['scannedAt']};
    final uploaded = _keptOf(p, eventId);
    for (final e in st.localChecked.entries) {
      if (!queued.contains(e.value.toUtc().toIso8601String()) && uploaded[e.key]?.at != e.value) uploaded[e.key] = (at: e.value, answer: 0);
    }
  }

  Event360Api get _api => ref.read(apiProvider);
  CrewSession get _session => ref.read(sessionProvider)!;

  /// Rejected scans stay stored per event until dismissed; so names do not sit on a device for ever, entries older than
  /// 7 days (of any event) are dropped at start-up, and so are the ids of dismissed scans.
  void _dropOldRejected(SharedPreferences p) {
    final cutoff = DateTime.now().subtract(const Duration(days: 7));
    for (final key in p.getKeys().where((k) => k.startsWith('crew_rejected_')).toList()) {
      final all = _readRejected(p.getString(key));
      final kept = all.where((r) => r.scannedAt.isAfter(cutoff)).toList();
      if (kept.length == all.length) continue;
      if (kept.isEmpty) {
        p.remove(key);
      } else {
        p.setString(key, jsonEncode([for (final r in kept) r.toJson()]));
      }
    }
    for (final key in p.getKeys().where((k) => k.startsWith('crew_dismissed_')).toList()) {
      final all = _readDismissed(p.getString(key));
      final kept = {for (final e in all.entries) if (e.value.isAfter(cutoff)) e.key: e.value};
      if (kept.length == all.length) continue;
      if (kept.isEmpty) {
        p.remove(key);
      } else {
        p.setString(key, _encodeDismissed(kept));
      }
    }
  }

  Map<String, DateTime> _readDismissed(String? raw) {
    if (raw == null) return {};
    try {
      return {for (final e in (jsonDecode(raw) as Map).entries) e.key as String: DateTime.parse(e.value as String)};
    } catch (_) {
      return {};
    }
  }

  String _encodeDismissed(Map<String, DateTime> d) => jsonEncode(d.map((k, v) => MapEntry(k, v.toUtc().toIso8601String())));

  List<RejectedScan> _readRejected(String? raw) {
    if (raw == null) return const [];
    try {
      return [for (final j in jsonDecode(raw) as List) RejectedScan.fromJson((j as Map).cast<String, dynamic>())];
    } catch (_) {
      return const []; // an unreadable store says nothing rather than breaking the door
    }
  }

  bool _isNetwork(Object e) => e is TimeoutException || (e is ApiException && e.isNetwork);

  bool _fetchingList = false, _syncing = false;
  int _syncEpoch = 0;

  /// Per event, when the newest list saved in this run was generated (server time), whichever controller saved it: an
  /// older one arriving late never replaces it. A list read back from disk is not compared (a fixture can differ).
  static final _newestList = <String, DateTime>{};

  /// Downloads the ticket list + key for offline use. One fetch at a time, none while a sync runs, and a list
  /// fetched before a sync finished (or older than the one held) never replaces the saved one.
  ///
  /// Once a list is saved in memory and in storage, the kept marks of uploads that answered before its fetch started
  /// go: that list has those check-ins (or, if one was undone meanwhile, says the ticket is valid again).
  Future<void> refreshManifest() async {
    if (_fetchingList || _syncing) return;
    _fetchingList = true;
    final epoch = _syncEpoch;
    final eventId = _eventId;
    final follows = _answers[eventId] ?? 0; // the uploads this fetch follows
    try {
      final m = await _api.crewManifest(eventId).timeout(manifestTimeout);
      // Saved only by a controller still open for the event it was fetched for, and never over a newer list
      bool live() => ref.mounted && ref.read(sessionProvider)?.event?.id == eventId;
      if (!live()) return;
      final newest = _newestList[eventId];
      if (epoch != _syncEpoch || (newest != null && m.generatedAt.isBefore(newest))) return;
      _newestList[eventId] = m.generatedAt;
      final p = ref.read(prefsProvider);
      final saved = await p.setString('crew_manifest_$eventId', jsonEncode(m.toJson()));
      if (!live()) return;
      if (!saved) {
        state = state.copyWith(manifest: m, online: true); // as before; marks are cleared only with a list on the disk
        return;
      }
      final k = _keysOf(eventId);
      final uploaded = _keptOf(p, eventId);
      // A mark whose scan is queued again (the shortened queue never reached the disk before a restart) waits for that
      // scan's upload: a mark's time is its scan's time
      final queued = {for (final s in state.pending) s['scannedAt']};
      final clear = {
        for (final e in uploaded.entries)
          if (e.value.answer <= follows && !queued.contains(e.value.at.toUtc().toIso8601String())) e.key: e.value,
      };
      // The list and the marks together: read-modify-write of the current state with no await between
      final st = state;
      state = st.copyWith(
        manifest: m,
        online: true,
        localChecked: clear.isEmpty ? null : {for (final e in st.localChecked.entries) if (clear[e.key]?.at != e.value) e.key: e.value},
      );
      if (clear.isEmpty) return;
      uploaded.removeWhere((id, _) => clear.containsKey(id));
      // The marks reach the disk before the record of which are uploaded: a restart in between leaves a record
      // without its mark (harmless), never a mark without its record (kept for ever)
      await _persistQueue(p, k);
      if (!_unsaved.contains(k.local)) await _write(p, k.kept, _encodeKept(uploaded));
    } catch (e) {
      if (_isNetwork(e)) state = state.copyWith(online: false);
    } finally {
      _fetchingList = false;
    }
  }

  /// Uploads queued offline scans, then refreshes the counters.
  Future<void> refresh() async {
    try {
      if (_failing(_keysOf(_eventId))) await _flushUnsaved(); // also with no network
      if (state.pending.isNotEmpty) {
        _syncing = true;
        try {
          await _sync();
        } finally {
          _syncing = false;
          _syncEpoch++;
        }
        if (!ref.mounted || ref.read(sessionProvider)?.event == null) return; // the session ended during the sync
        unawaited(refreshManifest()); // one refresh right after a sync
      }
      final s = await _api.crewStats(_eventId);
      state = state.copyWith(stats: s, online: true);
    } catch (e) {
      if (_isNetwork(e)) state = state.copyWith(online: false);
    }
  }

  /// Storage keys whose newest value reached only the prefs cache (SharedPreferences writes its cache before the
  /// platform store, so a failed write still reads back): each is written again until one returns true. Kept for the
  /// whole run, so a controller rebuilt for another session still knows.
  static final _unsaved = <String>{};

  /// Events whose queue is being uploaded right now (by whichever controller instance): no other upload of it starts.
  static final _uploading = <String>{};

  /// Per event, client ids the server has answered and that left the queue: never queued or sent again, even from a
  /// stale copy of the queue (a controller rebuilt from the cache while the upload was still out). The newest few
  /// thousand are kept.
  static final _answered = <String, Set<String>>{};
  static const _answeredKept = 2000;

  static Set<String> _answeredOf(String eventId) => _answered.putIfAbsent(eventId, () => <String>{});

  static void _markAnswered(String eventId, Iterable<String> ids) {
    final set = _answeredOf(eventId)..addAll(ids);
    if (set.length > _answeredKept) set.removeAll(set.take(set.length - _answeredKept).toList());
  }

  /// The controller now open for each event (an upload that outlives its own instance hands its answers to it).
  static final _current = <String, CheckinController>{};

  /// What lives only as long as the app process (a test starting a new "device" or a restart clears it).
  @visibleForTesting
  static void resetProcessState() {
    _unsaved.clear();
    _uploading.clear();
    _answered.clear();
    _current.clear();
    _answers.clear();
    _kept.clear();
    _newestList.clear();
  }

  /// Per event, how many uploads have answered in this run. A list clears the kept marks of the uploads that answered
  /// before its fetch started: the server took those scans before it generated that list. Counted, not timed: the
  /// upload's answer carries no server time, and the device clock can be wrong.
  static final _answers = <String, int>{};

  /// Per event, the marks of uploaded scans (ticket id → the mark's time and the number of the upload answer in
  /// [_answers]), kept until a list fetched after that answer is saved. Stored beside the marks; read back after a
  /// restart as 0 (answered in an earlier run, so before any fetch of this one).
  static final _kept = <String, Map<String, ({DateTime at, int answer})>>{};

  static Map<String, ({DateTime at, int answer})> _keptOf(SharedPreferences p, String eventId) => _kept.putIfAbsent(eventId, () {
        try {
          final raw = p.getString(_keysOf(eventId).kept);
          if (raw == null) return {};
          return {for (final e in (jsonDecode(raw) as Map).entries) e.key as String: (at: DateTime.parse(e.value as String), answer: 0)};
        } catch (_) {
          return {}; // unreadable: no mark is taken for uploaded (a mark still queued must never be cleared by a list)
        }
      });

  static String? _encodeKept(Map<String, ({DateTime at, int answer})> kept) =>
      kept.isEmpty ? null : jsonEncode(kept.map((k, v) => MapEntry(k, v.at.toIso8601String())));

  static _Keys _keysOf(String eventId) => (
        pending: 'crew_pending_$eventId',
        local: 'crew_local_$eventId',
        rejected: 'crew_rejected_$eventId',
        dismissed: 'crew_dismissed_$eventId',
        kept: 'crew_kept_$eventId',
      );

  /// What a sync saves has not all reached the disk.
  static bool _failing(_Keys k) =>
      _unsaved.contains(k.pending) || _unsaved.contains(k.local) || _unsaved.contains(k.rejected) || _unsaved.contains(k.dismissed) || _unsaved.contains(k.kept);

  /// Writes [value] (null removes the key); false when storage did not take it, which is remembered in [_unsaved].
  static Future<bool> _write(SharedPreferences p, String key, String? value) async {
    bool ok;
    try {
      ok = value == null ? await p.remove(key) : await p.setString(key, value);
    } catch (_) {
      ok = false;
    }
    ok ? _unsaved.remove(key) : _unsaved.add(key);
    return ok;
  }

  /// The stored rejected scans of an event, without any already dismissed.
  List<RejectedScan> _storedRejected(SharedPreferences p, _Keys k) {
    final dismissed = _readDismissed(p.getString(k.dismissed));
    return [for (final r in _readRejected(p.getString(k.rejected))) if (!dismissed.containsKey(r.clientId)) r];
  }

  String? _encodeRejected(List<RejectedScan> r) => r.isEmpty ? null : jsonEncode([for (final x in r) x.toJson()]);

  static String _encodeLocal(Map<String, DateTime> local) => jsonEncode(local.map((k, v) => MapEntry(k, v.toIso8601String())));

  /// Saves the queue and the local marks as they are in the state at the moment of each write (so the last write
  /// always carries the newest state), and says whether saving is failing.
  Future<void> _persistQueue(SharedPreferences p, _Keys k) async {
    // Both read from the state and started before either is awaited: a session change meanwhile cannot skip the marks
    // or put another event's state into these keys
    final queue = _write(p, k.pending, jsonEncode(state.pending));
    final marks = _write(p, k.local, _encodeLocal(state.localChecked));
    await queue;
    await marks;
    if (ref.mounted && ref.read(sessionProvider)?.event?.id == k.pending.substring('crew_pending_'.length)) {
      state = state.copyWith(syncFailing: _failing(k));
    }
  }

  /// Nothing left to upload, but an earlier save did not reach the disk: write what the cache holds again.
  Future<void> _flushUnsaved() async {
    final p = ref.read(prefsProvider);
    final k = _keysOf(_eventId);
    if (_unsaved.contains(k.rejected)) await _write(p, k.rejected, _encodeRejected(_storedRejected(p, k)));
    for (final key in [k.pending, k.local, k.dismissed, k.kept]) {
      if (_unsaved.contains(key)) await _write(p, key, p.getString(key));
    }
    if (ref.mounted) state = state.copyWith(syncFailing: _failing(k));
  }

  Future<void> _sync() async {
    // The event this sync is for: its answers are written to its own keys only, even if the session changes meanwhile
    final p = ref.read(prefsProvider);
    final eventId = _eventId;
    final k = _keysOf(eventId);
    final answered = _answeredOf(eventId);
    if (state.pending.any((s) => answered.contains(s['clientId']))) {
      state = state.copyWith(pending: [for (final s in state.pending) if (!answered.contains(s['clientId'])) s]);
    }
    // One upload of an event's queue at a time, whichever controller instance started it
    if (_uploading.contains(eventId) || state.pending.isEmpty) return;
    _uploading.add(eventId);
    try {
      await _syncBatch(p, eventId, k);
    } finally {
      _uploading.remove(eventId);
    }
  }

  Future<void> _syncBatch(SharedPreferences p, String eventId, _Keys k) async {
    final batch = [...state.pending];
    final marksTaken = state.localChecked;
    final results = await _api.crewSync(eventId, [for (final s in batch) Map.of(s)..removeWhere((k, _) => k.startsWith('_'))]).timeout(uploadTimeout);
    // The number of this answer, taken as it arrives: a list fetch started from now on follows it
    final answer = _answers[eventId] = (_answers[eventId] ?? 0) + 1;
    // The controller open for this event now: this one, a rebuilt one (switched away and back), or none (another
    // event or no session); the answers go to its state, and always to this event's own keys
    CheckinController? target() {
      final c = _current[eventId];
      return c != null && c.ref.mounted && c.ref.read(sessionProvider)?.event?.id == eventId ? c : null;
    }

    final byId = {for (final r in results) r.clientId: r};
    bool raises(Map<String, dynamic> s) => s['_accepted'] == true && noticeAfterSync.contains(byId[s['clientId']]?.result);
    // Rejected scans are saved before the queue is shortened: the notice is never lost to a restart in between.
    // Dismissed scans never come back; ones held only in memory or the cache (an earlier save failed) are written again.
    final dismissed = _readDismissed(p.getString(k.dismissed)).keys.toSet();
    final rawStored = _readRejected(p.getString(k.rejected));
    final stored = [for (final r in rawStored) if (!dismissed.contains(r.clientId)) r];
    final storedIds = stored.map((r) => r.clientId).toSet();
    final unsaved = [
      for (final r in target()?.state.rejected ?? const <RejectedScan>[])
        if (!storedIds.contains(r.clientId) && !dismissed.contains(r.clientId)) r,
    ];
    final known = {...storedIds, ...unsaved.map((r) => r.clientId), ...dismissed};
    final fresh = [
      for (final s in batch)
        if (raises(s) && !known.contains(s['clientId'])) _rejectedScan(s, byId[s['clientId']]!),
    ];
    var rejectedSaved = true;
    if (fresh.isNotEmpty || unsaved.isNotEmpty || stored.length != rawStored.length || _unsaved.contains(k.rejected)) {
      rejectedSaved = await _write(p, k.rejected, _encodeRejected([...stored, ...unsaved, ...fresh]));
    }
    // A failed save keeps queued only the scans whose rejection it could not store (sent again, they are found again);
    // every other scan reached the server and leaves the queue, as always: sent twice it would read "already checked in"
    final kept = {
      if (!rejectedSaved)
        for (final s in batch)
          if (raises(s) && !dismissed.contains(s['clientId'])) s['clientId'] as String,
    };
    final done = {for (final s in batch) if (!kept.contains(s['clientId'])) s['clientId'] as String};
    _markAnswered(eventId, done);
    final newConflicts = [
      for (final s in batch)
        if (done.contains(s['clientId']) && s['_accepted'] == true && notValidAfterSync.contains(byId[s['clientId']]?.result)) byId[s['clientId']]!,
    ];
    // Marks of the batch's own scans stay until a list fetched after this answer is saved (the connection can drop
    // before it comes, and the saved list does not have them yet); they are remembered as uploaded, and saved so
    // before the queue is shortened, so that a restart in between cannot leave a mark that nothing clears. A mark
    // already remembered keeps its earlier answer.
    final uploaded = _keptOf(p, eventId);
    for (final e in marksTaken.entries) {
      if (uploaded[e.key]?.at != e.value) uploaded[e.key] = (at: e.value, answer: answer);
    }
    await _write(p, k.kept, _encodeKept(uploaded));
    final c = target();
    if (c == null) {
      // Nobody shows this event now: its own keys are brought up to date from the cache
      final queued = [for (final s in (jsonDecode(p.getString(k.pending) ?? '[]') as List)) (s as Map).cast<String, dynamic>()];
      await _write(p, k.pending, jsonEncode([for (final s in queued) if (!done.contains(s['clientId'])) s]));
      return;
    }
    // The queue: read-modify-write of the current state with no await between (a scan accepted meanwhile is kept),
    // then saved
    final st = c.state;
    c.state = st.copyWith(
      pending: [for (final s in st.pending) if (!done.contains(s['clientId'])) s],
      online: true,
    );
    await c._persistQueue(p, k);
    // The notice and the banner, once the queue is saved (as before): a dismissal meanwhile only takes what was shown then
    final now = target();
    if (now == null) return;
    final dismissedNow = _readDismissed(p.getString(k.dismissed));
    final st2 = now.state;
    now.state = st2.copyWith(
      conflicts: [...st2.conflicts, ...newConflicts],
      rejected: rejectedSaved
          ? _storedRejected(p, k)
          : [
              for (final r in [...st2.rejected, ...fresh.where((f) => !st2.rejected.any((r) => r.clientId == f.clientId))])
                if (!dismissedNow.containsKey(r.clientId)) r,
            ],
      syncFailing: _failing(k),
    );
    now._clearWaiters();
    unawaited(now.refreshManifest());
  }

  /// What the notice says about a saved scan the server answered [a]: the name and place shown at the door come from the saved scan.
  RejectedScan _rejectedScan(Map<String, dynamic> saved, ScanOutcome a) {
    final shown = saved['_shown'];
    final sh = shown is Map ? shown.cast<String, dynamic>() : const <String, dynamic>{};
    final shownName = sh['name'] as String?;
    final holder = a.ticket?.holderName.trim();
    final moved = a.reason == 'outdated_qr' || a.reason == 'changed_hands' || a.result == 'TRANSFERRED';
    return RejectedScan(
      clientId: saved['clientId'] as String,
      result: a.result,
      reason: a.reason,
      shownName: shownName,
      shownSeat: sh['seat'] as String?,
      shownSeatMy: sh['seatMy'] as String?,
      holderNow: moved && holder != null && holder.isNotEmpty && holder != shownName?.trim() ? holder : null,
      scannedAt: DateTime.tryParse(saved['scannedAt'] as String? ?? '') ?? DateTime.now(),
    );
  }

  /// Door staff have seen the notice: everything shown is dismissed at once, and its ids are kept so a resend never shows it again.
  void dismissNotice() {
    final shown = state.rejected.map((r) => r.clientId).toSet();
    final p = ref.read(prefsProvider);
    final rest = _storedRejected(p, _keysOf(_eventId)).where((r) => !shown.contains(r.clientId)).toList();
    state = state.copyWith(rejected: rest);
    if (shown.isNotEmpty) {
      final now = DateTime.now();
      final dismissed = {..._readDismissed(p.getString(_dismissedKey)), for (final id in shown) id: now};
      unawaited(_write(p, _dismissedKey, _encodeDismissed(dismissed)));
    }
    unawaited(_write(p, _rejectedKey, _encodeRejected(rest)));
    _clearWaiters();
  }

  final _waiters = <Completer<bool>>[];

  void _clearWaiters() {
    if (state.rejected.isEmpty) _releaseWaiters(true);
  }

  void _releaseWaiters(bool dismissed) {
    final ws = [..._waiters];
    _waiters.clear();
    for (final w in ws) {
      if (!w.isCompleted) w.complete(dismissed);
    }
  }

  /// True at once when nothing is waiting to be dismissed; else true once door staff have dismissed the notice
  /// (changing the event or signing out by hand goes through it first), or false if the session resets first: the
  /// held action is then dropped, never run in a later session.
  Future<bool> whenNoticeDismissed() {
    if (state.rejected.isEmpty) return Future.value(true);
    final w = Completer<bool>();
    _waiters.add(w);
    return w.future;
  }

  /// A screen shows a result card of its own; the notice waits until it is released.
  void holdNotice() => state = state.copyWith(noticeHolds: state.noticeHolds + 1);
  void releaseNotice() => state = state.copyWith(noticeHolds: state.noticeHolds > 0 ? state.noticeHolds - 1 : 0);

  String _clientId() {
    final r = Random();
    return '${DateTime.now().microsecondsSinceEpoch}-${r.nextInt(1 << 30)}';
  }

  /// Ticket QR text from the scanner or keyboard. Returns null when it's a repeat of the last scan (camera bounce).
  Future<ScanOutcome?> scan(String raw) async {
    final qr = raw.trim();
    if (qr.isEmpty) return null;
    final now = DateTime.now();
    if (qr == _lastQr && _lastQrAt != null && now.difference(_lastQrAt!) < ref.read(scanDebounceProvider)) return null;
    _lastQr = qr;
    _lastQrAt = now;
    if (!qr.contains('.')) return lookupByCode(qr); // short ticket code typed by hand
    state = state.copyWith(busy: true);
    ScanOutcome out;
    try {
      out = await _api.crewScan(_eventId, qr, gate: _session.gate, deviceId: ref.read(deviceIdProvider), scannedAt: now).timeout(scanTimeout);
      state = state.copyWith(online: true);
      unawaited(refresh());
    } catch (e) {
      if (!_isNetwork(e)) {
        state = state.copyWith(busy: false);
        rethrow;
      }
      state = state.copyWith(online: false);
      out = await _offlineScan(qr, now);
    }
    state = state.copyWith(last: out, busy: false);
    return out;
  }

  Future<ScanOutcome> _offlineScan(String qr, DateTime at) async {
    final m = state.manifest;
    if (m == null) return ScanOutcome(result: 'NO_OFFLINE_DATA', offline: true);
    final claims = await OfflineTicketVerifier(base64Decode(m.publicKey)).verify(qr);
    if (claims == null) return ScanOutcome(result: 'INVALID', offline: true);
    if (claims.eventId != _eventId) return ScanOutcome(result: 'WRONG_EVENT', offline: true);
    final t = m.tickets.where((x) => x.id == claims.ticketId).firstOrNull;
    // A ticket that is no longer valid says so, even when the QR shown is also an old one
    if (t != null && ['VOID', 'REFUNDED', 'TRANSFERRED'].contains(t.status)) {
      return ScanOutcome(result: t.status, ticket: _ticketFromManifest(t), offline: true);
    }
    if (t != null && t.version != claims.version) return ScanOutcome(result: 'INVALID', reason: 'outdated_qr', offline: true);
    final already = state.localChecked[claims.ticketId] ?? (t?.status == 'CHECKED_IN' ? (t?.checkedInAt ?? at) : null);
    if (already != null) {
      return ScanOutcome(result: 'ALREADY_CHECKED_IN', ticket: t == null ? null : _ticketFromManifest(t, checkedAt: already), offline: true);
    }
    return _acceptOffline(at, {'qr': qr, 'method': 'QR'}, claims.ticketId, t, notInList: t == null);
  }

  Future<ScanOutcome> _acceptOffline(DateTime at, Map<String, dynamic> body, String ticketId, ManifestTicket? t, {bool notInList = false}) async {
    final item = {
      'clientId': _clientId(),
      ...body,
      if (_session.gate.isNotEmpty) 'gate': _session.gate,
      'deviceId': ref.read(deviceIdProvider),
      'scannedAt': at.toUtc().toIso8601String(),
      '_accepted': true,
      // What the card shows now, kept on the device (never uploaded) for the notice if the server does not accept the scan
      if (t != null) '_shown': {'name': t.holderName, 'seat': t.seat, 'seatMy': t.seatMy},
    };
    // Read-modify-write of the current state, with no await between (a sync finishing meanwhile cannot drop this scan
    // or bring its uploaded batch back), then saved; a failed save shows the banner and is written again later
    final answered = _answeredOf(_eventId);
    state = state.copyWith(
      pending: [for (final s in state.pending) if (!answered.contains(s['clientId'])) s, item],
      localChecked: {...state.localChecked, ticketId: at},
    );
    await _persistQueue(ref.read(prefsProvider), _keysOf(_eventId));
    return ScanOutcome(
      result: 'ACCEPTED',
      ticket: t == null ? null : _ticketFromManifest(t, checkedAt: at),
      reason: notInList ? 'not_in_list' : null,
      offline: true,
    );
  }

  CrewTicket _ticketFromManifest(ManifestTicket t, {DateTime? checkedAt}) {
    final tt = state.manifest?.ticketTypes[t.ticketTypeId];
    final at = checkedAt ?? t.checkedInAt;
    final m = state.manifest;
    final tbl = t.tableKey == null ? null : m?.tables[t.tableKey];
    return CrewTicket(
      id: t.id,
      code: t.code,
      status: at != null ? 'CHECKED_IN' : t.status,
      holderName: t.holderName,
      phoneLast4: t.phoneLast4,
      ticketTypeName: tt?.name ?? '',
      ticketTypeNameMy: tt?.nameMy,
      seat: t.seat,
      seatMy: t.seatMy,
      groups: state.manifest?.groupsOf(t) ?? const [],
      table: tbl == null ? null : (key: t.tableKey!, label: tbl.label, labelMy: tbl.labelMy, arrived: offlineArrived(m!, state.localChecked, t.tableKey!), places: tbl.places),
      checkedIn: at == null ? null : CheckedInInfo(at: at, gate: checkedAt != null ? _session.gate : null),
    );
  }

  /// A ticket code typed at the scan box: check that exact ticket in when the code is unique.
  Future<ScanOutcome?> lookupByCode(String code) async {
    final hits = await search(code);
    final exact = hits.where((t) => t.code.toLowerCase() == code.toLowerCase()).toList();
    if (exact.length != 1) {
      final out = ScanOutcome(result: 'INVALID', reason: 'unknown_code');
      state = state.copyWith(last: out);
      return out;
    }
    final out = await checkIn(exact.first);
    return out;
  }

  /// Manual lookup: server search, or the downloaded list when offline.
  Future<List<CrewTicket>> search(String q) async {
    try {
      final r = await _api.crewSearch(_eventId, q).timeout(scanTimeout);
      state = state.copyWith(online: true);
      return r;
    } catch (e) {
      if (!_isNetwork(e)) rethrow;
      state = state.copyWith(online: false);
      final m = state.manifest;
      if (m == null) return [];
      final term = q.trim().toLowerCase();
      final digits = term.replaceAll(RegExp(r'\D'), '');
      return m.tickets
          .where((t) =>
              t.holderName.toLowerCase().contains(term) ||
              t.code.toLowerCase().startsWith(term) ||
              (digits.length >= 3 && (t.phoneLast4 ?? '').contains(digits.length > 4 ? digits.substring(digits.length - 4) : digits)))
          .take(20)
          .map((t) => _ticketFromManifest(t, checkedAt: state.localChecked[t.id]))
          .toList();
    }
  }

  /// Manual check-in of a looked-up ticket.
  Future<ScanOutcome> checkIn(CrewTicket t) async {
    final now = DateTime.now();
    ScanOutcome out;
    try {
      out = await _api.crewManualCheckin(_eventId, t.id, gate: _session.gate, deviceId: ref.read(deviceIdProvider)).timeout(scanTimeout);
      state = state.copyWith(online: true);
      unawaited(refresh());
    } catch (e) {
      if (!_isNetwork(e)) rethrow;
      state = state.copyWith(online: false);
      if (t.isCheckedIn || state.localChecked.containsKey(t.id)) {
        out = ScanOutcome(result: 'ALREADY_CHECKED_IN', ticket: t, offline: true);
      } else {
        final mt = state.manifest?.tickets.where((x) => x.id == t.id).firstOrNull;
        out = await _acceptOffline(now, {'ticketId': t.id, 'method': 'MANUAL'}, t.id, mt);
      }
    }
    state = state.copyWith(last: out);
    return out;
  }

  /// Undo needs the server (it's the source of truth across gates).
  Future<CrewTicket> undo(String ticketId) async {
    final t = await _api.crewUndo(_eventId, ticketId);
    // A list fetched now follows the undo: it clears a mark still kept for the ticket, so it can be checked in again
    unawaited(refreshManifest());
    state = state.copyWith(clearLast: state.last?.ticket?.id == ticketId);
    await refresh();
    return t;
  }

  void dismissResult() => state = state.copyWith(clearLast: true);
  void clearConflicts() => state = state.copyWith(conflicts: const []);
}

final checkinProvider = NotifierProvider<CheckinController, CheckinState>(CheckinController.new);

/// Runs [action] after any rejected scans not yet dismissed have been (the notice is shown first).
Future<void> afterNotice(WidgetRef ref, Future<void> Function() action) async {
  if (!await ref.read(checkinProvider.notifier).whenNoticeDismissed()) return; // the session it was meant for is gone
  await action();
}
