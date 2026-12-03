import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import 'format.dart';

/// Where the app can be got, as in the event share text.
const _webBase = String.fromEnvironment('WEB_APP_URL', defaultValue: 'https://app.dev.event360.app');

/// A typed guest name that holds a phone number: a run of 7 or more digits (Latin or Myanmar), with spaces or dashes between them. The
/// server refuses such names (`NAME_LOOKS_LIKE_PHONE`); checking first saves the trip and shows the error under the name.
bool nameLooksLikePhone(String name) => RegExp(r'\d(?:[\s\-]*\d){6,}').hasMatch(latinDigits(name));

/// A guest name is at most this long.
const maxGuestNameLength = 60;

/// Whether a host's name is only a masked number ("•••• 1234") because the host has no profile name: "From your host's places" then.
bool hostNameIsMasked(String name) => name.contains('•') || name.contains('*') || RegExp(r'^[\d\s+\-()]+$').hasMatch(latinDigits(name).trim());

/// Places in the order they are shown: by table, then place number, with numbers counting by value (table 2 before table 10).
int comparePlaces(PlaceItem a, PlaceItem b) {
  final c = naturalCompare(a.tableKey ?? '', b.tableKey ?? '');
  return c != 0 ? c : (a.place ?? 1 << 20).compareTo(b.place ?? 1 << 20);
}

/// Whether [phone] is the signed-in person's own number ([mine] is their number from the session; 09…, 959… and +959… are the same).
bool isOwnNumber(String? mine, String phone) {
  final core = myanmarPhoneCore(phone);
  return mine != null && mine.isNotEmpty && core != null && myanmarPhoneCore(mine) == core;
}

/// The host has already kept or used a place of their own at this event: their checked-in place (it has no guest), or a place they hold
/// that cannot be sent.
bool hostKeepsAPlace(PlacesView v) => v.places.any((p) => (p.state == PlaceState.arrived && p.phone == null) || (p.state == PlaceState.notSent && !p.canSend));

/// Sending the [picked] places would send every place the host still holds for the event (and they kept none): no ticket left for them.
bool sendsAllPlaces(PlacesView v, Set<String> picked) {
  final held = v.places.where((p) => p.state == PlaceState.notSent).toList();
  return picked.isNotEmpty && !hostKeepsAPlace(v) && held.isNotEmpty && held.every((p) => picked.contains(p.ticketId));
}

/// How many of the [selected] places can still get a text (each has texts left, and today's texts are not used up).
int textablePlaces(PlacesView v, Iterable<PlaceItem> selected) {
  if (v.textsPerPlace <= 0 || v.textsLeftToday <= 0) return 0;
  final n = selected.where((p) => p.textsLeft > 0).length;
  return n < v.textsLeftToday ? n : v.textsLeftToday;
}

/// One pasted guest: the number and, when the line had a name next to it ("Ko Aung 09 7812 3456"), the name.
typedef PastedGuest = ({String phone, String? name});

/// The guests in pasted text. Lines end at new lines, commas, semicolons, the Myanmar comma and full stop, or a full stop at the end of a
/// number. A line of numbers separated by spaces is split when every piece is a whole number (a number written with spaces,
/// "09 711 111 111", stays one). A line with a name and a number gives both. Myanmar digits become Latin; spaces, dashes and brackets are
/// dropped from the number; pieces without a digit are left out.
List<PastedGuest> parsePastedGuests(String pasted) {
  final out = <PastedGuest>[];
  for (final line in pasted.split(RegExp(r'[\n\r]+'))) {
    _parseLine(line, out);
  }
  return out;
}

void _parseLine(String line, List<PastedGuest> out) {
  // A name on its own after a comma ("09790001302, Ma Hla") belongs to the number before it on the same line.
  var nameable = -1;
  for (final chunk in line.split(RegExp(r'[,;၊။]+|\.(?=\s|$)'))) {
    final text = latinDigits(chunk).trim();
    if (text.isEmpty) continue;
    if (nameable >= 0 && !RegExp(r'\d').hasMatch(text) && RegExp(r'[^\s\-()+.]').hasMatch(text)) {
      out[nameable] = (phone: out[nameable].phone, name: text.replaceAll(RegExp(r'\s+'), ' '));
      nameable = -1;
      continue;
    }
    nameable = -1;
    final hasLetters = RegExp(r'[^\d\s\-()+.]').hasMatch(text);
    if (!hasLetters) {
      final before = out.length;
      final words = text.split(RegExp(r'\s+'));
      if (words.length > 1 && words.every(isValidMyanmarPhone)) {
        out.addAll(words.map((w) => (phone: compactPhone(w), name: null)));
      } else {
        final one = compactPhone(text);
        if (RegExp(r'\d').hasMatch(one)) out.add((phone: one, name: null));
      }
      nameable = out.length > before ? out.length - 1 : -1;
      continue;
    }
    final run = RegExp(r'\+?\d[\d\s\-()]*\d').firstMatch(text);
    if (run == null) continue;
    final name = text.replaceRange(run.start, run.end, ' ').replaceAll(RegExp(r'^[\s:\-]+|[\s:\-]+$'), '').replaceAll(RegExp(r'\s+'), ' ');
    out.add((phone: compactPhone(run[0]!), name: name.isEmpty ? null : name));
  }
}

/// The ready-made message a host shares through their own apps: the event and where to get the app. One text that is true for every
/// guest (it says nothing about how many places went or which number was used).
String placesMessage(L10n t, PlacesView v, String lang) => t.shMessage(pickLang(lang, v.eventTitle, v.eventTitleMy), '$_webBase/#/tickets');

String placeStateText(L10n t, PlaceState s) => switch (s) {
      PlaceState.notSent => t.shStateNotSent,
      PlaceState.sent => t.shStateSent,
      PlaceState.opened => t.shStateOpened,
      PlaceState.arrived => t.shStateArrived,
      PlaceState.givenAway => t.shStateGivenAway,
    };

/// One colour per state, used for the table picture, the legend and the chips. Five clearly different hues from the app's palette, each at
/// least 3:1 against the page (checked in a test): slate, amber, green, navy and red.
Color placeStateColor(PlaceState s, ColorScheme c) {
  final dark = c.brightness == Brightness.dark;
  return switch (s) {
    PlaceState.notSent => dark ? E360DarkColors.muted : E360Colors.muted,
    PlaceState.sent => dark ? E360DarkColors.amberInk : E360Colors.amberInk,
    PlaceState.opened => dark ? E360DarkColors.success : E360Colors.success,
    PlaceState.arrived => dark ? E360DarkColors.navy : E360Colors.night,
    PlaceState.givenAway => dark ? E360DarkColors.danger : E360Colors.danger,
  };
}

/// A place at a table that is not the host's (the table is sold by the seat): neutral, and not one of the states in the legend.
Color placeNotYoursColor(ColorScheme c) => c.surfaceContainerHighest.withValues(alpha: 0.6);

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
      'NAME_LOOKS_LIKE_PHONE' => t.shErrNameLooksPhone,
      'DAILY_PLACES_LIMIT' => t.shErrPlacesLimit,
      'DAILY_TEXTS_LIMIT' => t.shErrTextsLimit,
      'PLACE_CHANGES_CLOSED' => t.tcErrChangesClosed,
      _ => null,
    };

/// What to tell the host when a places action (send, take back, give away, change name) failed: the app's words for the server's reason,
/// never its English message. No connection or an unreadable answer says the action failed ("Couldn't send"), never "Couldn't load".
String placeErrorText(L10n t, Object error, {bool sending = false}) {
  final failed = sending ? t.shErrSendFailed : t.shErrActionFailed;
  if (error is! ApiException) return failed;
  final known = placeReasonText(t, error.reasonCode);
  if (known != null) return known;
  if (error.isRateLimited) return t.shErrTooQuick;
  if (error.isNetwork) return failed;
  if (error.status == 400) return t.shErrCheckDetails;
  return t.shErrFailed;
}

/// "Changes close Thu, 10 Dec · 2:30 PM": when the organizer closes taking back and sending to someone else, in Myanmar time.
String changesCloseText(L10n t, DateTime at, String lang) => t.tcChangesClose('${formatDay(at, lang)} · ${formatTime(at, lang)}');
