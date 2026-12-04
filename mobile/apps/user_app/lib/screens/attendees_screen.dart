import 'dart:async';

import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/community_providers.dart';
import '../app/community_text.dart';
import '../app/providers.dart';
import '../l10n/app_localizations.dart';
import '../widgets/community_gate.dart';
import '../widgets/community_section.dart';
import '../widgets/private_photo.dart';

/// Who's attending: my own state on top, a search, and the people who are listed. Fetched live every time, never saved.
class AttendeesScreen extends StatelessWidget {
  const AttendeesScreen({super.key, required this.eventId});
  final String eventId;

  @override
  Widget build(BuildContext context) => CommunityGate(
        eventId: eventId,
        from: '/event/$eventId/guide/attendees',
        title: L10n.of(context).communityAttendees,
        builder: (context, event, data) => _AttendeesBody(eventId: event.id),
      );
}

class _AttendeesBody extends ConsumerStatefulWidget {
  const _AttendeesBody({required this.eventId});
  final String eventId;

  @override
  ConsumerState<_AttendeesBody> createState() => _AttendeesBodyState();
}

class _AttendeesBodyState extends ConsumerState<_AttendeesBody> {
  final _ctl = TextEditingController();
  Timer? _debounce;
  String _q = '';
  bool _leaving = false;

  /// I hid myself (or joined) here: my own row goes (or stays) at once, before the list is fetched again.
  bool? _iAmListed;

  @override
  void dispose() {
    _debounce?.cancel();
    _ctl.dispose();
    super.dispose();
  }

  void _search(String v, {bool now = false}) {
    _debounce?.cancel();
    void apply() {
      final q = v.trim();
      if (mounted && q != _q) setState(() => _q = q);
    }

    if (now) {
      apply();
    } else {
      _debounce = Timer(const Duration(milliseconds: 350), apply);
    }
  }

  void _leave(String to) {
    if (_leaving) return;
    _leaving = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.go(to);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final theme = Theme.of(context);
    final id = widget.eventId;
    final me = ref.watch(sessionProvider).value?.id;
    final state = ref.watch(communityStateProvider(id));
    final people = ref.watch(peopleProvider((eventId: id, q: _q)));
    final peopleValue = ref.owned(people); // nobody else's list, whatever the provider still holds
    final stateValue = ref.owned(state);

    final err = people.hasError && peopleValue == null ? people.error : null;
    if (err is ApiException && (err.isForbidden || err.isNotFound || err.isUnauthorized)) {
      _leave('/event/$id/guide'); // no ticket any more, or community went off: back to the guide, which sorts out where to go
    }

    Widget stateBlock(Widget child) => Padding(padding: const EdgeInsets.symmetric(vertical: 24), child: Center(child: child));
    Widget message(String text, {VoidCallback? retry}) => stateBlock(Column(mainAxisSize: MainAxisSize.min, children: [
          Text(text, textAlign: TextAlign.center, style: theme.textTheme.bodyLarge),
          if (retry != null) ...[
            const SizedBox(height: 12),
            OutlinedButton(key: const Key('attendeesRetry'), style: E360Buttons.outline, onPressed: retry, child: Text(t.retry)),
          ],
        ]));

    final items = [for (final p in peopleValue?.items ?? const <CommunityPerson>[]) if (!(p.userId == me && _iAmListed == false)) p];
    final next = peopleValue?.next;
    final List<Widget> rest;
    if (peopleValue == null) {
      if (err is ApiException && err.isGone) {
        rest = [message(t.communityClosed)];
      } else if (people.hasError) {
        final limited = rateLimitText(t, err);
        void retry() => ref.invalidate(peopleProvider((eventId: id, q: _q)));
        rest = [limited != null ? message(limited, retry: isViewLimit(err) ? null : retry) : message(t.communityConnect, retry: retry)];
      } else {
        rest = [stateBlock(const CircularProgressIndicator())];
      }
    } else if (items.isEmpty && next == null) {
      rest = [message(_q.isEmpty ? t.attendeesEmpty : t.attendeesNoMatch(_q))];
    } else {
      rest = [
        for (final p in items) _PersonRow(person: p, mine: p.userId == me, onTap: () => context.push(p.userId == me ? '/profile/me' : '/event/$id/guide/attendee/${Uri.encodeComponent(p.userId)}')),
        if (next != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (peopleValue.moreFailed) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(actionFailedText(t, peopleValue.moreError), textAlign: TextAlign.center, style: TextStyle(color: theme.colorScheme.error))),
              OutlinedButton(
                key: const Key('attendeesMore'),
                style: E360Buttons.outline,
                onPressed: () => ref.read(peopleProvider((eventId: id, q: _q)).notifier).loadMore(),
                child: Text(t.attendeesMore),
              ),
            ]),
          ),
      ];
    }

    return Scaffold(
      appBar: AppBar(automaticallyImplyLeading: !SideRailScope.activeOf(context), toolbarHeight: communityBarHeight(context), title: communityTitle(t.communityAttendees)),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.read(privatePhotoProvider.notifier).retryFailed();
          ref.invalidate(communityStateProvider(id));
          ref.invalidate(peopleProvider((eventId: id, q: _q)));
          await ref.read(peopleProvider((eventId: id, q: _q)).future).catchError((_) => const PeopleState());
        },
        child: ListView(
          key: const Key('attendeesList'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            if (stateValue case final s?) ...[MyListingCard(eventId: id, state: s, onApplied: (a) => setState(() => _iAmListed = a.listingState == 'LISTED')), const SizedBox(height: 12)],
            TextField(
              key: const Key('attendeesSearch'),
              controller: _ctl,
              maxLength: 60,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: t.attendeesSearch,
                counterText: '',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _ctl.text.isEmpty
                    ? null
                    : IconButton(
                        key: const Key('attendeesSearchClear'),
                        tooltip: MaterialLocalizations.of(context).deleteButtonTooltip,
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          _ctl.clear();
                          _search('', now: true);
                          setState(() {});
                        },
                      ),
              ),
              onChanged: (v) {
                setState(() {});
                _search(v);
              },
              onSubmitted: (v) => _search(v, now: true),
            ),
            const SizedBox(height: 8),
            ...rest,
          ],
        ),
      ),
    );
  }
}

class _PersonRow extends StatelessWidget {
  const _PersonRow({required this.person, required this.mine, required this.onTap});
  final CommunityPerson person;
  final bool mine;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final theme = Theme.of(context);
    final p = person;
    final work = [if ((p.jobTitle ?? '').isNotEmpty) p.jobTitle!, if ((p.company ?? '').isNotEmpty) p.company!].join(' · ');
    return InkWell(
      key: Key('attendee-${p.userId}'),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            PrivatePhoto(p.photoUrl, name: p.name),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(mine ? '${p.name} · ${t.communityYou}' : p.name, style: theme.textTheme.titleSmall),
                if (work.isNotEmpty) Text(work, style: theme.textTheme.bodyMedium),
                if ((p.headline ?? '').isNotEmpty) Text(p.headline!, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
              ]),
            ),
            const Icon(Icons.chevron_right),
          ]),
        ),
      ),
    );
  }
}
