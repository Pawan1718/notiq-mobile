import 'dart:async';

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
  final _pendingReplies = <int, Completer<void>>{};

  Future<void>? pendingReply(int id) => _pendingReplies[id]?.future;

  bool beginReply(int id) {
    if (_closed || unconfirmed.contains(id) || _pendingReplies.containsKey(id)) return false;
    _pendingReplies[id] = Completer<void>();
    return true;
  }

  void finishReply(int id, {required bool uncertain}) {
    final pending = _pendingReplies.remove(id);
    if (pending == null) return;
    if (uncertain) unconfirmed.add(id);
    pending.complete();
  }
  final _listTimes = <InboxFilter, DateTime>{};
  final _historyTimes = <int, DateTime>{};
  static const cacheLifetime = Duration(minutes: 15);

  InboxPageResult? cachedList(InboxFilter key) {
    if (_closed || !_fresh(_listTimes[key])) { lists.remove(key); _listTimes.remove(key); return null; }
    return lists[key];
  }
  InboxHistoryPage? cachedHistory(int key) {
    if (_closed || !_fresh(_historyTimes[key])) { histories.remove(key); _historyTimes.remove(key); return null; }
    return histories[key];
  }
  bool _fresh(DateTime? time) => time != null && DateTime.now().difference(time) < cacheLifetime;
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
    if (identical(lists[key], value)) return;
    lists.remove(key);
    lists[key] = value; _listTimes[key] = DateTime.now();
    while (lists.length > 12) { final oldest = lists.keys.first; lists.remove(oldest); _listTimes.remove(oldest); }
  }
  void saveHistory(int key, InboxHistoryPage value) {
    if (_closed) return;
    if (identical(histories[key], value)) return;
    histories.remove(key);
    histories[key] = value; _historyTimes[key] = DateTime.now();
    while (histories.length > 20) { final oldest = histories.keys.first; histories.remove(oldest); _historyTimes.remove(oldest); }
  }
  void saveDraft(int key, String value) {
    if (_closed) return;
    if (value.isEmpty) { drafts.remove(key); } else { drafts[key] = value; }
  }
  void clear() {
    _closed = true;
    lists.clear();
    histories.clear();
    _listTimes.clear(); _historyTimes.clear();
    drafts.clear();
    unconfirmed.clear();
    for (final pending in _pendingReplies.values) pending.complete();
    _pendingReplies.clear();
    templateAttempt = null;
    templateRequestInFlight = false;
  }
}

final inboxLiveUpdatesPausedProvider = Provider<bool>((ref) {
  return ref.watch(inboxRealtimeProvider.select((event) =>
      event.valueOrNull?.state == InboxConnectionState.disconnected));
});

class InboxActionsIcon extends StatelessWidget {
  const InboxActionsIcon({super.key, required this.hasSyncStatus});
  final bool hasSyncStatus;

  @override
  Widget build(BuildContext context) {
    const icon = Icon(Icons.more_vert_rounded);
    if (!hasSyncStatus) return icon;
    return Badge(
      smallSize: 6,
      backgroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
      child: icon,
    );
  }
}
