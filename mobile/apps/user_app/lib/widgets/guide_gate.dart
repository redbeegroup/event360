import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/guide_providers.dart';
import '../app/providers.dart';
import '../l10n/app_localizations.dart';

/// Where a signed-out or ticketless viewer of a guide page is sent; used by the router for `/event/:id/guide/...`.
String? guideRedirect(Ref ref, String id, String from) {
  final notifier = ref.read(myTicketsProvider.notifier);
  final a = guideAccessOf(
    session: ref.read(sessionProvider),
    tickets: ref.read(myTicketsProvider),
    idOrSlug: id,
    ticketsOwner: notifier.owner,
    ticketsEarly: notifier.updating,
  ).access;
  return switch (a) {
    GuideAccess.signedOut => '/login?from=${Uri.encodeQueryComponent(from)}',
    GuideAccess.noTicket => '/event/$id',
    _ => null,
  };
}

/// The access rules of the guide for a screen that is part of it: only a holder of a usable ticket, on a conference-guide event,
/// from the live event or the saved copy. [builder] runs once all of that is known and draws the whole screen.
class GuideGate extends ConsumerStatefulWidget {
  const GuideGate({super.key, required this.eventId, required this.from, required this.builder});
  final String eventId;

  /// The page itself, for the sign-in return.
  final String from;
  final Widget Function(BuildContext context, EventSummary event, List<MyTicket> tickets, GuideData data) builder;

  @override
  ConsumerState<GuideGate> createState() => _GuideGateState();
}

class _GuideGateState extends ConsumerState<GuideGate> {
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
    final access = guideAccessOf(
      session: ref.watch(sessionProvider),
      tickets: ref.watch(myTicketsProvider),
      idOrSlug: id,
      ticketsOwner: ref.read(myTicketsProvider.notifier).owner,
      ticketsEarly: ref.read(myTicketsProvider.notifier).updating,
    );
    Widget scaffold(Widget body) => Scaffold(appBar: AppBar(title: Text(t.eventGuide)), body: body);
    Widget loading() => scaffold(const Center(child: CircularProgressIndicator()));

    switch (access.access) {
      case GuideAccess.loading:
        return loading();
      case GuideAccess.error:
        return scaffold(MessageView(icon: Icons.wifi_off, message: t.loadError, actionLabel: t.retry, onAction: () => ref.invalidate(myTicketsProvider)));
      case GuideAccess.signedOut:
        _leave('/login?from=${Uri.encodeQueryComponent(widget.from)}');
        return loading();
      case GuideAccess.noTicket:
        _leave('/event/$id');
        return loading();
      case GuideAccess.allowed:
        break;
    }

    final guide = ref.watch(guideProvider(id));
    final data = guide.value;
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
        return scaffold(MessageView(icon: Icons.wifi_off, message: t.loadError, actionLabel: t.retry, onAction: () => ref.invalidate(guideProvider(id))));
      }
      return loading();
    }
    final event = data.event;
    if (event == null) {
      return scaffold(Padding(padding: const EdgeInsets.all(20), child: Text(t.neverSaved, key: const Key('guideNeverSaved'))));
    }
    if (!event.conferenceGuide) {
      _leave('/event/$id/guide'); // the programme and session pages only exist with the conference guide on
      return loading();
    }
    return widget.builder(context, event, access.tickets, data);
  }
}
