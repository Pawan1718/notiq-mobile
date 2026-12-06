import 'dart:async';
import 'inbox_sync_state.dart';
import 'inbox_channel_availability.dart';
import 'widgets/inbox_filter_bar.dart';
import 'widgets/conversation_tile.dart';
import '../../core/api/api_config.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/material.dart';
import '../../core/theme/notiq_theme.dart';
import '../../core/widgets/notiq_page_state.dart';
import 'package:file_picker/file_picker.dart';
import 'inbox_media.dart';
import 'inbox_media_view.dart';
import 'package:speech_to_text/speech_to_text.dart' as speech;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'inbox_repository.dart';
import 'inbox_models.dart';
import 'inbox_details_sheet.dart';
import 'package:intl/intl.dart';
import '../../core/realtime/inbox_realtime_service.dart';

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
  String view = 'all';
  String? paginationError;
  String? refreshError;
  bool unreadOnly = false;
  String search = '';
  bool searchOpen = false;
  int? selectedTagId;
  int? statusFilter;
  int? modeFilter;
  int? channelFilter;
  InboxFilter get activeFilter => (page: 1, search: search, status: statusFilter, mode: modeFilter, channel: channelFilter, unreadOnly: unreadOnly, tagId: selectedTagId, view: view);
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
      if (next.valueOrNull?.requiresSync == true && mounted) {
        // Collapse bursts of message/status events into one list refresh.
        _refreshTimer ??= Timer(const Duration(milliseconds: 250), () {
          _refreshTimer = null;
          if (mounted) {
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
    realtimeSubscription.close();
    searchController.dispose();
    scrollController.dispose();
    super.dispose();
  }

  void resetInbox({bool scrollToTop = true}) {
    listGeneration++;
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
    final expectedSearch = search;
    final expectedStatus = statusFilter;
    final expectedMode = modeFilter;
    setState(() { loadingMore = true; moreFailed = false; });
    try {
      final next = await ref.read(inboxRepositoryProvider).conversations(
        page: nextPage, search: expectedSearch,
        status: expectedStatus, mode: expectedMode, channel: filter.channel,
        unreadOnly: filter.unreadOnly, tagId: filter.tagId, view: filter.view,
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

  Future<void> _refreshVisible() async {
    if (!mounted) return;
    if (refreshingList) { refreshAgain = true; return; }
    final filter = activeFilter;
    final loadedPages = page;
    final generation = ++listGeneration;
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
          unreadOnly: filter.unreadOnly, tagId: filter.tagId, view: filter.view);
        if (!mounted || generation != listGeneration) return;
        refreshed.addAll(next.items.where((item) => seen.add(item.id)));
      }
      if (!mounted || generation != listGeneration) return;
      setState(() {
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
        if (again) unawaited(_refreshVisible());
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
          if (!item.canPin && item.unreadCount == 0)
            const ListTile(title: Text('No additional actions available')),
        ],
      )),
    );
    if (mounted && action != null) await _rowAction(item, action);
  }

  Future<void> _newChatOnWeb() async {
    // Quick Send is the existing approved-template/recipient validation flow.
    // Do not hand off any access token, recipient, or draft in the URL.
    final uri = Uri.parse(ApiConfig.baseUrl).resolve('/send');
    final open = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('New WhatsApp chat'),
        content: const Text('Open Notiq Web to select a recipient and send a permitted message or approved template. You may need to sign in.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Open Web')),
        ],
      ),
    );
    if (!mounted || open != true) return;
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) { /* Show the same safe error for an unavailable browser. */ }
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Could not open Notiq Web.')));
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

  InboxConversationFilter get conversationFilter {
    if (statusFilter == 2) return InboxConversationFilter.resolved;
    if (view == 'mine') return InboxConversationFilter.mine;
    if (unreadOnly) return InboxConversationFilter.unread;
    return InboxConversationFilter.all;
  }

  void _selectConversationFilter(InboxConversationFilter value) {
    setState(() {
      unreadOnly = value == InboxConversationFilter.unread;
      view = value == InboxConversationFilter.mine ? 'mine' : 'all';
      statusFilter = value == InboxConversationFilter.resolved ? 2 : null;
      if (value == InboxConversationFilter.all) {
        modeFilter = null;
        selectedTagId = null;
      }
      resetInbox();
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
        if (statusFilter == 2) { view = 'all'; unreadOnly = false; }
        resetInbox();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final availability = ref.watch(inboxChannelAvailabilityProvider);
    final channels = availability.valueOrNull?.channels ?? const <int>[];
    ref.listen(inboxChannelAvailabilityProvider, (_, next) {
      final confirmed = next.asData?.value;
      if (confirmed == null || channelFilter == null) return;
      if (confirmed.channels.length <= 1 || !confirmed.channels.contains(channelFilter)) {
        setState(() { channelFilter = null; resetInbox(); });
      }
    });
    final filter = activeFilter;
    final result = ref.watch(inboxFilteredProvider(filter));
    final cache = ref.watch(inboxSessionCacheProvider);
    ref.listen(inboxFilteredProvider(filter), (_, next) {
      final data = next.asData?.value;
      if (data != null) cache.saveList(filter, data);
    });
    if (result.asData != null) cache.saveList(filter, result.asData!.value);
    final cached = cache.lists[filter];
    final visible = result.valueOrNull ?? cached;
    final counts = ref.watch(inboxUnreadCountsProvider).valueOrNull;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notiq'),
        actions: [
          IconButton(
            tooltip: searchOpen ? 'Close search' : 'Search conversations',
            icon: Icon(searchOpen ? Icons.close_rounded : Icons.search_rounded),
            onPressed: searchOpen ? _closeSearch : () => setState(() => searchOpen = true),
          ),
          PopupMenuButton<String>(
            tooltip: 'Inbox actions',
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (value) {
              if (value == 'refresh') {
                setState(resetInbox);
                ref.invalidate(inboxFilteredProvider(filter));
                ref.invalidate(inboxUnreadCountsProvider);
                ref.invalidate(inboxChannelAvailabilityProvider);
              } else if (value == 'filters') {
                _showAdvancedFilters();
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'filters', child: Text('Status & mode filters')),
              PopupMenuItem(value: 'refresh', child: Text('Refresh')),
            ],
          ),
        ],
      ),
      floatingActionButton: !searchOpen && channels.contains(InboxChannel.whatsapp)
          ? FloatingActionButton.small(
              tooltip: 'New WhatsApp chat on Web',
              onPressed: _newChatOnWeb,
              child: const Icon(Icons.add_comment_outlined),
            ) : null,
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const InboxConnectionNotice(),
            if (refreshError != null)
              InboxStaleNotice(onRetry: _refreshVisible),
            if (result.hasError && visible != null)
              InboxStaleNotice(onRetry: () => ref.invalidate(inboxFilteredProvider(filter))),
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
            InboxChannelFilterBar(
              channels: channels,
              counts: counts,
              selected: channelFilter,
              onSelected: (value) {
                if (value != channelFilter) {
                  setState(() { channelFilter = value; resetInbox(); });
                }
              },
            ),
            if (availability.hasError || availability.valueOrNull?.incomplete == true)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: TextButton(
                  onPressed: () => ref.invalidate(inboxChannelAvailabilityProvider),
                  child: const Text('Some channel connections could not be verified · Retry'),
                ),
              ),
            InboxConversationFilterBar(
              selected: conversationFilter,
              onSelected: _selectConversationFilter,
              extra: Consumer(builder: (context, ref, _) {
                final tags = ref.watch(inboxTagsProvider);
                return tags.when(
                  loading: () => const SizedBox.shrink(),
                  error: (_, __) => TextButton(
                    onPressed: () => ref.invalidate(inboxTagsProvider),
                    child: const Text('Retry tags'),
                  ),
                  data: (items) => items.isEmpty ? const SizedBox.shrink() : PopupMenuButton<int>(
                    tooltip: 'Filter tags',
                    onSelected: (id) => setState(() {
                      selectedTagId = id == -1 ? null : id;
                      resetInbox();
                    }),
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: -1, child: Text('All tags')),
                      ...items.map((tag) => PopupMenuItem(
                        value: tag.id, child: Text(tag.name),
                      )),
                    ],
                    child: Chip(label: Text(selectedTagId == null
                        ? 'Tags'
                        : items.where((tag) => tag.id == selectedTagId)
                            .map((tag) => tag.name).firstOrNull ?? 'Tags')),
                  ),
                );
              }),
            ),
            const Divider(height: 1),
            Expanded(
              child: (visible == null ? result : AsyncData(visible)).when(
                loading: () => const NotiqPageState.loading(),
                error: (_, __) => NotiqPageState.error(title: 'Inbox could not be loaded', onRetry: () => ref.invalidate(inboxFilteredProvider(filter))),
                data: (data) {
                  final refreshedIds = data.items.map((item) => item.id).toSet();
                  final combined = [
                    ...data.items,
                    ...extraConversations.where((item) => !refreshedIds.contains(item.id)),
                  ];
                  final matches = combined.where((item) {
                    if (unreadOnly && item.unreadCount == 0) return false;
                    if (channelFilter != null && item.channel != channelFilter) return false;
                    if (statusFilter != null && item.status != statusFilter) return false;
                    if (selectedTagId != null && !item.tags.any((tag) => tag.id == selectedTagId)) return false;
                    return true;
                  }).toList()..sort(compareInboxConversations);
                  return RefreshIndicator(
                    onRefresh: () async {
                      ref.invalidate(inboxUnreadCountsProvider);
                      ref.invalidate(inboxChannelAvailabilityProvider);
                      await _refreshVisible();
                    },
                    child: ListView.builder(
                      padding: EdgeInsets.only(bottom: !searchOpen && channels.contains(InboxChannel.whatsapp) ? 64 : 0),
                      physics: const AlwaysScrollableScrollPhysics(),
                      controller: scrollController,
                      itemCount: matches.isEmpty && page >= data.totalPages ? 1 : matches.length + (page < data.totalPages ? 1 : 0),
                      findChildIndexCallback: (key) {
                        if (key is! ValueKey<int>) return null;
                        final index = matches.indexWhere((item) => item.id == key.value);
                        return index < 0 ? null : index;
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
                              ? const CircularProgressIndicator()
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

class ConversationPage extends ConsumerStatefulWidget {
  const ConversationPage({
    super.key, required this.conversationId, required this.title, this.initialConversation,
  });
  final int conversationId;
  final String title;
  final InboxConversation? initialConversation;
  @override
  ConsumerState<ConversationPage> createState() => _ConversationPageState();
}

class _ConversationPageState extends ConsumerState<ConversationPage> {
  final controller = TextEditingController();
  late final InboxSessionCache _sessionCache;
  bool _replyUnconfirmed = false;
  bool sending = false;
  bool uploading = false;
  InboxAttachment? attachment;
  final speech.SpeechToText recognizer = speech.SpeechToText();
  bool dictating = false;
  bool startingDictation = false;
  int dictationGeneration = 0;
  bool markingRead = false;
  bool loadingOlder = false;
  String? historyError;
  final List<InboxMessage> olderMessages = [];
  InboxHistoryPage? olderPage;
  Timer? _historyRefreshTimer;
  String? error;
  InboxConversation? currentConversation;
  int get channel => widget.initialConversation?.channel ?? 0;
  late final ProviderSubscription<AsyncValue<InboxRealtimeEvent>> realtimeSubscription;

  @override
  void initState() {
    super.initState();
    currentConversation = widget.initialConversation;
    _sessionCache = ref.read(inboxSessionCacheProvider);
    controller.text = _sessionCache.drafts[widget.conversationId] ?? '';
    controller.addListener(_saveDraft);
    _replyUnconfirmed = _sessionCache.unconfirmed.contains(widget.conversationId);
    if ((currentConversation?.unreadCount ?? 0) > 0 && InboxChannel.supported.contains(channel)) {
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) markRead(); });
    }
    realtimeSubscription = ref.listenManual(inboxRealtimeProvider, (_, next) {
      final event = next.valueOrNull;
      if (event == null || !event.requiresSync || !mounted) return;
      if (event.conversationId == widget.conversationId && event.updatedConversation != null && currentConversation != null) {
        final updated = applyInboxConversationUpdate(currentConversation!, event.updatedConversation!);
        if (updated != null) setState(() => currentConversation = updated);
      }
      if (event.conversationId == widget.conversationId && event.messageId != null && event.messageStatus != null) {
        final index = olderMessages.indexWhere((message) => message.id == event.messageId);
        if (index >= 0) setState(() => olderMessages[index] = olderMessages[index].withStatus(event.messageStatus));
      }
      if (event.conversationId == null ||
          event.conversationId == widget.conversationId) {
        _historyRefreshTimer ??= Timer(const Duration(milliseconds: 250), () {
          _historyRefreshTimer = null;
          if (mounted) ref.invalidate(inboxHistoryProvider(widget.conversationId));
        });
      }
    });
  }

  void _saveDraft() {
    _sessionCache.saveDraft(widget.conversationId, controller.text);
  }

  @override
  void dispose() {
    controller.removeListener(_saveDraft);
    _historyRefreshTimer?.cancel();
    dictationGeneration++;
    recognizer.cancel();
    realtimeSubscription.close();
    controller.dispose();
    super.dispose();
  }

  Future<void> loadOlder(InboxHistoryPage latest) async {
    final cursor = (olderPage ?? latest).nextBeforeMessageId;
    if (loadingOlder || cursor == null) return;
    setState(() { loadingOlder = true; historyError = null; });
    try {
      final next = await ref.read(inboxRepositoryProvider).history(widget.conversationId, beforeMessageId: cursor);
      if (!mounted) return;
      if (next.hasMore && (next.nextBeforeMessageId == null || next.nextBeforeMessageId! >= cursor)) {
        throw const FormatException('Invalid history cursor');
      }
      setState(() {
        final ids = olderMessages.map((message) => message.id).toSet();
        olderMessages.addAll(next.items.where((message) => ids.add(message.id)));
        olderPage = next;
      });
    } catch (_) {
      if (mounted) setState(() => historyError = 'Could not load older messages. Retry.');
    } finally {
      if (mounted) setState(() => loadingOlder = false);
    }
  }

  Future<void> openDetails() async {
    final conversation = currentConversation;
    if (conversation == null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => FractionallySizedBox(
        heightFactor: .82,
        child: InboxDetailsSheet(
          conversation: conversation,
          onUpdated: (updated) {
            if (!mounted) return;
            setState(() => currentConversation = updated);
            ref.invalidate(inboxFilteredProvider);
      ref.invalidate(inboxUnreadCountsProvider);
          },
        ),
      ),
    );
  }

  Future<void> insertQuickReply() async {
    final replies = await showModalBottomSheet<InboxQuickReply>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Consumer(builder: (context, ref, _) {
          final result = ref.watch(inboxQuickRepliesProvider);
          return result.when(
            loading: () => const NotiqPageState.loading(),
            error: (_, __) => Center(child: TextButton(
              onPressed: () => ref.invalidate(inboxQuickRepliesProvider),
              child: const Text('Retry loading quick replies'),
            )),
            data: (items) => ListView(
              shrinkWrap: true,
              children: [
                const ListTile(title: Text('Quick replies')),
                ...items.map((reply) => ListTile(
                  title: Text(reply.title),
                  subtitle: Text(reply.body, maxLines: 2, overflow: TextOverflow.ellipsis),
                  onTap: () => Navigator.pop(context, reply),
                )),
                if (items.isEmpty) const ListTile(title: Text('No quick replies yet')),
              ],
            ),
          );
        }),
      ),
    );
    if (replies == null || !mounted) return;
    if (controller.text.trim().isNotEmpty) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Replace your draft?'),
          content: const Text('Your current message will be replaced with this saved reply.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Replace'),
            ),
          ],
        ),
      );
      if (replace != true || !mounted) return;
    }
    controller.text = replies.body;
    controller.selection = TextSelection.collapsed(offset: controller.text.length);
  }

  Future<void> toggleDictation() async {
    if (startingDictation || sending || currentConversation?.canReply != true) return;
    if (dictating) { await recognizer.stop(); if (mounted) setState(() => dictating = false); return; }
    final generation = ++dictationGeneration;
    setState(() { startingDictation = true; error = null; });
    try {
      final available = await recognizer.initialize(
        onStatus: (status) {
          if (mounted && (status == 'done' || status == 'notListening')) {
            setState(() => dictating = false);
          }
        },
        onError: (_) {
          if (mounted) setState(() { dictating = false; error = 'Voice typing unavailable. Check microphone permission and retry.'; });
        },
        options: [speech.SpeechToText.androidNoBluetooth],
      );
      if (!mounted || generation != dictationGeneration) return;
      if (!available) { setState(() => error = 'Voice typing is not available on this device.'); return; }
      setState(() => dictating = true);
      await recognizer.listen(
        onResult: (result) {
          if (!mounted || generation != dictationGeneration || !result.finalResult ||
              sending || currentConversation?.canReply != true) {
            return;
          }
          final transcript = result.recognizedWords.trim();
          if (transcript.isEmpty) return;
          final value = [controller.text.trimRight(), transcript].where((s) => s.isNotEmpty).join(' ');
          controller.value = TextEditingValue(text: value,
            selection: TextSelection.collapsed(offset: value.length));
        },
        listenOptions: speech.SpeechListenOptions(partialResults: false,
          listenMode: speech.ListenMode.dictation, cancelOnError: true),
      );
      if (!mounted) { await recognizer.cancel(); return; }
      setState(() => dictating = recognizer.isListening);
    } catch (_) {
      if (mounted) setState(() { dictating = false; error = 'Could not start voice typing.'; });
    } finally {
      if (mounted) setState(() => startingDictation = false);
    }
  }

  Future<void> showMediaGallery() async {
    final latest = ref.read(inboxHistoryProvider(widget.conversationId)).valueOrNull;
    final byId = {for (final m in olderMessages) m.id: m,
      for (final m in latest?.items ?? <InboxMessage>[]) m.id: m};
    final items = byId.values.where((m) => m.hasAttachment &&
      InboxMediaRules.safeUri(m.attachmentUrl) != null).toList()
      ..sort((a,b) => b.id.compareTo(a.id));
    await showModalBottomSheet<void>(context: context, isScrollControlled: true,
      showDragHandle: true, builder: (context) => SafeArea(child: FractionallySizedBox(
        heightFactor: .8, child: Column(children: [
          const ListTile(title: Text('Media & documents'),
            subtitle: Text('Attachments in loaded messages. Load older messages to see more.')),
          Expanded(child: items.isEmpty ? const Center(child: Text('No attachments found.')) :
            ListView.separated(itemCount: items.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, index) => ListTile(
                title: InboxMediaView(key: ValueKey(items[index].id), message: items[index],
                  foreground: Theme.of(context).colorScheme.onSurface),
                subtitle: Text(items[index].attachmentName),
              ))),
        ]))));
  }

  Future<void> openAttachmentMenu() async {
    final extensions = await showModalBottomSheet<List<String>>(context: context,
      showDragHandle: true, builder: (context) => SafeArea(child: Column(
        mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.description_outlined), title: const Text('Document'),
            onTap: () => Navigator.pop(context, <String>['pdf', 'docx'])),
          ListTile(leading: const Icon(Icons.image_outlined), title: const Text('Photos and videos'),
            onTap: () => Navigator.pop(context, <String>['jpg', 'jpeg', 'png', 'mp4'])),
          ListTile(leading: const Icon(Icons.music_note_outlined), title: const Text('Audio file'),
            onTap: () => Navigator.pop(context, <String>['mp3', 'ogg'])),
        ])));
    if (mounted && extensions != null) await chooseAttachment(extensions);
  }

  Future<void> chooseAttachment(List<String> extensions) async {
    if (uploading || sending || channel != InboxChannel.whatsapp || currentConversation?.canReply != true) return;
    setState(() { uploading = true; error = null; });
    try {
      final selection = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: extensions,
        withReadStream: true, withData: false,
      );
      if (!mounted || selection == null || selection.files.isEmpty) return;
      final file = selection.files.single;
      final validation = InboxMediaRules.validateFile(file.name, file.size);
      if (validation != null) { setState(() => error = validation); return; }
      final stream = file.readStream;
      if (stream == null) { setState(() => error = 'Cannot read selected file.'); return; }
      final bytes = <int>[];
      await for (final chunk in stream) {
        if (!mounted) return;
        if (bytes.length + chunk.length > file.size) throw const FormatException('File size changed');
        bytes.addAll(chunk);
      }
      if (!mounted) return;
      if (bytes.length != file.size) throw const FormatException('Incomplete file');
      final uploaded = await ref.read(inboxRepositoryProvider).uploadAttachment(file.name, bytes);
      if (mounted) setState(() => attachment = uploaded);
    } catch (_) {
      if (mounted) setState(() => error = 'Attachment upload failed. Please retry.');
    } finally {
      if (mounted) setState(() => uploading = false);
    }
  }

  Future<void> sendReply() async {
    final body = controller.text.trim();
    if ((body.isEmpty && attachment == null) || sending || uploading || dictating || startingDictation || currentConversation?.canReply != true) return;
    if (channel == InboxChannel.whatsapp) {
      final validation = InboxMediaRules.validateBody(body, attachment?.mime);
      if (validation != null) { setState(() => error = validation); return; }
    }
    if (_replyUnconfirmed) {
      setState(() => error = 'Previous reply was not confirmed. Check the conversation and acknowledge before resending.');
      return;
    }
    setState(() { sending = true; error = null; });
    // Mark before the request so leaving the chat during a send cannot cause a blind retry.
    _sessionCache.unconfirmed.add(widget.conversationId);
    try {
      await ref.read(inboxRepositoryProvider).reply(widget.conversationId, body, channel: channel, attachment: attachment);
      _sessionCache.unconfirmed.remove(widget.conversationId);
      _sessionCache.saveDraft(widget.conversationId, '');
      if (!mounted) return;
      controller.clear();
      setState(() => attachment = null);
      ref.invalidate(inboxHistoryProvider(widget.conversationId));
      ref.invalidate(inboxFilteredProvider);
      ref.invalidate(inboxUnreadCountsProvider);
    } catch (_) {
      if (mounted) setState(() { _replyUnconfirmed = true; error = 'Reply not confirmed. Check messages before trying again.'; });
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<void> markRead() async {
    if (markingRead) return;
    setState(() { markingRead = true; error = null; });
    try {
      final updated = await ref.read(inboxRepositoryProvider).markRead(widget.conversationId, channel: channel);
      if (!mounted) return;
      setState(() => currentConversation = updated);
      ref.invalidate(inboxFilteredProvider);
      ref.invalidate(inboxUnreadCountsProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Marked as read')),
        );
      }
    } catch (_) {
      if (mounted) setState(() => error = 'Could not mark as read.');
    } finally {
      if (mounted) setState(() => markingRead = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final messages = ref.watch(inboxHistoryProvider(widget.conversationId));
    ref.listen(inboxHistoryProvider(widget.conversationId), (_, next) {
      final data = next.asData?.value;
      if (data != null) _sessionCache.saveHistory(widget.conversationId, data);
    });
    if (messages.asData != null) _sessionCache.saveHistory(widget.conversationId, messages.asData!.value);
    final cached = _sessionCache.histories[widget.conversationId];
    final visible = messages.valueOrNull ?? cached;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: colors.primaryContainer,
            child: Text(widget.title.isEmpty ? '?' : widget.title[0].toUpperCase(),
                style: TextStyle(color: colors.onPrimaryContainer,
                    fontSize: 14, fontWeight: FontWeight.bold)),
          ),
          const SizedBox(width: 10),
          Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.title, overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium),
              Text('${InboxChannel.label(channel)} conversation', style: theme.textTheme.bodySmall),
            ],
          )),
        ]),
        actions: [
          IconButton(
            tooltip: 'Conversation details',
            icon: const Icon(Icons.tune_rounded),
            onPressed: currentConversation == null || !InboxChannel.supported.contains(channel) ? null : openDetails,
          ),
          PopupMenuButton<String>(tooltip: 'Conversation actions', onSelected: (action) {
            if (action == 'read') { markRead(); }
            else if (action == 'media') { showMediaGallery(); }
            else if (action == 'refresh') { ref.invalidate(inboxHistoryProvider(widget.conversationId)); }
          }, itemBuilder: (_) => [
            PopupMenuItem(value: 'read', enabled: !markingRead && InboxChannel.supported.contains(channel), child: const Text('Mark as read')),
            const PopupMenuItem(value: 'media', child: Text('Media & documents')),
            const PopupMenuItem(value: 'refresh', child: Text('Refresh messages')),
          ]),
        ],
      ),
      body: SafeArea(
        child: Column(children: [
          const InboxConnectionNotice(),
          if (messages.hasError && visible != null)
            InboxStaleNotice(onRetry: () => ref.invalidate(inboxHistoryProvider(widget.conversationId))),
          if (_replyUnconfirmed) MaterialBanner(
            content: const Text('Previous reply unconfirmed. Refresh and check for duplicates before resending.'),
            actions: [TextButton(onPressed: () async {
              try {
                await ref.refresh(inboxHistoryProvider(widget.conversationId).future);
                if (!mounted) return;
                final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
                  title: const Text('Allow another send?'),
                  content: const Text('Check that your earlier reply was not already sent. Resending can create duplicates.'),
                  actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                    TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('I checked'))],
                ));
                if (confirmed == true && mounted) setState(() {
                  _sessionCache.unconfirmed.remove(widget.conversationId);
                  _replyUnconfirmed = false;
                });
              } catch (_) { if (mounted) setState(() => error = 'Could not refresh messages. Try again.'); }
            }, child: const Text('Check & unlock'))],
          ),
          if (currentConversation != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                Chip(label: Text(switch (currentConversation!.status) {
                  2 => 'Resolved',
                  3 => 'Pending',
                  _ => 'Open',
                })),
                Chip(label: Text(currentConversation!.mode == 2 ? 'Human' : 'Bot')),
                if (currentConversation!.assignedUserName?.isNotEmpty == true)
                  Chip(label: Text(currentConversation!.assignedUserName!)),
              ]),
            ),
          if (currentConversation?.mode == 1)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Text('Bot mode is active. Switch to Human in conversation details to reply.',
                style: theme.textTheme.bodySmall),
            ),
          if (error != null)
            MaterialBanner(
              content: Text(error!),
              leading: Icon(Icons.error_outline, color: colors.error),
              actions: [TextButton(
                onPressed: () => setState(() => error = null),
                child: const Text('Dismiss'),
              )],
            ),
          Expanded(child: (visible == null ? messages : AsyncData(visible)).when(
            loading: () => const NotiqPageState.loading(),
            error: (_, __) => NotiqPageState.error(title: 'Messages could not be loaded', onRetry: () => ref.invalidate(inboxHistoryProvider(widget.conversationId))),
            data: (latest) {
              final byId = {for (final item in olderMessages) item.id: item,
                for (final item in latest.items) item.id: item};
              final items = byId.values.toList()..sort((a,b) => a.id.compareTo(b.id));
              final more = (olderPage ?? latest).hasMore;
              if (items.isEmpty && !more) return const NotiqPageState.empty(title: 'No messages yet', icon: Icons.chat_bubble_outline);
              return ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 16, 12, 18),
                    itemCount: items.length + (more ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (more && index == 0) {
                        return TextButton(
                          onPressed: loadingOlder ? null : () => loadOlder(latest),
                          child: Text(loadingOlder ? 'Loading older messages…' : historyError ?? 'Load older messages'),
                        );
                      }
                      final message = items[index - (more ? 1 : 0)];
                      final delivery = inboxDeliveryLabel(message.status);
                      final outbound = message.direction == 2 ||
                          message.direction?.toString().toLowerCase() == 'outbound';
                      return Align(
                        alignment: outbound ? Alignment.centerRight : Alignment.centerLeft,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: (MediaQuery.sizeOf(context).width * (MediaQuery.sizeOf(context).width < 360 ? .92 : .82)).clamp(0.0, 560.0).toDouble(),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 9),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: outbound ? NotiqTheme.outgoingBubble(colors) : NotiqTheme.incomingBubble(colors),
                                border: outbound ? null : Border.all(color: colors.outlineVariant),
                                borderRadius: BorderRadius.only(
                                  topLeft: const Radius.circular(16),
                                  topRight: const Radius.circular(16),
                                  bottomLeft: Radius.circular(outbound ? 16 : 4),
                                  bottomRight: Radius.circular(outbound ? 4 : 16),
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 11),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (message.content.isNotEmpty || !message.hasAttachment) Text(
                                      message.content.isEmpty
                                          ? '[Non-text message]' : message.content,
                                      style: TextStyle(
                                        color: outbound ? NotiqTheme.outgoingText(colors) : colors.onSurface,
                                        height: 1.35,
                                      ),
                                    ),
                                    if (message.hasAttachment) InboxMediaView(message: message, foreground: outbound ? NotiqTheme.outgoingText(colors) : colors.onSurface),
                                    if (!message.hasAttachment && message.messageType.isNotEmpty &&
                                        message.messageType.toLowerCase() != 'text') ...[
                                      const SizedBox(height: 4),
                                      Text('Type: ${message.messageType}',
                                        style: TextStyle(fontSize: 11,
                                          color: outbound ? NotiqTheme.outgoingText(colors) : colors.onSurfaceVariant)),
                                    ],
                                    if (outbound && delivery != null) Text(delivery, style: TextStyle(fontSize: 10, color: NotiqTheme.outgoingText(colors))),
                                    if (message.createdAt != null) ...[
                                      const SizedBox(height: 5),
                                      Text(
                                        DateFormat('h:mm a').format(message.createdAt!.toLocal()),
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: outbound
                                              ? NotiqTheme.outgoingText(colors).withValues(alpha: .78)
                                              : colors.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  );
            },
          )),
          if (uploading) const LinearProgressIndicator(),
          if (attachment != null)
            ListTile(
              leading: const Icon(Icons.attach_file),
              title: Text(attachment!.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text('${(attachment!.size / InboxMediaRules.mb).toStringAsFixed(2)} MB · Ready to send'),
              trailing: IconButton(
                tooltip: 'Remove attachment',
                onPressed: sending || uploading ? null : () => setState(() => attachment = null),
                icon: const Icon(Icons.close),
              ),
            ),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              color: colors.surface,
              border: Border(top: BorderSide(color: theme.dividerColor)),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
              if (channel == InboxChannel.whatsapp) IconButton(
                tooltip: 'Attach file',
                onPressed: sending || uploading || currentConversation?.canReply != true ? null : openAttachmentMenu,
                icon: const Icon(Icons.attach_file_rounded),
              ),
              IconButton(
                tooltip: 'Quick replies',
                onPressed: sending || currentConversation?.canReply != true ? null : insertQuickReply,
                icon: const Icon(Icons.bolt_outlined),
              ),
              const Spacer(),
              IconButton(tooltip: dictating ? 'Stop voice typing' : 'Start voice typing', onPressed: sending || startingDictation || currentConversation?.canReply != true ? null : toggleDictation, icon: Icon(dictating ? Icons.mic : Icons.mic_none, color: dictating ? colors.error : null)),
              ]),
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(child: TextField(
                controller: controller,
                enabled: !sending && currentConversation?.canReply == true,
                minLines: 1,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  hintText: currentConversation?.canReply == true
                      ? 'Write a reply...' : 'Switch to Human mode to reply',
                  isDense: true,

                ),
              )),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: 'Send reply',
                onPressed: _replyUnconfirmed || sending || uploading || dictating || startingDictation || currentConversation?.canReply != true ? null : sendReply,
                icon: sending
                    ? SizedBox(width: 18, height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2,
                            color: colors.onPrimary))
                    : const Icon(Icons.send_rounded),
              ),
            ]),]),
          ),
        ]),
      ),
    );
  }
}
