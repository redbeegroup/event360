import 'package:event360_core/event360_core.dart';
import 'package:flutter/material.dart';

import '../app/community_providers.dart';
import '../l10n/app_localizations.dart';

/// "This event lists attendees by name to other attendees. You can hide yourself at any time." The same line as the inbox message.
/// Draws nothing unless the event has community on and lists attendees by default: where this is on screen, the buyer has been told,
/// and only then may the app send `listNoticeShown: true` (see [listedByDefault]).
class ListedNotice extends StatelessWidget {
  const ListedNotice(this.event, {super.key});
  final EventSummary? event;

  @override
  Widget build(BuildContext context) {
    if (!listedByDefault(event)) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Container(
      key: const Key('listedNotice'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.groups_outlined, size: 20, color: theme.colorScheme.primary),
        const SizedBox(width: 10),
        Expanded(child: Text(L10n.of(context).listedNotice, style: theme.textTheme.bodyMedium)),
      ]),
    );
  }
}
