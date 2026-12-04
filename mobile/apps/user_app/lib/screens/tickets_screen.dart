import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/format.dart';
import '../app/community_providers.dart';
import '../app/guide_providers.dart';
import '../app/places_providers.dart';
import '../app/places_text.dart';
import '../app/providers.dart';
import '../app/table_text.dart';
import '../l10n/app_localizations.dart';
import '../widgets/event_card.dart';
import '../widgets/group_chips.dart';
import '../widgets/today_card.dart';
import '../widgets/waitlist_offer.dart';

class TicketsScreen extends ConsumerWidget {
  const TicketsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = L10n.of(context);
    final session = ref.watch(sessionProvider);
    final tickets = ref.watch(myTicketsProvider);
    final fromCache = ref.read(myTicketsProvider.notifier).fromCache;
    // The saved copy is on screen while the live list is on its way (it changes together with the list, so watching it is enough).
    final updating = ref.read(myTicketsProvider.notifier).updating;
    final today = ref.watch(todayEventsProvider);
    // The host's places (memory only, tagged to the signed-in person); none while loading or when they cannot be loaded.
    final placesAsync = ref.watch(myPlacesProvider);
    final user = ref.watch(communityUserProvider);
    final placesOwned = ownedPlaces(placesAsync, user);
    // The last list that loaded for this person (memory only) stands in while the places cannot be loaded.
    final lastGood = lastGoodPlaces(ref.watch(lastPlacesProvider), user);
    final places = placesOwned ?? lastGood ?? const <PlacesEvent>[];
    // Only when the call failed (never for someone with no places).
    final placesUnavailable = placesOwned == null && !placesAsync.isLoading && placesAsync.hasError;
    // With the list on screen live: a retry. With the saved copy shown offline: a quiet line, unless the last list stands in.
    final placesFailed = placesUnavailable && !fromCache;
    final placesOffline = placesUnavailable && fromCache && lastGood == null;
    Widget placesNeedConnection() => Padding(
          key: const Key('placesNeedConnection'),
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(children: [
            const Icon(Icons.event_seat_outlined, size: 18),
            const SizedBox(width: 6),
            Expanded(child: Text(t.shPlacesNeedConnection, style: Theme.of(context).textTheme.bodySmall)),
          ]),
        );
    // Not a ListTile: at large text the message and the button must not have to share one line.
    Widget placesRetry() => Padding(
          key: const Key('placesLoadFailed'),
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.event_seat_outlined),
              const SizedBox(width: 16),
              Expanded(child: Text(t.shPlacesLoadFailed)),
            ]),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(style: TextButton.styleFrom(minimumSize: const Size(48, 48)), onPressed: () => ref.invalidate(myPlacesProvider), child: Text(t.retry)),
            ),
          ]),
        );
    final pending = (ref.watch(pendingOrdersProvider).value ?? const <Order>[]).where((o) => o.isOpen).toList();

    Widget body;
    if (session.value == null && !session.isLoading) {
      body = MessageView(icon: Icons.lock_outline, message: t.signInToRegister, actionLabel: t.signIn, onAction: () => context.push('/login'));
    } else {
      body = tickets.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => MessageView(icon: Icons.wifi_off, message: t.loadError, actionLabel: t.retry, onAction: () => ref.invalidate(myTicketsProvider)),
        data: (list) {
          final byEvent = <String, List<MyTicket>>{};
          for (final x in list) {
            byEvent.putIfAbsent(x.eventId, () => []).add(x);
          }
          // An event where every place was sent has no ticket of the host's own: it still gets a group, so My places and the guide stay reachable.
          final placesOnly = places.where((p) => p.places > 0 && !byEvent.containsKey(p.eventId)).toList();
          if (list.isEmpty && pending.isEmpty && placesOnly.isEmpty) {
            return Column(children: [
              const OfferBanner(),
              if (placesFailed) placesRetry(),
              if (placesOffline) Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 0), child: placesNeedConnection()),
              // Never "no tickets" while the places could not be checked: the retry (or the offline line) is all there is to say.
              if (placesFailed || placesOffline) const Spacer() else Expanded(child: MessageView(icon: Icons.confirmation_number_outlined, message: t.noTickets, actionLabel: t.explore, onAction: () => context.go('/explore'))),
            ]);
          }
          final now = ref.watch(nowProvider)();
          final entries = [
            for (final g in byEvent.values)
              _Entry(
                eventId: g.first.eventId,
                startsAt: g.first.startsAt,
                endsAt: g.map((x) => x.endsAt).reduce((a, b) => a.isAfter(b) ? a : b),
                cancelled: g.first.eventStatus == 'CANCELLED',
                tickets: g,
                places: places.where((p) => p.eventId == g.first.eventId && p.places > 0).firstOrNull,
              ),
            for (final p in placesOnly) _Entry(eventId: p.eventId, startsAt: p.startsAt, endsAt: p.endsAt, cancelled: p.status == 'CANCELLED', places: p),
          ];
          // A cancelled event never happens, so it is Past from the start.
          bool isPast(_Entry g) => g.cancelled || !g.endsAt.isAfter(now);
          final upcoming = entries.where((g) => !isPast(g)).toList()..sort((a, b) {
              final c = a.startsAt.compareTo(b.startsAt);
              return c != 0 ? c : a.eventId.compareTo(b.eventId);
            });
          final past = entries.where(isPast).toList()
            ..sort((a, b) {
              final c = b.endsAt.compareTo(a.endsAt); // most recent first
              return c != 0 ? c : a.eventId.compareTo(b.eventId);
            });
          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(pendingOrdersProvider);
              ref.invalidate(waitlistProvider);
              ref.invalidate(myPlacesProvider);
              await ref.read(myTicketsProvider.notifier).refresh();
            },
            child: ListView(padding: const EdgeInsets.all(16), children: [
              const OfferBanner(padding: EdgeInsets.only(bottom: 12)),
              if (placesFailed) placesRetry(),
              if (fromCache)
                Padding(padding: const EdgeInsets.only(bottom: 12), child: Row(children: [const Icon(Icons.cloud_off, size: 18), const SizedBox(width: 6), Expanded(child: Text(t.offlineReady))])),
              if (placesOffline) placesNeedConnection(),
              if (updating && !fromCache)
                Padding(
                  key: const Key('ticketsUpdating'),
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(children: [const Icon(Icons.sync, size: 18), const SizedBox(width: 6), Text(t.ticketsUpdating)]),
                ),
              for (final x in today) TodayCard(key: Key('todayCard-${x.eventId}'), ticket: x, padding: const EdgeInsets.only(bottom: 12)),
              if (pending.isNotEmpty) _Header(t.pendingPayments),
              for (final o in pending) _PendingTile(order: o),
              if (upcoming.isNotEmpty) _Header(t.upcomingTickets),
              for (final g in upcoming) g.tickets == null ? _PlacesOnlyGroup(event: g.places!, now: now) : _EventGroup(tickets: g.tickets!, now: now, places: g.places),
              if (past.isNotEmpty) _Header(t.past),
              for (final g in past) g.tickets == null ? _PlacesOnlyGroup(event: g.places!, now: now, dim: true) : _EventGroup(tickets: g.tickets!, now: now, dim: true, places: g.places),
            ]),
          );
        },
      );
    }
    return Scaffold(appBar: AppBar(automaticallyImplyLeading: !SideRailScope.activeOf(context), title: Text(t.myTickets)), body: body);
  }
}

/// One event of the list: the host's tickets for it, or only their places (every place sent).
class _Entry {
  const _Entry({required this.eventId, required this.startsAt, required this.endsAt, required this.cancelled, this.tickets, this.places});
  final String eventId;
  final DateTime startsAt, endsAt;
  final bool cancelled;
  final List<MyTicket>? tickets;
  final PlacesEvent? places;
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 12, 4, 10),
        child: Text(text, style: Theme.of(context).textTheme.titleLarge),
      );
}

/// One event: a header (cover, title, date, guide link) and a row per ticket held for it.
class _EventGroup extends ConsumerWidget {
  const _EventGroup({required this.tickets, required this.now, this.dim = false, this.places});
  final List<MyTicket> tickets;
  final DateTime now;
  final bool dim;

  /// The host's places at this event, when they have some: a card "Your places · 6 of 10 sent" opens the group, above the tickets.
  final PlacesEvent? places;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = L10n.of(context);
    final lang = ref.watch(langProvider);
    final theme = Theme.of(context);
    final first = tickets.first;
    final end = tickets.map((x) => x.endsAt).reduce((a, b) => a.isAfter(b) ? a : b);
    final hasGuide = tickets.any((x) => x.status == 'VALID' || x.isCheckedIn) && guideLinkVisible(endsAt: end, now: now);
    final cancelled = first.eventStatus == 'CANCELLED';
    Widget dimmed(Widget child) => Opacity(opacity: dim ? 0.6 : 1, child: child);
    // A single ticket: the header opens it, as the old card did. With several, only the rows are tappable.
    final single = tickets.length == 1 ? tickets.first : null;
    return Card(
      key: Key('ticketGroup-${first.eventId}'),
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          key: Key('ticketHeader-${first.eventId}'),
          onTap: single == null ? null : () => context.push('/ticket/${single.id}'),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              dimmed(ClipRRect(borderRadius: BorderRadius.circular(12), child: SizedBox(width: 64, height: 64, child: EventCover(url: first.coverImageUrl, aspectRatio: 1)))),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  dimmed(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(pickLang(lang, first.eventTitle, first.eventTitleMy), maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
                    const SizedBox(height: 2),
                    Text(formatEventDate(first.startsAt, lang), style: theme.textTheme.bodySmall),
                    if (cancelled)
                      Text(t.eventCancelled, key: Key('groupCancelled-${first.eventId}'), style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700, color: theme.colorScheme.error)),
                  ])),
                  if (hasGuide)
                    // Full opacity even in Past: the link is the way into the guide for a week after the event
                    TextButton.icon(
                      key: Key('groupGuideLink-${first.eventId}'),
                      style: TextButton.styleFrom(minimumSize: const Size(48, 48), padding: EdgeInsets.zero, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                      onPressed: () => context.push('/event/${first.eventId}/guide'),
                      iconAlignment: IconAlignment.end,
                      icon: const Icon(Icons.chevron_right, size: 18),
                      label: Text(t.eventGuide),
                    ),
                ]),
              ),
            ]),
          ),
          ),
        // The places card comes first: under ten tickets of a whole table it would be out of sight.
        if (places != null) ...[const Divider(height: 1), dimmed(_PlacesCard(event: places!))],
        for (final x in orderedTickets(tickets)) ...[
          const Divider(height: 1),
          // A whole table: its line "Whole table · price" once, above its places
          if (x.startsTable && showsWholeTable(x.ticket))
            dimmed(Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Text(wholeTableText(t, x.ticket.wholeTable!, lang), key: Key('wholeTable-${x.ticket.id}'), style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700)),
            )),
          dimmed(_TicketRow(ticket: x.ticket)),
        ],
      ]),
    );
  }
}

/// "Your places · 6 of 10 sent": opens My places for the event.
class _PlacesCard extends ConsumerWidget {
  const _PlacesCard({required this.event});
  final PlacesEvent event;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = L10n.of(context);
    final lang = ref.watch(langProvider);
    return InkWell(
      key: Key('placesCard-${event.eventId}'),
      onTap: () => context.push('/event/${event.eventId}/places'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          const Icon(Icons.event_seat_outlined),
          const SizedBox(width: 12),
          Expanded(child: Text(t.shYourPlaces(formatCount(event.sent, lang), formatCount(event.places, lang)), style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700))),
          const Icon(Icons.chevron_right),
        ]),
      ),
    );
  }
}

/// An event where the host sent every place: a header (cover, title, date, guide link) and the places card.
class _PlacesOnlyGroup extends ConsumerWidget {
  const _PlacesOnlyGroup({required this.event, required this.now, this.dim = false});
  final PlacesEvent event;
  final DateTime now;
  final bool dim;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = L10n.of(context);
    final lang = ref.watch(langProvider);
    final theme = Theme.of(context);
    final cancelled = event.status == 'CANCELLED';
    final hasGuide = !cancelled && guideLinkVisible(endsAt: event.endsAt, now: now);
    Widget dimmed(Widget child) => Opacity(opacity: dim ? 0.6 : 1, child: child);
    return Card(
      key: Key('ticketGroup-${event.eventId}'),
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            dimmed(ClipRRect(borderRadius: BorderRadius.circular(12), child: SizedBox(width: 64, height: 64, child: EventCover(url: event.coverImageUrl, aspectRatio: 1)))),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                dimmed(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(pickLang(lang, event.title, event.titleMy), maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
                  const SizedBox(height: 2),
                  Text(formatEventDate(event.startsAt, lang), style: theme.textTheme.bodySmall),
                  if (cancelled) Text(t.eventCancelled, style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700, color: theme.colorScheme.error)),
                ])),
                if (hasGuide)
                  TextButton.icon(
                    key: Key('groupGuideLink-${event.eventId}'),
                    style: TextButton.styleFrom(minimumSize: const Size(48, 48), padding: EdgeInsets.zero, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                    onPressed: () => context.push('/event/${event.eventId}/guide'),
                    iconAlignment: IconAlignment.end,
                    icon: const Icon(Icons.chevron_right, size: 18),
                    label: Text(t.eventGuide),
                  ),
              ]),
            ),
          ]),
        ),
        const Divider(height: 1),
        dimmed(_PlacesCard(event: event)),
      ]),
    );
  }
}

/// The tickets of one event in the order they are shown: the places of a whole table together, by table then place number (1, 2, 10,
/// not 1, 10, 2), the block where the table's first ticket was; every other ticket keeps its place. [startsTable] marks the first
/// place of a table, which carries the table's "Whole table · price" line.
List<({MyTicket ticket, bool startsTable})> orderedTickets(List<MyTicket> tickets) {
  final tables = tickets.where((x) => x.wholeTable != null).toList()
    ..sort((a, b) {
      final c = naturalCompare(a.wholeTable!.key, b.wholeTable!.key);
      return c != 0 ? c : naturalCompare(a.seatKey ?? a.seatLabel ?? '', b.seatKey ?? b.seatLabel ?? '');
    });
  final out = <({MyTicket ticket, bool startsTable})>[];
  var emitted = false;
  for (final x in tickets) {
    if (x.wholeTable == null) {
      out.add((ticket: x, startsTable: false));
    } else if (!emitted) {
      emitted = true;
      String? last;
      for (final y in tables) {
        out.add((ticket: y, startsTable: y.wholeTable!.key != last));
        last = y.wholeTable!.key;
      }
    }
  }
  return out;
}

class _TicketRow extends ConsumerWidget {
  const _TicketRow({required this.ticket});
  final MyTicket ticket;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = L10n.of(context);
    final lang = ref.watch(langProvider);
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final String? status = switch (ticket.status) {
      'VALID' => null,
      'CHECKED_IN' => ticket.checkedInAt == null ? t.checkedIn : t.checkedInAt(formatTime(ticket.checkedInAt!, lang)),
      'REFUNDED' => t.ticketStatusRefunded,
      _ => t.ticketStatusCancelled,
    };
    return InkWell(
      key: Key('ticketRow-${ticket.id}'),
      onTap: () => context.push('/ticket/${ticket.id}'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(pickLang(lang, ticket.ticketTypeName, ticket.ticketTypeNameMy), style: theme.textTheme.bodyMedium),
              if (ticket.seatText(lang) != null)
                Text(ticket.seatText(lang)!, key: Key('seat-${ticket.id}'), style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700, color: theme.colorScheme.primary)),
              if (ticket.isHosted)
                Text(hostNameIsMasked(ticket.hostName!) ? t.shFromYourHost : t.shFromHost(ticket.hostName!), key: Key('ticketHost-${ticket.id}'), style: theme.textTheme.bodySmall),
              if (ticket.groups.isNotEmpty)
                Padding(padding: const EdgeInsets.only(top: 4), child: GroupChips(key: Key('ticketGroups-${ticket.id}'), groups: ticket.groups, lang: lang)),
              if (ticket.isComplimentary)
                Text(
                  ticket.compLabel == null || ticket.compLabel!.isEmpty ? t.complimentary : t.complimentaryLabel(ticket.compLabel!),
                  style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700, color: dark ? E360DarkColors.success : E360Colors.success),
                ),
              if (status != null)
                Text(
                  status,
                  key: Key('ticketStatus-${ticket.id}'),
                  style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700, color: ticket.isCheckedIn ? (dark ? E360DarkColors.success : E360Colors.success) : theme.colorScheme.onSurfaceVariant),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 8, top: 2),
            child: Icon(ticket.status == 'VALID' ? Icons.qr_code_2 : (ticket.isCheckedIn ? Icons.check_circle_outline : Icons.block)),
          ),
        ]),
      ),
    );
  }
}

class _PendingTile extends ConsumerWidget {
  const _PendingTile({required this.order});
  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = L10n.of(context);
    final lang = ref.watch(langProvider);
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: theme.colorScheme.primaryContainer, borderRadius: BorderRadius.circular(12)),
              child: Icon(Icons.hourglass_top, color: theme.colorScheme.onPrimaryContainer),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(pickLang(lang, order.eventTitle, order.eventTitleMy), maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
                Text('${order.quantity} × · ${t.mmk(formatAmount(order.totalMmk, lang))}', style: theme.textTheme.bodySmall),
              ]),
            ),
          ]),
          const SizedBox(height: 12),
          FilledButton(
            style: E360Buttons.navy.copyWith(minimumSize: const WidgetStatePropertyAll(Size.fromHeight(48))),
            onPressed: () => context.push('/checkout/${order.id}'),
            child: Text(t.continuePayment),
          ),
        ]),
      ),
    );
  }
}
