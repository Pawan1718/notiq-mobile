import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/notiq_theme.dart';
import '../../../core/widgets/notiq_page_state.dart';
import '../inbox_models.dart';
import '../inbox_repository.dart';
import 'conversation_timeline.dart';
import 'mint_mark.dart';

class InboxContactTimeline extends ConsumerStatefulWidget {
  const InboxContactTimeline({
    super.key,
    required this.conversationId,
    required this.customerName,
    this.currentAgentName,
  });
  final int conversationId;
  final String customerName;
  final String? currentAgentName;
  @override
  ConsumerState<InboxContactTimeline> createState() => _InboxContactTimelineState();
}

class _InboxContactTimelineState extends ConsumerState<InboxContactTimeline> {
  final items = <int, InboxMessage>{};
  int? cursor;
  bool loading = false, more = true;
  String? error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) load(); });
  }

  Future<void> load() async {
    if (loading || !more) return;
    setState(() { loading = true; error = null; });
    try {
      final page = await ref.read(inboxRepositoryProvider).contactTimeline(widget.conversationId, beforeMessageId: cursor);
      if (!mounted) return;
      if (page.hasMore && (page.nextBeforeMessageId == null ||
          (cursor != null && page.nextBeforeMessageId! >= cursor!))) {
        throw const FormatException('Invalid timeline cursor');
      }
      setState(() {
        for (final item in page.items) { items[item.id] = item; }
        cursor = page.nextBeforeMessageId;
        more = page.hasMore;
      });
    } catch (_) {
      if (mounted) setState(() => error = 'Couldn’t load activity. Try again.');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = items.values.toList()..sort((a, b) => b.id.compareTo(a.id));
    final theme = NotiqTheme.conversation(Theme.of(context));
    return Theme(
      data: theme,
      child: Scaffold(
        appBar: AppBar(title: const Text('Customer journey')),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: _buildActivity(rows, theme),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActivity(List<InboxMessage> rows, ThemeData theme) {
    if (rows.isEmpty) {
      if (error != null) {
        return NotiqPageState.error(title: 'Couldn’t load activity', onRetry: load);
      }
      if (loading || (more && cursor == null)) return const NotiqPageState.loading();
      if (more) {
        return Center(child: TextButton(onPressed: load, child: const Text('Load older activity')));
      }
      return const NotiqPageState.empty(
        title: 'No activity yet',
        message: 'Messages will appear here when this customer has activity.',
        icon: Icons.history,
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: rows.length + 2,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(widget.customerName, style: theme.textTheme.titleLarge),
              Text('Message activity', style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant)),
            ]),
          );
        }
        if (index == rows.length + 1) {
          return Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Column(children: [
              if (loading) const LinearProgressIndicator(semanticsLabel: 'Loading older activity'),
              if (error != null) Text(error!, style: theme.textTheme.bodySmall),
              if (!loading && more)
                TextButton(onPressed: load, child: Text(error == null ? 'Load older activity' : 'Retry')),
            ]),
          );
        }

        final rowIndex = index - 1;
        final message = rows[rowIndex];
        final previous = rowIndex > 0 ? rows[rowIndex - 1] : null;
        final next = rowIndex + 1 < rows.length ? rows[rowIndex + 1] : null;
        final date = message.createdAt;
        final startsDay = previous == null ||
            (date != null ? !sameMessageDay(previous.createdAt, date) : previous.createdAt != null);
        final endsDay = next == null ||
            (date != null ? !sameMessageDay(date, next.createdAt) : next.createdAt != null);
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (startsDay)
            Padding(
              padding: EdgeInsets.only(top: rowIndex == 0 ? 0 : 12, bottom: 8),
              child: Semantics(
                header: true,
                child: Text(date == null ? 'Date unavailable' : messageDayLabel(date),
                  style: theme.textTheme.titleSmall),
              ),
            ),
          _JourneyEvent(
            message: message,
            currentAgentName: widget.currentAgentName,
            endsDay: endsDay,
          ),
        ]);
      },
    );
  }
}

class _JourneyEvent extends StatelessWidget {
  const _JourneyEvent({
    required this.message,
    required this.currentAgentName,
    required this.endsDay,
  });

  final InboxMessage message;
  final String? currentAgentName;
  final bool endsDay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final senderType = message.senderType.toString().toLowerCase();
    final isMint = !message.isCampaign && (senderType == '2' || senderType == 'bot');
    final ownName = currentAgentName?.trim().toLowerCase();
    final isOwnReply = message.outbound && !message.isCampaign &&
        (senderType == '3' || senderType == 'agent') &&
        ownName != null && ownName.isNotEmpty &&
        message.replyAgentName.trim().toLowerCase() == ownName;
    final label = isOwnReply ? 'You' :
        message.senderLabel ?? (message.outbound ? 'Outgoing message' : 'Customer');
    final icon = message.isCampaign ? Icons.campaign_outlined
        : message.outbound ? Icons.person_outline : Icons.chat_bubble_outline;
    final date = message.createdAt;
    return Stack(children: [
      if (!endsDay)
        PositionedDirectional(
          start: 15, top: 16, bottom: 0,
          child: Container(width: 1, color: colors.outlineVariant),
        ),
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: colors.surfaceContainerHighest,
            foregroundColor: colors.onSurfaceVariant,
            child: isMint ? const MintMark(size: 15) : Icon(icon, size: 16),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Wrap(
                    spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(label, style: theme.textTheme.titleSmall),
                      if (date != null)
                        Text(TimeOfDay.fromDateTime(date.toLocal()).format(context),
                          style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant)),
                    ],
                  ),
                  if (message.content.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(message.content, style: theme.textTheme.bodyMedium),
                    ),
                  if (message.hasAttachment)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(children: [
                        const Icon(Icons.attach_file, size: 15),
                        const SizedBox(width: 4),
                        Flexible(child: Text(message.attachmentName.trim().isEmpty
                          ? 'Attachment' : message.attachmentName)),
                      ]),
                    ),
                  if (message.content.trim().isEmpty && !message.hasAttachment)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text('Message preview unavailable', style: theme.textTheme.bodySmall),
                    ),
                ]),
              ),
            ),
          ),
        ]),
      ),
    ]);
  }
}
