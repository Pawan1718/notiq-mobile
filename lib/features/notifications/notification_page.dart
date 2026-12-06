import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/api/api_config.dart';
import 'notification_repository.dart';

class NotificationBell extends ConsumerWidget {
  const NotificationBell({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(unreadNotificationsProvider).valueOrNull;
    return IconButton(
      tooltip: count == null ? 'Notifications' : 'Notifications, $count unread',
      onPressed: () => context.push('/notifications'),
      icon: Badge(isLabelVisible: (count ?? 0) > 0,
        label: Text((count ?? 0) > 99 ? '99+' : '${count ?? 0}'),
        child: const Icon(Icons.notifications_outlined)),
    );
  }
}

class NotificationsPage extends ConsumerStatefulWidget {
  const NotificationsPage({super.key});
  @override
  ConsumerState<NotificationsPage> createState() => _NotificationsPageState();
}
class _NotificationsPageState extends ConsumerState<NotificationsPage> {
  final items = <int, NotiqNotification>{};
  int page = 0, totalPages = 1, generation = 0;
  bool loading = false, unreadOnly = false;
  final pending = <int>{};
  String? error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) refresh(); });
  }

  Future<void> refresh() async {
    if (pending.isNotEmpty) return;
    generation++;
    setState(() { page = 0; totalPages = 1; loading = false; error = null; });
    ref.invalidate(unreadNotificationsProvider);
    await load();
  }
  Future<void> load() async {
    if (loading || page >= totalPages) return;
    final request = generation, next = page + 1;
    setState(() { loading = true; error = null; });
    try {
      final result = await ref.read(notificationRepositoryProvider).page(next);
      if (!mounted || request != generation) return;
      setState(() {
        if (next == 1) items.clear();
        for (final item in result.items) { items[item.id] = item; }
        page = next; totalPages = result.totalPages;
      });
    } catch (_) {
      if (mounted && request == generation) setState(() => error = 'Could not load notifications. Retry.');
    } finally {
      if (mounted && request == generation) setState(() => loading = false);
    }
  }
  Future<bool> mark(NotiqNotification item) async {
    if (item.isRead) return true;
    if (pending.contains(item.id) || loading) return false;
    setState(() => pending.add(item.id));
    try {
      await ref.read(notificationRepositoryProvider).markRead(item.id);
      if (!mounted) return false;
      setState(() => items[item.id] = item.read());
      ref.invalidate(unreadNotificationsProvider);
      return true;
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Read status not confirmed. Retry.')));
      return false;
    } finally {
      if (mounted) setState(() => pending.remove(item.id));
    }
  }
  Future<void> open(NotiqNotification item) async {
    if (!await mark(item) || !mounted) return;
    if (item.destination == NotificationDestination.campaigns) {
      context.go('/campaigns');
    } else if (item.destination == NotificationDestination.webLogs) {
      final accepted = await showDialog<bool>(context: context, builder: (dialog) =>
        AlertDialog(title: const Text('Open Notiq Web logs?'),
          content: const Text('Log details are available in Notiq Web. Sign in there if required.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Open Web')),
          ]));
      if (accepted != true || !mounted) return;
      try {
        final uri = Uri.parse(ApiConfig.baseUrl).resolve('/logs');
        if (uri.scheme == 'https' && await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
      } catch (_) {}
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not open Web logs.')));
    }
  }

  IconData icon(NotiqNotification item) => switch (item.type.toString().toLowerCase()) {
    '1' || 'messagefailed' => Icons.sms_failed_outlined,
    '2' || 'campaigncompleted' => Icons.campaign_outlined,
    '3' || 'providerwebhookissue' => Icons.warning_amber_outlined,
    _ => Icons.notifications_outlined,
  };
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final count = ref.watch(unreadNotificationsProvider);
    final rows = items.values.where((item) => !unreadOnly || !item.isRead).toList();
    return Scaffold(appBar: AppBar(title: const Text('Notifications'), actions: [
      IconButton(tooltip: 'Refresh notifications', onPressed: loading || pending.isNotEmpty ? null : refresh,
        icon: const Icon(Icons.refresh)),
    ]), body: SafeArea(child: Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 8), child: Row(children: [
        Expanded(child: Text(count.valueOrNull == null ? 'Unread count unavailable' : '${count.valueOrNull} unread')),
        FilterChip(label: const Text('Unread'), selected: unreadOnly,
          onSelected: (value) => setState(() => unreadOnly = value)),
      ])),
      if (loading) const LinearProgressIndicator(),
      Expanded(child: RefreshIndicator(onRefresh: refresh, child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(), itemCount: rows.length + 1,
        itemBuilder: (context, index) {
          if (index == rows.length) return Column(children: [
            if (error != null) Padding(padding: const EdgeInsets.all(12), child: Text(error!)),
            if (!loading && (error != null || page < totalPages))
              TextButton(onPressed: pending.isNotEmpty ? null : load,
                child: Text(error != null ? 'Retry' : 'Load more')),
            if (rows.isEmpty && !loading && error == null)
              Padding(padding: const EdgeInsets.all(24), child: Text(unreadOnly
                ? 'No unread items in loaded notifications' : 'No notifications yet')),
          ]);
          final item = rows[index];
          return ListTile(
            key: ValueKey(item.id), tileColor: item.isRead ? null : colors.primaryContainer.withValues(alpha: .25),
            leading: Icon(icon(item), color: colors.primary),
            title: Text(item.title, style: TextStyle(fontWeight: item.isRead ? FontWeight.normal : FontWeight.w600)),
            subtitle: Text([item.message, if (item.createdAt != null) DateFormat('d MMM, h:mm a').format(item.createdAt!.toLocal())].join('\n')),
            trailing: pending.contains(item.id) ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : item.isRead ? const Icon(Icons.done, size: 18)
              : IconButton(tooltip: 'Mark as read', icon: Icon(Icons.mark_email_read_outlined, color: colors.primary),
                onPressed: loading ? null : () => mark(item)),
            onTap: pending.contains(item.id) || loading ? null : () => open(item),
          );
        },
      ))),
    ])));
  }
}
