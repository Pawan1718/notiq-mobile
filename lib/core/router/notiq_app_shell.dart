import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../realtime/inbox_realtime_service.dart';
import '../../features/inbox/inbox_repository.dart';

/// One navigation surface shared by the four existing tenant routes.
class NotiqAppShell extends ConsumerStatefulWidget {
  const NotiqAppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<NotiqAppShell> createState() => _NotiqAppShellState();
}

class _NotiqAppShellState extends ConsumerState<NotiqAppShell> with WidgetsBindingObserver {
  int? lastUnread;
  Timer? _unreadRefresh;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    _unreadRefresh?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) ref.invalidate(inboxUnreadCountsProvider);
  }

  static const destinations = <NavigationDestination>[
    NavigationDestination(
      icon: Icon(Icons.grid_view_outlined),
      selectedIcon: Icon(Icons.grid_view_rounded),
      label: 'Home',
    ),
    NavigationDestination(
      icon: Icon(Icons.chat_bubble_outline_rounded),
      selectedIcon: Icon(Icons.chat_bubble_rounded),
      label: 'Inbox',
    ),
    NavigationDestination(
      icon: Icon(Icons.campaign_outlined),
      selectedIcon: Icon(Icons.campaign_rounded),
      label: 'Campaigns',
    ),
    NavigationDestination(
      icon: Icon(Icons.people_outline_rounded),
      selectedIcon: Icon(Icons.people_rounded),
      label: 'Contacts',
    ),
    NavigationDestination(
      icon: Icon(Icons.more_horiz_rounded),
      selectedIcon: Icon(Icons.more_horiz_rounded),
      label: 'More',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final navigationShell = widget.navigationShell;
    ref.listen(inboxRealtimeProvider, (_, next) {
      if (next.valueOrNull != null) {
        _unreadRefresh ??= Timer(const Duration(milliseconds: 250), () {
          _unreadRefresh = null;
          if (mounted) ref.invalidate(inboxUnreadCountsProvider);
        });
      }
    });
    ref.listen(inboxUnreadCountsProvider, (_, next) {
      final counts = next.asData?.value;
      if (counts == null) return;
      final total = counts.values.fold<int>(0, (sum, count) => sum + count);
      final previous = lastUnread;
      lastUnread = total;
      if (previous == null || total <= previous || navigationShell.currentIndex == 1 ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }
      final messenger = ScaffoldMessenger.maybeOf(context);
      messenger?.hideCurrentSnackBar();
      messenger?.showSnackBar(SnackBar(
        content: const Text('New unread conversations'),
        action: SnackBarAction(label: 'Inbox', onPressed: () {
          if (mounted) widget.navigationShell.goBranch(1);
        }),
      ));
    });
    final counts = ref.watch(inboxUnreadCountsProvider).valueOrNull;
    final unread = counts?.values.fold<int>(0, (sum, count) => sum + count);
    Widget inboxIcon(IconData icon) => unread != null && unread > 0
      ? Badge(label: Text(unread > 99 ? '99+' : '$unread'), child: Icon(icon))
      : Icon(icon);
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surface,
          border: Border(
            top: BorderSide(color: colors.outlineVariant.withValues(alpha: .6)),
          ),
        ),
        child: SafeArea(
          top: false,
          child: NavigationBar(
            height: 70,
            elevation: 0,
            backgroundColor: colors.surface,
            surfaceTintColor: Colors.transparent,
            labelBehavior: MediaQuery.sizeOf(context).width < 360 ? NavigationDestinationLabelBehavior.onlyShowSelected : NavigationDestinationLabelBehavior.alwaysShow,
            selectedIndex: navigationShell.currentIndex,
            destinations: [destinations[0], NavigationDestination(
              icon: inboxIcon(Icons.chat_bubble_outline_rounded),
              selectedIcon: inboxIcon(Icons.chat_bubble_rounded), label: 'Inbox'),
              ...destinations.skip(2)],
            onDestinationSelected: (index) => navigationShell.goBranch(
              index,
              initialLocation: index == navigationShell.currentIndex,
            ),
          ),
        ),
      ),
    );
  }
}
