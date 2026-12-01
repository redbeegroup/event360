import 'package:event360_core/event360_core.dart';

import '../l10n/app_localizations.dart';

/// Our own words for a server refusal of a profile save. The server's text is English and only for people to read in logs, so known
/// refusals are recognised and shown in the app language; anything else gets a generic localized message. [nameFieldError] is the
/// message for the name field when the refusal is about the name, else null.
({String? nameFieldError, String general}) saveRefusal(L10n t, ApiException e) {
  final m = e.message.toLowerCase();
  final code = (e.reasonCode ?? '').toUpperCase();
  String? name;
  if (code == 'NAME_TOO_LONG' || m.contains('at most 60')) {
    name = t.profileNameLong;
  } else if (code == 'NAME_PHONE' || m.contains('phone number')) {
    name = t.profileNamePhone;
  } else if (m.contains('not allowed')) {
    name = t.profileNameChars;
  } else if (code == 'NAME_REQUIRED' || m.contains('name is required') || m.contains('name cannot be cleared')) {
    name = t.profileNameRequired;
  }
  return (nameFieldError: name, general: name ?? t.profileSaveRejected);
}

/// The one wording of a 429 for every community action. `POST_LIMIT_DAY` and `VIEW_LIMIT` are the server's daily limits; any other 429 (the
/// per-minute limits carry no code) is "too many requests". Null for anything that is not a 429: that is a connection problem or another refusal.
String? rateLimitText(L10n t, Object? e) {
  if (e is! ApiException || !e.isRateLimited) return null;
  return switch ((e.reasonCode ?? '').toUpperCase()) {
    'POST_LIMIT_DAY' => t.communityPostLimitDay,
    'VIEW_LIMIT' => t.communityViewLimit,
    _ => t.communityTooMany,
  };
}

/// The server said this viewer has opened too many people's pages today: nothing to retry until tomorrow.
bool isViewLimit(Object? e) => e is ApiException && e.isRateLimited && (e.reasonCode ?? '').toUpperCase() == 'VIEW_LIMIT';

/// "That didn't work. Check your connection" for an action that failed, unless the failure was a 429, which says what it was.
String actionFailedText(L10n t, Object? e) => rateLimitText(t, e) ?? t.communityTryAgain;

/// What went wrong with a post, so the sheet and the screen can do more than show a message.
enum PostProblem { generic, joinFirst, limit, closed, off }

/// The most open posts one person may have in an event (the server's limit).
const maxOpenPosts = 5;

/// The longest post, in code points.
const maxPostLength = 280;

/// Our own words for a server refusal of a post. The server's text is English and never shown; its reason code (or the status) says what happened.
({PostProblem problem, String message}) postRefusal(L10n t, ApiException e) {
  final code = (e.reasonCode ?? '').toUpperCase();
  if (code == 'JOIN_FIRST' || code == 'NAME_REQUIRED') return (problem: PostProblem.joinFirst, message: t.postJoinFirst);
  if (code == 'POST_LIMIT') return (problem: PostProblem.limit, message: t.postLimit);
  if (code == 'NEEDS_LEADS_OFF') return (problem: PostProblem.off, message: t.needsOff);
  if (code == 'POSTING_CLOSED' || code == 'COMMUNITY_CLOSED' || e.isGone) return (problem: PostProblem.closed, message: t.needsClosed);
  if (e.isRateLimited) {
    // The daily limits have their own words; the per-minute limit (no code) is the "too fast" line, which only posting can hit.
    final daily = code == 'POST_LIMIT_DAY' || code == 'VIEW_LIMIT';
    return (problem: PostProblem.generic, message: daily ? rateLimitText(t, e)! : t.postRateLimit);
  }
  if (e.status == 400) return (problem: PostProblem.generic, message: t.postBodyBad);
  return (problem: PostProblem.generic, message: t.communityTryAgain);
}
