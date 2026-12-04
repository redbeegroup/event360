import 'package:event360_core/event360_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/community_providers.dart';
import '../app/guide_providers.dart';
import '../app/places_providers.dart';
import '../app/providers.dart';
import '../l10n/app_localizations.dart';
import 'package:event360_ui/event360_ui.dart';

/// The access rules of the community pages (people lists and person pages): only a holder of a usable ticket, on an event with community on,
/// live. Like `GuideGate`, which also needs the conference guide and so cannot serve an event that only has community on. The people
/// of an event are never saved on the phone: from the saved copy [builder] is not run and "Connect to see this" is shown.
class CommunityGate extends ConsumerStatefulWidget {
  const CommunityGate({super.key, required this.eventId, required this.from, required this.title, required this.builder, this.savedCopyOk = false});
  final String eventId;

  /// The page only needs what is saved with the event (the companies): it is built from the saved copy too, and `data.offline` says which.
  final bool savedCopyOk;

  /// The page itself, for the sign-in return.
  final String from;
  final String title;
  final Widget Function(BuildContext context, EventSummary event, GuideData data) builder;

  @override
  ConsumerState<CommunityGate> createState() => _CommunityGateState();
}

class _CommunityGateState extends ConsumerState<CommunityGate> {
  bool _leaving = false;

  void _leave(String to) {
    if (_leaving) return;
    _leaving = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.go(to);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final id = widget.eventId;
    final access = guideAccessFor(ref, id);
    Widget scaffold(Widget body) => Scaffold(appBar: AppBar(automaticallyImplyLeading: !SideRailScope.activeOf(context), toolbarHeight: communityBarHeight(context), title: communityTitle(widget.title)), body: body);
    Widget loading() => scaffold(const Center(child: CircularProgressIndicator()));

    switch (access.access) {
      case GuideAccess.loading:
        return loading();
      case GuideAccess.error:
        return scaffold(MessageView(icon: Icons.wifi_off, message: t.loadError, actionLabel: t.retry, onAction: () => ref.invalidate(myTicketsProvider)));
      case GuideAccess.signedOut:
        _leave('/login?from=${Uri.encodeQueryComponent(widget.from)}');
        return loading();
      case GuideAccess.placesError:
        return scaffold(MessageView(icon: Icons.wifi_off, message: t.loadError, actionLabel: t.retry, onAction: () => ref.invalidate(myPlacesProvider)));
      case GuideAccess.noTicket:
        _leave('/event/$id');
        return loading();
      case GuideAccess.allowed:
        break;
    }

    final guide = ref.watch(guideProvider(id));
    final data = guideFor(guide.value, ref.watch(communityUserProvider)); // never what was fetched for somebody else
    if (data == null) {
      final error = guide.error;
      if (error is ApiException && error.isNotFound) {
        return scaffold(MessageView(
          icon: Icons.event_busy,
          message: t.guideGone,
          actionLabel: MaterialLocalizations.of(context).backButtonTooltip,
          onAction: () => context.canPop() ? context.pop() : context.go('/tickets'),
        ));
      }
      if (guide.hasError) {
        return scaffold(MessageView(icon: Icons.wifi_off, message: t.communityConnect, actionLabel: t.retry, onAction: () => ref.invalidate(guideProvider(id))));
      }
      return loading();
    }
    final event = data.event;
    if (event == null || (data.offline && !widget.savedCopyOk)) {
      return scaffold(MessageView(icon: Icons.wifi_off, message: t.communityConnect, actionLabel: t.retry, onAction: () => ref.invalidate(guideProvider(id))));
    }
    if (!event.community) {
      _leave('/event/$id/guide'); // nothing here with community off
      return loading();
    }
    return widget.builder(context, event, data);
  }
}

/// Leaves for [to] as soon as it is drawn (replacing this page): for a page whose subject has gone (a feature switched off, nothing left to show).
class LeaveTo extends StatefulWidget {
  const LeaveTo(this.to, {super.key});
  final String to;

  @override
  State<LeaveTo> createState() => _LeaveToState();
}

class _LeaveToState extends State<LeaveTo> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.go(widget.to);
    });
  }

  @override
  Widget build(BuildContext context) => const Scaffold(body: Center(child: CircularProgressIndicator()));
}

/// A page title for the app bars of the community pages: up to two lines, and the bar grows with the text size so a long Myanmar title
/// is not cut off at large text.
Widget communityTitle(String text) => Text(text, maxLines: 2, overflow: TextOverflow.ellipsis);

/// The height of the community pages' app bar at the current text size.
double communityBarHeight(BuildContext context) => MediaQuery.textScalerOf(context).scale(56).clamp(56.0, 120.0);
