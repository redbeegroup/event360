/// Pure helpers behind the conference guide: groups, "My programme" and the day-by-day programme.
library;

import 'guide.dart' show yangonOffset;
import 'models.dart';

/// The groups of all the given (usable) tickets, combined.
Set<String> holderGroupIds(Iterable<MyTicket> usableTickets) => {for (final t in usableTickets) for (final g in t.groups) g.id};

int _byStart(ScheduleItem a, ScheduleItem b) {
  final c = a.startsAt.compareTo(b.startsAt);
  if (c != 0) return c;
  final e = a.endsAt.compareTo(b.endsAt);
  return e != 0 ? e : a.title.compareTo(b.title);
}

/// The sessions for everyone (no groups) plus those of any of [groupIds], in start order, each once.
List<ScheduleItem> myProgramme(List<ScheduleItem> sessions, Set<String> groupIds) =>
    sessions.where((s) => s.groupIds.isEmpty || s.groupIds.any(groupIds.contains)).toList()..sort(_byStart);

/// The date (YYYY-MM-DD) of [t] in Yangon time (fixed UTC+6:30).
String yangonDay(DateTime t) {
  final l = t.toUtc().add(yangonOffset);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${l.year.toString().padLeft(4, '0')}-${two(l.month)}-${two(l.day)}';
}

class ProgrammeDay {
  const ProgrammeDay({required this.day, this.note, required this.sessions});
  final String day;
  final DayNote? note;
  final List<ScheduleItem> sessions;
}

/// One entry per day that has a session (by its start) or an introduction, ascending; sessions in start order.
List<ProgrammeDay> programmeDays(List<ScheduleItem> sessions, List<DayNote> notes) {
  final byDay = <String, List<ScheduleItem>>{};
  for (final s in sessions) {
    byDay.putIfAbsent(yangonDay(s.startsAt), () => []).add(s);
  }
  final noteOf = {for (final n in notes) n.day: n};
  final days = {...byDay.keys, ...noteOf.keys}.toList()..sort();
  return [for (final d in days) ProgrammeDay(day: d, note: noteOf[d], sessions: [...?byDay[d]]..sort(_byStart))];
}

/// The sessions a speaker is on, in start order.
List<ScheduleItem> sessionsOfPerformer(List<ScheduleItem> sessions, String performerId) =>
    sessions.where((s) => s.performerIds.contains(performerId)).toList()..sort(_byStart);

/// The groups with the given ids, in the event's own order; unknown ids are skipped.
List<EventGroup> groupsOf(List<String> ids, List<EventGroup> groups) => groups.where((g) => ids.contains(g.id)).toList();
