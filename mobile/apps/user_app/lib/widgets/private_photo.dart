import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/community_providers.dart';

/// A person's private photo, round, from memory only ([privatePhotoProvider]): never an image cache, never a file. While it loads, or
/// when there is none or it fails, the first letter of [name] is shown.
class PrivatePhoto extends ConsumerStatefulWidget {
  const PrivatePhoto(this.path, {super.key, this.name = '', this.size = 48});

  /// The `photoUrl` the API gave (a `/v1/me/...` path); null when the person shows no photo.
  final String? path;
  final String name;
  final double size;

  @override
  ConsumerState<PrivatePhoto> createState() => _PrivatePhotoState();
}

class _PrivatePhotoState extends ConsumerState<PrivatePhoto> {
  Timer? _retry;

  @override
  void initState() {
    super.initState();
    _ask();
  }

  @override
  void didUpdateWidget(PrivatePhoto old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path) _ask();
  }

  @override
  void dispose() {
    _retry?.cancel();
    super.dispose();
  }

  /// Asks for the photo; one failure is tried once more after a short while.
  void _ask() {
    _retry?.cancel();
    final p = widget.path;
    if (p == null) return;
    Future.microtask(() async {
      if (!mounted) return;
      final ok = await ref.read(privatePhotoProvider.notifier).load(p);
      if (ok || !mounted || widget.path != p) return;
      _retry = Timer(PrivatePhotoCache.retryAfter + const Duration(milliseconds: 100), () {
        if (mounted && widget.path == p) ref.read(privatePhotoProvider.notifier).load(p);
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.path;
    final user = ref.watch(communityUserProvider);
    final cached = ref.watch(privatePhotoProvider.select((m) => p == null ? null : m[p]));
    final bytes = ref.read(privatePhotoProvider.notifier).owner == user ? cached : null; // never somebody else's
    final theme = Theme.of(context);
    // An evicted photo comes back when its row is on screen again.
    if (p != null && bytes == null && _retry == null && !ref.read(privatePhotoProvider.notifier).failed(p)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(privatePhotoProvider.notifier).load(p);
      });
    }
    final initial = widget.name.trim().isEmpty ? '' : String.fromCharCode(widget.name.trim().runes.first);
    final fallback = Center(child: Text(initial, style: theme.textTheme.titleMedium?.copyWith(color: theme.colorScheme.onPrimaryContainer)));
    // Decoded at the size it is drawn (by width, so a non-square photo is not squeezed), whatever the picture's own size.
    final px = (widget.size * MediaQuery.devicePixelRatioOf(context)).ceil();
    return ExcludeSemantics(
      child: Container(
        key: const Key('privatePhoto'),
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(color: theme.colorScheme.primaryContainer, shape: BoxShape.circle),
        clipBehavior: Clip.antiAlias,
        child: bytes == null
            ? fallback
            : Image.memory(bytes, key: const Key('privatePhotoImage'), fit: BoxFit.cover, width: widget.size, height: widget.size, cacheWidth: px, gaplessPlayback: true, errorBuilder: (_, _, _) => fallback),
      ),
    );
  }
}
