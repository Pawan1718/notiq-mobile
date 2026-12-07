import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:speech_to_text/speech_to_text.dart' as speech;
import '../../core/widgets/notiq_page_state.dart';
import '../../core/theme/notiq_theme.dart';
import '../../core/api/api_response.dart';
import '../../core/realtime/inbox_realtime_service.dart';
import 'inbox_sync_state.dart';
import 'inbox_repository.dart';
import 'inbox_models.dart';
import 'inbox_details_sheet.dart';
import 'inbox_media.dart';
import 'widgets/inbox_media_gallery.dart';
import 'inbox_inline_player.dart';
import 'widgets/conversation_tile.dart';
import 'widgets/conversation_header.dart';
import 'widgets/conversation_timeline.dart';
import 'widgets/inbox_skeleton.dart';
import 'widgets/message_composer.dart';
import 'widgets/mint_mark.dart';
import '../notifications/chat_sounds.dart';
import 'widgets/inbox_group_picker.dart';
import 'widgets/inbox_contact_timeline.dart';
import '../../core/auth/auth_controller.dart';
import 'new_chat_page.dart';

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

class _ConversationPageState extends ConsumerState<ConversationPage> with WidgetsBindingObserver {
  final controller = TextEditingController();
  late final InboxSessionCache _sessionCache;
  bool _replyUnconfirmed = false;
  bool sending = false;
  bool uploading = false;
  bool uploadTransferring = false;
  double? uploadProgress;
  CancelToken? _uploadCancel;
  String? _uploadName;
  InboxAttachment? attachment;
  final speech.SpeechToText recognizer = speech.SpeechToText();
  bool dictating = false;
  bool startingDictation = false;
  int dictationGeneration = 0;
  bool markingRead = false;
  bool updatingConversation = false;
  bool messageSearchOpen = false;
  String messageSearch = '';
  final messageSearchController = TextEditingController();
  bool loadingOlder = false;
  String? historyError;
  final List<InboxMessage> olderMessages = [];
  int _messageRevision = 0, _sortedMessageRevision = -1;
  InboxHistoryPage? _sortedHistory;
  List<InboxMessage> _sortedMessages = const [];
  List<InboxMessage> _searchResults = const [];
  String? _lastSearchQuery;
  List<InboxMessage>? _searchedMessages;
  Timer? _messageSearchTimer;
  DateTime? _lastInboundAt;
  CancelToken? _olderCancel;
  String? _lastSavedDraft;
  InboxHistoryPage? olderPage;
  InboxHistoryPage? _previousLatest;
  int? _initialUnreadBoundary;
  bool _initialUnreadKnown = false;
  bool _initialUnreadIncomplete = false;
  String? _lastReadAttempt;
  String? _retriedReadKey;
  Timer? _readRetryTimer;
  Timer? _replyWindowTimer;
  DateTime? _scheduledReplyExpiry;
  bool _historyRefreshing = false, _historyRefreshAgain = false, _snapshotRequested = false;
  bool _remoteTyping = false, _botTyping = false;
  Timer? _remoteTypingTimer, _botTypingTimer, _typingIdle;
  DateTime? _lastTypingSent;
  final _composerFocus = FocusNode();
  final _liveStatuses = <int, Object>{};
  bool _foreground = true;
  int _conversationRevision = 0;
  late final InboxRealtimeService _realtime;
  bool _checkingReply = false;
  bool _historyGap = false;
  int? _gapCursor;
  int? _gapTarget;
  int _jumpToLatest = 0;
  Timer? _historyRefreshTimer;
  String? error;
  InboxConversation? currentConversation;
  int get channel => widget.initialConversation?.channel ?? 0;
  late final ProviderSubscription<AsyncValue<InboxRealtimeEvent>> realtimeSubscription;

  final _pendingIncomingSounds = <int>{};

  bool get _canPlayChatSounds => mounted && _foreground &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
      ModalRoute.of(context)?.isCurrent == true &&
      ref.read(chatSoundsProvider).valueOrNull == true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _realtime = ref.read(inboxRealtimeServiceProvider);
    _composerFocus.addListener(_onComposerFocus);
    currentConversation = widget.initialConversation;
    _sessionCache = ref.read(inboxSessionCacheProvider);
    controller.text = _sessionCache.drafts[widget.conversationId] ?? '';
    controller.addListener(_saveDraft);
    _replyUnconfirmed = _sessionCache.unconfirmed.contains(widget.conversationId);
    final pending = _sessionCache.pendingReply(widget.conversationId);
    if (pending != null) {
      sending = true;
      unawaited(_restoreAfterPendingReply(pending, controller.text));
    }
    realtimeSubscription = ref.listenManual(inboxRealtimeProvider, (_, next) {
      final event = next.valueOrNull;
      if (event == null || !mounted) return;
      if (event.state != InboxConnectionState.connected) {
        _clearTypingIndicators();
        _lastTypingSent = null;
      }
      if (event.typing != null) {
        if (event.conversationId == widget.conversationId) _handleTyping(event);
        return;
      }
      if (!event.requiresSync ||
          (event.conversationId != null && event.conversationId != widget.conversationId)) return;
      if (event.messageChanged || event.updatedConversation != null) _conversationRevision++;
      if (event.updatedConversation != null && currentConversation != null) {
        final updated = applyInboxConversationUpdate(currentConversation!, event.updatedConversation!);
        if (updated != null) setState(() => currentConversation = updated);
      }
      if (event.messageId != null && inboxDeliveryLabel(event.messageStatus) != null) {
        final id = event.messageId!;
        _messageRevision++;
        _liveStatuses[id] = mergeInboxDeliveryStatus(_liveStatuses[id], event.messageStatus)!;
        while (_liveStatuses.length > 1000) { _liveStatuses.remove(_liveStatuses.keys.first); }
        setState(() {
          final index = olderMessages.indexWhere((m) => m.id == id);
          if (index >= 0) olderMessages[index] = olderMessages[index].withStatus(
            mergeInboxDeliveryStatus(olderMessages[index].status, _liveStatuses[id]));
        });
      }
      if (event.messageChanged) {
        _clearTypingIndicators();
        final id = event.messageId;
        if (id != null && _canPlayChatSounds && _previousLatest != null &&
            id > (_previousLatest!.items.lastOrNull?.id ?? 0)) {
          _pendingIncomingSounds.add(id);
          while (_pendingIncomingSounds.length > 64) {
            _pendingIncomingSounds.remove(_pendingIncomingSounds.first);
          }
        }
      }
      _scheduleHistorySync(snapshot: event.conversationId == null || event.messageChanged ||
          event.updatedConversation != null);
    });
  }

  void _scheduleHistorySync({bool snapshot = false}) {
    if (!mounted || !_foreground) return;
    _snapshotRequested = _snapshotRequested || snapshot;
    if (_historyRefreshing) { _historyRefreshAgain = true; return; }
    _historyRefreshTimer ??= Timer(const Duration(milliseconds: 350), () {
      _historyRefreshTimer = null;
      if (mounted && _foreground) unawaited(_syncHistory());
    });
  }

  Future<void> _syncHistory() async {
    if (_historyRefreshing || !mounted || !_foreground) return;
    final snapshot = _snapshotRequested;
    final revision = _conversationRevision;
    _snapshotRequested = false;
    _historyRefreshing = true;
    try {
      ref.invalidate(inboxHistoryProvider(widget.conversationId));
      await ref.read(inboxHistoryProvider(widget.conversationId).future);
      if (!mounted || !_foreground) return;
      final item = currentConversation;
      if (snapshot && item != null) {
        try {
          final fresh = await ref.read(inboxRepositoryProvider).findConversation(item);
          if (mounted && fresh != null && currentConversation?.id == fresh.id && revision == _conversationRevision && !updatingConversation && !markingRead) {
            setState(() => currentConversation = fresh);
          }
        } catch (_) { /* Keep authorized last-known state; REST mutations remain authoritative. */ }
      }
    } catch (_) { /* Provider error and cached history remain visible. */ }
    finally {
      _historyRefreshing = false;
      if (mounted && _historyRefreshAgain) {
        _historyRefreshAgain = false;
        _scheduleHistorySync();
      }
    }
  }

  void _handleTyping(InboxRealtimeEvent event) {
    if (!_foreground) return;
    if (event.botTyping) {
      _botTypingTimer?.cancel();
      setState(() => _botTyping = event.typing == true);
      if (_botTyping) _botTypingTimer = Timer(const Duration(seconds: 120), () {
        if (mounted) setState(() => _botTyping = false);
      });
    } else {
      _remoteTypingTimer?.cancel();
      setState(() => _remoteTyping = event.typing == true);
      if (_remoteTyping) _remoteTypingTimer = Timer(const Duration(milliseconds: 3500), () {
        if (mounted) setState(() => _remoteTyping = false);
      });
    }
  }

  void _clearTypingIndicators() {
    _remoteTypingTimer?.cancel(); _botTypingTimer?.cancel();
    if (mounted && (_remoteTyping || _botTyping)) setState(() {
      _remoteTyping = false; _botTyping = false;
    });
  }

  void _onComposerFocus() { if (!_composerFocus.hasFocus) _stopLocalTyping(); }

  void _stopLocalTyping() {
    _typingIdle?.cancel();
    _lastTypingSent = null;
    _realtime.setTyping(widget.conversationId, false);
  }

  void _saveDraft() {
    if (_lastSavedDraft == controller.text) return;
    _lastSavedDraft = controller.text;
    _sessionCache.saveDraft(widget.conversationId, controller.text);
    if (!_foreground || !_composerFocus.hasFocus || channel != InboxChannel.whatsapp ||
        !_canReplyAsCurrentUser || controller.text.trim().isEmpty ||
        ModalRoute.of(context)?.isCurrent != true) {
      _stopLocalTyping();
      return;
    }
    final now = DateTime.now();
    if (_lastTypingSent == null || now.difference(_lastTypingSent!) >= const Duration(seconds: 2)) {
      _lastTypingSent = now;
      _realtime.setTyping(widget.conversationId, true);
    }
    _typingIdle?.cancel();
    _typingIdle = Timer(const Duration(seconds: 3), _stopLocalTyping);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      _scheduleHistorySync(snapshot: true);
    } else {
      _pendingIncomingSounds.clear();
      _stopLocalTyping();
      _clearTypingIndicators();
      _historyRefreshTimer?.cancel(); _historyRefreshTimer = null;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopLocalTyping();
    _remoteTypingTimer?.cancel(); _botTypingTimer?.cancel();
    _composerFocus.removeListener(_onComposerFocus);
    _composerFocus.dispose();
    _uploadCancel?.cancel('Conversation closed');
    _olderCancel?.cancel('Conversation closed');
    InboxPlaybackCoordinator.stop();
    controller.removeListener(_saveDraft);
    _historyRefreshTimer?.cancel();
    _readRetryTimer?.cancel();
    _replyWindowTimer?.cancel();
    _messageSearchTimer?.cancel();
    dictationGeneration++;
    recognizer.cancel();
    realtimeSubscription.close();
    controller.dispose();
    messageSearchController.dispose();
    super.dispose();
  }

  Future<void> loadOlder(InboxHistoryPage latest) async {
    final fetchingGap = _historyGap;
    final cursor = fetchingGap ? _gapCursor : (olderPage ?? latest).nextBeforeMessageId;
    if (loadingOlder || cursor == null) return;
    final token = CancelToken(); _olderCancel = token;
    setState(() { loadingOlder = true; historyError = null; });
    try {
      final next = await ref.read(inboxRepositoryProvider).history(widget.conversationId, beforeMessageId: cursor, cancelToken: token);
      if (!mounted) return;
      if (next.hasMore && (next.nextBeforeMessageId == null || next.nextBeforeMessageId! >= cursor)) {
        throw const FormatException('Invalid history cursor');
      }
      setState(() {
        _messageRevision++;
        final ids = olderMessages.map((message) => message.id).toSet();
        olderMessages.addAll(next.items.where((message) => ids.add(message.id)));
        _updateLastInbound();
        if (fetchingGap) {
          if (_gapCursor != cursor) return;
          if (next.items.any((item) => item.id <= (_gapTarget ?? 0)) || !next.hasMore) {
            _historyGap = false;
            _gapCursor = null;
            _gapTarget = null;
            if (!next.hasMore) olderPage = next;
          } else {
            _gapCursor = next.nextBeforeMessageId;
          }
        } else {
          olderPage = next;
        }
      });
    } catch (_) {
      if (mounted) setState(() => historyError = 'Could not load older messages. Retry.');
    } finally {
      if (mounted) setState(() => loadingOlder = false);
    }
  }

  void _acceptLatest(InboxHistoryPage data) {
    final previous = _previousLatest;
    if (identical(previous, data)) return;
    _messageRevision++;
    if (previous != null) {
      final latestIds = data.items.map((m) => m.id).toSet();
      final archived = {for (final m in olderMessages) m.id: m,
        for (final m in previous.items) if (!latestIds.contains(m.id)) m.id: m};
      olderMessages..clear()..addAll(archived.values);
      olderPage ??= previous;
      if (previous.items.isNotEmpty && data.items.isNotEmpty &&
          data.items.first.id > previous.items.last.id && data.hasMore) {
        _historyGap = true;
        _gapCursor = data.nextBeforeMessageId;
        _gapTarget = previous.items.last.id;
      }
    }
    // REST acknowledgement removes stale event overlays; retain only a newer
    // confirmed delivery progression until the REST response catches up.
    for (final message in data.items) {
      final live = _liveStatuses[message.id];
      if (live == null) continue;
      final server = inboxDeliveryLabel(message.status);
      final event = inboxDeliveryLabel(live);
      if (server == event || server == 'Read' || (server == 'Delivered' && event != 'Read') ||
          (server == 'Sent' && (event == 'Failed' || event == 'Cancelled'))) {
        _liveStatuses.remove(message.id);
      }
    }
    var playIncoming = false;
    for (final message in data.items) {
      if (!_pendingIncomingSounds.remove(message.id)) continue;
      if (const ['1', 'inbound'].contains(message.direction.toString().toLowerCase())) {
        playIncoming = true;
      }
    }
    if (playIncoming && _canPlayChatSounds) unawaited(playChatSound(ChatSound.incoming));
    _previousLatest = data;
    _updateLastInbound();
    if (!_initialUnreadKnown) {
      final count = widget.initialConversation?.unreadCount ?? 0;
      final boundary = initialUnreadBoundary(data.items, count);
      _initialUnreadBoundary = boundary;
      _initialUnreadIncomplete = count > 0 && boundary == null;
      _initialUnreadKnown = true;
    }
  }

  void _onLatestVisible() {
    if (!mounted || !_foreground || markingRead || messageSearchOpen ||
        !InboxChannel.supported.contains(channel) ||
        (currentConversation?.unreadCount ?? 0) <= 0 ||
        ref.read(inboxHistoryProvider(widget.conversationId)).asData == null ||
        ref.read(inboxHistoryProvider(widget.conversationId)).isLoading ||
        ModalRoute.of(context)?.isCurrent != true) return;
    final item = currentConversation!;
    final latestId = _previousLatest?.items.lastOrNull?.id;
    final key = '${item.unreadCount}:${item.lastMessageAtUtc}:$latestId';
    if (_lastReadAttempt == key) return;
    _readRetryTimer?.cancel();
    _lastReadAttempt = key;
    unawaited(markRead(quiet: true, readKey: key));
  }

  bool get _canReplyAsCurrentUser => currentConversation?.canReplyAs(ref.read(accountProfileProvider).valueOrNull?.userId) == true;
  bool get _assignedElsewhere => currentConversation?.assignedToAnother(ref.read(accountProfileProvider).valueOrNull?.userId) == true;

  final _actionsMenu = GlobalKey<PopupMenuButtonState<String>>();
  bool _showMoreActions = false;

  Future<void> _addToGroup() async {
    final item = currentConversation;
    if (item == null) return;
    final added = await showInboxGroupPicker(context, item);
    if (mounted && added == true) _scheduleHistorySync(snapshot: true);
  }

  Future<void> openDetails([InboxDetailsSection section = InboxDetailsSection.all]) async {
    final conversation = currentConversation;
    if (conversation == null || sending || uploading || dictating || startingDictation) return;
    final fullPage = section == InboxDetailsSection.all;
    final details = InboxDetailsSheet(
      conversation: conversation,
      section: section,
      fullPage: fullPage,
      onOpenMedia: fullPage ? showMediaGallery : null,
      onOpenTimeline: fullPage ? openCustomerTimeline : null,
      onUpdated: (updated) {
        if (!mounted) return;
        setState(() { currentConversation = updated; _conversationRevision++; });
        ref.invalidate(inboxFilteredProvider);
        ref.invalidate(inboxUnreadCountsProvider);
      },
    );
    if (fullPage) {
      await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (context) => Theme(
          data: NotiqTheme.conversation(Theme.of(context)),
          child: details,
        ),
      ));
    } else {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => FractionallySizedBox(heightFactor: .82, child: details),
      );
    }
  }

  Future<void> updateConversationAction(String action) async {
    final item = currentConversation;
    if (item == null || updatingConversation || markingRead) return;
    setState(() { updatingConversation = true; error = null; });
    try {
      final repo = ref.read(inboxRepositoryProvider);
      final updated = switch (action) {
        'pin' when item.canPin => await repo.setPinned(item.id, !item.isPinned, channel: channel),
        'status' when item.canCollaborate => await repo.updateStatus(item.id, item.status == 2 ? 1 : 2, channel: channel),
        _ => throw UnsupportedError('Conversation action unavailable'),
      };
      if (!mounted) return;
      setState(() { currentConversation = updated; _conversationRevision++; });
      ref.invalidate(inboxFilteredProvider);
      ref.invalidate(inboxUnreadCountsProvider);
    } catch (_) {
      if (mounted) setState(() => error = 'Could not update conversation. Check access and retry.');
    } finally {
      if (mounted) setState(() => updatingConversation = false);
    }
  }

  Future<void> openCustomerTimeline() async {
    InboxPlaybackCoordinator.stop();
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => InboxContactTimeline(
        conversationId: widget.conversationId,
        customerName: currentConversation == null
            ? widget.title : conversationDisplayName(currentConversation!),
        currentAgentName: ref.read(accountProfileProvider).valueOrNull?.name,
      ),
    ));
  }

  Future<void> openAiAssist() async {
    final item = currentConversation;
    if (item == null || !item.canAssist || sending || uploading || dictating ||
        startingDictation || updatingConversation || _replyUnconfirmed) return;
    setState(() { updatingConversation = true; error = null; });
    try {
      final result = await ref.read(inboxRepositoryProvider).assist(item.id, item.channel);
      if (!mounted) return;
      final draft = await showModalBottomSheet<String>(
        context: context, isScrollControlled: true, showDragHandle: true,
        builder: (sheet) => SafeArea(child: FractionallySizedBox(
          heightFactor: .8, child: ListView(padding: const EdgeInsets.all(16), children: [
            Text('Ask Mint', style: Theme.of(sheet).textTheme.titleLarge),
            const Text('Review suggestions before sending. Nothing is sent automatically.'),
            for (final entry in [
              ('Summary', result.summary), ('Customer intent', result.intent),
              ('Next action', result.nextAction), ('Suggested reply', result.suggestedReply),
            ])
              if (entry.$2.trim().isNotEmpty) Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(entry.$1, style: Theme.of(sheet).textTheme.titleSmall),
                  SelectableText(entry.$2),
                ]),
              ),
            if (result.unavailableReason.isNotEmpty) Text(result.unavailableReason),
            if (result.requiresHumanReview && result.suggestedReply.trim().isNotEmpty)
              FilledButton(onPressed: () => Navigator.pop(sheet, result.suggestedReply),
                child: const Text('Use as editable draft')),
          ]),
        )),
      );
      if (!mounted || draft == null) return;
      if (!_canReplyAsCurrentUser || !_windowKnownOpen || _replyUnconfirmed) {
        setState(() => error = 'Select You in the reply picker, then check the assignment and messaging window.');
        return;
      }
      if (controller.text.trim().isNotEmpty) {
        final accepted = await showDialog<bool>(context: context, builder: (dialog) => AlertDialog(
          title: const Text('Replace current draft?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Replace')),
          ],
        ));
        if (!mounted || accepted != true || !_canReplyAsCurrentUser || !_windowKnownOpen) return;
      }
      controller.text = draft;
      controller.selection = TextSelection.collapsed(offset: draft.length);
    } catch (_) {
      if (mounted) setState(() => error = 'Mint is unavailable. Check workspace setup and permissions.');
    } finally {
      if (mounted) setState(() => updatingConversation = false);
    }
  }

  void _scheduleMessageSearch(String value) {
    _messageSearchTimer?.cancel();
    final query = value.trim().toLowerCase();
    if (query == messageSearch) return;
    _messageSearchTimer = Timer(const Duration(milliseconds: 180), () {
      if (mounted && messageSearchOpen) setState(() => messageSearch = query);
    });
  }

  void toggleMessageSearch() {
    _messageSearchTimer?.cancel();
    setState(() {
      messageSearchOpen = !messageSearchOpen;
      messageSearch = '';
      messageSearchController.clear();
    });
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
    if (startingDictation || sending || !_canReplyAsCurrentUser) return;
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
              sending || !_canReplyAsCurrentUser) {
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
    InboxPlaybackCoordinator.stop();
    final latest = ref.read(inboxHistoryProvider(widget.conversationId)).valueOrNull;
    final byId = {for (final m in olderMessages) m.id: m,
      for (final m in latest?.items ?? <InboxMessage>[]) m.id: m};
    final items = byId.values.where((m) => m.hasAttachment).toList()
      ..sort((a,b) => b.id.compareTo(a.id));
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => InboxMediaGallery(messages: items)),
    );
    InboxPlaybackCoordinator.stop();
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
    if (uploading || sending || channel != InboxChannel.whatsapp ||
        !_canReplyAsCurrentUser || !_windowKnownOpen) return;
    setState(() { uploading = true; error = null; uploadProgress = null; });
    CancelToken? token;
    try {
      final selection = await FilePicker.platform.pickFiles(
        type: FileType.custom, allowedExtensions: extensions,
        withReadStream: true, withData: false,
      );
      if (!mounted || selection == null || selection.files.isEmpty) return;
      final file = selection.files.single;
      final validation = InboxMediaRules.validateFile(file.name, file.size);
      if (validation != null) { setState(() => error = validation); return; }
      final stream = file.readStream;
      if (stream == null) { setState(() => error = 'Cannot read selected file.'); return; }
      if (!_canReplyAsCurrentUser || !_windowKnownOpen) {
        setState(() => error = 'Reply window or permissions changed.');
        return;
      }
      final activeToken = CancelToken();
      token = activeToken;
      _uploadCancel = activeToken;
      setState(() { uploadTransferring = true; _uploadName = file.name; uploadProgress = 0; });
      final uploaded = await ref.read(inboxRepositoryProvider).uploadAttachmentStream(
        file.name, file.size, stream, cancelToken: activeToken,
        onProgress: (sent, total) {
          if (!mounted || _uploadCancel != activeToken || activeToken.isCancelled) return;
          final fraction = InboxMediaRules.uploadFraction(sent, total);
          if (fraction == null || uploadProgress == null ||
              (fraction - uploadProgress!).abs() >= .01 || fraction == 1) {
            setState(() => uploadProgress = fraction);
          }
        },
      );
      if (mounted && !activeToken.isCancelled) setState(() => attachment = uploaded);
    } catch (_) {
      if (mounted && token?.isCancelled != true) {
        setState(() => error = 'Attachment upload failed. Select the file again to retry.');
      }
    } finally {
      _uploadCancel = null;
      if (mounted) setState(() {
        uploading = false; uploadTransferring = false; uploadProgress = null; _uploadName = null;
      });
    }
  }

  bool get _hasTemplateContext {
    final item = currentConversation;
    return item != null && item.channel == InboxChannel.whatsapp &&
        (item.contactId ?? 0) > 0 && (item.providerSettingId ?? 0) > 0;
  }

  void _updateLastInbound() {
    final history = _previousLatest;
    if (channel != InboxChannel.whatsapp || history == null) return;
    DateTime? latest;
    for (final message in history.items.followedBy(olderMessages)) {
      if (!const ['1', 'inbound'].contains(message.direction.toString().toLowerCase())) continue;
      final time = message.createdAt;
      if (time != null && (latest == null || time.isAfter(latest))) latest = time;
    }
    _lastInboundAt = latest;
  }

  DateTime? _replyWindowExpiry(DateTime now) {
    final latest = _lastInboundAt;
    return latest == null || latest.isAfter(now)
        ? null : latest.add(const Duration(hours: 24));
  }

  bool get _windowKnownOpen {
    if (channel != InboxChannel.whatsapp) return true;
    final now = DateTime.now();
    return _replyWindowExpiry(now)?.isAfter(now) == true;
  }

  void _scheduleReplyWindowExpiry(DateTime? expiry, DateTime now) {
    final upcoming = expiry != null && expiry.isAfter(now) ? expiry : null;
    if (upcoming == _scheduledReplyExpiry) return;
    _replyWindowTimer?.cancel();
    _scheduledReplyExpiry = upcoming;
    if (upcoming == null) return;
    _replyWindowTimer = Timer(upcoming.difference(now), () {
      _scheduledReplyExpiry = null;
      if (mounted) setState(() {});
    });
  }

  Future<void> openApprovedTemplate() async {
    final item = currentConversation;
    if (item == null || !_hasTemplateContext || sending || uploading ||
        dictating || startingDictation || _replyUnconfirmed || !_canReplyAsCurrentUser) return;
    final queued = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => NewChatPage(conversation: item)),
    );
    if (mounted && queued == true) {
      setState(() => _jumpToLatest++);
      ref.invalidate(inboxHistoryProvider(widget.conversationId));
      ref.invalidate(inboxFilteredProvider);
      ref.invalidate(inboxUnreadCountsProvider);
    }
  }

  Future<void> _restoreAfterPendingReply(Future<void> pending, String openedDraft) async {
    await pending;
    if (!mounted) return;
    final id = widget.conversationId;
    final savedDraft = _sessionCache.drafts[id] ?? '';
    if (controller.text == openedDraft && savedDraft != openedDraft) {
      controller.text = savedDraft;
    }
    setState(() {
      sending = false;
      _replyUnconfirmed = _sessionCache.unconfirmed.contains(id);
    });
    ref.invalidate(inboxHistoryProvider(id));
    ref.invalidate(inboxFilteredProvider);
    ref.invalidate(inboxUnreadCountsProvider);
  }

  Future<void> sendReply() async {
    final sentDraft = controller.text;
    final body = sentDraft.trim();
    if (!_windowKnownOpen) {
      setState(() => error = 'WhatsApp reply window is closed or unverified. Open More → Approved templates if available.');
      return;
    }
    if ((body.isEmpty && attachment == null) || sending || uploading || dictating || startingDictation || !_canReplyAsCurrentUser) return;
    if (channel == InboxChannel.whatsapp) {
      final validation = InboxMediaRules.validateBody(body, attachment?.mime);
      if (validation != null) { setState(() => error = validation); return; }
    }
    if (_replyUnconfirmed) {
      setState(() => error = 'Previous reply was not confirmed. Check the conversation and acknowledge before resending.');
      return;
    }
    final id = widget.conversationId;
    if (!_sessionCache.beginReply(id)) return;
    _stopLocalTyping();
    setState(() { sending = true; error = null; });
    var uncertain = false;
    try {
      await ref.read(inboxRepositoryProvider).reply(id, body, channel: channel, attachment: attachment);
      if ((_sessionCache.drafts[id] ?? '') == sentDraft) {
        _sessionCache.saveDraft(id, '');
      }
      if (!mounted) return;
      if (_canPlayChatSounds) unawaited(playChatSound(ChatSound.sent));
      if (controller.text == sentDraft) controller.clear();
      setState(() { attachment = null; _jumpToLatest++; });
      ref.invalidate(inboxHistoryProvider(widget.conversationId));
      ref.invalidate(inboxFilteredProvider);
      ref.invalidate(inboxUnreadCountsProvider);
    } catch (failure) {
      final rejection = failure is ApiFailure ? switch (failure.statusCode) {
        400 || 422 => 'Reply rejected. Check your message and attachment, then try again.',
        401 || 403 => 'Your account cannot send this reply. Check your access.',
        404 => 'This conversation is unavailable.',
        409 => 'The conversation changed. Refresh it before trying again.',
        429 => 'Too many replies. Wait a moment and try again.',
        _ => failure.serverRejected ? 'Reply rejected. Check the conversation and your message.' : null,
      } : null;
      if (rejection != null) {
        if (mounted) setState(() => error = rejection);
      } else {
        uncertain = true;
        if (mounted) setState(() {
          _replyUnconfirmed = true;
          error = 'Reply not confirmed. Check messages before trying again.';
        });
      }
    } finally {
      _sessionCache.finishReply(id, uncertain: uncertain);
      if (mounted) setState(() => sending = false);
    }
  }

  Future<void> markRead({bool quiet = false, String? readKey}) async {
    if (markingRead) return;
    final revision = _conversationRevision;
    setState(() { markingRead = true; error = null; });
    try {
      final updated = await ref.read(inboxRepositoryProvider).markRead(widget.conversationId, channel: channel);
      if (!mounted) return;
      if (revision == _conversationRevision) {
        setState(() { currentConversation = updated; _conversationRevision++; });
      } else {
        _scheduleHistorySync(snapshot: true);
      }
      ref.invalidate(inboxFilteredProvider);
      ref.invalidate(inboxUnreadCountsProvider);
      if (mounted && !quiet) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Marked as read')),
        );
      }
    } catch (failure) {
      if (!mounted) return;
      final status = failure is ApiFailure ? failure.statusCode : null;
      final canRetry = status == null || status == 408 || status == 429 || status >= 500;
      if (readKey != null && _retriedReadKey != readKey && canRetry) {
        _retriedReadKey = readKey;
        _readRetryTimer = Timer(const Duration(seconds: 2), () {
          if (!mounted || _lastReadAttempt != readKey) return;
          // Rebuild so the timeline rechecks whether the latest message is visible.
          setState(() => _lastReadAttempt = null);
        });
      } else {
        setState(() => error = 'Could not mark as read.');
      }
    } finally {
      if (mounted) setState(() => markingRead = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(chatSoundsProvider);
    final agentName = ref.watch(accountProfileProvider).valueOrNull?.name;
    final messages = ref.watch(inboxHistoryProvider(widget.conversationId));
    ref.listen(inboxHistoryProvider(widget.conversationId), (_, next) {
      final data = next.asData?.value;
      if (data != null && !next.isLoading && !next.hasError) {
        _sessionCache.saveHistory(widget.conversationId, data);
        // Keep the previously loaded window when the newest page advances.
        _acceptLatest(data);
      }
    });
    if (messages.asData != null && !messages.isLoading && !messages.hasError) {
      _sessionCache.saveHistory(widget.conversationId, messages.asData!.value);
      _acceptLatest(messages.asData!.value);
    }
    final cached = _sessionCache.cachedHistory(widget.conversationId);
    final visible = messages.valueOrNull ?? cached;
    final livePaused = ref.watch(inboxLiveUpdatesPausedProvider);
    final syncStatus = visible == null ? null
        : messages.hasError ? 'Showing last synced messages'
        : livePaused ? 'Live updates paused' : null;
    final theme = NotiqTheme.conversation(Theme.of(context));
    final colors = theme.colorScheme;
    final now = DateTime.now();
    final replyExpiry = _replyWindowExpiry(now);
    _scheduleReplyWindowExpiry(replyExpiry, now);
    final windowClosed = replyExpiry != null && !replyExpiry.isAfter(now);
    final replyWindowOpen = channel != InboxChannel.whatsapp ||
        replyExpiry?.isAfter(now) == true;
    final showWindowUnavailable = channel == InboxChannel.whatsapp &&
        (_previousLatest != null || messages.hasError) && !replyWindowOpen &&
        !windowClosed;
    const closedWindowLabel = 'WhatsApp reply window closed';
    final page = Scaffold(
      appBar: AppBar(
        toolbarHeight: (56 + (MediaQuery.textScalerOf(context).scale(14) / 14 - 1).clamp(0.0, 1.0) * 24).toDouble(),
        titleSpacing: 0,
        leading: const BackButton(),
        leadingWidth: 48,
        title: ConversationHeader(
          name: currentConversation == null ? widget.title : conversationDisplayName(currentConversation!),
          channel: channel,
          mode: currentConversation?.mode,
          onTap: currentConversation == null ? null : () => openDetails(),
        ),
        actions: [
          PopupMenuButton<String>(
            key: _actionsMenu,
            tooltip: syncStatus ?? 'Conversation actions',
            icon: InboxActionsIcon(hasSyncStatus: syncStatus != null),
            offset: const Offset(0, 8),
            constraints: const BoxConstraints.tightFor(width: 248),
            popUpAnimationStyle: AnimationStyle.noAnimation,
            onCanceled: () => _showMoreActions = false,
            onSelected: (action) {
              _showMoreActions = action == 'more';
              if (action == 'more' || action == 'back') {
                _actionsMenu.currentState?.showButtonMenu();
                return;
              }
              switch (action) {
                case 'search': toggleMessageSearch(); break;
                case 'assignment': openDetails(InboxDetailsSection.assignment); break;
                case 'mode': openDetails(InboxDetailsSection.mode); break;
                case 'assist': openAiAssist(); break;
                case 'template': openApprovedTemplate(); break;
                case 'labels': openDetails(InboxDetailsSection.tags); break;
                case 'group': _addToGroup(); break;
                case 'read': markRead(); break;
                case 'pin':
                case 'status': updateConversationAction(action); break;
                case 'refresh':
                  if (livePaused) _realtime.resume();
                  ref.invalidate(inboxHistoryProvider(widget.conversationId));
                  break;
              }
            },
            itemBuilder: (_) {
              final conversation = currentConversation;
              final canUpdate = !updatingConversation && !markingRead;
              final supported = InboxChannel.supported.contains(channel);
              if (_showMoreActions) {
                return [
                  const PopupMenuItem(value: 'back',
                    child: ListTile(contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.chevron_left), title: Text('Back'))),
                  if (syncStatus != null)
                    PopupMenuItem<String>(enabled: false, child: Text(syncStatus)),
                  if (conversation?.canAssist == true)
                    PopupMenuItem(value: 'assist', enabled: !updatingConversation && !sending && !uploading && !_replyUnconfirmed,
                      child: const Text('Ask Mint')),
                  if (conversation?.canPin == true)
                    PopupMenuItem(value: 'pin', enabled: canUpdate,
                      child: Text(conversation!.isPinned ? 'Unpin' : 'Pin')),
                  if ((conversation?.unreadCount ?? 0) > 0 && supported)
                    PopupMenuItem(value: 'read', enabled: canUpdate,
                      child: const Text('Mark as read')),
                  if (_hasTemplateContext && _canReplyAsCurrentUser)
                    PopupMenuItem(value: 'template',
                      enabled: !sending && !uploading && !dictating && !startingDictation && !_replyUnconfirmed,
                      child: const Text('Approved templates')),
                  if (conversation?.canTag == true)
                    const PopupMenuItem(value: 'labels', child: Text('Manage labels')),
                  if (conversation != null && supported)
                    const PopupMenuItem(value: 'group', child: Text('Add to group')),
                  const PopupMenuItem(value: 'refresh', child: Text('Refresh messages')),
                ];
              }
              return [
                const PopupMenuItem(value: 'search', child: Text('Search conversation')),
                if (conversation != null && supported)
                  PopupMenuItem(value: 'mode', enabled: canUpdate,
                    child: const Text('Who should reply?')),
                if (conversation?.canCollaborate == true) ...[
                  PopupMenuItem(value: 'assignment', enabled: canUpdate,
                    child: const Text('Assign conversation')),
                  PopupMenuItem(value: 'status', enabled: canUpdate,
                    child: Text(conversation!.status == 2 ? 'Reopen conversation' : 'Resolve conversation')),
                ],
                const PopupMenuItem(value: 'more',
                  child: ListTile(contentPadding: EdgeInsets.zero,
                    title: Text('More'), trailing: Icon(Icons.chevron_right))),
              ];
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Column(children: [
          if (updatingConversation) const LinearProgressIndicator(),
          if (messageSearchOpen) Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
            child: TextField(
              controller: messageSearchController,
              autofocus: true,
              onChanged: _scheduleMessageSearch,
              decoration: InputDecoration(
                hintText: 'Search loaded messages', isDense: true,
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(tooltip: 'Close search', icon: const Icon(Icons.close), onPressed: toggleMessageSearch),
              ),
            ),
          ),
          if (_replyUnconfirmed) MaterialBanner(
            content: const Text('Previous reply unconfirmed. Refresh and check for duplicates before resending.'),
            actions: [TextButton(onPressed: _checkingReply ? null : () async {
              setState(() => _checkingReply = true);
              try {
                ref.invalidate(inboxHistoryProvider(widget.conversationId));
                await ref.read(inboxHistoryProvider(widget.conversationId).future);
                if (!mounted) return;
                _messageSearchTimer?.cancel();
                setState(() { messageSearchOpen = false; messageSearch = ''; messageSearchController.clear(); _jumpToLatest++; });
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
              finally { if (mounted) setState(() => _checkingReply = false); }
            }, child: Text(_checkingReply ? 'Checking…' : 'Check & unlock'))],
          ),
          if (currentConversation?.status case 2 || 3)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
              child: Text(currentConversation!.status == 2 ? 'Resolved' : 'Pending',
                style: theme.textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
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
            loading: () => const ConversationSkeleton(),
            error: (_, __) => NotiqPageState.error(title: 'Messages could not be loaded', onRetry: () => ref.invalidate(inboxHistoryProvider(widget.conversationId))),
            data: (latest) {
              final query = messageSearchOpen ? messageSearch : '';
              if (!identical(_sortedHistory, latest) || _sortedMessageRevision != _messageRevision) {
                final byId = {for (final item in olderMessages) item.id: item,
                  for (final item in latest.items) item.id: item};
                _sortedMessages = byId.values.map((message) => _liveStatuses.containsKey(message.id)
                    ? message.withStatus(mergeInboxDeliveryStatus(message.status, _liveStatuses[message.id]))
                    : message).toList()..sort((a, b) => a.id.compareTo(b.id));
                _sortedHistory = latest;
                _sortedMessageRevision = _messageRevision;
              }
              if (query.isNotEmpty &&
                  (_lastSearchQuery != query || !identical(_searchedMessages, _sortedMessages))) {
                _searchResults = _sortedMessages.where((message) =>
                    message.content.toLowerCase().contains(query) ||
                    (message.quotedMessage?.preview.toLowerCase().contains(query) ?? false)).toList();
                _searchedMessages = _sortedMessages;
                _lastSearchQuery = query;
              } else if (query.isEmpty && _searchedMessages != null) {
                _searchResults = const [];
                _searchedMessages = null;
                _lastSearchQuery = null;
              }
              final items = query.isEmpty ? _sortedMessages : _searchResults;
              final more = _historyGap || (olderPage ?? latest).hasMore;
              if (items.isEmpty && !more) return NotiqPageState.empty(title: messageSearchOpen ? 'No matching loaded messages' : 'No messages yet', message: messageSearchOpen ? 'Try a different search term.' : 'Messages will appear here when this conversation has activity.', icon: Icons.chat_bubble_outline);
              return ConversationTimeline(
                messages: items,
                currentAgentName: agentName,
                hasMore: more,
                loadingOlder: loadingOlder,
                historyError: historyError,
                searching: messageSearchOpen,
                unreadBoundaryId: _initialUnreadBoundary,
                unreadBoundaryIncomplete: _initialUnreadIncomplete,
                jumpRequest: _jumpToLatest,
                hasFreshHistory: messages.asData != null && !messages.isLoading,
                historyGap: _historyGap,
                onLoadOlder: () => loadOlder(latest),
                onLatestVisible: _onLatestVisible,
              );
            },
          )),
          if (uploading)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Row(children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(uploadTransferring
                    ? (uploadProgress == 1 ? 'Waiting for upload confirmation…' :
                      '${_uploadName ?? 'Attachment'} · ${((uploadProgress ?? 0) * 100).round()}%')
                    : 'Selecting attachment…', maxLines: 1, overflow: TextOverflow.ellipsis),
                  LinearProgressIndicator(value: uploadProgress == 1 ? null : uploadProgress),
                ])),
                if (uploadTransferring) TextButton(
                  onPressed: () => _uploadCancel?.cancel('Cancelled by user'),
                  child: const Text('Cancel'),
                ),
              ]),
            ),
          if (_remoteTyping || _botTyping)
            Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
              child: Align(alignment: Alignment.centerLeft,
                child: Text(_botTyping ? 'Mint is typing…' : 'Agent is typing…',
                  style: theme.textTheme.labelSmall))),
          if (currentConversation?.mode == 1)
            _ReplyNotice(
              mint: true,
              message: 'Mint is handling this chat',
              detail: windowClosed ? closedWindowLabel : null,
              action: !_assignedElsewhere && InboxChannel.supported.contains(channel)
                  ? TextButton(
                      style: TextButton.styleFrom(foregroundColor: colors.onPrimaryContainer),
                      onPressed: sending || uploading || updatingConversation ||
                          dictating || startingDictation
                          ? null : () => openDetails(InboxDetailsSection.mode),
                      child: const Text('Reply yourself'),
                    )
                  : null,
            )
          else if (windowClosed)
            const _ReplyNotice(message: closedWindowLabel)
          else
            MessageComposer(
              focusNode: _composerFocus,
              controller: controller,
              enabled: _canReplyAsCurrentUser && replyWindowOpen,
              busy: sending || uploading || updatingConversation,
              sending: sending,
              blocked: _replyUnconfirmed,
              dictating: dictating,
              startingDictation: startingDictation,
              hint: _assignedElsewhere ? 'Assigned to another agent' :
                  !_canReplyAsCurrentUser ? 'Replies unavailable' :
                  showWindowUnavailable ? 'WhatsApp reply window unavailable' : 'Message',
              attachment: attachment,
              onRemoveAttachment: () => setState(() => attachment = null),
              onSend: sendReply,
              onAttachment: channel == InboxChannel.whatsapp ? openAttachmentMenu : null,
              onQuickReplies: channel == InboxChannel.whatsapp ? insertQuickReply : null,
              onDictation: toggleDictation,
            ),
        ]),
      ),
    );
    return Theme(data: theme, child: page);
  }
}

class _ReplyNotice extends StatelessWidget {
  const _ReplyNotice({required this.message, this.mint = false, this.detail, this.action});

  final String message;
  final bool mint;
  final String? detail;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final foreground = dark ? const Color(0xFFE8D6B7) : const Color(0xFF5D4930);
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: action == null ? 12 : 4),
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF302820) : const Color(0xFFFFF4DC),
        border: Border(top: BorderSide(color: theme.colorScheme.outlineVariant)),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            if (mint) MintMark(size: 18, color: foreground)
            else Icon(Icons.schedule_outlined, size: 18, color: foreground),
            const SizedBox(width: 8),
            Flexible(child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(message, style: theme.textTheme.bodySmall?.copyWith(color: foreground)),
                if (detail != null)
                  Text(detail!, style: theme.textTheme.labelSmall?.copyWith(color: foreground)),
              ],
            )),
          ]),
          if (action != null) action!,
        ],
      ),
    );
  }
}
