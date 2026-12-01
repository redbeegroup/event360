/// Offline copy of the events a buyer holds tickets for (guide screens read it when the network is down).
library;

import 'dart:convert';

import 'models.dart';

/// The slice of key-value storage the cache needs; the app adapts SharedPreferences to it.
abstract class KeyValueStore {
  String? getString(String key);
  Future<void> setString(String key, String value);
  Future<void> remove(String key);
  Iterable<String> keys();
}

class SavedEvent {
  const SavedEvent({required this.event, required this.announcements, required this.savedAt, this.infoCards = const [], this.companies = const []});
  final Map<String, dynamic> event;
  final List<EventAnnouncement> announcements;
  final DateTime savedAt;

  /// The holder-only info cards (Wi-Fi, phones) fetched with the event; empty for copies saved before the conference guide.
  final List<InfoCard> infoCards;

  /// The event's companies. They are the only community data kept on the phone: people and posts are never saved.
  final List<EventCompany> companies;
}

class EventCache {
  EventCache(this.store, {DateTime Function()? now}) : _now = now ?? (() => DateTime.now().toUtc());
  final KeyValueStore store;
  final DateTime Function() _now;

  static const prefix = 'event_cache_v1_';
  static const maxEvents = 10;

  /// The only top-level keys of an event that are saved: those `EventSummary.fromJson` reads. Anything else the server
  /// sends (and so anything that could carry people or posts) never reaches the disk.
  static const _eventKeys = {
    'id', 'slug', 'status', 'title', 'titleMy', 'summary', 'summaryMy', 'description', 'descriptionMy', 'coverImageUrl', 'format',
    'isFree', 'minPriceMmk', 'startsAt', 'endsAt', 'category', 'venue', 'organization', 'ticketTypes', 'soldOut', 'seating', 'ageMin',
    'dressCode', 'dressCodeMy', 'languages', 'languagesMy', 'parking', 'parkingMy', 'accessibility', 'accessibilityMy', 'whatToBring',
    'whatToBringMy', 'terms', 'termsMy', 'refundPolicy', 'refundPolicyMy', 'sessions', 'performers', 'media', 'faqs', 'groupDiscounts',
    'conferenceGuide', 'groups', 'dayNotes', 'infoCards', 'community', 'attendeeListMode', 'needsLeads', 'companiesPublic',
  };

  SavedEvent? read(String eventId) => _parse(store.getString('$prefix$eventId'));

  Future<void> write(String eventId, Map<String, dynamic> event, List<EventAnnouncement> announcements,
          {List<InfoCard> infoCards = const [], List<EventCompany> companies = const []}) =>
      store.setString(
        '$prefix$eventId',
        jsonEncode({
          'savedAt': _now().toUtc().toIso8601String(),
          // The event's companies are the ones passed in, so what is saved is exactly what the typed model re-serialises.
          'event': {
            for (final e in event.entries) if (_eventKeys.contains(e.key)) e.key: e.value,
            if (companies.isNotEmpty) 'companies': companies.map((c) => c.toJson()).toList(),
          },
          'announcements': announcements.map((a) => a.toJson()).toList(),
          'infoCards': infoCards.map((c) => c.toJson()).toList(),
          'companies': companies.map((c) => c.toJson()).toList(),
        }),
      );

  /// Sign-out: forget every cached event (other keys are left alone).
  Future<void> clearAll() async {
    for (final k in _cacheKeys()) {
      await store.remove(k);
    }
  }

  /// An entry whose event JSON has no parsable `endsAt` is never treated as ended: it is kept if it is in the keep set (and within the cap).
  /// Keeps only events in [keepEventIds] that ended at most 7 days ago (and unreadable entries go), at most [maxEvents], newest save first.
  Future<void> prune({required Set<String> keepEventIds}) async {
    final now = _now().toUtc();
    final kept = <String, DateTime>{};
    for (final k in _cacheKeys()) {
      final id = k.substring(prefix.length);
      final saved = _parse(store.getString(k));
      final ends = saved == null ? null : DateTime.tryParse('${saved.event['endsAt']}');
      final stale = ends != null && now.isAfter(ends.toUtc().add(const Duration(days: 7)));
      if (saved == null || !keepEventIds.contains(id) || stale) {
        await store.remove(k);
      } else {
        kept[k] = saved.savedAt;
      }
    }
    if (kept.length > maxEvents) {
      // Equal save times fall back to the key so the result is deterministic.
      final oldestFirst = kept.keys.toList()
        ..sort((a, b) {
          final c = kept[a]!.compareTo(kept[b]!);
          return c != 0 ? c : a.compareTo(b);
        });
      for (final k in oldestFirst.take(kept.length - maxEvents)) {
        await store.remove(k);
      }
    }
  }

  List<String> _cacheKeys() => store.keys().where((k) => k.startsWith(prefix)).toList();

  SavedEvent? _parse(String? raw) {
    if (raw == null) return null;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      // The holder's cards are parsed on their own: one malformed card must not make the whole saved event unreadable.
      var cards = const <InfoCard>[];
      try {
        cards = ((j['infoCards'] as List?) ?? const []).map((c) => InfoCard.fromJson(c as Map<String, dynamic>)).toList();
      } catch (_) {}
      var companies = const <EventCompany>[];
      try {
        companies = ((j['companies'] as List?) ?? const []).map((c) => EventCompany.fromJson(c as Map<String, dynamic>)).toList();
      } catch (_) {}
      return SavedEvent(
        event: j['event'] as Map<String, dynamic>,
        announcements: ((j['announcements'] as List?) ?? const []).map((a) => EventAnnouncement.fromJson(a as Map<String, dynamic>)).toList(),
        savedAt: DateTime.parse(j['savedAt'] as String).toUtc(),
        infoCards: cards,
        companies: companies,
      );
    } catch (_) {
      return null;
    }
  }
}
