import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../screens/event_screen.dart';
import '../screens/events_screen.dart';
import '../screens/inbox_screen.dart';
import '../screens/login_screen.dart';
import '../screens/payouts_screen.dart';
import 'providers.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    initialLocation: '/',
    redirect: (context, state) {
      final s = ref.read(sessionProvider);
      if (s.isLoading && !s.hasValue) return null;
      final signedIn = s.value != null;
      final atLogin = state.matchedLocation == '/login';
      if (!signedIn) return atLogin ? null : '/login';
      if (atLogin) return '/';
      // Owners and finance only, by the organization chosen right now
      if (state.matchedLocation == '/payouts' && ref.read(currentOrgProvider)?.canSeePayouts != true) return '/';
      return null;
    },
    routes: [
      GoRoute(path: '/login', builder: (_, __) => const LoginScreen()),
      GoRoute(path: '/', builder: (_, __) => const EventsScreen()),
      GoRoute(
        path: '/event/:id',
        builder: (_, s) {
          // A notice opens `/event/<id>?org=<orgId>&tab=community&view=posts`: the event screen checks them (a member's organization is
          // selected first, the tab only exists for owners and managers of an event with the community on).
          final q = s.uri.queryParameters;
          return EventScreen(eventId: s.pathParameters['id']!, orgId: q['org'], initialTab: q['tab'], communityView: q['view']);
        },
      ),
      GoRoute(path: '/payouts', builder: (_, __) => const PayoutsScreen()),
      GoRoute(path: '/notifications', builder: (_, __) => const InboxScreen()),
    ],
  );
  ref.listen(sessionProvider, (_, __) => router.refresh());
  ref.listen(currentOrgProvider, (_, __) => router.refresh());
  return router;
});

/// Opens the link of a notice. A notice of another organization than the selected one (the event screen selects it) replaces the whole
/// stack, so nothing of the organization that was open stays underneath to be re-pointed at the new one; any other link is pushed, so
/// back returns to where the organizer was.
Future<void> openNoticeLink(GoRouter router, String? selectedOrgId, String link) async {
  final org = Uri.tryParse(link)?.queryParameters['org'];
  if (org != null && org != selectedOrgId) {
    router.go(link);
  } else {
    await router.push<Object?>(link);
  }
}
