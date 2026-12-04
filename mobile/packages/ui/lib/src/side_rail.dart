import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'side_insets.dart';

/// One button in the side rail.
class SideRailItem {
  const SideRailItem({required this.icon, required this.label, required this.onPressed, this.selectedIcon, this.selected = false, this.key});

  final IconData icon;
  final IconData? selectedIcon;

  /// Read out by screen readers; the rail shows icons only.
  final String label;
  final VoidCallback onPressed;
  final bool selected;
  final Key? key;
}

class _Entry {
  const _Entry(this.top, this.bottom);
  final List<SideRailItem> top, bottom;
}

/// What the screens on show have asked the rail to hold.
class SideRailController extends ChangeNotifier {
  final Map<Object, _Entry> _entries = {};
  bool _scheduled = false;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _put(Object owner, _Entry? entry) {
    if (entry == null) {
      if (_entries.remove(owner) == null) return;
    } else {
      _entries[owner] = entry;
    }
    // Screens register while they build; tell the rail once the frame is done.
    if (_scheduled || _disposed) return;
    _scheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!_disposed) notifyListeners();
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  List<SideRailItem> get _top => [for (final e in _entries.values) ...e.top];
  List<SideRailItem> get _bottom => [for (final e in _entries.values) ...e.bottom];
}

/// Tells screens whether the side rail is on show, so they can leave out the
/// back button, action buttons and bottom tabs the rail is holding for them.
class SideRailScope extends InheritedWidget {
  const SideRailScope({super.key, required this.active, required this.controller, required super.child});

  final bool active;
  final SideRailController controller;

  static bool activeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<SideRailScope>()?.active ?? false;

  @override
  bool updateShouldNotify(SideRailScope oldWidget) => active != oldWidget.active || controller != oldWidget.controller;
}

/// Puts a screen's buttons in the side rail while that screen is the one on
/// show: [top] under Back (the screen's actions), [bottom] at the foot (tabs).
/// Does nothing when there is no rail.
class SideRailItems extends StatefulWidget {
  const SideRailItems({super.key, this.top = const [], this.bottom = const [], required this.child});

  final List<SideRailItem> top, bottom;
  final Widget child;

  @override
  State<SideRailItems> createState() => _SideRailItemsState();
}

class _SideRailItemsState extends State<SideRailItems> {
  SideRailController? _controller;

  @override
  void dispose() {
    _controller?._put(this, null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<SideRailScope>();
    final controller = scope != null && scope.active ? scope.controller : null;
    if (controller != _controller) _controller?._put(this, null);
    _controller = controller;
    final onShow = ModalRoute.of(context)?.isCurrent ?? true;
    controller?._put(this, onShow ? _Entry(widget.top, widget.bottom) : null);
    return widget.child;
  }
}

/// Some phones keep a strip down one side of the screen for the clock and
/// signal (the front screen of a folding iPhone). Apps are expected to put
/// their own controls in that strip, under the clock: Back first, then the
/// screen's actions, with the tabs at the foot. This draws that rail when the
/// strip is wide enough for buttons, and otherwise just keeps the app clear of
/// the strip. Use as `MaterialApp(builder: ...)`.
class SideRailHost extends StatefulWidget {
  const SideRailHost({super.key, required this.child, this.back, this.listenable, this.minWidth = 56, this.statusReserve = 168});

  final Widget child;

  /// The Back button for the screen on show, or null where there is nowhere to go back to.
  final SideRailItem? Function(BuildContext context)? back;

  /// Rebuilds the rail (the screen on show has changed).
  final Listenable? listenable;

  /// The narrowest strip that gets a rail.
  final double minWidth;

  /// Room left at the top of the strip for the phone's own clock and signal.
  /// The phone does not report how tall they are; this is measured from one.
  final double statusReserve;

  @override
  State<SideRailHost> createState() => _SideRailHostState();
}

class _SideRailHostState extends State<SideRailHost> {
  final _controller = SideRailController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final onLeft = mq.padding.left > mq.padding.right;
    final width = onLeft ? mq.padding.left : mq.padding.right;
    if (width < widget.minWidth) {
      return SideRailScope(active: false, controller: _controller, child: SideInsets(child: widget.child));
    }
    final other = onLeft ? mq.padding.right : mq.padding.left;
    final rail = SizedBox(
      width: width,
      child: ListenableBuilder(
        listenable: Listenable.merge([_controller, if (widget.listenable != null) widget.listenable!]),
        builder: (context, _) {
          final back = widget.back?.call(context);
          return _Rail(
            top: [if (back != null) back, ..._controller._top],
            bottom: _controller._bottom,
            topSpace: mq.padding.top + widget.statusReserve,
            bottomSpace: mq.padding.bottom + 12,
          );
        },
      ),
    );
    final app = Expanded(
      child: Padding(
        padding: EdgeInsets.only(left: onLeft ? 0 : other, right: onLeft ? other : 0),
        child: MediaQuery(
          data: mq.copyWith(padding: mq.padding.copyWith(left: 0, right: 0), viewPadding: mq.viewPadding.copyWith(left: 0, right: 0)),
          child: widget.child,
        ),
      ),
    );
    return SideRailScope(
      active: true,
      controller: _controller,
      child: Material(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: Row(textDirection: TextDirection.ltr, children: onLeft ? [rail, app] : [app, rail]),
      ),
    );
  }
}

class _Rail extends StatelessWidget {
  const _Rail({required this.top, required this.bottom, required this.topSpace, required this.bottomSpace});

  final List<SideRailItem> top, bottom;
  final double topSpace, bottomSpace;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: IntrinsicHeight(
            child: Column(children: [
              SizedBox(height: topSpace),
              for (final item in top) _RailButton(item: item),
              const Spacer(),
              if (top.isNotEmpty && bottom.isNotEmpty)
                Container(width: 24, height: 1, margin: const EdgeInsets.symmetric(vertical: 8), color: Theme.of(context).colorScheme.outlineVariant),
              for (final item in bottom) _RailButton(item: item),
              SizedBox(height: bottomSpace),
            ]),
          ),
        ),
      ),
    );
  }
}

class _RailButton extends StatelessWidget {
  const _RailButton({required this.item});

  final SideRailItem item;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      key: item.key,
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Semantics(
        button: true,
        selected: item.selected ? true : null,
        label: item.label,
        excludeSemantics: true,
        child: Material(
          color: item.selected ? scheme.primary : scheme.surfaceContainerHighest,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: item.onPressed,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Icon(item.selected ? (item.selectedIcon ?? item.icon) : item.icon, size: 24, color: item.selected ? scheme.onPrimary : scheme.onSurface),
            ),
          ),
        ),
      ),
    );
  }
}
