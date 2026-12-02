import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart' show E360Buttons, MessageView;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/providers.dart';
import '../l10n/app_localizations.dart';
import 'event/announce_tab.dart';
import 'event/common.dart' show say;
import 'event/community_tab.dart';
import 'event/door_tab.dart';
import 'event/guests_tab.dart';
import 'event/overview_tab.dart';
import 'event/promos_tab.dart';
import 'event/sales_tab.dart';
import 'event/seats_tab.dart';

export 'event/overview_tab.dart' show StatTile, orderStatusLabel;

/// One event: live overview, guests, seats (only with a seat map), sales, door codes, announcements and promo codes.
class EventScreen extends ConsumerStatefulWidget {
  const EventScreen({super.key, required this.eventId, this.orgId, this.initialTab, this.communityView});
  final String eventId;

  /// From a link (a notice): the organization the event belongs to. When the organizer is a member of it, it is selected first.
  final String? orgId;

  /// From a link: the tab to open (only `community` is known). It opens only if the tab exists for this event and this member.
  final String? initialTab;

  /// From a link: `posts` opens the Posts view of the Community tab, anything else People.
  final String? communityView;

  @override
  ConsumerState<EventScreen> createState() => _EventScreenState();
}

class _EventScreenState extends ConsumerState<EventScreen> with TickerProviderStateMixin {
  TabController? _tabs;
  List<String> _ids = const [];
  // Replaced controllers wait here until the frame is done; disposed with the screen at the latest.
  final _retired = <TabController>[];
  // Bumped by Overview's "All orders": the Sales tab then shows its Orders view.
  final _openOrders = ValueNotifier<int>(0);
  // Bumped when the Sales tab becomes the visible tab again: it then fetches fresh totals and orders.
  final _salesShown = ValueNotifier<int>(0);
  int _lastIndex = 0;
  // The Sales tab keeps its search, filter and scroll when the Seats tab appears and the pages are rebuilt.
  final _salesKey = GlobalKey();
  // Likewise the Seats tab (its selection, zoom and view), which itself appears only once the seating data is in.
  final _seatsKey = GlobalKey();
  // The tab a link asked for, until it exists (the event's settings are still loading) or is known not to.
  late String? _pendingTab = widget.initialTab;
  // The organization a link asked for is the selected one (or the screen says it is not available).
  bool _orgReady = false, _switching = false;
  // The organization this screen was opened under (a link's, else the selected one at the first build). If the selected organization
  // is another one later (a notice switched it while this screen waited underneath), the screen is not available: it is never
  // re-pointed at the new organization.
  String? _pinned;

  @override
  void dispose() {
    _tabs?.removeListener(_onTab);
    _openOrders.dispose();
    _salesShown.dispose();
    _tabs?.dispose();
    for (final c in _retired) {
      c.dispose();
    }
    _retired.clear();
    super.dispose();
  }

  /// The Seats tab appears once the seating data says there is a map. The controller is replaced then,
  /// landing on the same tab as before, so the open tab is not reset.
  TabController _controllerFor(List<String> ids) {
    final old = _tabs;
    if (old != null && listEquals(_ids, ids)) return old;
    final current = old == null ? null : _ids[old.index];
    var index = current == null ? 0 : ids.indexOf(current).clamp(0, ids.length - 1);
    if (_pendingTab != null && ids.contains(_pendingTab)) {
      index = ids.indexOf(_pendingTab!);
      _pendingTab = null;
    }
    final next = TabController(length: ids.length, vsync: this, initialIndex: index);
    old?.removeListener(_onTab);
    _tabs = next;
    _ids = ids;
    _lastIndex = next.index;
    next.addListener(_onTab);
    if (old != null) {
      _retired.add(old);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_retired.remove(old)) old.dispose();
      });
    }
    return next;
  }

  void _onTab() {
    final c = _tabs;
    if (c == null) return;
    _pendingTab = null; // the organizer chose a tab: the link no longer decides
    if (c.index != _lastIndex && c.index == _ids.indexOf('sales')) _salesShown.value++;
    _lastIndex = c.index;
  }

  void _openSales() {
    final c = _tabs;
    final i = _ids.indexOf('sales');
    if (c == null || i < 0) return;
    _openOrders.value++;
    c.animateTo(i);
  }

  /// The whole screen says it is not available (nothing is fetched, no tab is built), with a way back to the events list.
  Widget _notAvailable(BuildContext context, L10n t) => Scaffold(
        appBar: AppBar(),
        body: Column(children: [
          Expanded(child: MessageView(icon: Icons.info_outline, message: t.notAvailable)),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            child: OutlinedButton(key: const Key('eventBackToEvents'), style: E360Buttons.outline, onPressed: () => context.go('/'), child: Text(t.events)),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final lang = ref.watch(langProvider);
    final org = ref.watch(currentOrgProvider);
    final eventId = widget.eventId;
    final event = ref.watch(orgEventsProvider).value?.where((e) => e.id == eventId).firstOrNull;
    if (org == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final wanted = widget.orgId;
    _pinned ??= wanted ?? org.id;
    if (_orgReady || wanted == null) {
      if (org.id != _pinned) return _notAvailable(context, t);
    }
    if (wanted != null && !_orgReady) {
      if (org.id == wanted) {
        _orgReady = true;
      } else if ((ref.watch(sessionProvider).value ?? const <OrgMembership>[]).any((o) => o.id == wanted)) {
        // A notice of another organization of this organizer: that one is selected first.
        if (!_switching) {
          _switching = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) ref.read(selectedOrgIdProvider.notifier).select(wanted);
          });
        }
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      } else {
        // Not a member of that organization: nothing is shown, and nothing is fetched, for it.
        return _notAvailable(context, t);
      }
    }
    final k = (orgId: org.id, eventId: eventId);
    // A failed fetch keeps the tab (with a retry) rather than hiding it on an event that has a map.
    final seating = ref.watch(orgSeatingProvider(k));
    final hasSeats = seating.hasValue ? seating.value!.hasMap : seating.hasError;
    // The Community tab is for owners and managers (the staff routes refuse finance) and only while the event's community is on. While
    // the event's settings load, or when they fail, it reads as off.
    final detail = ref.watch(orgEventDetailProvider(k));
    // A refused refresh of the settings (the member may not see the event's community any more) reads as off, like a switched-off one.
    final detailRefused = detail.hasError && !detail.isLoading && detail.error is ApiException && ((detail.error as ApiException).status == 403 || (detail.error as ApiException).status == 404);
    final communityOn = org.canEdit && !detailRefused && detail.value?.community == true;
    final ids = ['overview', 'guests', if (communityOn) 'community', if (hasSeats) 'seats', 'sales', 'door', 'announce', 'promos'];
    final controller = _controllerFor(ids);
    if (_pendingTab == 'community' && !communityOn && (!org.canEdit || detail.hasValue || detail.hasError)) {
      _pendingTab = null; // a link to the Community tab of an event that has none (any more) for this member: said once
      final messenger = ScaffoldMessenger.of(context);
      final text = t.communityUnavailable;
      WidgetsBinding.instance.addPostFrameCallback((_) => say(messenger, text));
    }
    return Scaffold(
      appBar: AppBar(
        // Opened by a notice that replaced the stack: nothing to go back to, so the events list is one tap away
        leading: Navigator.canPop(context) ? null : IconButton(key: const Key('eventHome'), tooltip: t.events, icon: const Icon(Icons.arrow_back), onPressed: () => context.go('/')),
        title: Text(event == null ? '' : pickLang(lang, event.title, event.titleMy), maxLines: 1, overflow: TextOverflow.ellipsis),
        bottom: TabBar(controller: controller, isScrollable: true, tabAlignment: TabAlignment.start, tabs: [
          Tab(key: const Key('tabOverview'), text: t.tabOverview),
          Tab(key: const Key('tabGuests'), text: t.tabGuests),
          if (communityOn) Tab(key: const Key('tabCommunity'), text: t.communityTab),
          if (hasSeats) Tab(key: const Key('tabSeats'), text: t.tabSeats),
          Tab(key: const Key('tabSales'), text: t.tabSales),
          Tab(key: const Key('tabDoor'), text: t.tabDoor),
          Tab(key: const Key('tabAnnounce'), text: t.tabAnnounce),
          Tab(key: const Key('tabPromos'), text: t.tabPromos),
        ]),
      ),
      body: TabBarView(controller: controller, children: [
        OverviewTab(k: k, onAllOrders: _openSales),
        GuestsTab(k: k, canEdit: org.canEdit, event: event),
        if (communityOn) CommunityTab(k: k, detail: detail.value!, initialView: widget.communityView == 'posts' ? CommunityView.posts : CommunityView.people),
        if (hasSeats) SeatsTab(key: _seatsKey, k: k, canEdit: org.canEdit),
        SalesTab(key: _salesKey, k: k, openOrders: _openOrders, shown: _salesShown),
        DoorTab(k: k, canEdit: org.canEdit),
        AnnounceTab(k: k, canEdit: org.canEdit),
        PromosTab(k: k, canEdit: org.canEdit),
      ]),
    );
  }
}
