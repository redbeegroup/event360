import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/material.dart';

/// A group's name as a small coloured label (a dot in the group's colour, then the name). Groups are labels, never access control.
/// The look lives in the shared [GroupLabels]; this only picks the name in the app language.
class GroupChips extends StatelessWidget {
  const GroupChips({super.key, required this.groups, required this.lang, this.textColor});
  final List<EventGroup> groups;
  final String lang;

  /// For a surface whose colours do not follow the theme (the ticket card).
  final Color? textColor;

  @override
  Widget build(BuildContext context) {
    if (groups.isEmpty) return const SizedBox.shrink();
    return GroupLabels(labels: [for (final g in groups) g.label(lang)], textColor: textColor);
  }
}
