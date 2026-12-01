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
