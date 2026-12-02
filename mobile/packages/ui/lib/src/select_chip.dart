import 'package:flutter/material.dart';

/// The label style and checkmark colour that keep a chip readable on the selected fill.
({TextStyle? labelStyle, Color checkmark}) _selectedLook(BuildContext context, bool selected) {
  final theme = Theme.of(context);
  final on = theme.colorScheme.onPrimary;
  return (labelStyle: selected ? theme.chipTheme.labelStyle?.copyWith(color: on) ?? TextStyle(color: on) : null, checkmark: on);
}

/// A choice chip whose label and checkmark stay readable when it is selected (the selected fill is the dark primary colour, and the
/// default dark label on it is not). One place for this, used by every ChoiceChip of the guide, the programme and the community screens.
ChoiceChip selectChip(BuildContext context, {Key? key, required Widget label, required bool selected, required VoidCallback? onSelected}) {
  final look = _selectedLook(context, selected);
  return ChoiceChip(
    key: key,
    label: label,
    selected: selected,
    labelStyle: look.labelStyle,
    checkmarkColor: look.checkmark,
    onSelected: onSelected == null ? null : (_) => onSelected(),
  );
}

/// The same for a filter chip (a switch that is on or off), as the Explore tab's "Free only".
FilterChip selectFilterChip(BuildContext context, {Key? key, required Widget label, required bool selected, required ValueChanged<bool> onSelected}) {
  final look = _selectedLook(context, selected);
  return FilterChip(
    key: key,
    label: label,
    selected: selected,
    labelStyle: look.labelStyle,
    checkmarkColor: look.checkmark,
    onSelected: onSelected,
  );
}
