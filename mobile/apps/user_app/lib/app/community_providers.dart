import 'dart:typed_data';

import 'package:event360_core/event360_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'guide_providers.dart';
import 'providers.dart';

// Everything here is other people's data (or the signed-in person's own profile). It lives in memory only: nothing below
// writes to SharedPreferences, a file or an image cache, and every provider is tied to the signed-in user, so when the user
// signs out or someone else signs in what the previous user could see is gone.

/// The id of the signed-in user (null when signed out). Community providers watch it, so a change of user drops their data.
final communityUserProvider = Provider<String?>((ref) => ref.watch(sessionProvider.select((s) => s.value?.id)));

String _requireUser(Ref ref) {
  final id = ref.watch(communityUserProvider);
  if (id == null || id.isEmpty) throw ApiException(401, 'Sign in first');
  return id;
}

/// Whether the event lists its attendees by default and says so: the notice must be on screen for it to count as told.
bool listedByDefault(EventSummary? e) => e != null && e.community && e.attendeeListMode == 'DEFAULT_LISTED';

/// The signed-in holder's state in an event's community (listing, counts). Live; never saved.
final communityStateProvider = FutureProvider.autoDispose.family<CommunityState, String>((ref, eventId) {
  _requireUser(ref);
  return ref.watch(apiProvider).community(eventId);
});

/// The signed-in person's own profile.
final myProfileProvider = FutureProvider.autoDispose<MyProfile>((ref) {
  _requireUser(ref);
  return ref.watch(apiProvider).myProfile();
});

/// Another attendee's page (what they chose to show, with their contact details).
final personProvider = FutureProvider.autoDispose.family<CommunityPerson, ({String eventId, String userId})>((ref, k) {
  _requireUser(ref);
  return ref.watch(apiProvider).communityPerson(k.eventId, k.userId);
});

/// One loaded page or more of the attendee list for a search text.
class PeopleState {
  const PeopleState({this.items = const [], this.next, this.moreFailed = false});
  final List<CommunityPerson> items;
  final String? next;
  final bool moreFailed;
}

typedef PeopleKey = ({String eventId, String q});

class PeopleNotifier extends AsyncNotifier<PeopleState> {
  PeopleNotifier(this.key);
  final PeopleKey key;
  bool _loadingMore = false;

  @override
  Future<PeopleState> build() async {
    _requireUser(ref);
    final page = await ref.read(apiProvider).communityPeople(key.eventId, q: key.q.isEmpty ? null : key.q);
    return PeopleState(items: page.items, next: page.nextCursor);
  }

  /// Appends the next page. A failure keeps what is shown and offers the button again.
  Future<void> loadMore() async {
    final cur = state.value;
    if (cur == null || cur.next == null || _loadingMore) return;
    _loadingMore = true;
    try {
      final page = await ref.read(apiProvider).communityPeople(key.eventId, q: key.q.isEmpty ? null : key.q, cursor: cur.next);
      if (!ref.mounted) return;
      state = AsyncData(PeopleState(items: [...cur.items, ...page.items], next: page.nextCursor));
    } on ApiException {
      if (ref.mounted) state = AsyncData(PeopleState(items: cur.items, next: cur.next, moreFailed: true));
    } finally {
      _loadingMore = false;
    }
  }
}

final peopleProvider = AsyncNotifierProvider.autoDispose.family<PeopleNotifier, PeopleState, PeopleKey>(PeopleNotifier.new);

/// Private photos as bytes, in memory only (never an image cache, never a file). Keyed by the path the API gave
/// (`.../photo?v=<version>`, so a new photo is a new key). Emptied whenever the signed-in user changes or signs out.
class PrivatePhotoCache extends Notifier<Map<String, Uint8List>> {
  static const maxPhotos = 150;
  final _loading = <String>{};
  final _failed = <String>{};
  int _epoch = 0;

  @override
  Map<String, Uint8List> build() {
    ref.listen<String?>(communityUserProvider, (prev, next) {
      if (prev != next) clear();
    });
    return const {};
  }

  /// Forgets every photo (and what was loading), now.
  void clear() {
    _epoch++;
    _loading.clear();
    _failed.clear();
    state = const {};
  }

  bool failed(String path) => _failed.contains(path);

  /// Loads [path] unless it is loaded, loading or failed. A result for a user who has left meanwhile is thrown away.
  Future<void> load(String path) async {
    if (state.containsKey(path) || _loading.contains(path) || _failed.contains(path)) return;
    if (ref.read(communityUserProvider) == null) return;
    final epoch = _epoch;
    _loading.add(path);
    try {
      final bytes = await ref.read(apiProvider).privatePhoto(path);
      if (epoch != _epoch || !ref.mounted) return;
      final next = {...state, path: bytes};
      while (next.length > maxPhotos) {
        next.remove(next.keys.first);
      }
      state = next;
    } catch (_) {
      if (epoch == _epoch) _failed.add(path);
    } finally {
      if (epoch == _epoch) _loading.remove(path);
    }
  }
}

final privatePhotoProvider = NotifierProvider<PrivatePhotoCache, Map<String, Uint8List>>(PrivatePhotoCache.new);

/// Joins (true) or hides (false) the signed-in person on an event's attendee list, and refreshes everything that shows it.
Future<CommunityState> setListedAndRefresh(WidgetRef ref, String eventId, bool listed) async {
  final api = ref.read(apiProvider);
  final s = await api.setListed(eventId, listed);
  ref.invalidate(communityStateProvider); // whole families: the screens may know the event by its id or its slug
  ref.invalidate(peopleProvider);
  ref.invalidate(guideProvider);
  ref.invalidate(myListingsProvider);
  return s;
}

/// Where the signed-in person is listed (for My profile): events they hold a usable ticket for that still count, with community on.
class MyListing {
  const MyListing({required this.eventId, required this.title, required this.byDefault});
  final String eventId;
  final LocalizedText title;
  final bool byDefault;
}

final myListingsProvider = FutureProvider.autoDispose<List<MyListing>>((ref) async {
  final user = ref.watch(communityUserProvider);
  if (user == null) return const [];
  final tickets = await ref.watch(myTicketsProvider.future);
  final now = ref.read(nowProvider)();
  final seen = <String>{};
  final events = <MyTicket>[];
  for (final t in tickets) {
    if (t.status != 'VALID' && t.status != 'CHECKED_IN') continue;
    if (t.eventStatus == 'CANCELLED' || t.endsAt.add(const Duration(days: 7)).isBefore(now)) continue;
    if (seen.add(t.eventId)) events.add(t);
  }
  events.sort((a, b) => a.startsAt.compareTo(b.startsAt));
  final out = <MyListing>[];
  for (final t in events.take(8)) {
    try {
      final e = await ref.read(eventProvider(t.eventId).future);
      if (!e.community) continue;
      final s = await ref.read(apiProvider).community(t.eventId);
      if (s.listingState == 'LISTED') out.add(MyListing(eventId: t.eventId, title: LocalizedText(e.title, e.titleMy), byDefault: s.listingSource == 'DEFAULT'));
    } on ApiException {
      // That event cannot be read now (offline, ticket gone): it is left out.
    }
  }
  return out;
});
