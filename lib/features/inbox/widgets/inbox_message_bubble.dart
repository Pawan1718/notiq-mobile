import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../../../core/theme/notiq_theme.dart';
import '../inbox_models.dart';
import '../inbox_media_view.dart';
import 'mint_mark.dart';

IconData? inboxDeliveryIcon(Object? status) => switch (inboxDeliveryLabel(status)) {
  'Sent' => Icons.done,
  'Delivered' || 'Read' => Icons.done_all,
  'Queued' || 'Processing' || 'Scheduled' => Icons.schedule,
  'Failed' => Icons.error_outline,
  'Cancelled' => Icons.cancel_outlined,
  _ => null,
};

class InboxMessageBubble extends StatelessWidget {
  const InboxMessageBubble({super.key, required this.message, this.currentAgentName});
  final InboxMessage message;
  final String? currentAgentName;
  Future<void> _copyMenu(BuildContext context) async {
    final value = message.content.trim();
    if (value.isEmpty) return;
    final copy = await showModalBottomSheet<bool>(
      context: context, showDragHandle: true,
      builder: (sheet) => SafeArea(child: ListTile(
        leading: const Icon(Icons.copy),
        title: const Text('Copy message'),
        onTap: () => Navigator.pop(sheet, true),
      )),
    );
    if (copy != true || !context.mounted) return;
    try {
      await Clipboard.setData(ClipboardData(text: message.content));
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Message copied')));
    } catch (_) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not copy message. Try again.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final outbound = message.outbound;
    final foreground = outbound ? NotiqTheme.outgoingText(colors) : colors.onSurface;
    final muted = foreground.withValues(alpha: .85);
    final label = inboxDeliveryLabel(message.status);
    final icon = inboxDeliveryIcon(message.status);
    final quoted = message.quotedMessage;
    final agentName = currentAgentName?.trim().toLowerCase();
    final senderType = message.senderType.toString().toLowerCase();
    final isOwnReply = outbound && !message.isCampaign &&
        (senderType == '3' || senderType == 'agent') &&
        agentName != null && agentName.isNotEmpty &&
        message.replyAgentName.trim().toLowerCase() == agentName;
    final sender = isOwnReply ? null : message.senderLabel;
    final metadataColor = colors.onSurfaceVariant;
    final width = MediaQuery.sizeOf(context).width;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    return Align(
      alignment: outbound ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: (width * (width < 360 || scale > 1.35 ? .92 : .82)).clamp(0.0, 560.0).toDouble()),
        child: GestureDetector(
          onLongPress: message.content.trim().isEmpty ? null : () => _copyMenu(context),
          child: Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: outbound ? NotiqTheme.outgoingBubble(colors) : NotiqTheme.incomingBubble(colors),
            border: outbound ? null : Border.all(color: colors.outlineVariant),
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(13), topRight: const Radius.circular(13),
              bottomLeft: Radius.circular(outbound ? 13 : 3),
              bottomRight: Radius.circular(outbound ? 3 : 13),
            ),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (sender != null) Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (!message.isCampaign && (senderType == '2' || senderType == 'bot')) ...[
                  MintMark(size: 14, color: foreground),
                  const SizedBox(width: 5),
                ],
                Flexible(child: Text(sender, style: TextStyle(
                  color: foreground, fontSize: 12, fontWeight: FontWeight.w700))),
              ]),
            ),
            if (quoted != null)
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: foreground.withValues(alpha: .07),
                  border: Border(left: BorderSide(color: foreground.withValues(alpha: .65), width: 3)),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(quoted.label.isNotEmpty ? quoted.label : quoted.isCampaign ? 'WhatsApp campaign' : 'Quoted message',
                    style: TextStyle(color: foreground, fontWeight: FontWeight.w600, fontSize: 12)),
                  if (quoted.preview.isNotEmpty) Text(quoted.preview, maxLines: 3, overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: muted, fontSize: 12)),
                ]),
              ),
            if (message.campaignHeader.isNotEmpty)
              Text(message.campaignHeader, style: TextStyle(color: foreground, fontWeight: FontWeight.w700)),
            if (message.content.isNotEmpty || !message.hasAttachment)
              Text(message.content.isEmpty ? '[Non-text message]' : message.content,
                style: TextStyle(color: foreground, height: 1.4, fontSize: 15)),
            if (message.hasAttachment) InboxMediaView(message: message, foreground: foreground),
            if (!message.hasAttachment && message.content.isEmpty && message.messageType.isNotEmpty)
              Text(message.messageType, style: TextStyle(fontSize: 11, color: muted)),
            if (message.campaignFooter.isNotEmpty)
              Text(message.campaignFooter, style: TextStyle(fontSize: 11, color: muted)),
            for (final button in message.campaignButtons)
              Padding(padding: const EdgeInsets.only(top: 4), child: Text(button,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: foreground))),
            const SizedBox(height: 3),
            Align(alignment: Alignment.centerRight, widthFactor: 1,
              child: Wrap(spacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                if (message.createdAt != null)
                  Text(DateFormat('h:mm a').format(message.createdAt!.toLocal()), style: TextStyle(fontSize: 11, color: metadataColor)),
                if (outbound && label != null)
                  Semantics(label: label, excludeSemantics: true,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (icon != null) Icon(icon, size: 14, color: metadataColor),
                      if (icon == null || const ['Read', 'Failed', 'Cancelled', 'Queued', 'Processing', 'Scheduled'].contains(label))
                        Text(label, style: TextStyle(fontSize: 10, color: metadataColor)),
                    ]),
                  ),
              ]),
            ),
          ]),
          ),
        ),
      ),
    );
  }
}
