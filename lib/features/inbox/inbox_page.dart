import 'dart:async';
import 'package:dio/dio.dart';
import 'inbox_sync_state.dart';
import 'inbox_channel_availability.dart';
import 'widgets/inbox_filter_bar.dart';
import 'widgets/conversation_tile.dart';
import 'widgets/inbox_skeleton.dart';
import 'package:flutter/material.dart';
import '../../core/widgets/notiq_page_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'inbox_repository.dart';
import 'inbox_models.dart';
import '../../core/realtime/inbox_realtime_service.dart';
import 'conversation_page.dart';
import 'inbox_details_sheet.dart';
import 'widgets/inbox_group_picker.dart';

export 'conversation_page.dart';

class InboxPage extends ConsumerStatefulWidget {
  const InboxPage({super.key});
  @override
  ConsumerState<InboxPage> createState() => _InboxPageState();
}

class _InboxPageState extends ConsumerState<InboxPage> {
  int page = 1;
  final scrollController = ScrollController();
  final List<InboxConversation> extraConversations = [];
  bool loadingMore = false;
  bool moreFailed = false;
  bool refreshingList = false;
  bool refreshAgain = false;
  final Set<int> pendingRowActions = {};
  int listGeneration = 0;
  Timer? _refreshTimer;
  Timer? _searchTimer;
  DateTime? _lastRealtimeRefresh;
  CancelToken? _rangeCancel;
  int _rowsRevision = 0;
  InboxPageResult? _sortedSource;
  InboxFilter? _sortedFilter;
  int _sortedRevision = -1;
  List<InboxConversation> _sortedRows = const [];
  Map<int, int> _sortedIndexes = const {};
  String? paginationError;
  String? refreshError;
  String search = '';
  bool searchOpen = false;
  int? statusFilter;
  int? modeFilter;
  int? channelFilter;
  InboxFilter get activeFilter => (page: 1, search: search, status: statusFilter, mode: modeFilter, channel: channelFilter, unreadOnly: false, tagId: null, view: 'all');
  final searchController = TextEditingController();
  late final ProviderSubscription<AsyncValue<InboxRealtimeEvent>> realtimeSubscription;

  @override
  void initState() {
    super.initState();
    scrollController.addListener(() {
      if (scrollController.hasClients &&
          scrollController.position.extentAfter < 350) {
        _loadMore();
      }
    });
    realtimeSubscription = ref.listenManual(inboxRealtimeProvider, (_, next) {
      if (next.valueOrNull?.affectsUnread == true && mounted) {
        // Delivery-only changes do not affect conversation rows.
        final elapsed = _lastRealtimeRefresh == null ? const Duration(seconds: 2) : DateTime.now().difference(_lastRealtimeRefresh!);
        final delay = elapsed < const Duration(seconds: 2) ? const Duration(seconds: 2) - elapsed : const Duration(milliseconds: 250);
        _refreshTimer ??= Timer(delay, () {
          _refreshTimer = null;
          if (mounted) {
            _lastRealtimeRefresh = DateTime.now();
            // Refresh the loaded range instead of collapsing it to page one.
            unawaited(_refreshVisible());
          }
        });
      }
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _searchTimer?.cancel();
    _rangeCancel?.cancel('Inbox disposed');
    realtimeSubscription.close();
    searchController.dispose();
    scrollController.dispose();
    super.dispose();
  }

  void resetInbox({bool scrollToTop = true}) {
    listGeneration++;
    _rangeCancel?.cancel('Filter changed'); _rangeCancel = null;
    _rowsRevision++;
    page = 1;
    extraConversations.clear();
    moreFailed = false;
    paginationError = null;
    refreshError = null;
    loadingMore = false;
    refreshingList = false;
    refreshAgain = false;
    if (scrollToTop && scrollController.hasClients) scrollController.jumpTo(0);
  }

  Future<void> _loadMore() async {
    if (loadingMore || refreshingList || moreFailed || !mounted) return;
    final filter = activeFilter;
    final current = ref.read(inboxFilteredProvider(filter)).valueOrNull;
    if (current == null || page >= current.totalPages) return;
    final generation = listGeneration;
    final nextPage = page + 1;
    final token = CancelToken(); _rangeCancel = token;
    final expectedSearch = search;
    final expectedStatus = statusFilter;
    final expectedMode = modeFilter;
    setState(() { loadingMore = true; moreFailed = false; });
    try {
      final next = await ref.read(inboxRepositoryProvider).conversations(
        page: nextPage, search: expectedSearch,
        status: expectedStatus, mode: expectedMode, channel: filter.channel,
        unreadOnly: filter.unreadOnly, tagId: filter.tagId, view: filter.view, cancelToken: token,
      );
      if (!mounted || generation != listGeneration || search != expectedSearch ||
          statusFilter != expectedStatus || modeFilter != expectedMode) {
        return;
      }
      if (next.items.isEmpty) {
        if (mounted) {
          setState(() {
            moreFailed = true;
            paginationError = 'No additional conversations returned. Retry.';
          });
        }
        return;
      }
      setState(() {
        page = nextPage;
        _rowsRevision++;
        final existingIds = {
          ...current.items.map((item) => item.id),
          ...extraConversations.map((item) => item.id),
        };
        extraConversations.addAll(
          next.items.where((item) => existingIds.add(item.id)),
        );
      });
    } catch (_) {
      if (mounted && generation == listGeneration && search == expectedSearch &&
          statusFilter == expectedStatus && modeFilter == expectedMode) {
        setState(() { moreFailed = true; paginationError = 'Unable to load more conversations.'; });
      }
    } finally {
      if (mounted && generation == listGeneration) {
        setState(() => loadingMore = false);
      }
    }
  }

  void _refreshInbox() {
    if (refreshingList) return;
    if (ref.read(inboxLiveUpdatesPausedProvider)) {
      ref.read(inboxRealtimeServiceProvider).resume();
    }
    ref.invalidate(inboxUnreadCountsProvider);
    ref.invalidate(inboxChannelAvailabilityProvider);
    unawaited(_refreshVisible());
  }

  Future<void> _refreshVisible() async {
    if (!mounted) return;
    if (refreshingList) { refreshAgain = true; return; }
    final filter = activeFilter;
    final loadedPages = page;
    final generation = ++listGeneration;
    _rangeCancel?.cancel('Refreshing visible range');
    final token = CancelToken(); _rangeCancel = token;
    setState(() {
      refreshingList = true;
      refreshError = null;
      loadingMore = false;
      moreFailed = false;
    });
    try {
      final first = await ref.refresh(inboxFilteredProvider(filter).future);
      if (!mounted || generation != listGeneration) return;
      final repo = ref.read(inboxRepositoryProvider);
      final last = loadedPages < first.totalPages ? loadedPages : first.totalPages;
      final refreshed = <InboxConversation>[];
      final seen = first.items.map((item) => item.id).toSet();
      for (var i = 2; i <= last; i++) {
        final next = await repo.conversations(page: i, search: filter.search,
          status: filter.status, mode: filter.mode, channel: filter.channel,
          unreadOnly: filter.unreadOnly, tagId: filter.tagId, view: filter.view, cancelToken: token);
        if (!mounted || generation != listGeneration) return;
        refreshed.addAll(next.items.where((item) => seen.add(item.id)));
      }
      if (!mounted || generation != listGeneration) return;
      setState(() {
        _rowsRevision++;
        extraConversations
          ..clear()
          ..addAll(refreshed);
        page = last < 1 ? 1 : last;
        paginationError = null;
      });
    } catch (_) {
      if (mounted && generation == listGeneration) {
        setState(() {
          refreshError = 'Could not refresh all loaded conversations.';
        });
      }
    } finally {
      if (mounted && generation == listGeneration) {
        final again = refreshAgain;
        setState(() { refreshingList = false; refreshAgain = false; });
        if (again) {
          _refreshTimer ??= Timer(const Duration(seconds: 2), () {
            _refreshTimer = null;
            if (mounted) { _lastRealtimeRefresh = DateTime.now(); unawaited(_refreshVisible()); }
          });
        }
      }
    }
  }

  Future<void> _rowAction(InboxConversation item, String action) async {
    if (pendingRowActions.contains(item.id)) return;
    setState(() => pendingRowActions.add(item.id));
    try {
      final repo = ref.read(inboxRepositoryProvider);
      if (action == 'pin' && item.canPin) {
        await repo.setPinned(item.id, !item.isPinned, channel: item.channel);
      } else if (action == 'read' && item.unreadCount > 0) {
        await repo.markRead(item.id, channel: item.channel);
      } else if (action == 'status' && item.canCollaborate) {
        await repo.updateStatus(item.id, item.status == 2 ? 1 : 2, channel: item.channel);
      } else {
        return;
      }
      if (!mounted) return;
      ref.invalidate(inboxUnreadCountsProvider);
      await _refreshVisible();
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not update conversation. Check access and retry.')));
    } finally {
      if (mounted) setState(() => pendingRowActions.remove(item.id));
    }
  }

  Future<void> _showRowActions(InboxConversation item) async {
    if (pendingRowActions.contains(item.id)) return;
    final action = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(title: Text(conversationDisplayName(item))),
          if (item.canPin) ListTile(
            leading: const Icon(Icons.push_pin_outlined),
            title: Text(item.isPinned ? 'Unpin' : 'Pin'),
            onTap: () => Navigator.pop(sheet, 'pin')),
          if (item.unreadCount > 0 && InboxChannel.supported.contains(item.channel))
            ListTile(leading: const Icon(Icons.mark_chat_read_outlined),
              title: const Text('Mark as read'),
              onTap: () => Navigator.pop(sheet, 'read')),
          if (item.canCollaborate) ListTile(
            leading: Icon(item.status == 2 ? Icons.refresh : Icons.check_circle_outline),
            title: Text(item.status == 2 ? 'Reopen' : 'Resolve'),
            onTap: () => Navigator.pop(sheet, 'status')),
          if (item.canTag) ListTile(
            leading: const Icon(Icons.sell_outlined),
            title: const Text('Manage labels'),
            onTap: () => Navigator.pop(sheet, 'labels')),
          if (InboxChannel.supported.contains(item.channel)) ListTile(
            leading: const Icon(Icons.group_add_outlined),
            title: const Text('Add to group'),
            onTap: () => Navigator.pop(sheet, 'group')),
        ],
      )),
    );
    if (!mounted || action == null) return;
    if (action == 'group') {
      final added = await showInboxGroupPicker(context, item);
      if (mounted && added == true) await _refreshVisible();
      return;
    }
    if (action == 'labels') {
      await showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => FractionallySizedBox(
          heightFactor: .82,
          child: InboxDetailsSheet(
            conversation: item,
            section: InboxDetailsSection.tags,
            onUpdated: (_) { if (mounted) unawaited(_refreshVisible()); },
          ),
        ),
      );
      return;
    }
    await _rowAction(item, action);
  }

  void _applySearch(String value) {
    _searchTimer?.cancel();
    if (!mounted || search == value.trim()) return;
    setState(() {
      search = value.trim();
      resetInbox();
    });
  }

  void _scheduleSearch(String value) {
    _searchTimer?.cancel();
    _searchTimer = Timer(const Duration(milliseconds: 350), () => _applySearch(value));
  }

  void _closeSearch() {
    _searchTimer?.cancel();
    setState(() {
      searchOpen = false;
      searchController.clear();
      if (search.isNotEmpty) {
        search = '';
        resetInbox();
      }
    });
  }

  Future<void> _showAdvancedFilters() async {
    int? pendingStatus = statusFilter;
    int? pendingMode = modeFilter;
    final result = await showModalBottomSheet<({int? status, int? mode})>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, updateSheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Align(
                alignment: Alignment.centerLeft,
                child: Text('Inbox filters', style: TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w600)),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<int?>(
                initialValue: pendingStatus,
                decoration: const InputDecoration(labelText: 'Status'),
                items: const [
                  DropdownMenuItem<int?>(value: null, child: Text('Any status')),
                  DropdownMenuItem<int?>(value: 1, child: Text('Open')),
                  DropdownMenuItem<int?>(value: 3, child: Text('Pending')),
                  DropdownMenuItem<int?>(value: 2, child: Text('Resolved')),
                ],
                onChanged: (value) => updateSheet(() => pendingStatus = value),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int?>(
                initialValue: pendingMode,
                decoration: const InputDecoration(labelText: 'Mode'),
                items: const [
                  DropdownMenuItem<int?>(value: null, child: Text('Any mode')),
                  DropdownMenuItem<int?>(value: 1, child: Text('Bot')),
                  DropdownMenuItem<int?>(value: 2, child: Text('Human')),
                ],
                onChanged: (value) => updateSheet(() => pendingMode = value),
              ),
              const SizedBox(height: 16),
              SizedBox(width: double.infinity, child: FilledButton(
                onPressed: () => Navigator.pop(sheetContext,
                    (status: pendingStatus, mode: pendingMode)),
                child: const Text('Apply filters'),
              )),
            ]),
          ),
        ),
      ),
    );
    if (result != null && mounted) {
      setState(() {
        statusFilter = result.status;
        modeFilter = result.mode;
        resetInbox();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final availability = ref.watch(inboxChannelAvailabilityProvider);
    final filter = activeFilter;
    final result = ref.watch(inboxFilteredProvider(filter));
    final cache = ref.watch(inboxSessionCacheProvider);
    ref.listen(inboxFilteredProvider(filter), (_, next) {
      final data = next.asData?.value;
      if (data != null) cache.saveList(filter, data);
    });
    if (result.asData != null) cache.saveList(filter, result.asData!.value);
    final cached = cache.cachedList(filter);
    final visible = result.valueOrNull ?? cached;
    final counts = ref.watch(inboxUnreadCountsProvider).valueOrNull;
    final livePaused = ref.watch(inboxLiveUpdatesPausedProvider);
    final syncStatus = visible == null ? null
        : refreshError != null || result.hasError ? 'Showing last synced chats'
        : livePaused ? 'Live updates paused' : null;
    final knownChannels = {
      ...?availability.valueOrNull?.channels,
      for (final item in visible?.items ?? const <InboxConversation>[]) item.channel,
      for (final entry in counts?.entries ?? const <MapEntry<int, int>>[])
        if (entry.value > 0) entry.key,
      if (channelFilter case final int selected) selected,
    };
    final channels = InboxChannel.supported.where(knownChannels.contains).toList();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notiq', maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: searchOpen ? 'Close search' : 'Search conversations',
            icon: Icon(searchOpen ? Icons.close_rounded : Icons.search_rounded),
            onPressed: searchOpen ? _closeSearch : () => setState(() => searchOpen = true),
          ),
          IconButton(
            tooltip: statusFilter != null || modeFilter != null
                ? 'Inbox filters, active' : 'Inbox filters',
            icon: Badge(
              isLabelVisible: statusFilter != null || modeFilter != null,
              backgroundColor: colors.primary,
              child: const Icon(Icons.filter_alt_outlined),
            ),
            onPressed: _showAdvancedFilters,
          ),
          PopupMenuButton<String>(
            tooltip: syncStatus ?? 'Inbox actions',
            offset: const Offset(0, 8),
            icon: InboxActionsIcon(hasSyncStatus: syncStatus != null),
            onSelected: (value) {
              if (value == 'refresh') {
                _refreshInbox();
              }
            },
            itemBuilder: (_) => [
              if (syncStatus != null)
                PopupMenuItem<String>(enabled: false, child: Text(syncStatus)),
              PopupMenuItem(value: 'refresh', enabled: !refreshingList, child: const Text('Refresh')),
            ],
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          SafeArea(
              top: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (searchOpen)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                      child: TextField(
                        controller: searchController,
                        autofocus: true,
                        textInputAction: TextInputAction.search,
                        onChanged: _scheduleSearch,
                        onSubmitted: _applySearch,
                        decoration: InputDecoration(
                          hintText: 'Search conversations',
                          prefixIcon: const Icon(Icons.search_rounded),
                          suffixIcon: IconButton(
                            tooltip: 'Clear search',
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () {
                              searchController.clear();
                              _applySearch('');
                            },
                          ),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        ),
                      ),
                    ),
                  if (availability.isLoading && channels.isEmpty)
                    const InboxChannelFilterSkeleton()
                  else InboxChannelFilterBar(
                    channels: channels,
                    counts: counts,
                    selected: channelFilter,
                    onSelected: (value) {
                      if (value != channelFilter) {
                        setState(() { channelFilter = value; resetInbox(); });
                      }
                    },
                  ),
                  if (!availability.isLoading && (availability.hasError || availability.valueOrNull?.incomplete == true))
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: TextButton(
                        onPressed: () => ref.invalidate(inboxChannelAvailabilityProvider),
                        child: const Text('Some channel connections could not be verified · Retry'),
                      ),
                    ),
                  const Divider(height: 1),
                  Expanded(
                    child: (visible == null ? result : AsyncData(visible)).when(
                      loading: () => const InboxListSkeleton(),
                      error: (_, __) => NotiqPageState.error(title: 'Inbox could not be loaded', onRetry: () => ref.invalidate(inboxFilteredProvider(filter))),
                      data: (data) {
                        if (!identical(_sortedSource, data) || _sortedFilter != filter || _sortedRevision != _rowsRevision) {
                          final refreshedIds = data.items.map((item) => item.id).toSet();
                        final combined = [
                          ...data.items,
                          ...extraConversations.where((item) => !refreshedIds.contains(item.id)),
                        ];
                        _sortedRows = combined.where((item) {
                          if (channelFilter != null && item.channel != channelFilter) return false;
                          if (statusFilter != null && item.status != statusFilter) return false;
                          return true;
                        }).toList()..sort(compareInboxConversations);
                          _sortedSource = data; _sortedFilter = filter; _sortedRevision = _rowsRevision;
                          _sortedIndexes = {for (var i = 0; i < _sortedRows.length; i++) _sortedRows[i].id: i};
                        }
                        final matches = _sortedRows;
                        return RefreshIndicator(
                          onRefresh: () async {
                            ref.invalidate(inboxUnreadCountsProvider);
                            ref.invalidate(inboxChannelAvailabilityProvider);
                            await _refreshVisible();
                          },
                          child: ListView.builder(
                            physics: const AlwaysScrollableScrollPhysics(),
                            controller: scrollController,
                            itemCount: matches.isEmpty && page >= data.totalPages ? 1 : matches.length + (page < data.totalPages ? 1 : 0),
                            findChildIndexCallback: (key) {
                              if (key is! ValueKey<int>) return null;
                              return _sortedIndexes[key.value];
                            },
                            itemBuilder: (context, index) {
                              if (matches.isEmpty && page >= data.totalPages) {
                                return Padding(
                                  padding: const EdgeInsets.all(36),
                                  child: Column(
                                    children: [
                                      Icon(Icons.mark_chat_read_outlined, size: 40,
                                          color: colors.onSurfaceVariant),
                                      const SizedBox(height: 12),
                                      const Text('No matching conversations'),
                                      const SizedBox(height: 4),
                                      Text('Try changing your inbox filters.',
                                          textAlign: TextAlign.center,
                                          style: theme.textTheme.bodySmall),
                                    ],
                                  ),
                                );
                              }
                              if (index == matches.length) {
                                return Center(child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: moreFailed ? TextButton(
                                    onPressed: () { setState(() => moreFailed = false); _loadMore(); },
                                    child: Text(paginationError ?? 'Retry loading conversations'),
                                  ) : loadingMore || refreshingList
                                    ? Semantics(label: 'Loading more conversations', child: const InboxRowSkeleton())
                                    : TextButton(
                                        onPressed: _loadMore,
                                        child: const Text('Load more conversations'),
                                      ),
                                ));
                              }
                              final item = matches[index];
                              final busy = pendingRowActions.contains(item.id);
                              final canRead = item.unreadCount > 0 && InboxChannel.supported.contains(item.channel);
                              final swipeAction = canRead ? 'read' : item.canPin ? 'pin' : null;
                              final tile = ConversationTile(
                                item: item,
                                busy: busy,
                                unreadBadge: item.unreadCount > 0 ? InboxUnreadBadge(count: item.unreadCount) : null,
                                onTap: () => Navigator.of(context, rootNavigator: true).push(
                                  MaterialPageRoute<void>(builder: (_) => ConversationPage(
                                    conversationId: item.id, title: conversationDisplayName(item),
                                    initialConversation: item)),
                                ),
                                onLongPress: () => _showRowActions(item),
                              );
                              return Dismissible(
                                key: ValueKey<int>(item.id),
                                direction: busy || swipeAction == null ? DismissDirection.none : DismissDirection.endToStart,
                                background: ColoredBox(
                                  color: colors.primaryContainer,
                                  child: Align(alignment: Alignment.centerRight,
                                    child: Padding(padding: const EdgeInsets.only(right: 20),
                                      child: Icon(canRead ? Icons.mark_chat_read_outlined : Icons.push_pin_outlined,
                                        color: colors.onPrimaryContainer))),
                                ),
                                confirmDismiss: (_) async {
                                  if (swipeAction != null) {
                                    // Action only; never remove a row as a side effect of swiping.
                                    unawaited(_rowAction(item, swipeAction));
                                  }
                                  return false;
                                },
                                child: Column(mainAxisSize: MainAxisSize.min, children: [
                                  tile,
                                  const Divider(height: 1, indent: 72),
                                ]),
                              );
                            },
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
          ),
          if (syncStatus != null && !searchOpen)
            SafeArea(
              top: false,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: FloatingActionButton.small(
                    heroTag: 'inbox-sync-refresh',
                    tooltip: 'Refresh chats',
                    backgroundColor: colors.secondaryContainer,
                    foregroundColor: colors.onSecondaryContainer,
                    onPressed: refreshingList ? null : _refreshInbox,
                    child: const Icon(Icons.sync_rounded),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A compact, content-sized trailing badge. A Container with alignment and
/// no width expands to the full ListTile width and breaks its layout.
class InboxUnreadBadge extends StatelessWidget {
  const InboxUnreadBadge({super.key, required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      label: '$count unread messages',
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: colors.primary,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Align(
          alignment: Alignment.center,
          widthFactor: 1,
          heightFactor: 1,
          child: Text(
            count > 99 ? '99+' : '$count',
            maxLines: 1,
            style: TextStyle(
              color: colors.onPrimary,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
        ),
      ),
    );
  }
}

