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

  /// Ticket ids checked in on this device while offline (id → time).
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

  /// The full-screen notice is due: something to say, and no result card or dialog on screen.
  bool get noticeDue => rejected.isNotEmpty && noticeHolds == 0;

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
    final initial = CheckinState(
      rejected: _readRejected(p.getString(_rejectedKey)),
      pending: [for (final s in (jsonDecode(p.getString(_pendingKey) ?? '[]') as List)) (s as Map).cast<String, dynamic>()],
      manifest: rawManifest == null ? null : CrewManifest.fromJson(jsonDecode(rawManifest) as Map<String, dynamic>),
      localChecked: rawLocal == null
          ? const {}
          : (jsonDecode(rawLocal) as Map<String, dynamic>).map((k, v) => MapEntry(k, DateTime.parse(v as String))),
    );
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

  /// False (or an error) when storage did not take it: SharedPreferences mostly reports a failed write by returning false.
  Future<bool> _saveRejected(List<RejectedScan> rejected) => rejected.isEmpty
      ? ref.read(prefsProvider).remove(_rejectedKey)
      : ref.read(prefsProvider).setString(_rejectedKey, jsonEncode([for (final r in rejected) r.toJson()]));

  Future<void> _savePending(List<Map<String, dynamic>> pending) =>
      ref.read(prefsProvider).setString(_pendingKey, jsonEncode(pending));

  Future<void> _saveLocal(Map<String, DateTime> local) =>
      ref.read(prefsProvider).setString(_localKey, jsonEncode(local.map((k, v) => MapEntry(k, v.toIso8601String()))));

  bool _isNetwork(Object e) => e is TimeoutException || (e is ApiException && e.isNetwork);

  bool _fetchingList = false, _syncing = false;
  int _syncEpoch = 0;

  /// When the newest list fetched in this run was generated (a list read back from disk is not compared: a device clock or fixture can differ).
  DateTime? _fetchedAt;

  /// Downloads the ticket list + key for offline use. One fetch at a time, none while a sync runs, and a list
  /// fetched before a sync finished (or older than the one held) never replaces the saved one.
  Future<void> refreshManifest() async {
    if (_fetchingList || _syncing) return;
    _fetchingList = true;
    final epoch = _syncEpoch;
    try {
      final m = await _api.crewManifest(_eventId).timeout(manifestTimeout);
      if (epoch != _syncEpoch || (_fetchedAt != null && m.generatedAt.isBefore(_fetchedAt!))) return;
      _fetchedAt = m.generatedAt;
      await ref.read(prefsProvider).setString(_manifestKey, jsonEncode(m.toJson()));
      state = state.copyWith(manifest: m, online: true);
    } catch (e) {
      if (_isNetwork(e)) state = state.copyWith(online: false);
    } finally {
      _fetchingList = false;
    }
  }

  /// Uploads queued offline scans, then refreshes the counters.
  Future<void> refresh() async {
    try {
      if (state.pending.isNotEmpty) {
        _syncing = true;
        try {
          await _sync();
        } finally {
          _syncing = false;
          _syncEpoch++;
        }
        unawaited(refreshManifest()); // one refresh right after a sync
      }
      final s = await _api.crewStats(_eventId);
      state = state.copyWith(stats: s, online: true);
    } catch (e) {
      if (_isNetwork(e)) state = state.copyWith(online: false);
    }
  }

  Future<void> _sync() async {
    final batch = [...state.pending];
    final results = await _api.crewSync(_eventId, [for (final s in batch) Map.of(s)..removeWhere((k, _) => k.startsWith('_'))]);
    final byId = {for (final r in results) r.clientId: r};
    final conflicts = [
      ...state.conflicts,
      for (final s in batch)
        if (s['_accepted'] == true && notValidAfterSync.contains(byId[s['clientId']]?.result)) byId[s['clientId']]!,
    ];
    final sent = batch.map((s) => s['clientId']).toSet();
    final remaining = state.pending.where((s) => !sent.contains(s['clientId'])).toList();
    // Rejected scans are saved before the queue is shortened: the notice is never lost to a restart in between
    // Storage is the truth: dismissed scans are gone from it, so they never come back, and a new one is added to it
    final stored = _readRejected(ref.read(prefsProvider).getString(_rejectedKey));
    final storedIds = stored.map((r) => r.clientId).toSet();
    // Ones held only in memory (an earlier save failed) are written now too, so none is lost when the state is re-read below
    final unsaved = [for (final r in state.rejected) if (!storedIds.contains(r.clientId)) r];
    final dismissed = _readDismissed(ref.read(prefsProvider).getString(_dismissedKey)).keys.toSet();
    final known = {...storedIds, ...unsaved.map((r) => r.clientId), ...dismissed};
    final fresh = [
      for (final s in batch)
        if (s['_accepted'] == true && noticeAfterSync.contains(byId[s['clientId']]?.result) && !known.contains(s['clientId'])) _rejectedScan(s, byId[s['clientId']]!),
    ];
    if (fresh.isNotEmpty || unsaved.isNotEmpty) {
      bool saved;
      try {
        saved = await _saveRejected([...stored, ...unsaved, ...fresh]);
      } catch (_) {
        saved = false;
      }
      if (!saved) {
        // Nowhere to keep them: the queue stays (the next sync tries again), staff see them now and are told syncing is failing
        state = state.copyWith(rejected: [...state.rejected, ...fresh], syncFailing: true);
        return;
      }
    }
    await _savePending(remaining);
    await _saveLocal(const {});
    final dismissedNow = _readDismissed(ref.read(prefsProvider).getString(_dismissedKey));
    state = state.copyWith(
      pending: remaining,
      conflicts: conflicts,
      rejected: [for (final r in _readRejected(ref.read(prefsProvider).getString(_rejectedKey))) if (!dismissedNow.containsKey(r.clientId)) r],
      localChecked: const {},
      online: true,
      syncFailing: false,
    );
    _clearWaiters();
    unawaited(refreshManifest());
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
    final rest = _readRejected(p.getString(_rejectedKey)).where((r) => !shown.contains(r.clientId)).toList();
    state = state.copyWith(rejected: rest);
    if (shown.isNotEmpty) {
      final now = DateTime.now();
      final dismissed = {..._readDismissed(p.getString(_dismissedKey)), for (final id in shown) id: now};
      unawaited(p.setString(_dismissedKey, _encodeDismissed(dismissed)).then((_) {}, onError: (_) {}));
    }
    unawaited(_saveRejected(rest).then((_) {}, onError: (_) {}));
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
    final pending = [...state.pending, item];
    final local = {...state.localChecked, ticketId: at};
    await _savePending(pending);
    await _saveLocal(local);
    state = state.copyWith(pending: pending, localChecked: local);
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
