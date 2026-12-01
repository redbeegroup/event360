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

  void _ask() {
    final p = widget.path;
    if (p == null) return;
    Future.microtask(() {
      if (mounted) ref.read(privatePhotoProvider.notifier).load(p);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.path;
    final bytes = ref.watch(privatePhotoProvider.select((m) => p == null ? null : m[p]));
    final theme = Theme.of(context);
    final initial = widget.name.trim().isEmpty ? '' : String.fromCharCode(widget.name.trim().runes.first);
    final fallback = Center(child: Text(initial, style: theme.textTheme.titleMedium?.copyWith(color: theme.colorScheme.onPrimaryContainer)));
    return ExcludeSemantics(
      child: Container(
        key: const Key('privatePhoto'),
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(color: theme.colorScheme.primaryContainer, shape: BoxShape.circle),
        clipBehavior: Clip.antiAlias,
        child: bytes == null
            ? fallback
            : Image.memory(bytes, key: const Key('privatePhotoImage'), fit: BoxFit.cover, width: widget.size, height: widget.size, gaplessPlayback: true, errorBuilder: (_, _, _) => fallback),
      ),
    );
  }
}
