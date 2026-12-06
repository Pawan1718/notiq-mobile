import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:speech_to_text/speech_to_text.dart' as speech;
import '../../core/widgets/notiq_page_state.dart';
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
import 'widgets/message_composer.dart';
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

class _ConversationPageState extends ConsumerState<ConversationPage> {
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
  InboxHistoryPage? olderPage;
  InboxHistoryPage? _previousLatest;
  int? _initialUnreadBoundary;
  bool _initialUnreadKnown = false;
  bool _initialUnreadIncomplete = false;
  bool _autoReadAttempted = false;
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

  @override
  void initState() {
    super.initState();
    currentConversation = widget.initialConversation;
    _sessionCache = ref.read(inboxSessionCacheProvider);
    controller.text = _sessionCache.drafts[widget.conversationId] ?? '';
    controller.addListener(_saveDraft);
    _replyUnconfirmed = _sessionCache.unconfirmed.contains(widget.conversationId);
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
    _uploadCancel?.cancel('Conversation closed');
    InboxPlaybackCoordinator.stop();
    controller.removeListener(_saveDraft);
    _historyRefreshTimer?.cancel();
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
    _previousLatest = data;
    if (!_initialUnreadKnown) {
      final count = widget.initialConversation?.unreadCount ?? 0;
      final boundary = initialUnreadBoundary(data.items, count);
      _initialUnreadBoundary = boundary;
      _initialUnreadIncomplete = count > 0 && boundary == null;
      _initialUnreadKnown = true;
    }
  }

  void _onLatestVisible() {
    if (!mounted || _autoReadAttempted || messageSearchOpen ||
        !InboxChannel.supported.contains(channel) ||
        (currentConversation?.unreadCount ?? 0) <= 0 ||
        ref.read(inboxHistoryProvider(widget.conversationId)).asData == null ||
        ref.read(inboxHistoryProvider(widget.conversationId)).isLoading ||
        ModalRoute.of(context)?.isCurrent != true) return;
    _autoReadAttempted = true;
    unawaited(markRead(quiet: true));
  }

  bool get _canReplyAsCurrentUser => currentConversation?.canReplyAs(ref.read(accountProfileProvider).valueOrNull?.userId) == true;
  bool get _assignedElsewhere => currentConversation?.assignedToAnother(ref.read(accountProfileProvider).valueOrNull?.userId) == true;

  Future<void> openDetails([InboxDetailsSection section = InboxDetailsSection.all]) async {
    final conversation = currentConversation;
    if (conversation == null || sending || uploading || dictating || startingDictation) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => FractionallySizedBox(
        heightFactor: .82,
        child: InboxDetailsSheet(
          conversation: conversation,
          section: section,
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
      setState(() => currentConversation = updated);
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
      builder: (_) => InboxContactTimeline(conversationId: widget.conversationId),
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
            Text('AI assistance', style: Theme.of(sheet).textTheme.titleLarge),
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
        setState(() => error = 'Switch to Human mode, check assignment and messaging window before using a draft.');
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
      if (mounted) setState(() => error = 'AI assistance unavailable. Check workspace setup and permissions.');
    } finally {
      if (mounted) setState(() => updatingConversation = false);
    }
  }

  void toggleMessageSearch() {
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

  bool get _windowKnownOpen {
    if (channel != InboxChannel.whatsapp) return true;
    final state = ref.read(inboxHistoryProvider(widget.conversationId));
    if (state.asData == null || state.isLoading || state.hasError) return false;
    DateTime? lastInbound;
    for (final message in [...olderMessages, ...state.asData!.value.items]) {
      if (!const ['1', 'inbound'].contains(message.direction.toString().toLowerCase())) continue;
      final time = message.createdAt;
      if (time != null && (lastInbound == null || time.isAfter(lastInbound))) lastInbound = time;
    }
    final now = DateTime.now();
    return lastInbound != null && !lastInbound.isAfter(now) &&
        now.difference(lastInbound) < const Duration(hours: 24);
  }

  Future<void> openApprovedTemplate() async {
    final item = currentConversation;
    if (item == null || !_hasTemplateContext || sending || uploading ||
        dictating || startingDictation || _replyUnconfirmed || _assignedElsewhere) return;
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

  Future<void> sendReply() async {
    final body = controller.text.trim();
    if (!_windowKnownOpen) {
      setState(() => error = 'WhatsApp reply window is closed or unverified. Use an approved template.');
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
    setState(() { sending = true; error = null; });
    // Mark before the request so leaving the chat during a send cannot cause a blind retry.
    _sessionCache.unconfirmed.add(widget.conversationId);
    try {
      await ref.read(inboxRepositoryProvider).reply(widget.conversationId, body, channel: channel, attachment: attachment);
      _sessionCache.unconfirmed.remove(widget.conversationId);
      _sessionCache.saveDraft(widget.conversationId, '');
      if (!mounted) return;
      controller.clear();
      setState(() { attachment = null; _jumpToLatest++; });
      ref.invalidate(inboxHistoryProvider(widget.conversationId));
      ref.invalidate(inboxFilteredProvider);
      ref.invalidate(inboxUnreadCountsProvider);
    } catch (_) {
      if (mounted) setState(() { _replyUnconfirmed = true; error = 'Reply not confirmed. Check messages before trying again.'; });
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<void> markRead({bool quiet = false}) async {
    if (markingRead) return;
    setState(() { markingRead = true; error = null; });
    try {
      final updated = await ref.read(inboxRepositoryProvider).markRead(widget.conversationId, channel: channel);
      if (!mounted) return;
      setState(() => currentConversation = updated);
      ref.invalidate(inboxFilteredProvider);
      ref.invalidate(inboxUnreadCountsProvider);
      if (mounted && !quiet) {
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
    ref.watch(accountProfileProvider);
    final messages = ref.watch(inboxHistoryProvider(widget.conversationId));
    ref.listen(inboxHistoryProvider(widget.conversationId), (_, next) {
      final data = next.asData?.value;
      if (data != null) {
        _sessionCache.saveHistory(widget.conversationId, data);
        // Keep the previously loaded window when the newest page advances.
        _acceptLatest(data);
      }
    });
    if (messages.asData != null) {
      _sessionCache.saveHistory(widget.conversationId, messages.asData!.value);
      _acceptLatest(messages.asData!.value);
    }
    final cached = _sessionCache.histories[widget.conversationId];
    final visible = messages.valueOrNull ?? cached;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 56,
        titleSpacing: 0,
        leading: const BackButton(),
        title: ConversationHeader(
          name: currentConversation == null ? widget.title : conversationDisplayName(currentConversation!),
          channel: channel,
          mode: currentConversation?.mode,
          onTap: currentConversation == null ? null : () => openDetails(InboxDetailsSection.customer),
        ),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Conversation actions',
            onSelected: (action) {
              switch (action) {
                case 'customer': openDetails(InboxDetailsSection.customer); break;
                case 'details': openDetails(); break;
                case 'search': toggleMessageSearch(); break;
                case 'media': showMediaGallery(); break;
                case 'assignment': openDetails(InboxDetailsSection.assignment); break;
                case 'mode': openDetails(InboxDetailsSection.mode); break;
                case 'tags': openDetails(InboxDetailsSection.tags); break;
                case 'notes': openDetails(InboxDetailsSection.notes); break;
                case 'timeline': openCustomerTimeline(); break;
                case 'assist': openAiAssist(); break;
                case 'read': markRead(); break;
                case 'pin':
                case 'status': updateConversationAction(action); break;
                case 'refresh': ref.invalidate(inboxHistoryProvider(widget.conversationId)); break;
              }
            },
            itemBuilder: (_) => [
              if (currentConversation != null)
                const PopupMenuItem(value: 'customer', child: Text('Customer details')),
              const PopupMenuItem(value: 'search', child: Text('Search conversation')),
              const PopupMenuItem(value: 'media', child: Text('Media & documents')),
              if (currentConversation != null)
                const PopupMenuItem(value: 'timeline', child: Text('Customer timeline')),
              if (currentConversation?.canUseNotes == true)
                PopupMenuItem(value: 'notes', enabled: !updatingConversation && !sending && !uploading, child: const Text('Internal notes')),
              if (currentConversation?.canAssist == true)
                PopupMenuItem(value: 'assist', enabled: !updatingConversation && !sending && !uploading && !_replyUnconfirmed, child: const Text('AI assistance')),
              if (currentConversation?.canCollaborate == true)
                PopupMenuItem(value: 'assignment', enabled: !updatingConversation && !markingRead, child: const Text('Assign conversation')),
              if (currentConversation?.canCollaborate == true)
                PopupMenuItem(value: 'details', enabled: !updatingConversation && !markingRead, child: const Text('Conversation details')),
              if (currentConversation != null && InboxChannel.supported.contains(channel))
                PopupMenuItem(value: 'mode', enabled: !updatingConversation && !markingRead, child: const Text('AI / Human mode')),
              if (currentConversation?.canTag == true)
                PopupMenuItem(value: 'tags', enabled: !updatingConversation && !markingRead, child: const Text('Manage tags')),
              if ((currentConversation?.unreadCount ?? 0) > 0 && InboxChannel.supported.contains(channel))
                PopupMenuItem(value: 'read', enabled: !markingRead && !updatingConversation, child: const Text('Mark as read')),
              if (currentConversation?.canPin == true)
                PopupMenuItem(value: 'pin', enabled: !updatingConversation && !markingRead,
                  child: Text(currentConversation!.isPinned ? 'Unpin' : 'Pin')),
              if (currentConversation?.canCollaborate == true)
                PopupMenuItem(value: 'status', enabled: !updatingConversation && !markingRead,
                  child: Text(currentConversation!.status == 2 ? 'Reopen conversation' : 'Resolve conversation')),
              const PopupMenuItem(value: 'refresh', child: Text('Refresh messages')),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: Column(children: [
          const InboxConnectionNotice(),
          if (updatingConversation) const LinearProgressIndicator(),
          if (messageSearchOpen) Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
            child: TextField(
              controller: messageSearchController,
              autofocus: true,
              onChanged: (value) => setState(() => messageSearch = value.trim().toLowerCase()),
              decoration: InputDecoration(
                hintText: 'Search loaded messages', isDense: true,
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(tooltip: 'Close search', icon: const Icon(Icons.close), onPressed: toggleMessageSearch),
              ),
            ),
          ),
          if (messages.hasError && visible != null)
            InboxStaleNotice(onRetry: () => ref.invalidate(inboxHistoryProvider(widget.conversationId))),
          if (_replyUnconfirmed) MaterialBanner(
            content: const Text('Previous reply unconfirmed. Refresh and check for duplicates before resending.'),
            actions: [TextButton(onPressed: _checkingReply ? null : () async {
              setState(() => _checkingReply = true);
              try {
                await ref.refresh(inboxHistoryProvider(widget.conversationId).future);
                if (!mounted) return;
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
          if (currentConversation != null &&
              (currentConversation!.status != 1 || currentConversation!.assignedUserName?.isNotEmpty == true))
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
              child: Text([
                if (currentConversation!.status == 2) 'Resolved',
                if (currentConversation!.status == 3) 'Pending',
                if (currentConversation!.assignedUserName?.isNotEmpty == true) currentConversation!.assignedUserName!,
              ].join(' · '), style: theme.textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          if (currentConversation?.mode == 1)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Text('AI mode is active. Switch to Human in the conversation menu to reply.',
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
              final items = byId.values.where((message) => !messageSearchOpen || messageSearch.isEmpty ||
                  message.content.toLowerCase().contains(messageSearch) ||
                  (message.quotedMessage?.preview.toLowerCase().contains(messageSearch) ?? false))
                  .toList()..sort((a,b) => a.id.compareTo(b.id));
              final more = _historyGap || (olderPage ?? latest).hasMore;
              if (items.isEmpty && !more) return NotiqPageState.empty(title: messageSearchOpen ? 'No matching loaded messages' : 'No messages yet', icon: Icons.chat_bubble_outline);
              return ConversationTimeline(
                messages: items,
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
          MessageComposer(
            controller: controller,
            enabled: _canReplyAsCurrentUser && _windowKnownOpen,
            busy: sending || uploading || updatingConversation,
            sending: sending,
            blocked: _replyUnconfirmed,
            dictating: dictating,
            startingDictation: startingDictation,
            hint: _assignedElsewhere ? 'Assigned to another agent' :
                !_canReplyAsCurrentUser ? 'Switch to Human mode' :
                !_windowKnownOpen ? 'Use an approved template' : 'Message',
            attachment: attachment,
            onRemoveAttachment: () => setState(() => attachment = null),
            onSend: sendReply,
            onAttachment: channel == InboxChannel.whatsapp ? openAttachmentMenu : null,
            onQuickReplies: channel == InboxChannel.whatsapp ? insertQuickReply : null,
            onTemplate: _hasTemplateContext && !_assignedElsewhere ? openApprovedTemplate : null,
            onDictation: toggleDictation,
          ),
        ]),
      ),
    );
  }
}
