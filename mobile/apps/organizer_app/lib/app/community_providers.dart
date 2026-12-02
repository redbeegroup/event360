import 'dart:typed_data';

import 'package:event360_core/event360_core.dart';
import 'package:flutter/painting.dart' show PaintingBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers.dart';

// Everything here is other people's data: the attendee list, one person's page with the contact details they chose to show, their
// photo, and the posts. It is fetched live, one page (or one person) at a time, and held in memory only. Nothing below writes to
// the app's preferences, a file or an image cache, and every provider is keyed on who is looking: the session, the organization and the
// event. When the organizer signs out, the session ends, or the selected organization changes, all of it goes.
//
// Riverpod keeps the previous value of a provider across a rebuild and across an error, so invalidating is not enough: a provider that
// is rebuilt for a new session or organization would still hold the old data in `.value`. Every value is therefore tagged with the key
// it was fetched for and is read only through [ownedValue]; a value tagged for anything but the current key is no value. The providers
// also check the key before they fetch, so an old key is never fetched again (that would be the new session asking for the old
// organization's people).

/// Who a community value is for: the session ([epoch] counts sign-outs and expiries), the selected organization and the event.
typedef CommunityKey = ({int epoch, String orgId, String eventId});

/// The key for [eventId] under the current session and the selected organization (null: no organization).
final communityKeyProvider = Provider.family<CommunityKey?, String>((ref, eventId) {
  final org = ref.watch(currentOrgProvider);
  final epoch = ref.watch(sessionEpochProvider);
  return org == null ? null : (epoch: epoch, orgId: org.id, eventId: eventId);
});

final _owners = Expando<CommunityKey>('community value owner');

/// Marks [v] as fetched for [k]. [v] must be a fresh object (never a shared const).
T tagKey<T extends Object>(T v, CommunityKey k) {
  _owners[v] = k;
  return v;
}

/// [next] is the same key's data as [from] (a copy that was changed).
T sameKey<T extends Object>(Object from, T next) {
  final o = _owners[from];
  if (o != null) _owners[next] = o;
  return next;
}

/// The key a value was tagged with (null: none).
CommunityKey? keyOf(Object? v) => v == null ? null : _owners[v];

/// The value of [a] when it was fetched for [now] (the current key); null while loading, on error, and for anything else's.
T? ownedValue<T extends Object>(AsyncValue<T> a, CommunityKey? now) {
  final v = a.value;
  return v != null && now != null && _owners[v] == now ? v : null;
}

/// A provider that is built for a key that is not the current one (the session ended or the organization changed meanwhile) does nothing.
class StaleCommunityKey implements Exception {
  const StaleCommunityKey();
  @override
  String toString() => 'StaleCommunityKey';
}

bool _current(Ref ref, CommunityKey k) => ref.mounted && ref.read(communityKeyProvider(k.eventId)) == k;

void _requireCurrent(Ref ref, CommunityKey k) {
  if (!_current(ref, k)) throw const StaleCommunityKey();
}

/// Starts in the app shell: when the session ends or the selected organization changes, everything held about other people goes,
/// including the pictures decoded in memory.
final communityGuardProvider = Provider<void>((ref) {
  void drop() {
    // Not in the middle of a build: the session or the organization may change while widgets are being built.
    Future.microtask(() {
      if (!ref.mounted) return;
      ref.invalidate(staffPeopleProvider);
      ref.invalidate(staffPostsProvider);
      ref.invalidate(staffPersonProvider);
      ref.invalidate(staffPhotoProvider);
      final cache = PaintingBinding.instance.imageCache;
      cache.clear();
      cache.clearLiveImages();
    });
  }

  ref.listen<int>(sessionEpochProvider, (prev, next) {
    if (prev != next) drop();
  });
  ref.listen<String?>(currentOrgProvider.select((o) => o?.id), (prev, next) {
    if (prev != next) drop();
  });
});

/// How many pages in a row are fetched while they come back empty (the server only looks at so much per page, so an empty page can
/// still have a cursor). After that "Load more" takes over; an empty page is never the end while there is a cursor.
const maxEmptyRun = 5;

/// Follows a cursor from [cursor] adding to [have]: one page, or on while pages come back empty (at most [maxEmptyRun] in all).
/// Stops at once when the key is no longer the current one.
Future<({List<T> items, String? next})> _follow<T>(Ref ref, CommunityKey k, Future<CommunityPage<T>> Function(String? cursor) fetch, List<T> have, String? cursor) async {
  final items = [...have];
  var next = cursor;
  var fetched = 0;
  do {
    _requireCurrent(ref, k);
    final page = await fetch(next);
    fetched++;
    items.addAll(page.items);
    next = page.nextCursor;
    if (page.items.isNotEmpty) break;
  } while (next != null && fetched < maxEmptyRun);
  _requireCurrent(ref, k);
  return (items: items, next: next);
}

// ───── People ─────

class StaffPeopleState {
  const StaffPeopleState({this.items = const [], this.next, this.q = '', this.loadingMore = false, this.moreError, this.searching = false});
  final List<StaffPerson> items;

  /// The cursor of the next page (null: that was the last one).
  final String? next;

  /// The search text these items are for.
  final String q;
  final bool loadingMore;

  /// Why the last "Load more" failed.
  final Object? moreError;

  /// A search is on its way; [items] are still the answer to the one before.
  final bool searching;

  StaffPeopleState copyWith({List<StaffPerson>? items, String? next, bool? loadingMore, Object? moreError, bool clearMoreError = false, bool? searching}) => StaffPeopleState(
        items: items ?? this.items,
        next: next ?? this.next,
        q: q,
        loadingMore: loadingMore ?? this.loadingMore,
        moreError: clearMoreError ? null : (moreError ?? this.moreError),
        searching: searching ?? this.searching,
      );
}

/// The attendee view of one event (listed and removed people), a page at a time, the search on the server.
class StaffPeopleNotifier extends AsyncNotifier<StaffPeopleState> {
  StaffPeopleNotifier(this.k);
  final CommunityKey k;
  String _q = '';

  /// Bumped by every search and refresh: an answer to an older question is thrown away.
  int _gen = 0;

  bool get _mine => _current(ref, k);

  Future<({List<StaffPerson> items, String? next})> _pages(List<StaffPerson> have, String? cursor, String q) => _follow<StaffPerson>(
      ref, k, (c) => ref.read(apiProvider).staffPeople(k.orgId, k.eventId, q: q.isEmpty ? null : q, cursor: c), have, cursor);

  @override
  Future<StaffPeopleState> build() async {
    _requireCurrent(ref, k);
    final gen = ++_gen;
    final q = _q;
    final r = await _pages(const [], null, q);
    if (gen != _gen) {
      // A search was made while this was loading: its answer is the state, not this one.
      final cur = ownedValue(state, k);
      if (cur != null) return cur;
    }
    return tagKey(StaffPeopleState(items: r.items, next: r.next, q: q), k);
  }

  void _set(StaffPeopleState s) => state = AsyncData(tagKey(s, k));

  /// Searches on the server (an empty text lists everyone again). The list shown stays until the answer comes.
  Future<void> search(String q) async {
    if (q == _q) return;
    _q = q;
    final gen = ++_gen;
    final cur = ownedValue(state, k);
    if (cur == null) {
      state = const AsyncLoading<StaffPeopleState>();
    } else {
      _set(cur.copyWith(searching: true, loadingMore: false, clearMoreError: true));
    }
    try {
      final r = await _pages(const [], null, q);
      if (gen != _gen || !_mine) return;
      _set(StaffPeopleState(items: r.items, next: r.next, q: q));
    } catch (e, st) {
      if (gen == _gen && _mine) state = AsyncError<StaffPeopleState>(e, st);
    }
  }

  /// Appends the next page (or goes on over empty ones). A failure keeps what is shown and offers the button again.
  Future<void> loadMore() async {
    final cur = ownedValue(state, k);
    if (cur == null || cur.next == null || cur.loadingMore) return;
    final gen = _gen;
    _set(cur.copyWith(loadingMore: true, clearMoreError: true));
    try {
      final r = await _pages(cur.items, cur.next, cur.q);
      if (gen != _gen || !_mine) return;
      // The rows shown may have changed while this page was loading (a person removed or restored): add the new rows to what is
      // shown now, not to the list this request started from.
      final now = ownedValue(state, k)?.items ?? cur.items;
      _set(StaffPeopleState(items: [...now, ...r.items.skip(cur.items.length)], next: r.next, q: cur.q));
    } catch (e) {
      if (gen == _gen && _mine) _set((ownedValue(state, k) ?? cur).copyWith(loadingMore: false, moreError: e));
    }
  }

  /// Fetches the first page again (after an action, or by pulling down). The list shown stays until the answer comes. Returns why it
  /// failed (the list then stays as it was), or null.
  Future<Object?> refresh() async {
    final gen = ++_gen;
    try {
      final r = await _pages(const [], null, _q);
      if (gen != _gen || !_mine) return null;
      _set(StaffPeopleState(items: r.items, next: r.next, q: _q));
      return null;
    } catch (e, st) {
      if (gen != _gen || !_mine) return null;
      if (ownedValue(state, k) == null) state = AsyncError<StaffPeopleState>(e, st);
      return e;
    }
  }

  /// A person was just removed: their row is a bare removed row at once (nothing of what they showed stays).
  void markRemoved(String userId) {
    final cur = ownedValue(state, k);
    if (cur == null) return;
    _set(cur.copyWith(items: [
      for (final p in cur.items)
        p.userId == userId ? StaffPerson(userId: p.userId, name: p.name, state: 'REMOVED', source: p.source, visible: false, removedAt: DateTime.now().toUtc()) : p,
    ]));
  }

  /// A person was just restored: they are hidden now, so the row leaves.
  void dropRestored(String userId) {
    final cur = ownedValue(state, k);
    if (cur == null) return;
    _set(cur.copyWith(items: [for (final p in cur.items) if (p.userId != userId) p]));
  }
}

final staffPeopleProvider = AsyncNotifierProvider.autoDispose.family<StaffPeopleNotifier, StaffPeopleState, CommunityKey>(StaffPeopleNotifier.new);

// ───── Posts ─────

class StaffPostsState {
  const StaffPostsState({this.items = const [], this.next, this.loadingMore = false, this.moreError});
  final List<StaffPost> items;
  final String? next;
  final bool loadingMore;
  final Object? moreError;

  StaffPostsState copyWith({List<StaffPost>? items, String? next, bool? loadingMore, Object? moreError, bool clearMoreError = false}) => StaffPostsState(
        items: items ?? this.items,
        next: next ?? this.next,
        loadingMore: loadingMore ?? this.loadingMore,
        moreError: clearMoreError ? null : (moreError ?? this.moreError),
      );
}

/// The posts of one event in the server's order (reported first), a page at a time.
class StaffPostsNotifier extends AsyncNotifier<StaffPostsState> {
  StaffPostsNotifier(this.k);
  final CommunityKey k;
  int _gen = 0;

  bool get _mine => _current(ref, k);

  Future<({List<StaffPost> items, String? next})> _pages(List<StaffPost> have, String? cursor) =>
      _follow<StaffPost>(ref, k, (c) => ref.read(apiProvider).staffPosts(k.orgId, k.eventId, cursor: c), have, cursor);

  @override
  Future<StaffPostsState> build() async {
    _requireCurrent(ref, k);
    ++_gen;
    final r = await _pages(const [], null);
    return tagKey(StaffPostsState(items: r.items, next: r.next), k);
  }

  void _set(StaffPostsState s) => state = AsyncData(tagKey(s, k));

  Future<void> loadMore() async {
    final cur = ownedValue(state, k);
    if (cur == null || cur.next == null || cur.loadingMore) return;
    final gen = _gen;
    _set(cur.copyWith(loadingMore: true, clearMoreError: true));
    try {
      final r = await _pages(cur.items, cur.next);
      if (gen != _gen || !_mine) return;
      // As for people: keep whatever changed on screen while the page was loading.
      final now = ownedValue(state, k)?.items ?? cur.items;
      _set(StaffPostsState(items: [...now, ...r.items.skip(cur.items.length)], next: r.next));
    } catch (e) {
      if (gen == _gen && _mine) _set((ownedValue(state, k) ?? cur).copyWith(loadingMore: false, moreError: e));
    }
  }

  Future<Object?> refresh() async {
    final gen = ++_gen;
    try {
      final r = await _pages(const [], null);
      if (gen != _gen || !_mine) return null;
      _set(StaffPostsState(items: r.items, next: r.next));
      return null;
    } catch (e, st) {
      if (gen != _gen || !_mine) return null;
      if (ownedValue(state, k) == null) state = AsyncError<StaffPostsState>(e, st);
      return e;
    }
  }

  /// A person was just removed or restored: their posts show the author as such at once (a bare author: only the name).
  void setAuthorState(String userId, String authorState) {
    final cur = ownedValue(state, k);
    if (cur == null) return;
    _set(cur.copyWith(items: [
      for (final p in cur.items)
        p.author.userId == userId
            ? StaffPost(id: p.id, kind: p.kind, body: p.body, createdAt: p.createdAt, author: StaffPostAuthor(userId: userId, name: p.author.name, state: authorState), removedAt: p.removedAt, deletedByAuthor: p.deletedByAuthor, reportCount: p.reportCount)
            : p,
    ]));
  }

  /// A post as the server answered after a change (removed): it replaces the one shown.
  void replace(StaffPost p) {
    final cur = ownedValue(state, k);
    if (cur == null) return;
    _set(cur.copyWith(items: [for (final x in cur.items) x.id == p.id ? p : x]));
  }
}

final staffPostsProvider = AsyncNotifierProvider.autoDispose.family<StaffPostsNotifier, StaffPostsState, CommunityKey>(StaffPostsNotifier.new);

// ───── One person and the photo ─────

/// One person's page, with the contact details they chose to show. Every request costs one of the staff member's daily views and is
/// audited on the server, so it is made only when the organizer opens the person: never ahead of time, never again by itself (no
/// retry, no refetch when something rebuilds), and dropped when the sheet closes.
final staffPersonProvider = FutureProvider.autoDispose.family<StaffPerson, ({CommunityKey k, String userId})>((ref, a) async {
  _requireCurrent(ref, a.k);
  final p = await ref.read(apiProvider).staffPerson(a.k.orgId, a.k.eventId, a.userId);
  _requireCurrent(ref, a.k);
  return tagKey(p, a.k);
}, retry: (_, __) => null);

/// A photo as bytes in memory (never a file, never a network image cache).
class StaffPhoto {
  const StaffPhoto(this.bytes);
  final Uint8List bytes;
}

/// The photo of the opened person, from the path the person's page gave. Asked for once, only while the sheet is open.
final staffPhotoProvider = FutureProvider.autoDispose.family<StaffPhoto, ({CommunityKey k, String path})>((ref, a) async {
  _requireCurrent(ref, a.k);
  final bytes = await ref.read(apiProvider).staffPhoto(a.path);
  _requireCurrent(ref, a.k);
  return tagKey(StaffPhoto(bytes), a.k);
}, retry: (_, __) => null);
