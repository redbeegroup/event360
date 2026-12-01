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

/// The signed-in user, once the session is known (a cold start with the early ticket copy waits for it instead of leaving). Signed out is a 401.
Future<String> _user(Ref ref) async {
  final me = await ref.watch(sessionProvider.future);
  if (me == null || me.id.isEmpty) throw ApiException(401, 'Sign in first');
  return me.id;
}

/// Starts in the app shell: when the signed-in user changes (or signs out) everything of the previous user's community goes: photos,
/// lists, needs-and-leads posts, person pages, listing states, and the guide's copy of the community state.
final communityGuardProvider = Provider<void>((ref) {
  ref.listen<String?>(communityUserProvider, (prev, next) {
    if (prev == next) return;
    // Not in the middle of a build: the session may change while widgets are being built.
    Future.microtask(() {
      if (!ref.mounted) return;
      ref.read(privatePhotoProvider.notifier).clear();
      if (prev == null) return; // the first answer of the session check: nothing of anybody yet
      ref.invalidate(communityStateProvider);
      ref.invalidate(peopleProvider);
      ref.invalidate(postsProvider);
      ref.invalidate(personProvider);
      ref.invalidate(myListingsProvider);
      ref.invalidate(guideProvider);
    });
  });
});

/// Whether the event lists its attendees by default and says so: the notice must be on screen for it to count as told.
bool listedByDefault(EventSummary? e) => e != null && e.community && e.attendeeListMode == 'DEFAULT_LISTED';

/// The signed-in holder's state in an event's community (listing, counts). Live; never saved.
final communityStateProvider = FutureProvider.autoDispose.family<CommunityState, String>((ref, eventId) async {
  await _user(ref);
  return ref.watch(apiProvider).community(eventId);
});

/// The signed-in person's own profile.
final myProfileProvider = FutureProvider.autoDispose<MyProfile>((ref) async {
  await _user(ref);
  return ref.watch(apiProvider).myProfile();
});

/// Another attendee's page (what they chose to show, with their contact details).
final personProvider = FutureProvider.autoDispose.family<CommunityPerson, ({String eventId, String userId})>((ref, k) async {
  await _user(ref);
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

/// How many empty pages in a row are followed before "Show more" takes over.
const followedEmptyPages = 4;

/// Follows a cursor-paged list from [cursor], adding to [have]. A page may come back empty while there is more (the server only looks at so
/// much per page): paging follows the cursor alone, and an empty page with a cursor is followed by the next one at once, up to
/// [followedEmptyPages] in a row. Anything found ends the run. Shared by the attendee list and the posts.
Future<({List<T> items, String? next})> followCursor<T>(Future<CommunityPage<T>> Function(String? cursor) fetch, List<T> have, String? cursor) async {
  final items = [...have];
  var next = cursor;
  var empty = 0;
  do {
    final page = await fetch(next);
    items.addAll(page.items);
    next = page.nextCursor;
    empty = page.items.isEmpty ? empty + 1 : followedEmptyPages; // anything found ends the run
  } while (next != null && empty < followedEmptyPages);
  return (items: items, next: next);
}

class PeopleNotifier extends AsyncNotifier<PeopleState> {
  PeopleNotifier(this.key);
  final PeopleKey key;
  bool _loadingMore = false;

  /// See [followCursor].
  static const maxEmptyPages = followedEmptyPages;

  Future<({List<CommunityPerson> items, String? next})> _pages(List<CommunityPerson> have, String? cursor) {
    final q = key.q.isEmpty ? null : key.q;
    return followCursor<CommunityPerson>((c) => ref.read(apiProvider).communityPeople(key.eventId, q: q, cursor: c), have, cursor);
  }

  @override
  Future<PeopleState> build() async {
    await _user(ref);
    final r = await _pages(const [], null);
    return PeopleState(items: r.items, next: r.next);
  }

  /// Appends the next page. A failure keeps what is shown and offers the button again.
  Future<void> loadMore() async {
    final cur = state.value;
    if (cur == null || cur.next == null || _loadingMore) return;
    _loadingMore = true;
    try {
      final r = await _pages(cur.items, cur.next);
      if (!ref.mounted) return;
      state = AsyncData(PeopleState(items: r.items, next: r.next));
    } on ApiException {
      if (ref.mounted) state = AsyncData(PeopleState(items: cur.items, next: cur.next, moreFailed: true));
    } finally {
      _loadingMore = false;
    }
  }
}

final peopleProvider = AsyncNotifierProvider.autoDispose.family<PeopleNotifier, PeopleState, PeopleKey>(PeopleNotifier.new);

/// Needs-and-leads posts of one kind (NEED or OFFER). Live only: held in memory, never written anywhere, and dropped when the signed-in user
/// changes ([communityGuardProvider]).
class PostsState {
  const PostsState({this.items = const [], this.next, this.moreFailed = false});
  final List<CommunityPost> items;
  final String? next;
  final bool moreFailed;
}

typedef PostsKey = ({String eventId, String kind});

CommunityPost _reported(CommunityPost p) =>
    CommunityPost(id: p.id, kind: p.kind, body: p.body, createdAt: p.createdAt, author: p.author, mine: p.mine, reportedByMe: true);

class PostsNotifier extends AsyncNotifier<PostsState> {
  PostsNotifier(this.key);
  final PostsKey key;
  bool _loadingMore = false;

  /// Posts I am deleting right now: they are not shown, whatever a refresh brings, until the call has come back.
  final _deleting = <String>{};

  Future<({List<CommunityPost> items, String? next})> _pages(List<CommunityPost> have, String? cursor) =>
      followCursor<CommunityPost>((c) => ref.read(apiProvider).communityPosts(key.eventId, key.kind, cursor: c), have, cursor);

  List<CommunityPost> _live(List<CommunityPost> items) => [for (final p in items) if (!_deleting.contains(p.id)) p];

  @override
  Future<PostsState> build() async {
    await _user(ref);
    final r = await _pages(const [], null);
    return PostsState(items: _live(r.items), next: r.next);
  }

  /// Appends the next page. A failure keeps what is shown and offers the button again.
  Future<void> loadMore() async {
    final cur = state.value;
    if (cur == null || cur.next == null || _loadingMore) return;
    _loadingMore = true;
    try {
      final r = await _pages(cur.items, cur.next);
      if (!ref.mounted) return;
      state = AsyncData(PostsState(items: _live(r.items), next: r.next));
    } on ApiException {
      if (ref.mounted) state = AsyncData(PostsState(items: cur.items, next: cur.next, moreFailed: true));
    } finally {
      _loadingMore = false;
    }
  }

  /// A post I just made, at the top (unless it is there already).
  void addFirst(CommunityPost p) {
    final cur = state.value;
    if (cur == null || cur.items.any((x) => x.id == p.id)) return;
    state = AsyncData(PostsState(items: [p, ...cur.items], next: cur.next));
  }

  /// Deletes my post: it is gone from the list at once, and put back where it was if the call fails. Returns false when it failed
  /// (or is already being deleted). A post that is already gone on the server (404) stays gone.
  Future<bool> delete(String id) async {
    final cur = state.value;
    if (cur == null || _deleting.contains(id)) return false;
    final at = cur.items.indexWhere((p) => p.id == id);
    if (at < 0) return false;
    final post = cur.items[at];
    _deleting.add(id);
    state = AsyncData(PostsState(items: [...cur.items]..removeAt(at), next: cur.next, moreFailed: cur.moreFailed));
    try {
      await ref.read(apiProvider).deletePost(key.eventId, id);
      return true;
    } on ApiException catch (e) {
      if (e.isNotFound) return true;
      if (ref.mounted) {
        final now = state.value;
        if (now != null && !now.items.any((p) => p.id == id)) {
          final i = at.clamp(0, now.items.length);
          state = AsyncData(PostsState(items: [...now.items]..insert(i, post), next: now.next, moreFailed: now.moreFailed));
        }
      }
      return false;
    } finally {
      _deleting.remove(id);
    }
  }

  /// Marks a post as reported by me.
  void markReported(String id) {
    final cur = state.value;
    if (cur == null) return;
    state = AsyncData(PostsState(items: [for (final p in cur.items) p.id == id ? _reported(p) : p], next: cur.next, moreFailed: cur.moreFailed));
  }

  /// Takes a post out of the list (it is gone on the server).
  void remove(String id) {
    final cur = state.value;
    if (cur == null) return;
    state = AsyncData(PostsState(items: [for (final p in cur.items) if (p.id != id) p], next: cur.next, moreFailed: cur.moreFailed));
  }
}

final postsProvider = AsyncNotifierProvider.autoDispose.family<PostsNotifier, PostsState, PostsKey>(PostsNotifier.new);

/// The counts in the guide and my open-post count are asked for again (after a post or a delete).
void refreshCommunityCounts(WidgetRef ref) {
  ref.invalidate(communityStateProvider);
  ref.invalidate(guideProvider);
}

/// Private photos as bytes, in memory only (never an image cache, never a file). Keyed by the path the API gave
/// (`.../photo?v=<version>`, so a new photo is a new key). At most [maxBytes] in all (the oldest go first). Emptied whenever the
/// signed-in user changes or signs out.
class PrivatePhotoCache extends Notifier<Map<String, Uint8List>> {
  static const maxBytes = 24 * 1024 * 1024;
  static const retryAfter = Duration(seconds: 6);
  final _loading = <String>{};
  final _failed = <String, DateTime>{};
  int _epoch = 0;

  @override
  Map<String, Uint8List> build() {
    ref.listen<String?>(communityUserProvider, (prev, next) {
      if (prev != next) Future.microtask(() => ref.mounted ? clear() : null);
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

  bool failed(String path) => _failed.containsKey(path);

  /// Loads [path] unless it is loaded or loading; a failed one is tried again after [retryAfter]. True when it is (now) in memory.
  /// A result for a user who has left meanwhile is thrown away.
  Future<bool> load(String path) async {
    if (state.containsKey(path)) return true;
    if (_loading.contains(path)) return false;
    final at = _failed[path];
    if (at != null && ref.read(nowProvider)().difference(at) < retryAfter) return false;
    if (ref.read(communityUserProvider) == null) return false;
    final epoch = _epoch;
    _loading.add(path);
    try {
      final bytes = await ref.read(apiProvider).privatePhoto(path);
      if (epoch != _epoch || !ref.mounted) return false;
      _failed.remove(path);
      final next = {...state, path: bytes};
      var total = next.values.fold<int>(0, (n, b) => n + b.length);
      while (total > maxBytes && next.length > 1) {
        total -= next.remove(next.keys.first)!.length;
      }
      state = next;
      return true;
    } catch (_) {
      if (epoch == _epoch) _failed[path] = ref.read(nowProvider)();
      return false;
    } finally {
      if (epoch == _epoch) _loading.remove(path);
    }
  }

  /// Pull to refresh: photos that failed are asked for again now.
  void retryFailed() {
    final paths = _failed.keys.toList();
    _failed.clear();
    for (final p in paths) {
      load(p);
    }
  }
}

final privatePhotoProvider = NotifierProvider<PrivatePhotoCache, Map<String, Uint8List>>(PrivatePhotoCache.new);

/// Everything that shows the signed-in person's place on an event's list, asked again (in the background).
void refreshCommunity(WidgetRef ref) {
  ref.invalidate(communityStateProvider); // whole families: the screens may know the event by its id or its slug
  ref.invalidate(peopleProvider);
  ref.invalidate(postsProvider);
  ref.invalidate(personProvider);
  ref.invalidate(guideProvider);
  ref.invalidate(myListingsProvider);
}

/// Joins (true) or hides (false) the signed-in person on an event's attendee list. Returns the state the server answered with, which
/// the caller applies at once; the refresh of everything else runs in the background.
Future<CommunityState> setListedAndRefresh(WidgetRef ref, String eventId, bool listed) async {
  final s = await ref.read(apiProvider).setListed(eventId, listed);
  refreshCommunity(ref);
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
  if (ref.watch(communityUserProvider) == null) return const [];
  final tickets = await ref.watch(myTicketsProvider.future);
  final now = ref.read(nowProvider)();
  final seen = <String>{};
  final events = <MyTicket>[];
  for (final t in tickets) {
    if (t.status != 'VALID' && t.status != 'CHECKED_IN') continue;
    if (t.eventStatus == 'CANCELLED' || t.endsAt.add(const Duration(days: 7)).isBefore(now)) continue;
    if (seen.add(t.eventId)) events.add(t);
  }
  // Events that are not over come first (soonest first), then those still readable after their end (latest first); at most 8.
  final upcoming = events.where((t) => t.endsAt.isAfter(now)).toList()..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  final past = events.where((t) => !t.endsAt.isAfter(now)).toList()..sort((a, b) => b.endsAt.compareTo(a.endsAt));
  final api = ref.read(apiProvider);
  ApiException? network;
  Future<MyListing?> one(MyTicket t) async {
    try {
      final e = await ref.read(eventProvider(t.eventId).future);
      if (!e.community) return null;
      final s = await api.community(t.eventId);
      return s.listingState == 'LISTED' ? MyListing(eventId: t.eventId, title: LocalizedText(e.title, e.titleMy), byDefault: s.listingSource == 'DEFAULT') : null;
    } on ApiException catch (e) {
      if (e.isNetwork) network ??= e;
      return null; // that event cannot be read now (ticket gone, ended): it is left out
    }
  }

  final found = await Future.wait([for (final t in [...upcoming, ...past].take(8)) one(t)]);
  if (network != null) throw network!; // offline: say so, do not show an empty section
  return [for (final l in found) ?l];
});
