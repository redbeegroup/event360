import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/community_providers.dart';
import '../../app/providers.dart';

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

/// Wraps a sheet or dialog opened for an event of [orgId]. It shows [child] while that organization is still the selected one and the
/// session is the one it was opened in; the moment either changes it shows nothing and takes its own route off the navigator, so
/// what it holds (buyer names, phone numbers, amounts) never outlives them.
class OrgKeyGuard extends ConsumerStatefulWidget {
  const OrgKeyGuard({super.key, required this.orgId, required this.epoch, required this.child});
  final String orgId;

  /// [sessionEpochProvider]'s value when the sheet was opened.
  final int epoch;
  final Widget child;

  @override
  ConsumerState<OrgKeyGuard> createState() => _OrgKeyGuardState();
}

class _OrgKeyGuardState extends ConsumerState<OrgKeyGuard> {
  bool _left = false;

  @override
  Widget build(BuildContext context) {
    final org = ref.watch(currentOrgProvider)?.id;
    final epoch = ref.watch(sessionEpochProvider);
    if (org == widget.orgId && epoch == widget.epoch) return widget.child;
    if (!_left) {
      _left = true;
      removeOwnRoute(context);
    }
    return const SizedBox.shrink();
  }
}
