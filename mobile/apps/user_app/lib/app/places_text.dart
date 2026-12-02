import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import 'format.dart';

/// Where the app can be got, as in the event share text.
const _webBase = String.fromEnvironment('WEB_APP_URL', defaultValue: 'https://app.dev.event360.app');

final _phoneShape = RegExp(r'^(?:\+?959|09)\d{7,10}$');

String _compact(String s) => latinDigits(s).replaceAll(RegExp(r'[\s\-()]'), '');

/// A number as typed, ready to send: Latin digits, no spaces, dashes or brackets.
String normalizePhoneInput(String s) => _compact(s);

/// One pasted guest: the number and, when the line had a name next to it ("Ko Aung 09 7812 3456"), the name.
typedef PastedGuest = ({String phone, String? name});

/// The guests in pasted text. Lines end at new lines, commas, semicolons, the Myanmar comma and full stop, or a full stop at the end of a
/// number. A line of numbers separated by spaces is split when every piece is a whole number (a number written with spaces,
/// "09 711 111 111", stays one). A line with a name and a number gives both. Myanmar digits become Latin; spaces, dashes and brackets are
/// dropped from the number; pieces without a digit are left out.
List<PastedGuest> parsePastedGuests(String pasted) {
  final out = <PastedGuest>[];
  for (final chunk in pasted.split(RegExp(r'[\n\r,;၊။]+|\.(?=\s|$)'))) {
    final text = latinDigits(chunk).trim();
    if (text.isEmpty) continue;
    final hasLetters = RegExp(r'[^\d\s\-()+.]').hasMatch(text);
    if (!hasLetters) {
      final words = text.split(RegExp(r'\s+'));
      if (words.length > 1 && words.every((w) => _phoneShape.hasMatch(_compact(w)))) {
        out.addAll(words.map((w) => (phone: _compact(w), name: null)));
      } else {
        final one = _compact(text);
        if (RegExp(r'\d').hasMatch(one)) out.add((phone: one, name: null));
      }
      continue;
    }
    final run = RegExp(r'\+?\d[\d\s\-()]*\d').firstMatch(text);
    if (run == null) continue;
    final name = text.replaceRange(run.start, run.end, ' ').replaceAll(RegExp(r'^[\s:\-]+|[\s:\-]+$'), '').replaceAll(RegExp(r'\s+'), ' ');
    out.add((phone: _compact(run[0]!), name: name.isEmpty ? null : name));
  }
  return out;
}

/// The phone numbers in pasted text (see [parsePastedGuests]).
List<String> parsePhoneList(String pasted) => [for (final g in parsePastedGuests(pasted)) g.phone];

/// The part of a number that identifies the subscriber: 09…, +959… and 959… of the same number are equal.
String phoneCore(String s) {
  final c = _compact(s);
  for (final prefix in const ['+959', '959', '09']) {
    if (c.startsWith(prefix)) return c.substring(prefix.length);
  }
  return c;
}

/// The ready-made message a host shares through their own apps: the event, how many places went, and where to get the app.
String placesMessage(L10n t, PlacesView v, int count, String lang) {
  final event = pickLang(lang, v.eventTitle, v.eventTitleMy);
  const link = '$_webBase/#/tickets';
  return count == 1 ? t.shMessageOne(event, link) : t.shMessageMany(event, formatCount(count, lang), link);
}

String placeStateText(L10n t, PlaceState s) => switch (s) {
      PlaceState.notSent => t.shStateNotSent,
      PlaceState.sent => t.shStateSent,
      PlaceState.opened => t.shStateOpened,
      PlaceState.arrived => t.shStateArrived,
      PlaceState.givenAway => t.shStateGivenAway,
    };

/// One colour per state, used for the table picture, the legend and the chips.
Color placeStateColor(PlaceState s, ColorScheme c) => switch (s) {
      PlaceState.notSent => c.outline,
      PlaceState.sent => E360Colors.gold,
      PlaceState.opened => c.primary,
      PlaceState.arrived => E360Colors.success,
      PlaceState.givenAway => c.onSurfaceVariant.withValues(alpha: 0.4),
    };

/// Plain words for a refusal code of the places routes (also the `releaseBlock` of a place).
String? placeReasonText(L10n t, String? code) => switch ((code ?? '').toUpperCase()) {
      'INVALID_PHONE' => t.shErrInvalidPhone,
      'OWN_NUMBER' => t.shErrOwnNumber,
      'DUPLICATE_PLACE' => t.shErrDuplicate,
      'PLACE_NOT_FOUND' => t.shErrNotFound,
      'PLACE_NOT_SENDABLE' => t.shErrNotSendable,
      'PLACE_CHANGED' => t.shErrChanged,
      'EVENT_ENDED' => t.shErrEnded,
      'ALREADY_CHECKED_IN' => t.shErrCheckedIn,
      'HOSTED_PLACE' => t.shErrHosted,
      'GUEST_TICKET' => t.shErrGuestTicket,
      'TRANSFERS_OFF' => t.shErrTransfersOff,
      'TRANSFER_CUTOFF' => t.shErrCutoff,
      'TRANSFER_LIMIT' => t.shErrTransferLimit,
      'SAME_GUEST' => t.shErrSame,
      'DAILY_PLACES_LIMIT' => t.shErrPlacesLimit,
      'DAILY_TEXTS_LIMIT' => t.shErrTextsLimit,
      _ => null,
    };

/// What to tell the host when a places call failed: the app's words for the server's reason, never its English message.
String placeErrorText(L10n t, Object error) {
  if (error is! ApiException) return t.loadError;
  final known = placeReasonText(t, error.reasonCode);
  if (known != null) return known;
  if (error.isRateLimited) return t.shErrTooQuick;
  if (error.isNetwork) return t.loadError;
  return t.shErrFailed;
}
