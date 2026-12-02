import 'package:flutter/material.dart';

/// One group label: id (for the widget key), the text already in the viewer's language, and the organizer's "#rrggbb" colour.
typedef GroupLabel = ({String id, String text, String? color});

/// "#RRGGBB" to a colour; null for anything else. Plain 32-bit maths, safe in a web build.
Color? groupColor(String? hex) {
  if (hex == null) return null;
  final m = RegExp(r'^#?([0-9a-fA-F]{6})$').firstMatch(hex.trim());
  return m == null ? null : Color(0xFF000000 | int.parse(m.group(1)!, radix: 16));
}

/// Groups as small coloured labels (a dot in the group's colour, then the name). Labels only, never access control.
class GroupLabels extends StatelessWidget {
  const GroupLabels({super.key, required this.labels, this.textColor, this.solid = false});
  final List<GroupLabel> labels;

  /// On a strongly coloured surface (the door result card) a tinted label disappears when the group's colour is close to the
  /// surface's: solid labels are white with dark text, keeping the group's colour for the dot and the border.
  final bool solid;

  /// For a surface whose colours do not follow the theme (the ticket card, the door result card).
  final Color? textColor;

  @override
  Widget build(BuildContext context) {
    final shown = [for (final g in labels) if (g.text.trim().isNotEmpty) g];
    if (shown.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final fg = solid ? const Color(0xFF16182F) : (textColor ?? theme.colorScheme.onSurface);
    return Wrap(spacing: 6, runSpacing: 6, children: [
      for (final g in shown)
        Container(
          key: Key('groupChip-${g.id}'),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: solid ? Colors.white : (groupColor(g.color) ?? theme.colorScheme.outline).withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: (groupColor(g.color) ?? theme.colorScheme.outline).withValues(alpha: 0.6)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 8, height: 8, decoration: BoxDecoration(color: groupColor(g.color) ?? theme.colorScheme.outline, shape: BoxShape.circle)),
            const SizedBox(width: 6),
            Flexible(child: Text(g.text, style: theme.textTheme.labelMedium?.copyWith(color: fg), softWrap: true)),
          ]),
        ),
    ]);
  }
}
