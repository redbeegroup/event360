import 'package:event360_core/event360_core.dart';

import '../l10n/app_localizations.dart';

/// The reason code of a failed call, from an [ApiException] or a [SeatsChanged].
String? reasonCodeOf(Object error) => switch (error) {
      ApiException(:final reasonCode) => reasonCode,
      SeatsChanged(:final reasonCode) => reasonCode,
      _ => null,
    };

/// Plain text for a failed call, for load errors and action errors alike. Never the server's English `message`.
/// 401, 403 and 404 say what happened; a known `reasonCode` has its own sentence; connection problems and anything
/// else read as the connection text.
String errorText(L10n t, Object error) {
  if (error is ApiException) {
    if (error.status == 401) return t.sessionEnded;
    if (error.status == 403) return t.noAccess;
    if (error.status == 404 && reasonCodeText(t, error.reasonCode) == null) return t.notAvailable;
  }
  final reason = reasonCodeText(t, reasonCodeOf(error));
  if (reason != null) return reason;
  // Only a failure with no answer from the server reads as a connection problem
  return isNetworkError(error) ? t.loadError : t.somethingWentWrong;
}

/// No answer from the server at all (no connection, timeout).
bool isNetworkError(Object error) => error is ApiException && error.isNetwork;

/// The sentence for a machine code from the API, or null when the code is not known (or absent).
String? reasonCodeText(L10n t, String? code) => switch (code) {
      'SEATS_NOT_AVAILABLE' => t.reasonSeatsNotAvailable,
      'SEATS_NOT_HELD' || 'SEATS_MUST_BE_HELD_FIRST' => t.reasonSeatsNotHeld,
      'NO_SEAT_MAP' => t.reasonNoSeatMap,
      'EVENT_ENDED' => t.reasonEventEnded,
      'GUEST_ALREADY_CHECKED_IN' => t.reasonGuestAlreadyCheckedIn,
      'ALREADY_CHECKED_IN' => t.reasonAlreadyCheckedIn,
      'WHOLE_TABLE' => t.reasonWholeTable,
      'TABLE_IN_USE' => t.reasonTableInUse,
      'FEE_CHANGED' => t.reasonFeeChanged,
      'FEE_NOT_PREVIEWED' => t.reasonFeeNotPreviewed,
      'DIRECT_SALE_CHANGED' => t.reasonDirectChanged,
      'DIRECT_SALE_NOT_FOUND' => t.reasonDirectNotFound,
      'UNKNOWN_SEAT' => t.reasonUnknownSeat,
      'EVENT_STARTED' => t.reasonEventStarted,
      'DIRECT_SALE_CANCELLED' => t.reasonDirectCancelled,
      'SEAT_HAS_NO_TYPE' => t.reasonSeatHasNoType,
      'GUEST_ALREADY_REVOKED' => t.reasonGuestAlreadyRevoked,
      'GUEST_TICKET_NOT_FOUND' => t.reasonGuestTicketNotFound,
      'NOT_CHECKED_IN' => t.reasonNotCheckedIn,
      'PROMO_CODE_EXISTS' => t.promoCodeExists,
      'PROMO_PERCENT_RANGE' => t.promoPercentRange,
      'PROMO_DATES_ORDER' => t.promoDatesOrder,
      'ANNOUNCE_NOT_PUBLISHED' => t.announceNotPublished,
      'ANNOUNCE_DAILY_LIMIT' => t.announceDailyLimit,
      _ => null,
    };

/// A load error that retrying cannot fix: no access, or the thing is gone.
bool isFinalError(Object? error) => error is ApiException && (error.status == 403 || error.status == 404);

/// Plain text for a failed community call. A 404 means the person or post is gone (the caller refreshes its list); `VIEW_LIMIT` is
/// today's cap on opening people; a 429 without a code is the per-minute limit; community off or closed have their own sentences.
/// Anything else reads as in [errorText]. Never the server's English text.
String communityErrorText(L10n t, Object error) {
  if (error is ApiException) {
    final code = error.reasonCode;
    if (code == 'COMMUNITY_OFF') return t.reasonCommunityOff;
    if (code == 'COMMUNITY_CLOSED') return t.reasonCommunityClosed;
    if (error.status == 429) return code == 'VIEW_LIMIT' ? t.reasonViewLimit : t.tooManyRequests;
    if (error.status == 404) return t.communityGone;
  }
  return errorText(t, error);
}

/// The person or post is gone (404): the list it came from is fetched again.
bool isCommunityGone(Object? error) => error is ApiException && error.status == 404 && error.reasonCode != 'COMMUNITY_OFF';

/// Whether asking again can help: no answer, a server fault, or the per-minute limit. Not for today's view limit, a closed or switched-off
/// community, or anything that is gone or not allowed.
bool communityRetryable(Object? error) =>
    error is ApiException && (error.isNetwork || (error.status ?? 0) >= 500 || (error.status == 429 && error.reasonCode != 'VIEW_LIMIT'));
