import 'dart:async';

import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/format.dart';
import '../app/guide_providers.dart';
import '../app/providers.dart';
import '../l10n/app_localizations.dart';
import '../widgets/event_sections.dart';
import '../widgets/group_chips.dart';
import '../widgets/guide_gate.dart';

/// `/event/:id/guide/session/:sessionId`: a session for a ticket holder (the guide's own access rules, saved copy when offline).
class GuideSessionScreen extends StatelessWidget {
  const GuideSessionScreen({super.key, required this.eventId, required this.sessionId});
  final String eventId;
  final String sessionId;

  @override
  Widget build(BuildContext context) => GuideGate(
        eventId: eventId,
        from: '/event/$eventId/guide/session/$sessionId',
        builder: (context, event, tickets, data) => SessionPage(event: event, sessionId: sessionId, inGuide: true, offline: data.offline),
      );
}

/// `/event/:id/session/:sessionId`: the public page of a session. Nothing personal: no tickets, no programme.
class PublicSessionScreen extends ConsumerWidget {
  const PublicSessionScreen({super.key, required this.idOrSlug, required this.sessionId});
  final String idOrSlug;
  final String sessionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = L10n.of(context);
    final event = ref.watch(eventProvider(idOrSlug));
    return event.when(
      loading: () => Scaffold(appBar: AppBar(automaticallyImplyLeading: !SideRailScope.activeOf(context)), body: const Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(
        appBar: AppBar(automaticallyImplyLeading: !SideRailScope.activeOf(context)),
        body: MessageView(
          icon: Icons.event_busy,
          message: e is ApiException && e.status == 404 ? t.noEvents : t.loadError,
          actionLabel: t.retry,
          onAction: () => ref.invalidate(eventProvider(idOrSlug)),
        ),
      ),
      // The session pages only exist with the conference guide on: a hand-typed link for any other event goes to the event page.
      data: (e) => e.conferenceGuide ? SessionPage(event: e, sessionId: sessionId, inGuide: false, offline: false) : _GoTo('/event/${e.id}'),
    );
  }
}

/// Replaces itself with [to] once it is on screen.
class _GoTo extends StatefulWidget {
  const _GoTo(this.to);
  final String to;
  @override
  State<_GoTo> createState() => _GoToState();
}

class _GoToState extends State<_GoTo> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.go(widget.to);
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(automaticallyImplyLeading: !SideRailScope.activeOf(context)), body: const Center(child: CircularProgressIndicator()));
}

/// Where a session's page is, for the guide or for the public event page.
String sessionPath(String eventId, String sessionId, {required bool inGuide}) => inGuide ? '/event/$eventId/guide/session/$sessionId' : '/event/$eventId/session/$sessionId';

/// A session: type, title, time, doors, place, groups, what to wear, note, description, speakers; Watch while it is live.
class SessionPage extends ConsumerStatefulWidget {
  const SessionPage({super.key, required this.event, required this.sessionId, required this.inGuide, required this.offline});
  final EventSummary event;
  final String sessionId;
  final bool inGuide;

  /// Showing the saved copy: whether a stream is live is unknown.
  final bool offline;

  @override
  ConsumerState<SessionPage> createState() => _SessionPageState();
}

class _SessionPageState extends ConsumerState<SessionPage> {
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    // Whether the session is live changes on its own: look again every minute.
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && !widget.offline) ref.invalidate(guideStreamsProvider(widget.event.id));
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final theme = Theme.of(context);
    final lang = ref.watch(langProvider);
    final e = widget.event;
    final s = e.schedule.where((x) => x.id == widget.sessionId).firstOrNull;
    final back = AppBar(automaticallyImplyLeading: !SideRailScope.activeOf(context), title: Text(widget.inGuide ? t.programmeTitle : pickLang(lang, e.title, e.titleMy), maxLines: 1, overflow: TextOverflow.ellipsis));
    if (s == null) {
      return Scaffold(
        appBar: back,
        body: MessageView(
          icon: Icons.event_busy,
          message: t.sessionGone,
          actionLabel: MaterialLocalizations.of(context).backButtonTooltip,
          onAction: () => context.canPop() ? context.pop() : context.go(widget.inGuide ? '/event/${e.id}/guide' : '/event/${e.id}'),
        ),
      );
    }
    final streams = widget.offline ? null : ref.watch(guideStreamsProvider(e.id)).value;
    final live = streams?.live.where((l) => l.sessionId == s.id && l.isLive).firstOrNull;
    final kind = pickLang(lang, s.kind, s.kindMy);
    final description = pickLang(lang, s.description, s.descriptionMy);
    final note = pickLang(lang, s.note, s.noteMy);
    final dress = pickLang(lang, s.dressCode, s.dressCodeMy);
    final groups = groupsOf(s.groupIds, e.groups);
    final speakers = [
      for (final id in s.performerIds)
        if (e.performers.where((p) => p.id == id).firstOrNull case final p?) p,
    ];

    Widget heading(String text) => Padding(padding: const EdgeInsets.only(top: 20, bottom: 6), child: Text(text, style: theme.textTheme.titleMedium));

    Widget block(Key key, String title, Widget body) => Column(key: key, crossAxisAlignment: CrossAxisAlignment.start, children: [heading(title), body]);

    void openSession(ScheduleItem other) {
      if (other.id == null || other.id == s.id) return;
      context.push(sessionPath(e.id, other.id!, inGuide: widget.inGuide));
    }

    return Scaffold(
      appBar: back,
      body: SafeArea(
        child: ListView(
          key: const Key('sessionList'),
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            if (kind.isNotEmpty) Text(kind, key: const Key('sessionKind'), style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.w700)),
            Text(pickLang(lang, s.title, s.titleMy), key: const Key('sessionTitle'), style: theme.textTheme.headlineSmall),
            const SizedBox(height: 8),
            _line(theme, Icons.schedule, '${formatDay(s.startsAt, lang)} · ${formatTimeRange(s.startsAt, s.endsAt, lang)}', key: const Key('sessionTime')),
            if (s.doorsAt != null) _line(theme, Icons.meeting_room_outlined, t.doorsAt(formatTime(s.doorsAt!, lang)), key: const Key('sessionDoors')),
            if (s.location != null && s.location!.isNotEmpty) _line(theme, Icons.place_outlined, s.location!, key: const Key('sessionLocation')),
            if (groups.isNotEmpty) block(const Key('sessionGroups'), t.sessionFor, GroupChips(groups: groups, lang: lang)),
            if (dress.isNotEmpty) block(const Key('sessionDressCode'), t.whatToWear, Text(dress, style: theme.textTheme.bodyLarge)),
            if (note.isNotEmpty) block(const Key('sessionNote'), t.sessionNote, Text(note, style: theme.textTheme.bodyLarge)),
            if (description.isNotEmpty) ...[
              const SizedBox(height: 20),
              Text(description, key: const Key('sessionDescription'), style: theme.textTheme.bodyLarge),
            ],
            if (speakers.isNotEmpty) ...[
              heading(t.speakers),
              for (final p in speakers)
                InkWell(
                  key: Key('sessionSpeaker-${p.id}'),
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => showPerformerSheet(context, p, lang, sessions: sessionsOfPerformer(e.schedule, p.id!), onSession: openSession),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 56),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(children: [
                        PerformerAvatar(performer: p, radius: 24, backgroundColor: theme.colorScheme.secondaryContainer, letterStyle: theme.textTheme.titleMedium),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(pickLang(lang, p.name, p.nameMy), style: theme.textTheme.titleSmall),
                            if (pickLang(lang, p.role, p.roleMy).isNotEmpty) Text(pickLang(lang, p.role, p.roleMy), style: theme.textTheme.bodySmall),
                          ]),
                        ),
                        const Icon(Icons.chevron_right),
                      ]),
                    ),
                  ),
                ),
            ],
            if (live != null) ...[
              const SizedBox(height: 24),
              FilledButton.icon(
                key: const Key('sessionWatch'),
                style: E360Buttons.gold,
                onPressed: () => context.push('/watch/live/${live.channelId}?title=${Uri.encodeQueryComponent(pickLang(lang, live.title, live.titleMy))}'),
                icon: const Icon(Icons.live_tv),
                label: Text(t.watch),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _line(ThemeData theme, IconData icon, String text, {Key? key}) => Padding(
        key: key,
        padding: const EdgeInsets.only(top: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 18),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: theme.textTheme.bodyLarge)),
        ]),
      );
}
