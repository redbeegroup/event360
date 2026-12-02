import 'package:event360_core/event360_core.dart' show latinDigits;
import 'package:intl/intl.dart';

/// Myanmar Standard Time is UTC+06:30 all year (no DST) — events are shown in Yangon time
/// regardless of the phone's time zone.
const _mmt = Duration(hours: 6, minutes: 30);

DateTime toYangon(DateTime utc) => utc.toUtc().add(_mmt);

String _loc(String lang) => lang == 'my' ? 'my' : 'en';

/// e.g. "Fri, 15 Jan 2027 · 5:00 PM"
String formatEventDate(DateTime start, String lang) {
  final d = toYangon(start);
  return '${DateFormat('EEE, d MMM y', _loc(lang)).format(d)} · ${DateFormat.jm(_loc(lang)).format(d)}';
}

/// e.g. "5:00 PM – 10:00 PM" (same day) or full end date otherwise.
String formatTimeRange(DateTime start, DateTime end, String lang) {
  final s = toYangon(start), e = toYangon(end);
  final sameDay = s.year == e.year && s.month == e.month && s.day == e.day;
  final t = DateFormat.jm(_loc(lang));
  return sameDay ? '${t.format(s)} – ${t.format(e)}' : '${t.format(s)} – ${DateFormat('d MMM y', _loc(lang)).add_jm().format(e)}';
}

/// Short date for cards: day number + month.
({String day, String month}) dateBadge(DateTime start, String lang) {
  final d = toYangon(start);
  return (day: DateFormat('d', _loc(lang)).format(d), month: DateFormat('MMM', _loc(lang)).format(d));
}

String formatAmount(int mmk, String lang) => NumberFormat.decimalPattern(_loc(lang)).format(mmk);

/// A whole count in the language's own numerals (Myanmar digits in Burmese); plural selection should still use the int.
String formatCount(int n, String lang) => NumberFormat.decimalPattern(_loc(lang)).format(n);

/// A typed number with Latin digits and without spaces, dashes or brackets ("၀၉ 711-111 111" becomes "09711111111").
String compactPhone(String input) => latinDigits(input).replaceAll(RegExp(r'[\s\-()]'), '');

final _myanmarMobile = RegExp(r'^(?:\+?959|09)(\d{7,10})$');

/// The part of a Myanmar mobile number that identifies the subscriber (09…, 959… and +959… of the same number give the same text),
/// null when [input] is not a Myanmar mobile number. Mirrors the API's normalizeMyanmarPhone.
String? myanmarPhoneCore(String input) => _myanmarMobile.firstMatch(compactPhone(input))?.group(1);

/// Accepts 09…, 959…, +959… with spaces/dashes, in Latin or Myanmar digits.
bool isValidMyanmarPhone(String input) => myanmarPhoneCore(input) != null;

/// e.g. "Sat, 5 Dec" — a day header for schedules.
String formatDay(DateTime start, String lang) => DateFormat('EEE, d MMM', _loc(lang)).format(toYangon(start));

/// e.g. "5:00 PM"
String formatTime(DateTime t, String lang) => DateFormat.jm(_loc(lang)).format(toYangon(t));

/// A countdown as "9:56" in the language's own digits (Myanmar digits in Burmese, as prices are); [padMinutes] gives "09:56".
String formatClock(int totalSeconds, String lang, {bool padMinutes = false}) {
  final s = totalSeconds < 0 ? 0 : totalSeconds;
  final loc = _loc(lang);
  return '${NumberFormat(padMinutes ? '00' : '0', loc).format(s ~/ 60)}:${NumberFormat('00', loc).format(s % 60)}';
}

/// Compares text so that numbers inside it count by value: "Seat 2" before "Seat 10".
int naturalCompare(String a, String b) {
  final re = RegExp(r'\d+|\D+');
  final pa = re.allMatches(a).map((m) => m[0]!).toList(), pb = re.allMatches(b).map((m) => m[0]!).toList();
  for (var i = 0; i < pa.length && i < pb.length; i++) {
    final x = pa[i], y = pb[i];
    final nx = int.tryParse(x), ny = int.tryParse(y);
    final c = nx != null && ny != null ? nx.compareTo(ny) : x.compareTo(y);
    if (c != 0) return c;
  }
  return pa.length.compareTo(pb.length);
}
