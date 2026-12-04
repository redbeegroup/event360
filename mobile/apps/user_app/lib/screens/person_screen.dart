import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/community_providers.dart';
import '../app/community_text.dart';
import '../app/guide_providers.dart';
import '../l10n/app_localizations.dart';
import '../widgets/community_gate.dart';
import '../widgets/community_section.dart' show contactKindLabel;
import '../widgets/private_photo.dart';

/// One attendee: what they chose to show, with contact details that open mail, the dialler or the browser. Live, never saved.
class PersonScreen extends StatelessWidget {
  const PersonScreen({super.key, required this.eventId, required this.userId});
  final String eventId;
  final String userId;

  @override
  Widget build(BuildContext context) => CommunityGate(
        eventId: eventId,
        from: '/event/$eventId/guide/attendee/$userId',
        title: L10n.of(context).communityAttendees,
        builder: (context, event, data) => _PersonBody(eventId: event.id, userId: userId),
      );
}

class _PersonBody extends ConsumerStatefulWidget {
  const _PersonBody({required this.eventId, required this.userId});
  final String eventId;
  final String userId;

  @override
  ConsumerState<_PersonBody> createState() => _PersonBodyState();
}

class _PersonBodyState extends ConsumerState<_PersonBody> {
  bool _leaving = false;

  void _leave(String to) {
    if (_leaving) return;
    _leaving = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.go(to);
    });
  }

  Future<void> _open(ProfileContact c) async {
    final uri = contactUri(c);
    if (uri == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final failed = L10n.of(context).openFailed;
    var ok = false;
    try {
      ok = await ref.read(urlOpenerProvider)(uri);
    } catch (_) {}
    if (!ok) messenger.showSnackBar(SnackBar(content: Text(failed)));
  }

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final theme = Theme.of(context);
    final key = (eventId: widget.eventId, userId: widget.userId);
    final person = ref.watch(personProvider(key));
    Widget scaffold(Widget body, {String? title}) => Scaffold(appBar: AppBar(automaticallyImplyLeading: !SideRailScope.activeOf(context), toolbarHeight: communityBarHeight(context), title: communityTitle(title ?? t.communityAttendees)), body: body);

    final p = ref.owned(person);
    if (p == null) {
      final e = person.error;
      if (e is ApiException) {
        if (e.isForbidden || e.isUnauthorized) {
          _leave('/event/${widget.eventId}/guide');
          return scaffold(const Center(child: CircularProgressIndicator()));
        }
        if (e.isNotFound) return scaffold(MessageView(icon: Icons.person_off_outlined, message: t.personGone));
        if (e.isGone) return scaffold(MessageView(icon: Icons.lock_clock, message: t.communityClosed));
      }
      final limited = rateLimitText(t, e);
      if (limited != null) {
        // Too many requests: said as it is, never as a lost connection. Today's view limit has nothing to retry until tomorrow.
        return scaffold(Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(limited, key: const Key('personLimited'), textAlign: TextAlign.center, style: theme.textTheme.bodyLarge),
              if (!isViewLimit(e)) ...[
                const SizedBox(height: 16),
                OutlinedButton(key: const Key('personRetry'), style: E360Buttons.outline, onPressed: () => ref.invalidate(personProvider(key)), child: Text(t.retry)),
              ],
            ]),
          ),
        ));
      }
      if (person.hasError) {
        return scaffold(MessageView(icon: Icons.wifi_off, message: t.communityConnect, actionLabel: t.retry, onAction: () => ref.invalidate(personProvider(key))));
      }
      return scaffold(const Center(child: CircularProgressIndicator()));
    }

    final work = [if ((p.jobTitle ?? '').isNotEmpty) p.jobTitle!, if ((p.company ?? '').isNotEmpty) p.company!].join(' · ');
    final empty = work.isEmpty && (p.headline ?? '').isEmpty && p.photoUrl == null && p.contacts.isEmpty;

    Widget contact(int i, ProfileContact c) {
      final uri = contactUri(c);
      final label = (c.label ?? '').isNotEmpty ? c.label! : contactKindLabel(t, c.kind);
      final icon = switch (c.kind) { 'EMAIL' => Icons.mail_outline, 'PHONE' => Icons.call_outlined, _ => Icons.open_in_new };
      // On the web build a phone number is selectable text (no dialler); mail and links still open.
      final selectable = kIsWeb && c.kind == 'PHONE';
      final text = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: theme.textTheme.bodySmall),
        selectable ? SelectableText(c.value, key: Key('contactValue-$i'), style: theme.textTheme.titleMedium) : Text(c.value, style: theme.textTheme.titleMedium),
      ]);
      final row = Row(children: [Icon(icon, color: uri != null && !selectable ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant), const SizedBox(width: 12), Expanded(child: text)]);
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: uri == null || selectable
              ? Padding(padding: const EdgeInsets.all(12), child: row)
              : InkWell(
                  key: Key('contact-$i'),
                  onTap: () => _open(c),
                  child: Semantics(
                    button: true,
                    label: '${contactKindLabel(t, c.kind)}: ${c.value}',
                    child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 48), child: Padding(padding: const EdgeInsets.all(12), child: row)),
                  ),
                ),
        ),
      );
    }

    return scaffold(
      title: p.name,
      ListView(
        key: const Key('personPage'),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        children: [
          Center(child: PrivatePhoto(p.photoUrl, name: p.name, size: 96)),
          const SizedBox(height: 12),
          Text(p.name, key: const Key('personName'), textAlign: TextAlign.center, style: theme.textTheme.headlineSmall),
          if (work.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(work, key: const Key('personWork'), textAlign: TextAlign.center, style: theme.textTheme.bodyLarge)),
          if ((p.headline ?? '').isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: Text(p.headline!, key: const Key('personHeadline'), textAlign: TextAlign.center, style: theme.textTheme.bodyMedium)),
          if (empty) Padding(padding: const EdgeInsets.only(top: 16), child: Text(t.personNoDetails(p.name), key: const Key('personEmpty'), textAlign: TextAlign.center, style: theme.textTheme.bodyMedium)),
          if (p.contacts.isNotEmpty) ...[
            const SizedBox(height: 24),
            Text(t.personContact, style: theme.textTheme.titleLarge),
            const SizedBox(height: 12),
            for (final (i, c) in p.contacts.indexed) contact(i, c),
          ],
        ],
      ),
    );
  }
}
