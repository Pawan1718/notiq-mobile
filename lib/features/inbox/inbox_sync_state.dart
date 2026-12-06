import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/realtime/inbox_realtime_service.dart';
import 'inbox_models.dart';
import 'inbox_repository.dart';

/// Memory only. Replaced on every auth epoch; never written to device storage.
final inboxSessionCacheProvider = Provider<InboxSessionCache>((ref) {
  ref.watch(sessionEpochProvider);
  final cache = InboxSessionCache();
  ref.onDispose(cache.clear);
  return cache;
});

class InboxSessionCache {
  final lists = <InboxFilter, InboxPageResult>{};
  final histories = <int, InboxHistoryPage>{};
  final drafts = <int, String>{};
  final unconfirmed = <int>{};
  bool _closed = false;
  // One unconfirmed template queue request per authenticated session.
  ({int contactId, DateTime startedAt})? templateAttempt;
  bool templateRequestInFlight = false;
  bool beginTemplateAttempt(int contactId) {
    if (_closed || templateAttempt != null || templateRequestInFlight) return false;
    templateAttempt = (contactId: contactId, startedAt: DateTime.now().toUtc());
    templateRequestInFlight = true;
    return true;
  }
  void finishTemplateAttempt({required bool confirmed}) {
    if (_closed) return;
    templateRequestInFlight = false;
    if (confirmed) templateAttempt = null;
  }
  void acknowledgeTemplateAttempt() {
    if (!_closed && !templateRequestInFlight) templateAttempt = null;
  }

  void saveList(InboxFilter key, InboxPageResult value) {
    if (_closed) return;
    lists.remove(key);
    lists[key] = value;
    while (lists.length > 12) { lists.remove(lists.keys.first); }
  }
  void saveHistory(int key, InboxHistoryPage value) {
    if (_closed) return;
    histories.remove(key);
    histories[key] = value;
    while (histories.length > 20) { histories.remove(histories.keys.first); }
  }
  void saveDraft(int key, String value) {
    if (_closed) return;
    if (value.isEmpty) { drafts.remove(key); } else { drafts[key] = value; }
  }
  void clear() {
    _closed = true;
    lists.clear();
    histories.clear();
    drafts.clear();
    unconfirmed.clear();
    templateAttempt = null;
    templateRequestInFlight = false;
  }
}

class InboxConnectionNotice extends ConsumerWidget {
  const InboxConnectionNotice({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(inboxRealtimeProvider.select((event) =>
      event.valueOrNull?.state ?? InboxConnectionState.connecting));
    if (state == InboxConnectionState.connected) return const SizedBox.shrink();
    final label = switch (state) {
      InboxConnectionState.connecting => 'Connecting live updates…',
      InboxConnectionState.reconnecting => 'Reconnecting live updates…',
      InboxConnectionState.disconnected => 'Live updates unavailable',
      InboxConnectionState.connected => '',
    };
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Row(children: [
          const Icon(Icons.sync_problem, size: 16),
          const SizedBox(width: 8),
          Expanded(child: Text(label)),
          TextButton(onPressed: () => ref.read(inboxRealtimeServiceProvider).resume(),
            child: const Text('Sync')),
        ]),
      ),
    );
  }
}

class InboxStaleNotice extends StatelessWidget {
  const InboxStaleNotice({super.key, required this.onRetry});
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(children: [
        const Expanded(child: Text('Showing previously loaded data')),
        TextButton(onPressed: onRetry, child: const Text('Retry')),
      ]),
    ),
  );
}
