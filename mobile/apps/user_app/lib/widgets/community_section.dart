import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/community_providers.dart';
import '../app/community_text.dart';
import '../app/format.dart';
import '../app/providers.dart';
import '../l10n/app_localizations.dart';
import 'private_photo.dart';

/// The guide's Community block: my own state on the attendee list, then one entry per feature that is on and not empty (Who's attending,
/// Companies, Needs and leads). [community] is null when the state could not be read ([failed]: "Connect to see this") or the holder is
/// refused (nothing is shown then). [companies] are the event's companies (saved with it, so they show offline too).
class CommunitySection extends StatelessWidget {
  const CommunitySection({super.key, required this.eventId, required this.community, required this.failed, required this.lang, this.companies = const []});
  final String eventId;
  final CommunityState? community;
  final bool failed;
  final String lang;
  final List<EventCompany> companies;

  /// Whether there is anything to draw.
  bool get visible {
    final c = community;
    if (c == null) return failed;
    return (c.readable && (hasPeopleEntry(c) || hasNeedsEntry(c))) || companies.isNotEmpty;
  }

  /// Needs and leads is switched on and can still be read (it is there to post in even while it is empty).
  static bool hasNeedsEntry(CommunityState c) => c.needsLeads && c.readable;

  static bool hasPeopleEntry(CommunityState c) => c.people > 0 || c.canJoin || c.listingState == 'LISTED' || c.listingState == 'REMOVED';

  @override
  Widget build(BuildContext context) {
    if (!visible) return const SizedBox.shrink();
    final t = L10n.of(context);
    final theme = Theme.of(context);
    final c = community;
    return Padding(
      key: const Key('guideCommunity'),
      padding: const EdgeInsets.only(top: 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(t.communityTitle, style: theme.textTheme.titleLarge),
        const SizedBox(height: 12),
        if (c == null)
          Text(t.communityConnect, key: const Key('communityConnect'), style: theme.textTheme.bodyMedium)
        else if (c.readable) ...[
          MyListingCard(eventId: eventId, state: c),
          if (c.people > 0 || c.listingState == 'LISTED')
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: CommunityEntry(
                key: const Key('communityAttendeesEntry'),
                icon: Icons.groups_outlined,
                label: t.communityAttendeesCount(formatCount(c.people, lang)),
                onTap: () => context.push('/event/${Uri.encodeComponent(eventId)}/guide/attendees'),
              ),
            ),
        ],
        if (companies.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: CommunityEntry(
              key: const Key('communityCompaniesEntry'),
              icon: Icons.business_outlined,
              label: t.communityCompaniesCount(formatCount(companies.length, lang)),
              onTap: () => context.push('/event/${Uri.encodeComponent(eventId)}/guide/companies'),
            ),
          ),
        if (c != null && CommunitySection.hasNeedsEntry(c))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: CommunityEntry(
              key: const Key('communityNeedsEntry'),
              icon: Icons.handshake_outlined,
              label: c.needs + c.offers > 0 ? t.communityNeedsCount(formatCount(c.needs + c.offers, lang)) : t.communityNeeds,
              onTap: () => context.push('/event/${Uri.encodeComponent(eventId)}/guide/needs'),
            ),
          ),
      ]),
    );
  }
}

/// One tappable row of the Community block (outlined card, chevron).
class CommunityEntry extends StatelessWidget {
  const CommunityEntry({super.key, required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: theme.colorScheme.outlineVariant)),
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(children: [
              Icon(icon, color: theme.colorScheme.primary),
              const SizedBox(width: 12),
              Expanded(child: Text(label, style: theme.textTheme.titleSmall)),
              const Icon(Icons.chevron_right),
            ]),
          ),
        ),
      ),
    );
  }
}

/// My state on an event's attendee list: "Join the list", or "You are listed · Hide me" ("You are listed by name · Hide me" when the event
/// listed me by default), or nothing but a note when the organizer removed me. Joining and hiding refresh everything that shows them.
class MyListingCard extends ConsumerStatefulWidget {
  const MyListingCard({super.key, required this.eventId, required this.state, this.onApplied});
  final String eventId;
  final CommunityState state;

  /// Called with the state the server answered with, as soon as a join or hide went through (before the lists are fetched again).
  final ValueChanged<CommunityState>? onApplied;

  @override
  ConsumerState<MyListingCard> createState() => _MyListingCardState();
}

class _MyListingCardState extends ConsumerState<MyListingCard> {
  bool _busy = false;
  String? _error;

  /// What the server answered to my last join or hide: shown at once, until a newer state comes in from the refresh.
  CommunityState? _applied;

  @override
  void didUpdateWidget(MyListingCard old) {
    super.didUpdateWidget(old);
    if (!identical(old.state, widget.state)) _applied = null;
  }

  void _apply(CommunityState s) {
    setState(() => _applied = s);
    widget.onApplied?.call(s);
  }

  Future<void> _join() async {
    final s = await showJoinSheet(context, widget.eventId);
    if (s != null && mounted) _apply(s);
  }

  Future<void> _hide() async {
    if (_busy) return;
    final t = L10n.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final s = await setListedAndRefresh(ref, widget.eventId, false);
      if (mounted) _apply(s);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = actionFailedText(t, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final theme = Theme.of(context);
    final s = _applied ?? widget.state;
    Widget card(List<Widget> children) => Material(
          color: theme.colorScheme.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: theme.colorScheme.outlineVariant)),
          child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children)),
        );
    final error = _error == null ? null : Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, key: const Key('communityError'), style: TextStyle(color: theme.colorScheme.error)));

    if (s.listingState == 'REMOVED') {
      return card([Text(t.communityRemoved, key: const Key('communityRemoved'), style: theme.textTheme.bodyMedium)]);
    }
    if (s.listingState == 'LISTED') {
      final byDefault = s.listingSource == 'DEFAULT';
      return card([
        Row(children: [
          Icon(Icons.check_circle_outline, color: theme.colorScheme.primary),
          const SizedBox(width: 10),
          Expanded(child: Text(byDefault ? t.communityListedByName : t.communityListed, key: const Key('communityListedLine'), style: theme.textTheme.titleSmall)),
        ]),
        const SizedBox(height: 10),
        OutlinedButton(
          key: const Key('communityHide'),
          style: E360Buttons.outline,
          onPressed: _busy ? null : _hide,
          child: _busy ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)) : Text(t.communityHideMe),
        ),
        // Hiding takes my posts off the lists too: said where "Hide me" is, when there are posts to hide.
        if (s.myOpenPosts > 0) Padding(padding: const EdgeInsets.only(top: 6), child: Text(t.communityPostsHidden, key: const Key('communityPostsHidden'), style: theme.textTheme.bodySmall)),
        ?error,
      ]);
    }
    if (!s.canJoin) return const SizedBox.shrink(); // the list has closed
    return card([
      Text(t.communityJoinBody, style: theme.textTheme.bodyMedium),
      const SizedBox(height: 10),
      OutlinedButton(
        key: const Key('communityJoin'),
        style: E360Buttons.outline,
        onPressed: _join,
        child: Text(t.communityJoin),
      ),
    ]);
  }
}

/// The sheet that shows exactly what other attendees will see, then joins the list. With no name on the account it asks for one first
/// (saved to the profile). Returns the state the server answered with when the person joined.
Future<CommunityState?> showJoinSheet(BuildContext context, String eventId) => showModalBottomSheet<CommunityState>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => JoinSheet(eventId: eventId),
    );

class JoinSheet extends ConsumerStatefulWidget {
  const JoinSheet({super.key, required this.eventId});
  final String eventId;

  @override
  ConsumerState<JoinSheet> createState() => _JoinSheetState();
}

class _JoinSheetState extends ConsumerState<JoinSheet> {
  final _name = TextEditingController();
  bool _askName = false; // the server said NAME_REQUIRED although the profile looked fine
  bool _busy = false;
  String? _error;
  String? _nameError;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _join(bool needName) async {
    final t = L10n.of(context);
    String? name;
    if (needName) {
      name = _name.text.trim();
      final bad = name.isEmpty ? t.profileNameRequired : (isPhoneLike(name) ? t.profileNamePhone : (name.runes.length > 60 ? t.profileNameLong : null));
      if (bad != null) {
        setState(() => _nameError = bad);
        return;
      }
    }
    setState(() {
      _busy = true;
      _error = null;
      _nameError = null;
    });
    final navigator = Navigator.of(context);
    try {
      if (name != null) {
        try {
          await ref.read(apiProvider).saveProfile({'displayName': name});
        } on ApiException catch (e) {
          if (e.status == 400) {
            // The server is the authority on what counts as a name; its refusal is shown in our words.
            if (mounted) setState(() => _nameError = saveRefusal(t, e).general);
            return;
          }
          rethrow;
        }
        ref.invalidate(myProfileProvider);
      }
      final s = await setListedAndRefresh(ref, widget.eventId, true);
      if (mounted) navigator.pop(s);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        if (e.reasonCode == 'NAME_REQUIRED') {
          _askName = true;
        } else if (e.reasonCode == 'LISTING_REMOVED') {
          _error = t.communityRemoved;
        } else if (e.reasonCode == 'COMMUNITY_CLOSED') {
          _error = t.communityClosed;
        } else {
          _error = actionFailedText(t, e);
        }
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final theme = Theme.of(context);
    final profile = ref.watch(myProfileProvider);
    final mine = ref.owned(profile);
    Widget body;
    if (mine == null) {
      body = profile.hasError
          ? MessageView(icon: Icons.wifi_off, message: t.loadError, actionLabel: t.retry, onAction: () => ref.invalidate(myProfileProvider))
          : const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()));
    } else {
      final p = mine;
      final needName = _askName || (p.displayName ?? '').trim().isEmpty;
      final shown = <Widget>[];
      if (!needName) {
        Widget line(String text, {Key? key}) => Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(text, key: key, style: theme.textTheme.bodyLarge));
        shown.add(line(p.displayName!.trim(), key: const Key('joinShowsName')));
        if (p.showCompany && (p.company ?? '').isNotEmpty) shown.add(line(p.company!, key: const Key('joinShowsCompany')));
        if (p.showJobTitle && (p.jobTitle ?? '').isNotEmpty) shown.add(line(p.jobTitle!, key: const Key('joinShowsJobTitle')));
        if (p.showHeadline && (p.headline ?? '').isNotEmpty) shown.add(line(p.headline!, key: const Key('joinShowsHeadline')));
        if (p.showPhoto && p.photoUrl != null) {
          shown.add(Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(children: [
              PrivatePhoto(p.photoUrl, name: p.displayName!, size: 40),
              const SizedBox(width: 10),
              Expanded(child: Text(t.joinYourPhoto, key: const Key('joinShowsPhoto'), style: theme.textTheme.bodyLarge)),
            ]),
          ));
        }
        var i = 0;
        for (final c in p.contacts.where((c) => c.show)) {
          shown.add(line('${_kindLabel(t, c.kind)}: ${c.value}${(c.label ?? '').isEmpty ? '' : ' (${c.label})'}', key: Key('joinShowsContact-${i++}')));
        }
      }
      final onlyName = !needName && shown.length == 1;
      body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (needName) ...[
          Text(t.joinNameNeeded, style: theme.textTheme.bodyLarge),
          const SizedBox(height: 12),
          TextField(
            key: const Key('joinNameField'),
            controller: _name,
            maxLength: 60,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(labelText: t.profileName, errorText: _nameError, counterText: ''),
            onChanged: (_) {
              if (_nameError != null) setState(() => _nameError = null);
            },
          ),
        ] else ...[
          Text(t.joinShows, style: theme.textTheme.titleSmall),
          const SizedBox(height: 10),
          ...shown,
          if (onlyName) Text(t.joinNameOnly, key: const Key('joinNameOnly'), style: theme.textTheme.bodySmall),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              key: const Key('joinEditProfile'),
              onPressed: () {
                Navigator.of(context).pop();
                context.push('/profile/me');
              },
              child: Text(t.joinEditProfile),
            ),
          ),
        ],
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, key: const Key('joinError'), style: TextStyle(color: theme.colorScheme.error))),
        const SizedBox(height: 14),
        FilledButton(
          key: const Key('joinSubmit'),
          style: E360Buttons.gold.copyWith(minimumSize: const WidgetStatePropertyAll(Size.fromHeight(54))),
          onPressed: _busy ? null : () => _join(needName),
          child: _busy
              ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: E360Colors.goldInk))
              : Text(needName ? t.joinSaveAndJoin : t.communityJoin),
        ),
      ]);
    }
    return SingleChildScrollView(
      key: const Key('joinSheet'),
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(t.communityJoin, style: theme.textTheme.titleLarge),
        const SizedBox(height: 12),
        body,
      ]),
    );
  }
}

/// "Email", "Phone" or "Link" in the app language.
String _kindLabel(L10n t, String kind) => switch (kind) {
      'EMAIL' => t.contactEmail,
      'PHONE' => t.contactPhone,
      _ => t.contactLink,
    };

/// Same labels for the other screens.
String contactKindLabel(L10n t, String kind) => _kindLabel(t, kind);
