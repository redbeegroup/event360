import 'package:event360_core/event360_core.dart';
import 'package:flutter/material.dart';

/// "#RRGGBB" to a colour; null for anything else.
Color? groupColor(String? hex) {
  if (hex == null) return null;
  final m = RegExp(r'^#?([0-9a-fA-F]{6})$').firstMatch(hex.trim());
  return m == null ? null : Color(0xFF000000 | int.parse(m.group(1)!, radix: 16));
}

/// A group's name as a small coloured label (a dot in the group's colour, then the name). Groups are labels, never access control.
class GroupChips extends StatelessWidget {
  const GroupChips({super.key, required this.groups, required this.lang, this.textColor});
  final List<EventGroup> groups;
  final String lang;

  /// For a surface whose colours do not follow the theme (the ticket card).
  final Color? textColor;

  @override
  Widget build(BuildContext context) {
    if (groups.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final fg = textColor ?? theme.colorScheme.onSurface;
    return Wrap(spacing: 6, runSpacing: 6, children: [
      for (final g in groups)
        Container(
          key: Key('groupChip-${g.id}'),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: (groupColor(g.color) ?? theme.colorScheme.outline).withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: (groupColor(g.color) ?? theme.colorScheme.outline).withValues(alpha: 0.6)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 8, height: 8, decoration: BoxDecoration(color: groupColor(g.color) ?? theme.colorScheme.outline, shape: BoxShape.circle)),
            const SizedBox(width: 6),
            Flexible(child: Text(pickLang(lang, g.name, g.nameMy), style: theme.textTheme.labelMedium?.copyWith(color: fg), softWrap: true)),
          ]),
        ),
    ]);
  }
}
