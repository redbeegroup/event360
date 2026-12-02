import 'package:event360_core/event360_core.dart';
import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';

const _mmt = Duration(hours: 6, minutes: 30);

/// Myanmar Standard Time (UTC+06:30), whatever the device's zone.
DateTime toYangon(DateTime t) => t.toUtc().add(_mmt);

String _loc(String lang) => lang == 'my' ? 'my' : 'en';

/// e.g. "5:42 PM"
String formatTime(DateTime t, String lang) => DateFormat.jm(_loc(lang)).format(toYangon(t));

/// e.g. "Sat, 19 Dec · 5:00 PM"
String formatDayTime(DateTime t, String lang) => '${DateFormat('EEE, d MMM', _loc(lang)).format(toYangon(t))} · ${formatTime(t, lang)}';

/// "K7QM-4XRT" from a typed code or from a redeem link (…?code=K7QM-4XRT).
String? extractEventCode(String raw) {
  final s = raw.trim();
  final uri = Uri.tryParse(s);
  final fromLink = uri?.queryParameters['code'] ?? Uri.tryParse(uri?.fragment ?? '')?.queryParameters['code'];
  final code = (fromLink ?? s).toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
  return code.length == 8 ? '${code.substring(0, 4)}-${code.substring(4)}' : null;
}

/// A count in the language's own digits (Myanmar digits in Myanmar).
String formatCount(int n, String lang) => NumberFormat.decimalPattern(_loc(lang)).format(n);

/// "Table 12 · 4 of 10 here". [approximate]: counted from what this device knows, so it says "at least" and never claims the exact figure.
String tableLine(L10n t, String lang, ({String key, String label, String? labelMy, int arrived, int places}) table, {bool approximate = false}) {
  final raw = lang == 'my' && (table.labelMy ?? '').isNotEmpty ? table.labelMy! : table.label;
  final n = int.tryParse(raw);
  final label = n != null && n.toString() == raw ? formatCount(n, lang) : raw;
  final arrived = formatCount(table.arrived.clamp(0, table.places), lang), places = formatCount(table.places, lang);
  return approximate ? t.shTableArrivedAtLeast(label, arrived, places) : t.shTableArrived(label, arrived, places);
}

/// The ticket's table line and host line, for the result card and lookup rows (hosted: "Guest of <host>").
({String? table, String? guestOf}) sharingLines(L10n t, String lang, CrewTicket tk, {bool approximate = false}) => (
      table: tk.table == null || tk.table!.places <= 0 ? null : tableLine(t, lang, tk.table!, approximate: approximate),
      guestOf: tk.hostName == null || tk.hostName!.trim().isEmpty ? null : t.shGuestOf(tk.hostName!),
    );

/// Why an offline check-in is not valid after the sync, in plain words ("this place went to someone else"). [c] is the server's answer.
String syncReason(L10n t, ScanOutcome c) => switch (c.result) {
      'VOID' => t.syncWhyVoid,
      'REFUNDED' => t.syncWhyRefunded,
      'ALREADY_CHECKED_IN' => t.syncWhyDuplicate,
      _ => switch (c.reason) {
          'changed_hands' => t.syncWhyChangedHands,
          'outdated_qr' => t.syncWhyOutdated,
          'signature' => t.syncWhySignature,
          'unknown_ticket' => t.syncWhyUnknown,
          _ => t.syncWhyInvalid,
        },
    };

/// "Not valid after sync — this place went to someone else".
String syncProblemText(L10n t, ScanOutcome c) => t.syncNotValidRow(syncReason(t, c));
