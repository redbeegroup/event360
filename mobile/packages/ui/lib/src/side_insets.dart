import 'package:flutter/material.dart';

/// Keeps the whole app clear of the parts of the screen a device keeps for
/// itself on the left and right (the clock beside the app on a folding
/// phone's front screen, a notch in landscape), and fills those strips with
/// the app's own background.
///
/// Top and bottom are left alone: each screen already handles those with
/// `SafeArea` or an app bar, so photos can run up under the status bar.
/// Use as `MaterialApp(builder: ...)`.
class SideInsets extends StatelessWidget {
  const SideInsets({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final left = mq.padding.left;
    final right = mq.padding.right;
    if (left == 0 && right == 0) return child;
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Padding(
        padding: EdgeInsets.only(left: left, right: right),
        child: MediaQuery(
          data: mq.copyWith(
            padding: mq.padding.copyWith(left: 0, right: 0),
            viewPadding: mq.viewPadding.copyWith(left: 0, right: 0),
          ),
          child: child,
        ),
      ),
    );
  }
}
