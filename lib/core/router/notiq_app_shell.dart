import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../realtime/inbox_realtime_service.dart';
import '../../features/inbox/inbox_repository.dart';

/// Keeps tenant branches mounted without a persistent bottom navigation bar.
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
    }
  }

  @override
  Widget build(BuildContext context) {
    final navigationShell = widget.navigationShell;
    ref.listen(inboxRealtimeProvider, (_, next) {
      if (next.valueOrNull?.requiresSync == true) {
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
    // Keep unread counts subscribed for foreground alerts on every branch.
    ref.watch(inboxUnreadCountsProvider);
    return navigationShell;
  }
}
