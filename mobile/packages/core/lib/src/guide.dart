/// Pure helpers behind the event guide: status, the "today" window, now-and-next and in-event search.
/// Every function takes `now` explicitly (UTC) so it can be tested without a clock.
library;

import 'models.dart';

/// Yangon is a fixed UTC+6:30 (no daylight saving); same offset as the app's `toYangon`.
const yangonOffset = Duration(hours: 6, minutes: 30);

enum GuidePhase { before, onNow, ended, cancelled }

GuidePhase guidePhase({required DateTime startsAt, required DateTime endsAt, String? status, required DateTime now}) {
  if (status == 'CANCELLED') return GuidePhase.cancelled;
  if (now.isBefore(startsAt)) return GuidePhase.before;
  if (now.isBefore(endsAt)) return GuidePhase.onNow;
  return GuidePhase.ended;
}

/// Time until the start, rounded to the nearest minute, hour or day (at least 1 minute): minutes below an hour, hours below a
/// day (59 min 59 s is 1 hour, 2 h 40 is 3 hours), then days: the difference in calendar days in Yangon time, at least 1 (23 h 40 is 1 day).
({int value, String unit}) startsIn(DateTime startsAt, DateTime now) {
  final d = startsAt.difference(now);
  // No clamp against a large shift here: on the web build `1 << 62` is 0 and clamp(1, 0) throws.
  var m = (d.inMicroseconds / Duration.microsecondsPerMinute).round();
  if (m < 1) m = 1;
  if (m < 60) return (value: m, unit: 'minutes');
  final h = (m / 60).round();
  if (h < 24) return (value: h, unit: 'hours');
  // Days are calendar days in Yangon time, so a start tomorrow evening is "1 day" however many hours away (23 h 40 and
  // exactly 24 h are 1 day too: never below 1). Plain int arithmetic, safe on the web.
  final a = startsAt.toUtc().add(yangonOffset), b = now.toUtc().add(yangonOffset);
  final days = DateTime.utc(a.year, a.month, a.day).difference(DateTime.utc(b.year, b.month, b.day)).inDays;
  return (value: days < 1 ? 1 : days, unit: 'days');
}

/// True from the earlier of 00:00 Yangon on the start date and six hours before the start, until the end.
bool isEventToday({required DateTime startsAt, required DateTime endsAt, required DateTime now}) {
  final local = startsAt.toUtc().add(yangonOffset);
  final midnight = DateTime.utc(local.year, local.month, local.day).subtract(yangonOffset);
  final sixBefore = startsAt.toUtc().subtract(const Duration(hours: 6));
  final opens = midnight.isBefore(sixBefore) ? midnight : sixBefore;
  return !now.isBefore(opens) && now.isBefore(endsAt);
}

/// The guide link stays on the ticket until a week after the event ends.
bool guideLinkVisible({required DateTime endsAt, required DateTime now}) => now.isBefore(endsAt.add(const Duration(days: 7)));

/// Sessions running at [now] (start order) and the next [nextCount] sessions that have not started.
({List<ScheduleItem> now, List<ScheduleItem> next}) nowAndNext(List<ScheduleItem> sessions, DateTime now, {int nextCount = 3}) {
  int byTime(ScheduleItem a, ScheduleItem b) {
    final c = a.startsAt.compareTo(b.startsAt);
    if (c != 0) return c;
    final e = a.endsAt.compareTo(b.endsAt);
    return e != 0 ? e : a.title.compareTo(b.title);
  }

  final sorted = [...sessions]..sort(byTime);
  final running = sorted.where((s) => !s.startsAt.isAfter(now) && now.isBefore(s.endsAt)).toList();
  final upcoming = sorted.where((s) => s.startsAt.isAfter(now)).take(nextCount).toList();
  return (now: running, next: upcoming);
}

class GuideHit {
  const GuideHit({required this.group, required this.index, required this.title, this.snippet, this.id});

  /// 'schedule' | 'lineup' | 'faq' | 'info' | 'dayNote' | 'group' | 'card' | 'company'
  final String group;

  /// Position in the event's own list for that group (`event.schedule`, `event.performers`, `event.faqs`, [infoFields] for 'info', `event.dayNotes`, `event.groups`, or the cards or companies searched),
  /// never in a re-sorted or day-grouped list.
  final int index;

  /// The session's id for 'schedule' hits (null for other groups, or sessions without an id).
  final String? id;
  final String title;
  final String? snippet;
}

/// Order of the 'info' group's [GuideHit.index].
const infoFields = ['Dress code', 'Languages', 'Parking', 'Accessibility', 'What to bring', 'Terms', 'Refund policy', 'Getting there'];

/// Case-insensitive search of one event's guide content in both languages. One hit per item (never per field).
/// [lang] only picks which language the hit's title and snippet are shown in.
/// [cards] are the info cards to search; null means the event's own (public) ones, an empty list means none.
/// [companies] likewise (null: the event's own). People and posts are never searched.
List<GuideHit> searchEvent(EventSummary event, String query, {String lang = 'en', List<InfoCard>? cards, List<EventCompany>? companies}) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return const [];

  // First matching field of the item, as a snippet; null when nothing matches.
  String? match(Iterable<String?> fields) {
    final texts = fields.whereType<String>().where((t) => t.isNotEmpty).toList();
    for (final t in texts) {
      if (t.toLowerCase().contains(q)) return _snippet(t, q);
    }
    return null;
  }

  // For day introductions, groups and cards: the first (en, my) pair that matches in either language, shown in the app language when
  // that text exists (the other language only when it does not). Centred on the match when the shown text has it, else its start.
  String? matchPairs(Iterable<(String?, String?)> pairs) {
    for (final (en, my) in pairs) {
      final found = [en, my].whereType<String>().any((t) => t.toLowerCase().contains(q));
      if (!found) continue;
      final shown = pickLang(lang, en, my);
      if (shown.isEmpty) continue;
      return shown.toLowerCase().contains(q) ? _snippet(shown, q) : _head(shown);
    }
    return null;
  }

  final hits = <GuideHit>[];
  for (var i = 0; i < event.schedule.length; i++) {
    final s = event.schedule[i];
    final m = matchPairs([(s.title, s.titleMy), (s.description, s.descriptionMy), (s.location, null), (s.kind, s.kindMy), (s.note, s.noteMy), (s.dressCode, s.dressCodeMy)]);
    if (m != null) hits.add(GuideHit(group: 'schedule', index: i, title: pickLang(lang, s.title, s.titleMy), snippet: m, id: s.id));
  }
  for (var i = 0; i < event.performers.length; i++) {
    final p = event.performers[i];
    final m = matchPairs([(p.name, p.nameMy), (p.role, p.roleMy), (p.bio, p.bioMy)]);
    if (m != null) hits.add(GuideHit(group: 'lineup', index: i, title: pickLang(lang, p.name, p.nameMy), snippet: m));
  }
  for (var i = 0; i < event.faqs.length; i++) {
    final f = event.faqs[i];
    final m = matchPairs([(f.question, f.questionMy), (f.answer, f.answerMy)]);
    if (m != null) hits.add(GuideHit(group: 'faq', index: i, title: pickLang(lang, f.question, f.questionMy), snippet: m));
  }
  final info = <LocalizedText>[
    event.dressCode,
    event.languages,
    event.parking,
    event.accessibility,
    event.whatToBring,
    event.terms,
    event.refundPolicy,
    LocalizedText(event.venue?.directions, event.venue?.directionsMy),
  ];
  for (var i = 0; i < info.length; i++) {
    final m = match([info[i].en, info[i].my]);
    if (m != null) hits.add(GuideHit(group: 'info', index: i, title: infoFields[i], snippet: m));
  }
  for (var i = 0; i < event.dayNotes.length; i++) {
    final n = event.dayNotes[i];
    final m = matchPairs([(n.title, n.titleMy), (n.body, n.bodyMy)]);
    if (m != null) hits.add(GuideHit(group: 'dayNote', index: i, title: pickLang(lang, n.title ?? n.day, n.titleMy), snippet: m));
  }
  for (var i = 0; i < event.groups.length; i++) {
    final g = event.groups[i];
    final m = matchPairs([(g.name, g.nameMy)]);
    if (m != null) hits.add(GuideHit(group: 'group', index: i, title: pickLang(lang, g.name, g.nameMy), snippet: m));
  }
  final searched = cards ?? event.infoCards;
  for (var i = 0; i < searched.length; i++) {
    final c = searched[i];
    final m = matchPairs([(c.title, c.titleMy), (c.body, c.bodyMy), for (final p in c.phones) ...[(p.label, p.labelMy), (p.number, null)]]);
    if (m != null) hits.add(GuideHit(group: 'card', index: i, title: pickLang(lang, c.title, c.titleMy), snippet: m));
  }
  final firms = companies ?? event.companies;
  for (var i = 0; i < firms.length; i++) {
    final c = firms[i];
    final m = matchPairs([(c.name, c.nameMy), (c.label, c.labelMy), (c.description, c.descriptionMy)]);
    if (m != null) hits.add(GuideHit(group: 'company', index: i, title: pickLang(lang, c.name, c.nameMy), snippet: m));
  }
  return hits;
}

/// The start of a text, for a hit whose match is in the other language.
String _head(String text) {
  const n = 80;
  return text.length <= n ? text : '${text.substring(0, _afterMarks(text, n)).trim()}…';
}

/// True for a character that attaches to the one before it (Myanmar vowel signs, medials, tone marks and asat; Latin combining
/// accents), so an excerpt must not start on it or end just before it.
bool _isMark(int c) =>
    (c >= 0x0300 && c <= 0x036F) ||
    (c >= 0x102B && c <= 0x103E) ||
    (c >= 0x1056 && c <= 0x1059) ||
    (c >= 0x105E && c <= 0x1060) ||
    (c >= 0x1062 && c <= 0x1064) ||
    (c >= 0x1067 && c <= 0x106D) ||
    (c >= 0x1071 && c <= 0x1074) ||
    (c >= 0x1082 && c <= 0x108D) ||
    c == 0x108F ||
    (c >= 0x109A && c <= 0x109D);

/// The first cut position at or after [i] that does not split a letter from its marks.
int _afterMarks(String text, int i) {
  while (i > 0 && i < text.length && _isMark(text.codeUnitAt(i))) {
    i++;
  }
  return i;
}

String _snippet(String text, String q) {
  const radius = 40;
  final at = text.toLowerCase().indexOf(q);
  final from = _afterMarks(text, (at - radius).clamp(0, text.length));
  final to = _afterMarks(text, (at + q.length + radius).clamp(0, text.length));
  return '${from > 0 ? '…' : ''}${text.substring(from, to).trim()}${to < text.length ? '…' : ''}';
}
