import 'package:flutter/material.dart';

/// At large text sizes a dialog's two buttons no longer fit side by side without squeezing a label into a tall pill: they stack at the
/// full width of the dialog (the main action first), each with room for its label. At normal size they stay side by side.
List<Widget> dialogActions(BuildContext context, {required Widget cancel, required Widget confirm}) {
  final large = MediaQuery.textScalerOf(context).scale(14) / 14 >= 1.3;
  if (!large) return [cancel, confirm];
  return [
    SizedBox(
      width: double.infinity,
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        confirm,
        const SizedBox(height: 8),
        cancel,
      ]),
    ),
  ];
}
