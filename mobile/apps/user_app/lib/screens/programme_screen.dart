import 'package:event360_core/event360_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../app/format.dart';
import '../app/providers.dart';
import '../l10n/app_localizations.dart';
import '../widgets/group_chips.dart';
import '../widgets/guide_gate.dart';
import 'session_screen.dart';

/// "Thu, 10 Dec" for a `YYYY-MM-DD` Yangon day.
String programmeDayLabel(String day, String lang) {
  final p = day.split('-').map(int.parse).toList();
  return DateFormat('EEE, d MMM', lang == 'my' ? 'my' : 'en').format(DateTime(p[0], p[1], p[2]));
}

/// `/event/:id/guide/programme`: the programme by day, opening on the holder's own programme.
class ProgrammeScreen extends StatelessWidget {
  const ProgrammeScreen({super.key, required this.eventId});
  final String eventId;

  @override
  Widget build(BuildContext context) => GuideGate(
        eventId: eventId,
        from: '/event/$eventId/guide/programme',
        builder: (context, event, tickets, data) => _Programme(event: event, groupIds: holderGroupIds(tickets)),
      );
}

class _Programme extends ConsumerStatefulWidget {
  const _Programme({required this.event, required this.groupIds});
  final EventSummary event;
  final Set<String> groupIds;

  @override
  ConsumerState<_Programme> createState() => _ProgrammeState();
}

class _ProgrammeState extends ConsumerState<_Programme> {
  bool _mine = true;

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final lang = ref.watch(langProvider);
    final e = widget.event;
    final days = programmeDays(e.schedule, e.dayNotes);
    final today = yangonDay(ref.read(nowProvider)());
    final initial = days.indexWhere((d) => d.day == today);

    // The selected fill is the primary colour: the label and the tick must read on it (as the organizer app's filter chips do).
    final chipTheme = Theme.of(context);
    TextStyle? chipLabel(bool selected) =>
        selected ? chipTheme.chipTheme.labelStyle?.copyWith(color: chipTheme.colorScheme.onPrimary) ?? TextStyle(color: chipTheme.colorScheme.onPrimary) : null;

    Widget switcher() => Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            ChoiceChip(
              key: const Key('programmeMine'),
              label: Text(t.myProgramme),
              selected: _mine,
              labelStyle: chipLabel(_mine),
              checkmarkColor: chipTheme.colorScheme.onPrimary,
              onSelected: (_) => setState(() => _mine = true),
            ),
            ChoiceChip(
              key: const Key('programmeAll'),
              label: Text(t.allSessions),
              selected: !_mine,
              labelStyle: chipLabel(!_mine),
              checkmarkColor: chipTheme.colorScheme.onPrimary,
              onSelected: (_) => setState(() => _mine = false),
            ),
          ]),
        );

    if (days.isEmpty) {
      return Scaffold(appBar: AppBar(title: Text(t.programmeTitle)), body: Column(children: [switcher(), Padding(padding: const EdgeInsets.all(20), child: Text(t.programmeNothing, key: const Key('programmeEmpty')))]));
    }
    return DefaultTabController(
      length: days.length,
      initialIndex: initial < 0 ? 0 : initial,
      child: Scaffold(
        appBar: AppBar(
          title: Text(t.programmeTitle),
          bottom: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [for (final d in days) Tab(key: Key('programmeDayTab-${d.day}'), text: programmeDayLabel(d.day, lang))],
          ),
        ),
        body: Column(children: [
          switcher(),
          Expanded(
            child: TabBarView(children: [for (final d in days) _DayPage(event: e, day: d, mine: _mine, groupIds: widget.groupIds, lang: lang)]),
          ),
        ]),
      ),
    );
  }
}

class _DayPage extends StatelessWidget {
  const _DayPage({required this.event, required this.day, required this.mine, required this.groupIds, required this.lang});
  final EventSummary event;
  final ProgrammeDay day;
  final bool mine;
  final Set<String> groupIds;
  final String lang;

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final theme = Theme.of(context);
    final sessions = mine ? myProgramme(day.sessions, groupIds) : day.sessions;
    final note = day.note;
    final noteTitle = note == null ? '' : pickLang(lang, note.title, note.titleMy);
    final noteBody = note == null ? '' : pickLang(lang, note.body, note.bodyMy);
    return ListView(
      key: PageStorageKey('programmeDay-${day.day}'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        if (note != null && (noteTitle.isNotEmpty || noteBody.isNotEmpty))
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Material(
              key: const Key('programmeDayNote'),
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(14),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (noteTitle.isNotEmpty) Text(noteTitle, style: theme.textTheme.titleSmall),
                  if (noteBody.isNotEmpty) Text(noteBody, style: theme.textTheme.bodyMedium),
                ]),
              ),
            ),
          ),
        if (sessions.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(mine && day.sessions.isNotEmpty ? t.programmeNothingMine : t.programmeNothing, key: const Key('programmeEmpty'), style: theme.textTheme.bodyLarge),
          ),
        for (final s in sessions) _Row(event: event, session: s, lang: lang),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.event, required this.session, required this.lang});
  final EventSummary event;
  final ScheduleItem session;
  final String lang;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = session;
    final kind = pickLang(lang, s.kind, s.kindMy);
    final groups = groupsOf(s.groupIds, event.groups);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: theme.colorScheme.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: theme.colorScheme.outlineVariant)),
        child: InkWell(
          key: Key('programmeRow-${s.id}'),
          onTap: s.id == null ? null : () => context.push(sessionPath(event.id, s.id!, inGuide: true)),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(formatTimeRange(s.startsAt, s.endsAt, lang), style: theme.textTheme.labelLarge),
              if (kind.isNotEmpty) Text(kind, style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(pickLang(lang, s.title, s.titleMy), style: theme.textTheme.titleSmall),
              if (s.location != null && s.location!.isNotEmpty) Text(s.location!, style: theme.textTheme.bodySmall),
              if (groups.isNotEmpty) ...[const SizedBox(height: 8), GroupChips(groups: groups, lang: lang)],
            ]),
          ),
        ),
      ),
    );
  }
}
