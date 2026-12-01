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
  if (e.isRateLimited) return (problem: PostProblem.generic, message: t.postRateLimit);
  if (e.status == 400) return (problem: PostProblem.generic, message: t.postBodyBad);
  return (problem: PostProblem.generic, message: t.communityTryAgain);
}
