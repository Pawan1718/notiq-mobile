import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../realtime/inbox_realtime_service.dart';
import '../../features/inbox/inbox_repository.dart';

import 'notiq_bottom_navigation.dart';
import '../../features/notifications/notification_repository.dart';
import '../../features/more/preferences_help_page.dart';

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
  Timer? _notificationPoll;
  int? _lastNotifications;
  void _startNotificationPolling() {
    _notificationPoll?.cancel();
    _notificationPoll = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          !ref.read(unreadNotificationsProvider).isLoading) ref.invalidate(unreadNotificationsProvider);
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startNotificationPolling();
  }

  @override
  void dispose() {
    _unreadRefresh?.cancel();
    _notificationPoll?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(inboxRealtimeServiceProvider).resume();
      _startNotificationPolling();
      ref.invalidate(unreadNotificationsProvider);
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      _unreadRefresh?.cancel(); _unreadRefresh = null;
      _notificationPoll?.cancel(); _notificationPoll = null;
      ref.read(inboxRealtimeServiceProvider).suspend();
    }
  }

  @override
  Widget build(BuildContext context) {
    final navigationShell = widget.navigationShell;
    final foregroundAlerts = ref.watch(foregroundAlertsProvider).valueOrNull ?? true;
    ref.listen(unreadNotificationsProvider, (_, next) {
      final count = next.asData?.value;
      if (count == null) return;
      final previous = _lastNotifications;
      _lastNotifications = count;
      if (!foregroundAlerts || previous == null || count <= previous ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
          ModalRoute.of(context)?.isCurrent != true) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
        content: const Text('New workspace notifications'),
        action: SnackBarAction(label: 'View', onPressed: () { if (mounted) context.push('/notifications'); }),
      ));
    });
    ref.watch(unreadNotificationsProvider);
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
      if (!foregroundAlerts || previous == null || total <= previous || navigationShell.currentIndex == 0 ||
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
