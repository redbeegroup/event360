import 'dart:async';

import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/community_providers.dart';
import '../../app/errors.dart';
import '../../app/providers.dart';
import '../../l10n/app_localizations.dart';
import '../../widgets/lang_button.dart' show compactFilled;
import 'common.dart' show say;
import 'key_guard.dart';

/// Opens one person's page. The request is made here, once, because the organizer asked for this person: it costs one of the
/// day's views and is audited on the server. Nothing is fetched ahead of time and nothing is asked for again by itself.
Future<void> showStaffPersonSheet(BuildContext context, CommunityKey k, String userId) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      enableDrag: false, // a swipe could close the sheet while a request is in flight
      builder: (_) => CommunityKeyGuard(k: k, child: StaffPersonSheet(k: k, userId: userId)),
    );

/// What the person shows (name, company, job title, short line, photo, the contact details they chose to show), and Remove (after a
/// confirmation) or, for a removed person, Restore. Both are outline buttons: the sheet has no main action. Contact details exist
/// only in this sheet and only as the server sent them: no copy-all, no export.
class StaffPersonSheet extends ConsumerStatefulWidget {
  const StaffPersonSheet({super.key, required this.k, required this.userId});
  final CommunityKey k;
  final String userId;

  @override
  ConsumerState<StaffPersonSheet> createState() => _StaffPersonSheetState();
}

class _StaffPersonSheetState extends ConsumerState<StaffPersonSheet> {
  bool _busy = false;
  bool _dialogOpen = false;
  String? _error;

  ({CommunityKey k, String userId}) get _key => (k: widget.k, userId: widget.userId);

  /// Still the key this sheet was opened under (nothing changed in the session or the organization since).
  /// Takes the container, so it is safe after an await, when the sheet may be gone.
  bool _same(ProviderContainer c) => c.read(communityKeyProvider(widget.k.eventId)) == widget.k;

  /// The lists behind this sheet show what was just done, where they are on screen at all, and keep the pages and the place the
  /// organizer had reached: nothing is fetched again after an action that worked. Takes the container so it works after an await.
  void _showDone(ProviderContainer c, {required bool remove}) {
    final k = widget.k;
    if (c.exists(staffPeopleProvider(k))) {
      final n = c.read(staffPeopleProvider(k).notifier);
      if (remove) {
        n.markRemoved(widget.userId);
      } else {
        n.dropRestored(widget.userId);
      }
    }
    if (c.exists(staffPostsProvider(k))) c.read(staffPostsProvider(k).notifier).setAuthorState(widget.userId, remove ? 'REMOVED' : 'HIDDEN');
  }

  /// After a refusal (the person is gone, say) the lists are fetched again, once: that is what is true now.
  void _refetchLists(ProviderContainer c) {
    final k = widget.k;
    if (c.exists(staffPeopleProvider(k))) unawaited(c.read(staffPeopleProvider(k).notifier).refresh());
    if (c.exists(staffPostsProvider(k))) unawaited(c.read(staffPostsProvider(k).notifier).refresh());
  }

  Future<void> _act({required bool remove}) async {
    final c = ProviderScope.containerOf(context, listen: false);
    if (_busy || _dialogOpen || !_same(c)) return;
    final t = L10n.of(context);
    final messenger = ScaffoldMessenger.of(context);
    if (remove) {
      _dialogOpen = true;
      bool? ok;
      try {
        ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => CommunityKeyGuard(
            k: widget.k,
            child: AlertDialog(
              content: Text(t.personRemoveConfirm, key: const Key('personRemoveConfirmText')),
              actions: [
                TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(t.cancel)),
                FilledButton(key: const Key('personRemoveConfirm'), style: compactFilled, onPressed: () => Navigator.of(ctx).pop(true), child: Text(t.communityRemove)),
              ],
            ),
          ),
        );
      } finally {
        _dialogOpen = false;
      }
      if (ok != true || !mounted || _busy || !_same(c)) return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final api = ref.read(apiProvider);
    final k = widget.k;
    try {
      if (remove) {
        await api.staffRemovePerson(k.orgId, k.eventId, widget.userId);
      } else {
        await api.staffRestorePerson(k.orgId, k.eventId, widget.userId);
      }
      if (!_same(c)) return; // the organization or the session changed meanwhile: nothing of it is touched
      _showDone(c, remove: remove);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (!_same(c)) return;
      if (isCommunityGone(e)) {
        // The person is not there any more: the lists are fetched again, the neutral message is said, and the sheet closes (its
        // Remove would act on someone who is gone).
        _refetchLists(c);
        say(messenger, communityErrorText(t, e));
        if (mounted) removeOwnRoute(context);
        return;
      }
      if (mounted) {
        setState(() {
          _busy = false;
          _error = communityErrorText(t, e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final theme = Theme.of(context);
    final k = widget.k;
    // Read through the CURRENT key: what was fetched for any other key is nothing here (the guard around the sheet also removes the
    // sheet's own route the moment the key changes, so this is the second lock).
    final now = ref.watch(communityKeyProvider(k.eventId));
    if (now != k) return const SizedBox.shrink();
    // A person who is no longer there: the list they came from is fetched again (once, when the answer arrives).
    ref.listen<AsyncValue<StaffPerson>>(staffPersonProvider(_key), (prev, next) {
      if (next is AsyncError && isCommunityGone(next.error)) _refetchLists(ProviderScope.containerOf(context, listen: false));
    });
    final async = ref.watch(staffPersonProvider(_key));
    final p = ownedValue(async, now);
    final Widget body;
    if (p != null) {
      body = _person(t, theme, p);
    } else if (async.hasError && !async.isLoading) {
      final e = async.error!;
      body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(communityErrorText(t, e), key: const Key('personError'), style: theme.textTheme.bodyLarge),
        if (communityRetryable(e)) ...[
          const SizedBox(height: 12),
          // The organizer's own tap: it makes one new request, which counts as a view like any other.
          OutlinedButton(key: const Key('personRetry'), style: E360Buttons.outline, onPressed: () => ref.invalidate(staffPersonProvider(_key)), child: Text(t.retry)),
        ],
      ]);
    } else {
      body = const Padding(padding: EdgeInsets.symmetric(vertical: 32), child: Center(child: CircularProgressIndicator(key: Key('personLoading'))));
    }
    return PopScope(
      canPop: !_busy,
      child: SafeArea(
        child: SingleChildScrollView(
          key: const Key('personSheet'),
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: IconButton(key: const Key('personClose'), tooltip: t.communityClose, icon: const Icon(Icons.close), onPressed: _busy ? null : () => Navigator.of(context).pop()),
            ),
            body,
          ]),
        ),
      ),
    );
  }

  Widget _person(L10n t, ThemeData theme, StaffPerson p) {
    final work = [if (p.jobTitle != null) p.jobTitle!, if (p.company != null) p.company!].join(' · ');
    final name = p.name.isEmpty ? t.communityNoName : p.name;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _Photo(k: widget.k, person: p),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, key: const Key('personName'), style: theme.textTheme.titleLarge),
            if (p.removed) ...[
              const SizedBox(height: 6),
              E360Badge(t.communityRemovedTag, key: const Key('personRemovedTag')),
            ] else ...[
              if (work.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(work, style: theme.textTheme.bodyMedium)),
              if (p.headline != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(p.headline!, style: theme.textTheme.bodyMedium)),
              if (p.listedByDefault) Padding(padding: const EdgeInsets.only(top: 8), child: E360Badge(t.communityDefaultMark, key: const Key('personDefaultMark'))),
            ],
          ]),
        ),
      ]),
      if (!p.removed) ...[
        const SizedBox(height: 16),
        Text(t.personContacts, style: theme.textTheme.titleSmall),
        const SizedBox(height: 6),
        if (p.contacts.isEmpty)
          Text(t.personNoContacts, key: const Key('personNoContacts'), style: theme.textTheme.bodyMedium)
        else
          Column(key: const Key('personContacts'), crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final c in p.contacts)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(switch (c.kind) { 'EMAIL' => Icons.mail_outline, 'PHONE' => Icons.call_outlined, _ => Icons.link }, size: 20),
                  const SizedBox(width: 8),
                  Expanded(child: Text(c.label == null || c.label!.isEmpty ? c.value : '${c.label}: ${c.value}')),
                ]),
              ),
          ]),
      ],
      const SizedBox(height: 12),
      Text(p.removed ? t.personRestoreHint : t.personRemoveHint, style: theme.textTheme.bodySmall),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, key: const Key('personActionError'), style: TextStyle(color: theme.colorScheme.error))),
      const SizedBox(height: 12),
      OutlinedButton(
        key: Key(p.removed ? 'personRestore' : 'personRemove'),
        style: E360Buttons.outline,
        onPressed: _busy ? null : () => _act(remove: !p.removed),
        child: _busy
            ? Row(mainAxisSize: MainAxisSize.min, children: [
                const SizedBox(key: Key('personBusy'), width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                const SizedBox(width: 10),
                Flexible(child: Text(p.removed ? t.communityRestore : t.personRemove)),
              ])
            : Text(p.removed ? t.communityRestore : t.personRemove),
      ),
    ]);
  }
}

/// The person's picture, as bytes held in memory (an `Image.memory`, never a network or file image), asked for once while the sheet is
/// open and only when the person shows one. While it loads, or when it fails (no retry: nothing is asked for again), an initial stands in.
class _Photo extends ConsumerWidget {
  const _Photo({required this.k, required this.person});
  final CommunityKey k;
  final StaffPerson person;
  static const _size = 72.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final initial = person.name.isEmpty ? '·' : person.name.characters.first;
    final fallback = CircleAvatar(
      radius: _size / 2,
      backgroundColor: theme.colorScheme.surfaceContainerHighest,
      foregroundColor: theme.colorScheme.primary,
      child: Text(initial, style: theme.textTheme.titleLarge),
    );
    // Through the current key: another key's picture (or person) is not shown
    final now = ref.watch(communityKeyProvider(k.eventId));
    if (now != k) return const SizedBox.shrink();
    final path = person.removed ? null : person.photoUrl;
    if (path == null) return fallback;
    final photo = ownedValue(ref.watch(staffPhotoProvider((k: k, path: path))), now);
    if (photo == null) return fallback;
    return ClipOval(
      child: Image.memory(photo.bytes, key: const Key('personPhoto'), width: _size, height: _size, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, __, ___) => fallback),
    );
  }
}
