import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../realtime/inbox_realtime_service.dart';
import '../../features/inbox/inbox_repository.dart';

import 'notiq_bottom_navigation.dart';

/// Keeps tenant branches mounted while switching communication tabs.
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
    if (state == AppLifecycleState.resumed) {
      ref.read(inboxRealtimeServiceProvider).resume();
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      _unreadRefresh?.cancel(); _unreadRefresh = null;
      ref.read(inboxRealtimeServiceProvider).suspend();
    }
  }

  @override
  Widget build(BuildContext context) {
    final navigationShell = widget.navigationShell;
    ref.listen(inboxRealtimeProvider, (_, next) {
      if (next.valueOrNull?.affectsUnread == true) {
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
      if (previous == null || total <= previous || navigationShell.currentIndex == 0 ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }
      final messenger = ScaffoldMessenger.maybeOf(context);
      messenger?.hideCurrentSnackBar();
      messenger?.showSnackBar(SnackBar(
        content: const Text('New unread conversations'),
        action: SnackBarAction(label: 'Chats', onPressed: () {
          if (mounted) widget.navigationShell.goBranch(0);
        }),
      ));
    });
    // Keep unread counts subscribed for foreground alerts on every branch.
    final counts = ref.watch(inboxUnreadCountsProvider).valueOrNull;
    final unreadCount = counts?.values.fold<int>(0, (sum, count) => sum + count);
    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: NotiqBottomNavigation(
        selectedIndex: navigationShell.currentIndex,
        unreadCount: unreadCount,
        onSelected: (index) {
          if (index != navigationShell.currentIndex) navigationShell.goBranch(index);
        },
      ),
    );
  }
}
