import 'package:event360_core/event360_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/community_providers.dart';
import '../l10n/app_localizations.dart';

/// "This event lists attendees by name to other attendees. You can hide yourself at any time." The same line as the inbox message.
/// Draws nothing unless the event has community on and lists attendees by default: where this is on screen, the buyer has been told,
/// and only then may the app send `listNoticeShown: true` (see [listedByDefault]).
class ListedNotice extends StatelessWidget {
  const ListedNotice(this.event, {super.key});
  final EventSummary? event;

  @override
  Widget build(BuildContext context) => listedByDefault(event) ? const ListedNoticeBox(key: Key('listedNotice')) : const SizedBox.shrink();
}

/// The notice line in its box (drawn whatever the event says: callers decide).
class ListedNoticeBox extends StatelessWidget {
  const ListedNoticeBox({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(12)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.groups_outlined, size: 20, color: theme.colorScheme.primary),
        const SizedBox(width: 10),
        Expanded(child: Text(L10n.of(context).listedNotice, style: theme.textTheme.bodyMedium)),
      ]),
    );
  }
}

/// After a ticket was issued: the line, but only when the event really listed this person by default (their listing is LISTED by
/// DEFAULT). Nothing while that is unknown or the state could not be read, and nothing for someone who has no name, was hidden already,
/// or whose order was made elsewhere.
class ListedConfirmation extends ConsumerWidget {
  const ListedConfirmation(this.eventId, {super.key, required this.event});
  final String eventId;

  /// The event as the buyer saw it; with anything but listed-by-default nothing is asked or shown.
  final EventSummary? event;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!listedByDefault(event)) return const SizedBox.shrink();
    final s = ref.owned(ref.watch(communityStateProvider(eventId)));
    if (s == null || s.listingState != 'LISTED' || s.listingSource != 'DEFAULT') return const SizedBox.shrink();
    return const ListedNoticeBox(key: Key('listedConfirmed'));
  }
}
