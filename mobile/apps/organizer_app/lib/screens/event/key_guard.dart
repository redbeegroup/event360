import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/community_providers.dart';

/// Takes the route that holds [context] off the navigator, wherever it is in the stack (covered by another route too) and whatever its
/// pop rules say (a sheet that is busy refuses a normal pop; this does not ask). Safe to call twice.
void removeOwnRoute(BuildContext context) {
  final route = ModalRoute.of(context);
  final nav = Navigator.maybeOf(context);
  if (route == null || nav == null) return;
  // Not inside a build: the key may change while widgets are being built.
  scheduleMicrotask(() {
    if (route.isActive) nav.removeRoute(route);
  });
}

/// Wraps a sheet or a dialog of the community that was opened under [k] (session, organization, event). While the current key is [k]
/// it shows [child]. The moment it is not (another organization, a new session) it shows nothing and removes its own route, even when
/// another route covers it. Whatever [child] holds for other people goes with it.
class CommunityKeyGuard extends ConsumerStatefulWidget {
  const CommunityKeyGuard({super.key, required this.k, required this.child});
  final CommunityKey k;
  final Widget child;

  @override
  ConsumerState<CommunityKeyGuard> createState() => _CommunityKeyGuardState();
}

class _CommunityKeyGuardState extends ConsumerState<CommunityKeyGuard> {
  bool _left = false;

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(communityKeyProvider(widget.k.eventId));
    if (now == widget.k) return widget.child;
    if (!_left) {
      _left = true;
      removeOwnRoute(context);
    }
    return const SizedBox.shrink();
  }
}
