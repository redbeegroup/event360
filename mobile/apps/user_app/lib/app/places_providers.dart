import 'package:event360_core/event360_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import 'community_providers.dart';
import 'guide_providers.dart';
import 'providers.dart';

// What a host sees of their places is other people's names and numbers: it needs a connection and lives in memory only, tagged with the
// signed-in user (see community_providers.dart) and dropped on sign-out or an account change. Nothing here is saved to the phone.

/// The events where the signed-in person hosts places or holds several outright. Empty when signed out. A failed load is an error, never
/// an empty list: "could not load" must not look like "no places" (the previous list stays in the error's value for the same person).
final myPlacesProvider = FutureProvider.autoDispose<List<PlacesEvent>>((ref) async {
  final me = await ref.watch(sessionProvider.future);
  if (me == null || me.id.isEmpty) return <PlacesEvent>[];
  try {
    final list = await ref.watch(apiProvider).myPlaces();
    return tagOwner(list, me.id);
  } on ApiException catch (e) {
    // "Could not ask" (no connection, a timeout, a server error, too many requests) is an error. A refusal (a 4xx: not allowed, not there
    // on an older server) is an answer: no places.
    if (e.status == null || e.status! >= 500 || e.isRateLimited) rethrow;
    return tagOwner(<PlacesEvent>[], me.id);
  }
}, retry: (_, __) => null); // an error shows at once, with its own retry

/// One event's places for the host. Throws when it cannot be loaded (the screen shows a retry view).
final eventPlacesProvider = FutureProvider.autoDispose.family<PlacesView, String>((ref, eventId) async {
  final me = await ref.watch(sessionProvider.future);
  if (me == null || me.id.isEmpty) throw ApiException(401, 'Sign in first');
  return tagOwner(await ref.watch(apiProvider).eventPlaces(eventId), me.id);
});

/// [a]'s places when they were fetched for the signed-in person; none otherwise (null while loading).
List<PlacesEvent>? ownedPlaces(AsyncValue<List<PlacesEvent>> a, String? user) => ownedValue(a.value, user);

/// The entry of [places] for an event given by id or slug, when the host has places there.
PlacesEvent? placesEventFor(List<PlacesEvent> places, String idOrSlug) {
  for (final p in places) {
    if (p.places > 0 && (p.eventId == idOrSlug || p.slug == idOrSlug)) return p;
  }
  return null;
}

typedef GuideAccessResult = ({GuideAccess access, List<MyTicket> tickets});

/// [guideAccessOf] for a widget, adding the host's places: a host with every place sent has no ticket of their own for the event,
/// and keeps the guide. The places are only asked for when the ticket list says no ticket.
GuideAccessResult guideAccessFor(WidgetRef ref, String id) {
  final notifier = ref.read(myTicketsProvider.notifier);
  final session = ref.watch(sessionProvider);
  final tickets = ref.watch(myTicketsProvider);
  GuideAccessResult of({List<PlacesEvent> places = const [], bool pending = false, bool failed = false}) => guideAccessOf(
        session: session,
        tickets: tickets,
        idOrSlug: id,
        ticketsOwner: notifier.owner,
        ticketsEarly: notifier.updating,
        places: places,
        placesPending: pending,
        placesFailed: failed,
      );
  final base = of();
  if (base.access != GuideAccess.noTicket) return base;
  final a = ref.watch(myPlacesProvider);
  final owned = ownedPlaces(a, ref.watch(communityUserProvider));
  return of(places: owned ?? const [], pending: owned == null && a.isLoading, failed: owned == null && !a.isLoading && a.hasError);
}

/// The same for the router's redirects, which only read: while the places are not known the guide's own screen decides.
GuideAccessResult guideAccessForRef(Ref ref, String id) {
  final notifier = ref.read(myTicketsProvider.notifier);
  GuideAccessResult of({List<PlacesEvent> places = const [], bool pending = false, bool failed = false}) => guideAccessOf(
        session: ref.read(sessionProvider),
        tickets: ref.read(myTicketsProvider),
        idOrSlug: id,
        ticketsOwner: notifier.owner,
        ticketsEarly: notifier.updating,
        places: places,
        placesPending: pending,
        placesFailed: failed,
      );
  final base = of();
  if (base.access != GuideAccess.noTicket) return base;
  final a = ref.read(myPlacesProvider);
  final owned = ownedPlaces(a, ref.read(communityUserProvider));
  return of(places: owned ?? const [], pending: owned == null && !a.hasError, failed: owned == null && !a.isLoading && a.hasError);
}

/// Hands a text to the phone's share menu. Tests override it.
final shareTextProvider = Provider<Future<void> Function(String)>((ref) => (text) async {
      await SharePlus.instance.share(ShareParams(text: text));
    });

/// Everything that shows places is read again after a change: the host's view, the list of events, and the ticket list (a place taken
/// back or given up changes it; a sent place leaves it at the next refresh).
void refreshPlaces(WidgetRef ref, String eventId) {
  ref.invalidate(eventPlacesProvider(eventId));
  ref.invalidate(myPlacesProvider);
  ref.read(myTicketsProvider.notifier).refresh();
}

/// The hosted tickets whose "opened" call went through in this app session (a place is reported once).
final openedTicketsProvider = Provider<Set<String>>((ref) {
  ref.watch(communityUserProvider); // another account starts afresh
  return <String>{};
});
