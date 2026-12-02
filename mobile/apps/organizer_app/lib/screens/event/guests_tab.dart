import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/format.dart';
import '../../app/providers.dart';
import '../../app/errors.dart';
import '../../l10n/app_localizations.dart';
import '../../widgets/lang_button.dart' show compactFilled;
import 'common.dart';
import 'group_picker.dart';

/// The gate label every check-in made from this app carries.
const organizerGate = 'Organizer app';

/// Check-in and undo are offered only while the crew app would list the event: PUBLISHED or ONGOING,
/// from one day before the start to twelve hours after the end.
bool checkInOpen(OrgEvent e, DateTime now) =>
    (e.status == 'PUBLISHED' || e.status == 'ONGOING') &&
    !now.isBefore(e.startsAt.subtract(const Duration(hours: 24))) &&
    !now.isAfter(e.endsAt.add(const Duration(hours: 12)));

/// True when the check-in window is over for good, or the event can no longer take check-ins (cancelled, completed)
/// although it has started. Before the start the "not yet open" text applies instead.
bool checkInHasEnded(OrgEvent e, DateTime now) {
  if (now.isAfter(e.endsAt.add(const Duration(hours: 12)))) return true;
  final live = e.status == 'PUBLISHED' || e.status == 'ONGOING';
  return !live && !now.isBefore(e.startsAt);
}

/// What the attendee sheet gets back from a check-in or undo that ran in the tab.
class _Done {
  const _Done({this.closes = false, this.error});

  /// The sheet can close (the tab shows any message itself).
  final bool closes;

  /// Shown in the sheet, which then stays.
  final String? error;
}

/// What the sheet gets back from setting or resetting a guest's groups (run in the tab).
class _GroupsDone {
  const _GroupsDone({this.result, this.error});

  /// The ticket's groups as the server now has them.
  final TicketGroups? result;

  /// Plain words for a refusal, shown in the sheet.
  final String? error;
}

/// Groups can be changed only while the server would take it: its editable set of event statuses (a started, completed
/// or cancelled event refuses).
const groupEditableStatuses = {'DRAFT', 'SUBMITTED', 'REJECTED', 'PUBLISHED'};

/// The number as dialled: no spaces, dashes or brackets (a leading + stays).
String telNumber(String phone) => phone.replaceAll(RegExp(r'[^0-9+]'), '');

String attendeeStatusLabel(L10n t, Attendee a) => a.isIn
    ? t.statusIn
    : a.isValid
        ? t.statusNotIn
        : t.statusCancelled;

/// A place a host sent to this person (the server adds "guest of").
bool isHostedGuest(Attendee a) => a.guestOf != null && a.guestOf!.isNotEmpty;

/// The name on a row: a hosted guest's profile name, else the name the host typed, else the masked number; everyone else as before.
String shownName(Attendee a) {
  if (!isHostedGuest(a)) return a.displayName;
  for (final v in [a.holderName, a.shareName, a.phone]) {
    if (v != null && v.isNotEmpty) return v;
  }
  return '';
}

/// An attendee with its search text worked out once, so typing in the search box stays quick with thousands of rows.
class _Row {
  _Row(this.a)
      : text = [a.phoneMasked && shownName(a) == a.phone ? null : shownName(a), a.shareName, a.guestName, a.seatLabel, a.seatLabelMy].whereType<String>().join('\n').toLowerCase(),
        // a masked number's few digits would match the wrong people
        digits = a.phoneMasked ? '' : (a.phone ?? '').replaceAll(RegExp(r'\D'), ''),
        nameKey = shownName(a).toLowerCase(),
        group = a.isValid ? 0 : (a.isIn ? 1 : 2);
  final Attendee a;
  final String text, digits, nameKey;
  final int group;

  bool matches(String q, String qDigits) => text.contains(q) || (qDigits.isNotEmpty && digits.contains(qDigits));
}

/// Not in first, then checked in, then cancelled; by name within each group.
List<_Row> _sorted(List<Attendee> list) => [for (final a in list) _Row(a)]
  ..sort((x, y) {
    final g = x.group.compareTo(y.group);
    if (g != 0) return g;
    final n = x.nameKey.compareTo(y.nameKey);
    if (n != 0) return n;
    final c = x.a.createdAt.compareTo(y.a.createdAt);
    return c != 0 ? c : x.a.id.compareTo(y.a.id);
  });

class GuestsTab extends ConsumerStatefulWidget {
  const GuestsTab({super.key, required this.k, required this.canEdit, required this.event});
  final EventKey k;
  final bool canEdit;
  /// Null while the event is still loading (or failed to load): the list shows, with no actions.
  final OrgEvent? event;
  @override
  ConsumerState<GuestsTab> createState() => _GuestsTabState();
}

final _phoneLike = RegExp(r'^[0-9\s+\-()]+$');

class _GuestsTabState extends ConsumerState<GuestsTab> {
  final _search = TextEditingController();
  bool _onlyNotIn = false;
  // The group the list is filtered to (null: everyone). The server answers the filter.
  String? _groupId;
  // The failed group list already handled (so the event is fetched again once, not on every build).
  Object? _goneHandled;
  // Groups just saved, shown in the rows at once; dropped when a fresh list arrives.
  final _saved = <String, TicketGroups>{};
  String _q = '';
  List<Attendee>? _source;
  List<_Row> _rows = const [];
  DateTime _updated = DateTime.now();
  // A refresh that failed while earlier data is on screen: the hint stays through the reload that follows, and goes with the next answer that works.
  bool _refreshFailed = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// The group filter in force: only while the guide is on and the event still has that group.
  String? _filterOf(OrgEventDetail? d) => d != null && d.conferenceGuide && d.groups.any((g) => g.id == _groupId) ? _groupId : null;

  Future<void> _refresh() async {
    ref.invalidate(attendeesProvider(widget.k));
    ref.invalidate(attendanceProvider(widget.k));
    ref.invalidate(orgEventDetailProvider(widget.k)); // groups and the guide switch may have changed in the portal
    final g = _filterOf(ref.read(orgEventDetailProvider(widget.k)).value);
    if (g != null) ref.invalidate(groupAttendeesProvider((k: widget.k, groupId: g)));
    try {
      await ref.read((g == null ? attendeesProvider(widget.k) : groupAttendeesProvider((k: widget.k, groupId: g))).future);
    } catch (_) {}
  }

  /// A ticket's groups: what was just saved, else what the list says.
  ({List<EventGroup> groups, bool byHand}) _groupsOf(Attendee a) {
    final s = _saved[a.id];
    return s == null ? (groups: a.groups, byHand: a.groupsOverridden) : (groups: s.groups, byHand: s.groupsOverridden);
  }

  void _open(Attendee a, OrgEventDetail? detail) {
    final guide = detail != null && detail.conferenceGuide;
    final g = _groupsOf(a);
    final ev = widget.event;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      enableDrag: false, // a swipe could close the sheet while a request is in flight
      builder: (_) => AttendeeSheet(
        k: widget.k,
        attendee: a,
        canEdit: widget.canEdit,
        event: widget.event,
        onCheckIn: () => _checkIn(a),
        onUndo: () => _undo(a),
        allGroups: guide ? detail.groups : null,
        groups: g.groups,
        groupsByHand: g.byHand,
        groupsEditable: widget.canEdit && guide && ev != null && groupEditableStatuses.contains(ev.status),
        onSetGroups: (ids) => _writeGroups(a, (api) => api.setTicketGroups(widget.k.orgId, widget.k.eventId, a.id, ids)),
        onResetGroups: () => _writeGroups(a, (api) => api.resetTicketGroups(widget.k.orgId, widget.k.eventId, a.id)),
      ),
    );
  }

  /// Runs here, in the tab: the answer shows in the rows at once, and both lists are fetched again whatever came back.
  Future<_GroupsDone> _writeGroups(Attendee a, Future<TicketGroups> Function(Event360Api api) run) async {
    final t = L10n.of(context);
    final lang = ref.read(langProvider);
    final api = ref.read(apiProvider);
    final c = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final detail = ref.read(orgEventDetailProvider(widget.k)).value;
    final filter = _filterOf(detail);
    final filterGroup = filter == null ? null : detail!.groups.firstWhere((g) => g.id == filter);
    void reload({bool detailToo = false}) {
      c.invalidate(attendeesProvider(widget.k));
      c.invalidate(groupAttendeesProvider);
      if (detailToo) c.invalidate(orgEventDetailProvider(widget.k));
    }

    try {
      final out = await run(api);
      if (mounted) setState(() => _saved[a.id] = out);
      reload();
      // The row leaves a filtered list once the lists are fetched again: say why.
      if (filterGroup != null && !out.groups.any((g) => g.id == filter)) say(messenger, t.groupsMovedOut(filterGroup.label(lang).text));
      return _GroupsDone(result: out);
    } on ApiException catch (e) {
      // The event's groups or settings changed in the portal: fetch them again too.
      reload(detailToo: const {400, 404, 409}.contains(e.status));
      return _GroupsDone(error: e.status == 409 ? t.groupsNotEditable : e.status == 400 ? t.groupsGone : errorText(t, e));
    } catch (_) {
      reload();
      return _GroupsDone(error: t.somethingWentWrong);
    }
  }

  /// Reloads what a check-in or undo changes. On a container, so it works after the sheet (or this tab) is gone.
  void _reload(ProviderContainer c) {
    c.invalidate(attendeesProvider(widget.k));
    c.invalidate(attendanceProvider(widget.k));
    c.invalidate(guestTicketsProvider(widget.k));
  }

  void _say(ScaffoldMessengerState messenger, String message) {
    say(messenger, message);
  }

  /// Runs here, in the tab: the lists are refreshed and the result shown even if the sheet is gone.
  Future<_Done> _checkIn(Attendee a) async {
    final t = L10n.of(context);
    final lang = ref.read(langProvider);
    final api = ref.read(apiProvider);
    final c = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final out = await api.crewManualCheckin(widget.k.eventId, a.id, gate: organizerGate);
      _reload(c);
      if (out.accepted) {
        _say(messenger, t.checkedInOk(_name(t, a)));
      } else if (out.result == 'ALREADY_CHECKED_IN') {
        final ci = out.ticket?.checkedIn;
        final time = ci == null ? '' : formatTime(ci.at, lang);
        final gate = ci?.gate;
        _say(messenger, ci == null ? t.statusIn : (gate == null || gate.isEmpty) ? t.alreadyCheckedIn(time) : t.alreadyCheckedInGate(time, gate));
      } else {
        final dead = const {'VOID', 'REFUNDED', 'TRANSFERRED'}.contains(out.result);
        _say(messenger, dead ? t.checkInRefused(t.statusCancelled) : t.checkInRefusedGeneric);
      }
      return const _Done(closes: true);
    } on ApiException catch (e) {
      return _Done(error: e.isNetwork ? t.checkInNoConnection : errorText(t, e));
    } catch (_) {
      return _Done(error: t.checkInRefusedGeneric);
    }
  }

  Future<_Done> _undo(Attendee a) async {
    final t = L10n.of(context);
    final api = ref.read(apiProvider);
    final c = ProviderScope.containerOf(context, listen: false);
    try {
      await api.crewUndo(widget.k.eventId, a.id);
      _reload(c);
      return const _Done(closes: true);
    } on ApiException catch (e) {
      if (e.status == 409) {
        // Not checked in any more: the list was out of date.
        _reload(c);
        return const _Done(closes: true);
      }
      return _Done(error: errorText(t, e));
    } catch (_) {
      return _Done(error: t.somethingWentWrong);
    }
  }

  /// All, then one chip per group of the event; one row that scrolls sideways.
  Widget _groupRow(L10n t, String lang, List<EventGroup> groups, String? selected) => FadingHScroll(
        fadeKey: const Key('groupFiltersFade'),
        padding: const EdgeInsets.only(right: kFadeWidth),
        child: Row(children: [
          selectChip(context, key: const Key('groupFilterAll'), label: Text(t.groupsAll), selected: selected == null, onSelected: () => setState(() => _groupId = null)),
          for (final g in groups) ...[
            const SizedBox(width: 8),
            selectChip(context, key: Key('groupFilter-${g.id}'), label: Text(g.label(lang).text), selected: selected == g.id, onSelected: () => setState(() => _groupId = g.id)),
          ],
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final lang = ref.watch(langProvider);
    final theme = Theme.of(context);
    final detailAsync = ref.watch(orgEventDetailProvider(widget.k));
    final detail = detailAsync.value;
    // Without the answer the labels and the filter are hidden: say so, so it is not mistaken for "no groups".
    final detailFailed = detailAsync.hasError && !detailAsync.hasValue;
    final guide = detail != null && detail.conferenceGuide;
    final groupId = _filterOf(detail);
    final async = groupId == null ? ref.watch(attendeesProvider(widget.k)) : ref.watch(groupAttendeesProvider((k: widget.k, groupId: groupId)));
    final data = async.value;
    final err = async.error;
    if (groupId != null && err != null && !async.hasValue && err is ApiException && const {400, 404, 409}.contains(err.status) && !identical(err, _goneHandled)) {
      // The group is gone, or the guide was switched off: fetch the event again, and a filter that cannot work goes back to All.
      _goneHandled = err;
      final back = err.status != 404;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.invalidate(orgEventDetailProvider(widget.k));
        if (back) setState(() => _groupId = null);
      });
    }
    if (async.hasError && async.hasValue) {
      _refreshFailed = true;
    } else if (async.hasValue && !async.isLoading) {
      _refreshFailed = false;
    }
    if (data == null) {
      final body = async.hasError ? loadError(t, _refresh, async.error!) : const Center(child: CircularProgressIndicator());
      if (groupId == null) return body;
      // A group's list that is loading or failed: the filter row stays, so "All" is one tap away.
      return Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 8), child: _groupRow(t, lang, detail!.groups, groupId)),
        const Divider(),
        Expanded(child: body),
      ]);
    }
    if (!identical(data, _source)) {
      _source = data;
      _saved.clear();
      _rows = _sorted(data);
      _updated = DateTime.now();
    }
    final total = data.where((a) => !a.isDead).length;
    final inCount = data.where((a) => a.isIn).length;
    final q = _q.trim().toLowerCase();
    // Phone digits are matched only when the query reads as a number: "A12" is a seat, not a phone.
    final qDigits = _phoneLike.hasMatch(q) ? q.replaceAll(RegExp(r'\D'), '') : '';
    final shown = [
      for (final r in _rows)
        if ((!_onlyNotIn || r.a.isValid) && (q.isEmpty || r.matches(q, qDigits))) r.a,
    ];
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            groupId == null
                ? t.guestsCount(formatAmount(inCount, lang), formatAmount(total, lang))
                : t.guestsCountGroup(detail!.groups.firstWhere((g) => g.id == groupId).label(lang).text, formatAmount(inCount, lang), formatAmount(total, lang)),
            key: const Key('guestsCount'),
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('guestSearch'),
            controller: _search,
            decoration: InputDecoration(
              hintText: t.guestsSearch,
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _q.isEmpty ? null : IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() {
                    _search.clear();
                    _q = '';
                  })),
            ),
            onChanged: (v) => setState(() => _q = v),
          ),
          if (guide && detail.groups.isNotEmpty) ...[
            const SizedBox(height: 8),
            _groupRow(t, lang, detail.groups, groupId),
          ],
          const SizedBox(height: 8),
          selectFilterChip(
            context,
            key: const Key('guestFilterNotIn'),
            label: Text(t.guestsNotIn),
            selected: _onlyNotIn,
            onSelected: (v) => setState(() => _onlyNotIn = v),
          ),
          if (detailFailed)
            Padding(padding: const EdgeInsets.only(top: 8), child: Text(t.guestsDetailFailed, key: const Key('guestsDetailFailed'), style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error))),
          if (_refreshFailed)
            Padding(padding: const EdgeInsets.only(top: 8), child: Text(t.refreshFailed, key: const Key('guestsRefreshFailed'), style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error))),
          const SizedBox(height: 8),
        ]),
      ),
      const Divider(),
      Expanded(
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: shown.isEmpty
              ? ListView(padding: const EdgeInsets.all(24), children: [Text(data.isEmpty ? t.guestsEmpty : t.guestsNoMatch, textAlign: TextAlign.center, style: theme.textTheme.bodyMedium)])
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 16),
                  itemCount: shown.length + 1,
                  itemBuilder: (_, i) {
                    if (i == shown.length) {
                      return Padding(padding: const EdgeInsets.all(12), child: Text(t.updatedAt(formatTime(_updated, lang)), textAlign: TextAlign.center, style: theme.textTheme.bodySmall));
                    }
                    final a = shown[i];
                    final g = _groupsOf(a);
                    return _GuestTile(a: a, lang: lang, onTap: () => _open(a, detail), groups: guide ? g.groups : const [], byHand: guide && g.byHand);
                  },
                ),
        ),
      ),
    ]);
  }
}

/// "Stalls · Row C · Seat 4": when the first part of the seat label is the ticket type's name (ignoring case) the name is not given again.
String typeAndSeat(String type, String seat) {
  if (seat.isEmpty) return type;
  if (type.trim().isEmpty) return seat;
  final first = seat.split(' · ').first.trim();
  return first.toLowerCase() == type.trim().toLowerCase() ? seat : '$type · $seat';
}

String _seat(String lang, Attendee a) => a.seatLabel == null ? '' : pickLang(lang, a.seatLabel!, a.seatLabelMy);

String _name(L10n t, Attendee a) => shownName(a).isEmpty ? t.guestBadge : shownName(a);

E360BadgeKind _statusKind(Attendee a) => a.isIn ? E360BadgeKind.success : E360BadgeKind.neutral;

class _GuestTile extends StatelessWidget {
  const _GuestTile({required this.a, required this.lang, required this.onTap, this.groups = const [], this.byHand = false});
  final Attendee a;
  final String lang;
  final VoidCallback onTap;

  /// Empty with the guide off.
  final List<EventGroup> groups;
  final bool byHand;

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final seat = _seat(lang, a);
    final tile = ListTile(
      key: Key('guestRow-${a.id}'),
      onTap: onTap,
      title: Text(_name(t, a), maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (isHostedGuest(a)) Text(t.shGuestOf(a.guestOf!), key: Key('guestRowOf-${a.id}'), maxLines: 2, overflow: TextOverflow.ellipsis),
        Text(typeAndSeat(a.ticketTypeName, seat), maxLines: 2, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 4),
        Wrap(spacing: 6, runSpacing: 4, children: [
          E360Badge(attendeeStatusLabel(t, a), kind: _statusKind(a)),
          if (a.isComplimentary) E360Badge(t.guestBadge, kind: E360BadgeKind.gold),
        ]),
        if (groups.isNotEmpty || byHand)
          Padding(
            key: Key('guestGroups-${a.id}'),
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              GroupLabels(labels: [for (final g in groups) g.label(lang)]),
              if (byHand) E360Badge(t.groupsByHand, key: Key('guestByHand-${a.id}')),
            ]),
          ),
      ]),
    );
    return a.isDead ? Opacity(opacity: 0.55, child: tile) : tile;
  }
}

/// Bottom sheet with one ticket: details and, inside the check-in window, Check in or Undo.
class AttendeeSheet extends ConsumerStatefulWidget {
  const AttendeeSheet({
    super.key,
    required this.k,
    required this.attendee,
    required this.canEdit,
    required this.event,
    required this.onCheckIn,
    required this.onUndo,
    this.allGroups,
    this.groups = const [],
    this.groupsByHand = false,
    this.groupsEditable = false,
    this.onSetGroups,
    this.onResetGroups,
  });
  final EventKey k;
  final Attendee attendee;
  final bool canEdit;
  final OrgEvent? event;

  /// Both run in the tab, so the refresh and the message survive the sheet.
  final Future<_Done> Function() onCheckIn;
  final Future<_Done> Function() onUndo;

  /// The event's groups; null while the conference guide is off (then the sheet says nothing about groups).
  final List<EventGroup>? allGroups;

  /// This ticket's groups now, and whether they were set by hand.
  final List<EventGroup> groups;
  final bool groupsByHand;

  /// Owners and managers, guide on, an event the server still lets change: "Change groups" and "Reset to ticket type" show.
  final bool groupsEditable;
  final Future<_GroupsDone> Function(List<String> groupIds)? onSetGroups;
  final Future<_GroupsDone> Function()? onResetGroups;
  @override
  ConsumerState<AttendeeSheet> createState() => _AttendeeSheetState();
}

class _AttendeeSheetState extends ConsumerState<AttendeeSheet> {
  bool _busy = false;
  String? _error;
  late List<EventGroup> _groups = widget.groups;
  late bool _byHand = widget.groupsByHand;

  void _showGroups(TicketGroups g) {
    _groups = g.groups;
    _byHand = g.groupsOverridden;
  }

  Future<void> _changeGroups() async {
    final t = L10n.of(context);
    final a = widget.attendee;
    final lang = ref.read(langProvider);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      enableDrag: false,
      // The groups follow the event as it is fetched again (a group deleted in the portal stops being offered).
      builder: (_) => Consumer(
        builder: (_, ref, __) => GroupPickerSheet(
          guestName: _name(t, a),
          groups: ref.watch(orgEventDetailProvider(widget.k)).value?.groups ?? widget.allGroups!,
          selected: {for (final g in _groups) g.id},
          lang: lang,
          onSave: (ids) async {
            final out = await widget.onSetGroups!(ids);
            if (out.result != null && mounted) setState(() => _showGroups(out.result!));
            return out.error;
          },
        ),
      ),
    );
  }

  Future<void> _resetGroups() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final out = await widget.onResetGroups!();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = out.error;
      if (out.result != null) _showGroups(out.result!);
    });
  }

  Future<void> _apply(Future<_Done> Function() run) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final out = await run();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = out.error;
    });
    if (out.closes) Navigator.of(context).pop();
  }

  Future<void> _checkIn() => _apply(widget.onCheckIn);

  Future<void> _undo() async {
    final t = L10n.of(context);
    final a = widget.attendee;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(t.undoCheckInConfirm(_name(t, a))),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(t.cancel)),
          FilledButton(key: const Key('guestUndoConfirm'), style: compactFilled, onPressed: () => Navigator.of(ctx).pop(true), child: Text(t.undoCheckIn)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _apply(widget.onUndo);
  }

  Future<void> _call(String phone) async {
    await launchUrl(Uri(scheme: 'tel', path: telNumber(phone))).catchError((_) => false);
  }

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final lang = ref.watch(langProvider);
    final theme = Theme.of(context);
    final a = widget.attendee;
    final seat = _seat(lang, a);
    final phone = a.phone ?? '';
    final ev = widget.event;
    final now = DateTime.now();
    final open = ev != null && checkInOpen(ev, now);
    final ended = ev != null && !open && checkInHasEnded(ev, now);
    return PopScope(
      canPop: !_busy,
      child: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text(_name(t, a), style: theme.textTheme.titleLarge),
          if (isHostedGuest(a)) Padding(padding: const EdgeInsets.only(top: 4), child: Text(t.shGuestOf(a.guestOf!), key: const Key('guestOf'), style: theme.textTheme.bodyLarge)),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 4, children: [
            E360Badge(attendeeStatusLabel(t, a), kind: _statusKind(a)),
            if (a.isComplimentary) E360Badge(t.guestBadge, kind: E360BadgeKind.gold),
          ]),
          const SizedBox(height: 12),
          if (phone.isNotEmpty) ...[
            // a number a host typed is shown masked, as plain text: there is nothing to copy or call
            if (a.phoneMasked)
              Text(phone, key: const Key('guestPhone'), style: theme.textTheme.titleMedium)
            else
              SelectableText(phone, key: const Key('guestPhone'), style: theme.textTheme.titleMedium),
            if (!kIsWeb && !a.phoneMasked)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(key: const Key('guestCall'), onPressed: () => _call(phone), icon: const Icon(Icons.call_outlined), label: Text(t.call)),
              ),
            const SizedBox(height: 4),
          ],
          Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(typeAndSeat(a.ticketTypeName, seat), style: theme.textTheme.bodyLarge)),
          Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(t.registeredOn(formatDayTime(a.createdAt, lang)), style: theme.textTheme.bodySmall)),
          if (widget.allGroups != null) ...[
            Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(t.groupsTitle, style: theme.textTheme.labelLarge)),
            if (_groups.isEmpty && !_byHand)
              Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(t.groupsNone, key: const Key('sheetNoGroups'), style: theme.textTheme.bodySmall))
            else
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  KeyedSubtree(key: const Key('sheetGroups'), child: GroupLabels(labels: [for (final g in _groups) g.label(lang)])),
                  if (_byHand) E360Badge(t.groupsByHand, key: const Key('sheetByHand')),
                ]),
              ),
          ],
          if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_error!, key: const Key('guestError'), style: TextStyle(color: theme.colorScheme.error))),
          if (widget.canEdit && a.isValid)
            if (open)
              FilledButton.icon(key: const Key('guestCheckIn'), style: E360Buttons.gold, onPressed: _busy ? null : _checkIn, icon: const Icon(Icons.how_to_reg_outlined), label: Text(t.checkIn))
            else
              Text(ended ? t.checkInEnded : t.checkInClosed, key: const Key('guestClosed'), style: theme.textTheme.bodySmall),
          if (widget.canEdit && a.isIn && open)
            OutlinedButton.icon(key: const Key('guestUndo'), style: E360Buttons.outline, onPressed: _busy ? null : _undo, icon: const Icon(Icons.undo), label: Text(t.undoCheckIn)),
          if (widget.groupsEditable && (widget.allGroups?.isNotEmpty ?? false)) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(key: const Key('groupsChange'), style: E360Buttons.outline, onPressed: _busy ? null : _changeGroups, icon: const Icon(Icons.label_outline), label: Text(t.groupsChange)),
          ],
          if (widget.groupsEditable && _byHand) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(key: const Key('groupsReset'), style: E360Buttons.outline, onPressed: _busy ? null : _resetGroups, icon: const Icon(Icons.restart_alt), label: Text(t.groupsReset)),
          ],
          if (!widget.canEdit) readOnly(context, t),
        ]),
      ),
      ),
    );
  }
}
