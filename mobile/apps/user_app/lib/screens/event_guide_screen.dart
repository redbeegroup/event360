import 'dart:async';

import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/community_providers.dart';
import '../app/format.dart';
import '../app/guide_providers.dart';
import '../app/places_providers.dart';
import '../app/providers.dart';
import '../l10n/app_localizations.dart';
import '../widgets/community_section.dart';
import '../widgets/event_search.dart';
import '../widgets/event_sections.dart';
import '../widgets/group_chips.dart';
import '../widgets/info_cards.dart';
import 'session_screen.dart' show sessionPath;

/// How often the open guide refetches the event.
const guideRefreshInterval = Duration(minutes: 5);

/// Everything a guide section needs to decide whether (and how) to draw itself.
class GuideContext {
  GuideContext({
    required this.eventId,
    required this.event,
    required this.announcements,
    this.infoCards = const [],
    this.community,
    this.communityFailed = false,
    this.companies = const [],
    required this.tickets,
    required this.streams,
    required this.savedAt,
    required this.neverSaved,
    required this.now,
    required this.lang,
  });

  final String eventId;

  /// Null only while nothing was ever saved and there is no network ([neverSaved]).
  final EventSummary? event;
  final List<EventAnnouncement> announcements;

  /// Conference guide: the cards of the Info section (every holder card, else the public ones).
  final List<InfoCard> infoCards;

  /// Community on: the holder's state (never saved); null when off, refused or unreadable ([communityFailed]).
  final CommunityState? community;
  final bool communityFailed;

  /// Community on: the event's companies for the holder (saved with the event).
  final List<EventCompany> companies;

  /// The viewer's usable tickets for this event.
  final List<MyTicket> tickets;
  final EventStreams? streams;
  final DateTime? savedAt;
  final bool neverSaved;
  final DateTime now;
  final String lang;

  bool get offline => savedAt != null || neverSaved;

  DateTime get startsAt => event?.startsAt ?? tickets.first.startsAt;
  DateTime get endsAt => event?.endsAt ?? tickets.first.endsAt;
  String get title => event == null ? pickLang(lang, tickets.first.eventTitle, tickets.first.eventTitleMy) : pickLang(lang, event!.title, event!.titleMy);

  GuidePhase get phase => guidePhase(startsAt: startsAt, endsAt: endsAt, status: event?.status ?? tickets.first.eventStatus, now: now);
}

typedef GuideSectionBuilder = Widget? Function(BuildContext context, GuideContext g);

/// One block of the guide. The builder returns null when it has nothing to show, so empty sections never appear.
class GuideSection {
  const GuideSection(this.id, this.build);
  final String id;
  final GuideSectionBuilder build;
}

/// Top to bottom. Later rounds insert their sections here.
final List<GuideSection> guideSections = [
  GuideSection('savedCopy', _savedCopySection),
  GuideSection('neverSaved', _neverSavedSection),
  GuideSection('header', _headerSection),
  GuideSection('tickets', _ticketsSection),
  GuideSection('nowNext', _nowNextSection),
  GuideSection('venue', _venueSection),
  GuideSection('watch', _watchSection),
  GuideSection('announcements', _announcementsSection),
  GuideSection('info', _infoSection),
  GuideSection('thanks', _thanksSection),
];

/// The sections for this event. With the conference guide on, "My programme" takes the place of "Now and next"; otherwise the list is [guideSections].
///
/// With community on, the Community block follows Info (conference guide) or the venue; with it off nothing here changes.
List<GuideSection> guideSectionsFor(EventSummary? event) {
  if (event == null || (!event.conferenceGuide && !event.community)) return guideSections;
  return [
    for (final s in guideSections) ...[
      event.conferenceGuide && s.id == 'nowNext' ? GuideSection('myProgramme', _myProgrammeSection) : s,
      if (s.id == 'venue' && event.conferenceGuide) GuideSection('conferenceInfo', _conferenceInfoSection),
      if (s.id == 'venue' && event.community) GuideSection('community', _communitySection),
    ],
  ];
}

class EventGuideScreen extends ConsumerStatefulWidget {
  const EventGuideScreen({super.key, required this.eventId});
  final String eventId;

  @override
  ConsumerState<EventGuideScreen> createState() => _EventGuideScreenState();
}

class _EventGuideScreenState extends ConsumerState<EventGuideScreen> with WidgetsBindingObserver {
  Timer? _refetch;
  Timer? _clock;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startTimers();
  }

  void _startTimers() {
    _refetch?.cancel();
    _clock?.cancel();
    _refetch = Timer.periodic(guideRefreshInterval, (_) => _refresh());
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {}); // the status line follows the clock
    });
  }

  void _stopTimers() {
    _refetch?.cancel();
    _clock?.cancel();
    _refetch = null;
    _clock = null;
  }

  /// In the background nothing ticks; coming back refreshes once and restarts the clock.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_refetch == null) {
        _startTimers();
        _refresh();
        setState(() {});
      }
    } else if (state != AppLifecycleState.inactive) {
      _stopTimers();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopTimers();
    super.dispose();
  }

  /// When the ticket list was last asked for (by the app or by this guide); the timer and the resume handler leave it alone for a minute.
  late DateTime _ticketsAt = ref.read(nowProvider)();
  static const _ticketsEvery = Duration(seconds: 60);

  /// Refetches the event, announcements and cards, and (online only) the ticket list, so a change to the holder's groups or ticket
  /// status shows without a restart. [force] (a pull) ignores the one-minute spacing. The list reloads in place: the current tickets
  /// stay on screen until the new ones arrive, and a failed reload keeps them.
  void _refresh({bool force = false}) {
    final offline = ref.read(guideProvider(widget.eventId)).value?.offline == true; // on the saved copy: nothing to ask
    ref.invalidate(guideProvider(widget.eventId));
    ref.invalidate(guideStreamsProvider(widget.eventId));
    if (!offline) _refreshTickets(force: force);
  }

  Future<void> _refreshTickets({required bool force}) async {
    final now = ref.read(nowProvider)();
    if (!force && now.difference(_ticketsAt).abs() < _ticketsEvery) return;
    final tickets = ref.read(myTicketsProvider);
    if (tickets.isLoading || ref.read(myTicketsProvider.notifier).updating) return; // already on its way
    _ticketsAt = now;
    ref.invalidate(myTicketsProvider);
    try {
      await ref.read(myTicketsProvider.future);
    } catch (_) {} // a failed reload keeps what is shown
  }

  void _leave(String to) {
    if (_leaving) return;
    _leaving = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.go(to);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final id = widget.eventId;
    final access = guideAccessFor(ref, id);

    Widget scaffold(Widget body, {List<Widget> actions = const []}) => Scaffold(appBar: AppBar(automaticallyImplyLeading: !SideRailScope.activeOf(context), title: Text(t.eventGuide), actions: actions), body: body);
    Widget loading() => scaffold(const Center(child: CircularProgressIndicator()));

    switch (access.access) {
      case GuideAccess.loading:
        return loading();
      case GuideAccess.error:
        return scaffold(MessageView(icon: Icons.wifi_off, message: t.loadError, actionLabel: t.retry, onAction: () => ref.invalidate(myTicketsProvider)));
      case GuideAccess.signedOut:
        _leave('/login?from=${Uri.encodeQueryComponent('/event/$id/guide')}');
        return loading();
      case GuideAccess.placesError:
        return scaffold(MessageView(icon: Icons.wifi_off, message: t.loadError, actionLabel: t.retry, onAction: () => ref.invalidate(myPlacesProvider)));
      case GuideAccess.noTicket:
        _leave('/event/$id');
        return loading();
      case GuideAccess.allowed:
        break;
    }

    final guide = ref.watch(guideProvider(id));
    final data = guideFor(guide.value, ref.watch(communityUserProvider)); // never what was fetched for somebody else
    if (data == null) {
      final error = guide.error;
      if (error is ApiException && error.isNotFound) {
        // The event was removed: nothing to retry.
        return scaffold(MessageView(
          icon: Icons.event_busy,
          message: t.guideGone,
          actionLabel: MaterialLocalizations.of(context).backButtonTooltip,
          onAction: () => context.canPop() ? context.pop() : context.go('/tickets'),
        ));
      }
      if (guide.hasError) {
        return scaffold(MessageView(icon: Icons.wifi_off, message: t.loadError, actionLabel: t.retry, onAction: _refresh));
      }
      return loading();
    }
    // A host with every place sent has no ticket: with nothing saved and no connection there is nothing to show yet.
    if (data.event == null && access.tickets.isEmpty) {
      return scaffold(MessageView(icon: Icons.wifi_off, message: t.loadError, actionLabel: t.retry, onAction: _refresh));
    }
    final g = GuideContext(
      eventId: id,
      event: data.event,
      announcements: data.announcements,
      infoCards: data.cards,
      community: data.community,
      communityFailed: data.communityFailed,
      companies: data.companies,
      tickets: access.tickets,
      streams: data.offline ? null : ref.watch(guideStreamsProvider(id)).value,
      savedAt: data.savedAt,
      neverSaved: data.neverSaved,
      now: ref.watch(nowProvider)(),
      lang: ref.watch(langProvider),
    );
    return scaffold(
      RefreshIndicator(
        onRefresh: () async {
          _refresh(force: true);
          await ref.read(guideProvider(id).future).catchError((_) => data);
        },
        child: ListView(
          key: const Key('guideList'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            for (final s in guideSectionsFor(g.event)) ...[
              if (s.build(context, g) case final w?) KeyedSubtree(key: Key('guideSection-${s.id}'), child: w),
            ],
          ],
        ),
      ),
      actions: _appBarActions(context, g),
    );
  }
}

/// The app bar's action slot: search this event (from the live or the saved copy).
List<Widget> _appBarActions(BuildContext context, GuideContext g) =>
    [
      if (eventSearchAction(
        context,
        g.event,
        cards: g.event?.conferenceGuide == true ? g.infoCards : const <InfoCard>[],
        inGuide: g.event?.conferenceGuide == true,
        companies: g.event?.community == true ? g.companies : const <EventCompany>[],
        companiesInGuide: true,
      ) case final w?)
        w,
    ];

// ───── Building blocks ─────

Widget _titled(BuildContext context, {Key? key, required String title, required List<Widget> children, double top = 24}) {
  final theme = Theme.of(context);
  return Padding(
    key: key,
    padding: EdgeInsets.only(top: top),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: theme.textTheme.titleLarge),
      const SizedBox(height: 12),
      ...children,
    ]),
  );
}

Widget _card(BuildContext context, Widget child) {
  final theme = Theme.of(context);
  return Material(
    color: theme.colorScheme.surface,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: theme.colorScheme.outlineVariant)),
    child: child,
  );
}

Widget _needsConnection(BuildContext context) => Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(L10n.of(context).needsConnection, style: Theme.of(context).textTheme.bodySmall),
    );

// ───── Sections ─────

Widget? _savedCopySection(BuildContext context, GuideContext g) {
  if (g.savedAt == null) return null;
  final t = L10n.of(context);
  final theme = Theme.of(context);
  return Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 4),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Icon(Icons.cloud_off, size: 18),
      const SizedBox(width: 8),
      Expanded(child: Text(t.savedCopy(formatEventDate(g.savedAt!, g.lang)), key: const Key('guideSavedCopy'), style: theme.textTheme.bodyMedium)),
    ]),
  );
}

Widget? _neverSavedSection(BuildContext context, GuideContext g) {
  if (!g.neverSaved) return null;
  final theme = Theme.of(context);
  return Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 4),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Icon(Icons.cloud_off, size: 18),
      const SizedBox(width: 8),
      Expanded(child: Text(L10n.of(context).neverSaved, key: const Key('guideNeverSaved'), style: theme.textTheme.bodyMedium)),
    ]),
  );
}

Widget? _headerSection(BuildContext context, GuideContext g) {
  final t = L10n.of(context);
  final theme = Theme.of(context);
  final phase = g.phase;
  final status = switch (phase) {
    GuidePhase.cancelled => t.guideCancelled,
    GuidePhase.ended => t.guideEnded,
    GuidePhase.onNow => t.guideOnNow,
    GuidePhase.before => () {
        final s = startsIn(g.startsAt, g.now);
        return switch (s.unit) {
          'days' => t.guideStartsInDays(s.value, formatCount(s.value, g.lang)),
          'hours' => t.guideStartsInHours(s.value, formatCount(s.value, g.lang)),
          _ => t.guideStartsInMinutes(s.value, formatCount(s.value, g.lang)),
        };
      }(),
  };
  final bad = phase == GuidePhase.cancelled;
  final dark = theme.brightness == Brightness.dark;
  final color = bad ? theme.colorScheme.error : (phase == GuidePhase.onNow ? (dark ? E360DarkColors.success : E360Colors.success) : theme.colorScheme.onSurfaceVariant);
  return Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(g.title, key: const Key('guideTitle'), style: theme.textTheme.headlineSmall),
      const SizedBox(height: 4),
      Text(formatEventDate(g.startsAt, g.lang), style: theme.textTheme.bodyMedium),
      const SizedBox(height: 8),
      Text(status, key: const Key('guideStatus'), style: theme.textTheme.titleMedium?.copyWith(color: color, fontWeight: FontWeight.w700)),
      if (phase == GuidePhase.ended) ...[
        const SizedBox(height: 4),
        Text(t.guideThanks, key: const Key('guideThanks'), style: theme.textTheme.bodyLarge),
      ],
    ]),
  );
}

Widget? _ticketsSection(BuildContext context, GuideContext g) {
  if (g.tickets.isEmpty) return null;
  final t = L10n.of(context);
  final theme = Theme.of(context);
  final single = g.tickets.length == 1;
  final dark = theme.brightness == Brightness.dark;

  Widget row(MyTicket x) {
    final seat = x.seatText(g.lang);
    final body = Padding(
      padding: const EdgeInsets.all(14),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(pickLang(g.lang, x.ticketTypeName, x.ticketTypeNameMy), style: theme.textTheme.titleSmall),
            if (seat != null) Text(seat, key: Key('guideSeat-${x.id}'), style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700, color: theme.colorScheme.primary)),
            if (x.isCheckedIn)
              Text(
                x.checkedInAt == null ? t.checkedIn : t.checkedInAt(formatTime(x.checkedInAt!, g.lang)),
                key: Key('guideChecked-${x.id}'),
                style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700, color: dark ? E360DarkColors.success : E360Colors.success),
              ),
            if (x.groups.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: GroupChips(key: Key('guideTicketGroups-${x.id}'), groups: x.groups, lang: g.lang)),
          ]),
        ),
        if (!single) const Icon(Icons.chevron_right),
      ]),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: _card(context, single ? body : InkWell(key: Key('guideTicket-${x.id}'), onTap: () => context.push('/ticket/${x.id}'), child: body)),
    );
  }

  return _titled(context, key: const Key('guideTickets'), title: t.yourTickets, children: [
    for (final x in g.tickets) row(x),
    if (single)
      Padding(
        padding: const EdgeInsets.only(top: 4),
        // After the event, or once it is cancelled, the ticket is spent: no gold button, the guide has nothing left to push.
        child: g.phase == GuidePhase.ended || g.phase == GuidePhase.cancelled
            ? OutlinedButton(
                key: const Key('guideShowTicket'),
                style: E360Buttons.outline,
                onPressed: () => context.push('/ticket/${g.tickets.first.id}'),
                child: Text(t.showTicket),
              )
            : FilledButton(
                key: const Key('guideShowTicket'),
                style: E360Buttons.gold,
                onPressed: () => context.push('/ticket/${g.tickets.first.id}'),
                child: Text(t.showTicket),
              ),
      ),
  ]);
}

/// The session's running stream, when it is live now (matched by session id).
LiveStream? _liveFor(GuideContext g, ScheduleItem s) {
  if (s.id == null) return null;
  return g.streams?.live.where((l) => l.sessionId == s.id && l.isLive).firstOrNull;
}

Widget? _nowNextSection(BuildContext context, GuideContext g) {
  final e = g.event;
  if (e == null || e.schedule.length < 2) return null;
  final phase = g.phase;
  if (phase == GuidePhase.ended || phase == GuidePhase.cancelled) return null;
  final t = L10n.of(context);
  final theme = Theme.of(context);
  final nn = nowAndNext(e.schedule, g.now);
  if (nn.now.isEmpty && nn.next.isEmpty) return null;

  Widget session(ScheduleItem s) {
    final live = _liveFor(g, s);
    final where = [formatTimeRange(s.startsAt, s.endsAt, g.lang), if (s.location != null && s.location!.isNotEmpty) s.location!].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: _card(
        context,
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(pickLang(g.lang, s.title, s.titleMy), style: theme.textTheme.titleSmall),
            const SizedBox(height: 2),
            Text(where, style: theme.textTheme.bodySmall),
            if (live != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: OutlinedButton.icon(
                  key: Key('guideWatch-${s.id}'),
                  style: E360Buttons.outline,
                  onPressed: () => context.push('/watch/live/${live.channelId}?title=${Uri.encodeQueryComponent(pickLang(g.lang, live.title, live.titleMy))}'),
                  icon: const Icon(Icons.live_tv),
                  label: Text(t.watch),
                ),
              ),
          ]),
        ),
      ),
    );
  }

  return _titled(context, key: const Key('guideNowNext'), title: t.nowTitle, children: [
    if (nn.now.isNotEmpty) Column(key: const Key('guideNow'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final s in nn.now) session(s)]),
    if (nn.next.isNotEmpty) ...[
      Padding(padding: const EdgeInsets.only(top: 8, bottom: 8), child: Text(t.nextTitle, style: theme.textTheme.titleLarge)),
      Column(key: const Key('guideNext'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final s in nn.next) session(s)]),
    ],
    // Which sessions are on a stream is only known online: offline, an event with online sessions shows Watch disabled.
    if (g.offline && e.format != 'IN_PERSON')
      Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          OutlinedButton.icon(key: const Key('guideWatchOfflineSessions'), style: E360Buttons.outline, onPressed: null, icon: const Icon(Icons.live_tv), label: Text(t.watch)),
          _needsConnection(context),
        ]),
      ),
    Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton(
        key: const Key('guideFullSchedule'),
        style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
        onPressed: () => _showFullSchedule(context, e, g.lang),
        child: Text(t.fullSchedule),
      ),
    ),
  ]);
}

/// Conference guide: the same now/next as above, over the sessions for everyone plus those of the holder's groups, and the way to the whole programme.
Widget? _myProgrammeSection(BuildContext context, GuideContext g) {
  final e = g.event;
  if (e == null || e.schedule.isEmpty) return null;
  final phase = g.phase;
  if (phase == GuidePhase.ended || phase == GuidePhase.cancelled) return null;
  final t = L10n.of(context);
  final theme = Theme.of(context);
  final nn = nowAndNext(myProgramme(e.schedule, holderGroupIds(g.tickets)), g.now);

  Widget session(ScheduleItem s) {
    final live = _liveFor(g, s);
    final where = [formatTimeRange(s.startsAt, s.endsAt, g.lang), if (s.location != null && s.location!.isNotEmpty) s.location!].join(' · ');
    final kind = pickLang(g.lang, s.kind, s.kindMy);
    final groups = groupsOf(s.groupIds, e.groups);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: _card(
        context,
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          InkWell(
            key: Key('guideSession-${s.id}'),
            onTap: s.id == null ? null : () => context.push(sessionPath(e.id, s.id!, inGuide: true)),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (kind.isNotEmpty) Text(kind, style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.w700)),
                Text(pickLang(g.lang, s.title, s.titleMy), style: theme.textTheme.titleSmall),
                const SizedBox(height: 2),
                Text(where, style: theme.textTheme.bodySmall),
                if (groups.isNotEmpty) ...[const SizedBox(height: 8), GroupChips(groups: groups, lang: g.lang)],
              ]),
            ),
          ),
          if (live != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton.icon(
                  key: Key('guideWatch-${s.id}'),
                  style: E360Buttons.outline,
                  onPressed: () => context.push('/watch/live/${live.channelId}?title=${Uri.encodeQueryComponent(pickLang(g.lang, live.title, live.titleMy))}'),
                  icon: const Icon(Icons.live_tv),
                  label: Text(t.watch),
                ),
              ),
            ),
        ]),
      ),
    );
  }

  return _titled(context, key: const Key('guideMyProgramme'), title: t.myProgramme, children: [
    if (nn.now.isNotEmpty) ...[
      Text(t.nowTitle, style: theme.textTheme.titleMedium),
      const SizedBox(height: 8),
      Column(key: const Key('guideNow'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final s in nn.now) session(s)]),
    ],
    if (nn.next.isNotEmpty) ...[
      Padding(padding: const EdgeInsets.only(top: 8, bottom: 8), child: Text(t.nextTitle, style: theme.textTheme.titleMedium)),
      Column(key: const Key('guideNext'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final s in nn.next) session(s)]),
    ],
    if (g.offline && e.format != 'IN_PERSON')
      Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          OutlinedButton.icon(key: const Key('guideWatchOfflineSessions'), style: E360Buttons.outline, onPressed: null, icon: const Icon(Icons.live_tv), label: Text(t.watch)),
          _needsConnection(context),
        ]),
      ),
    Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton(
        key: const Key('guideFullProgramme'),
        style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
        onPressed: () => context.push('/event/${g.eventId}/guide/programme'),
        child: Text(t.fullProgramme),
      ),
    ),
  ]);
}

void _showFullSchedule(BuildContext context, EventSummary e, String lang) {
  final t = L10n.of(context);
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (context, controller) => ListView(
        key: const Key('guideScheduleSheet'),
        controller: controller,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
        children: [
          Text(t.fullSchedule, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          ScheduleDayList(items: e.schedule, lang: lang),
        ],
      ),
    ),
  );
}

Widget? _venueSection(BuildContext context, GuideContext g) {
  final e = g.event;
  if (e == null || e.venue == null || e.format == 'ONLINE' || g.phase == GuidePhase.cancelled) return null;
  final v = e.venue!;
  final t = L10n.of(context);
  final theme = Theme.of(context);
  final directions = pickLang(g.lang, v.directions, v.directionsMy);
  final address = [v.address, v.city].whereType<String>().where((x) => x.isNotEmpty).join(', ');
  return Consumer(builder: (context, ref, _) {
    return _titled(context, key: const Key('guideVenue'), title: t.venue, children: [
      _card(
        context,
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(pickLang(g.lang, v.name, v.nameMy), style: theme.textTheme.titleMedium),
            if (address.isNotEmpty) Text(address, style: theme.textTheme.bodyMedium),
            if (directions.isNotEmpty) ...[const SizedBox(height: 8), Text(directions, style: theme.textTheme.bodyMedium)],
            const SizedBox(height: 12),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                key: const Key('guideDirections'),
                style: E360Buttons.outline,
                onPressed: g.offline
                    ? null
                    : () async {
                        final messenger = ScaffoldMessenger.of(context);
                        final failed = t.openFailed;
                        var ok = false;
                        try {
                          ok = await ref.read(urlOpenerProvider)(guideDirectionsUri(v));
                        } catch (_) {}
                        if (!ok) messenger.showSnackBar(SnackBar(content: Text(failed)));
                      },
                icon: const Icon(Icons.map_outlined),
                label: Text(t.getDirections),
              ),
            ),
            if (g.offline) _needsConnection(context),
          ]),
        ),
      ),
    ]);
  });
}

/// Community on: my place on the attendee list and the entries to the lists. Live only; offline it says "Connect to see this".
Widget? _communitySection(BuildContext context, GuideContext g) {
  if (g.event?.community != true || g.phase == GuidePhase.cancelled) return null;
  final w = CommunitySection(eventId: g.event!.id, community: g.community, failed: g.communityFailed || g.offline, lang: g.lang, companies: g.companies);
  return w.visible ? w : null;
}

/// Conference guide: emergency and team buttons, then the cards. Holders see every card; offline they come from the saved copy.
Widget? _conferenceInfoSection(BuildContext context, GuideContext g) {
  if (g.infoCards.isEmpty || g.phase == GuidePhase.cancelled) return null;
  return _titled(context, key: const Key('guideConferenceInfo'), title: L10n.of(context).infoTitle, children: [InfoSection(cards: g.infoCards, lang: g.lang)]);
}

/// Online-only events: the Watch entry takes the venue's place.
Widget? _watchSection(BuildContext context, GuideContext g) {
  final e = g.event;
  if (e == null || e.format != 'ONLINE' || g.phase == GuidePhase.cancelled || g.phase == GuidePhase.ended) return null;
  final t = L10n.of(context);
  final theme = Theme.of(context);
  final live = g.streams?.live ?? const <LiveStream>[];
  if (!g.offline && g.streams == null) return null; // not loaded yet, or not loadable
  Widget tile(LiveStream l) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: _card(
          context,
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(pickLang(g.lang, l.title, l.titleMy), style: theme.textTheme.titleSmall),
              Text(l.isLive ? t.watchLive : t.startsAtTime(formatEventDate(l.startsAt, g.lang)), style: theme.textTheme.bodySmall),
              if (l.isLive)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: OutlinedButton.icon(
                    key: Key('guideWatch-${l.sessionId}'),
                    style: E360Buttons.outline,
                    onPressed: () => context.push('/watch/live/${l.channelId}?title=${Uri.encodeQueryComponent(pickLang(g.lang, l.title, l.titleMy))}'),
                    icon: const Icon(Icons.live_tv),
                    label: Text(t.watch),
                  ),
                ),
            ]),
          ),
        ),
      );
  return _titled(context, key: const Key('guideWatchEntry'), title: t.watch, children: [
    if (g.offline)
      _card(
        context,
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t.formatOnline, style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            OutlinedButton.icon(key: const Key('guideWatchOffline'), style: E360Buttons.outline, onPressed: null, icon: const Icon(Icons.live_tv), label: Text(t.watch)),
            _needsConnection(context),
          ]),
        ),
      )
    else if (live.isEmpty)
      _card(
        context,
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t.formatOnline, style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            OutlinedButton.icon(key: const Key('guideWatchNotStarted'), style: E360Buttons.outline, onPressed: null, icon: const Icon(Icons.live_tv), label: Text(t.watch)),
            Padding(padding: const EdgeInsets.only(top: 4), child: Text(t.guideStreamNotStarted, style: theme.textTheme.bodySmall)),
          ]),
        ),
      )
    else
      for (final l in live) tile(l),
  ]);
}

Widget? _announcementsSection(BuildContext context, GuideContext g) {
  if (g.announcements.isEmpty) return null;
  final t = L10n.of(context);
  final all = [...g.announcements]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  const shown = 3;
  return _titled(context, key: const Key('guideAnnouncements'), title: t.announcements, children: [
    for (final a in all.take(shown)) Padding(padding: const EdgeInsets.only(bottom: 8), child: _AnnouncementCard(a: a, lang: g.lang, clamp: true)),
    if (all.length > shown)
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextButton(
            key: const Key('guideSeeAllAnnouncements'),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: g.offline ? null : () => _showAllAnnouncements(context, all, g.lang),
            child: Text(t.seeAll),
          ),
          if (g.offline) Padding(padding: const EdgeInsets.only(left: 4), child: _needsConnection(context)),
        ]),
      ),
  ]);
}

class _AnnouncementCard extends StatelessWidget {
  const _AnnouncementCard({required this.a, required this.lang, required this.clamp});
  final EventAnnouncement a;
  final String lang;
  final bool clamp;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: double.infinity,
      child: _card(
      context,
      Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(pickLang(lang, a.title, a.titleMy), style: theme.textTheme.titleSmall),
          Text(formatEventDate(a.createdAt, lang), style: theme.textTheme.bodySmall),
          const SizedBox(height: 6),
          Text(
            pickLang(lang, a.body, a.bodyMy),
            key: Key('announcementBody-${a.id}'),
            maxLines: clamp ? 3 : null,
            overflow: clamp ? TextOverflow.ellipsis : TextOverflow.clip,
            style: theme.textTheme.bodyMedium,
          ),
        ]),
      ),
    ),
    );
  }
}

void _showAllAnnouncements(BuildContext context, List<EventAnnouncement> all, String lang) {
  final t = L10n.of(context);
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (context, controller) => ListView(
        key: const Key('guideAnnouncementsSheet'),
        controller: controller,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
        children: [
          Text(t.announcements, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          for (final a in all) Padding(padding: const EdgeInsets.only(bottom: 8), child: _AnnouncementCard(a: a, lang: lang, clamp: false)),
        ],
      ),
    ),
  );
}

Widget? _infoSection(BuildContext context, GuideContext g) {
  final e = g.event;
  if (e == null || g.phase == GuidePhase.cancelled) return null;
  final t = L10n.of(context);
  final items = practicalInfoItems(t, e, g.lang);
  if (items.isEmpty && e.faqs.isEmpty) return null;
  return _titled(context, key: const Key('guideInfo'), title: t.goodToKnow, children: [
    if (items.isNotEmpty) PracticalInfoRows(items: items),
    if (e.faqs.isNotEmpty) FaqTiles(faqs: e.faqs, lang: g.lang),
  ]);
}

/// Recordings of an ended event. The thank-you line itself sits under the status in the header.
Widget? _thanksSection(BuildContext context, GuideContext g) {
  if (g.phase != GuidePhase.ended) return null;
  final recordings = g.streams?.recordings ?? const <Recording>[];
  if (recordings.isEmpty) return null;
  final t = L10n.of(context);
  final theme = Theme.of(context);
  return _titled(context, key: const Key('guideRecordings'), title: t.recordingsTitle, children: [
    for (final r in recordings)
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: _card(
          context,
          ListTile(
            key: Key('guideRecording-${r.id}'),
            leading: const Icon(Icons.play_circle_outline),
            title: Text(pickLang(g.lang, r.title, r.titleMy), style: theme.textTheme.titleSmall),
            subtitle: r.availableUntil == null ? null : Text(t.availableUntil(formatEventDate(r.availableUntil!, g.lang))),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/watch/vod/${r.id}?title=${Uri.encodeQueryComponent(pickLang(g.lang, r.title, r.titleMy))}'),
          ),
        ),
      ),
  ]);
}
