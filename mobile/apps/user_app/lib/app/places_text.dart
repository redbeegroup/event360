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

/// The phone numbers in pasted text: separated by new lines, commas or semicolons, or by spaces when every piece is a whole number
/// (a number written with spaces, "09 711 111 111", stays one number). Myanmar digits become Latin; spaces, dashes and brackets are
/// dropped; the 09… / +959… / 959… shapes are kept as typed. Pieces without a digit are left out.
List<String> parsePhoneList(String pasted) {
  final out = <String>[];
  for (final chunk in pasted.split(RegExp(r'[\n\r,;၊]+'))) {
    final text = latinDigits(chunk).trim();
    if (text.isEmpty) continue;
    final words = text.split(RegExp(r'\s+'));
    if (words.length > 1 && words.every((w) => _phoneShape.hasMatch(_compact(w)))) {
      out.addAll(words.map(_compact));
    } else {
      final one = _compact(text);
      if (RegExp(r'\d').hasMatch(one)) out.add(one);
    }
  }
  return out;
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
  if (error.isRateLimited) return t.communityTooMany;
  if (error.isNetwork) return t.loadError;
  return t.shErrFailed;
}
