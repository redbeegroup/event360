import 'package:flutter/material.dart';

/// At large text sizes a dialog's two buttons no longer fit side by side without squeezing a label into a tall pill: they stack at the
/// full width of the dialog (the main action first), each with room for its label. At normal size they stay side by side.
List<Widget> dialogActions(BuildContext context, {required Widget cancel, required Widget confirm}) {
  final large = MediaQuery.textScalerOf(context).scale(14) / 14 >= 1.3;
  if (!large) return [cancel, confirm];
  // The pill shape and its wide side padding squeeze a label that has to wrap (a Myanmar word does not fit on one line at 2x): the main
  // button becomes a plain rounded rectangle with narrow sides and comfortable height, so the label gets the width and wraps calmly.
  if (confirm is FilledButton) {
    confirm = FilledButton(
      key: confirm.key,
      onPressed: confirm.onPressed,
      // merge: the receiver's own properties win, so the large-text ones are the receiver here
      style: ButtonStyle(
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 16, vertical: 14)),
      ).merge(confirm.style),
      child: confirm.child,
    );
  }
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
