import 'package:flutter/material.dart';

/// A choice chip whose label and checkmark stay readable when it is selected (the selected fill is the dark primary colour, and the
/// default dark label on it is not). One place for this, used by every ChoiceChip of the guide, the programme and the community screens.
ChoiceChip selectChip(BuildContext context, {Key? key, required Widget label, required bool selected, required VoidCallback onSelected}) {
  final theme = Theme.of(context);
  final on = theme.colorScheme.onPrimary;
  return ChoiceChip(
    key: key,
    label: label,
    selected: selected,
    labelStyle: selected ? theme.chipTheme.labelStyle?.copyWith(color: on) ?? TextStyle(color: on) : null,
    checkmarkColor: on,
    onSelected: (_) => onSelected(),
  );
}
