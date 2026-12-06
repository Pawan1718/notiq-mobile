import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../inbox_models.dart';

String conversationDisplayName(InboxConversation item) {
  final name = item.contactName.trim();
  if (name.isNotEmpty) return name;
  final phone = item.phoneNumber.trim();
  return phone.isEmpty ? 'Unknown customer' : phone;
}

String conversationInitials(String name) {
  final words = name.trim().split(RegExp(r'\s+')).where((word) => word.isNotEmpty);
  return words.isEmpty ? '?' : words.take(2)
      .map((word) => String.fromCharCode(word.runes.first)).join().toUpperCase();
}

String formatConversationTime(DateTime? time, {DateTime? now}) {
  if (time == null) return '';
  final local = time.toLocal();
  final today = (now ?? DateTime.now()).toLocal();
  final days = DateTime.utc(today.year, today.month, today.day)
      .difference(DateTime.utc(local.year, local.month, local.day)).inDays;
  if (days == 0) return DateFormat('h:mm a').format(local);
  if (days == 1) return 'Yesterday';
  if (days > 1 && days < 7) return DateFormat('EEEE').format(local);
  return DateFormat('dd/MM/yyyy').format(local);
}

int compareInboxConversations(InboxConversation a, InboxConversation b) {
  if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
  final aTime = a.lastMessageAtUtc?.millisecondsSinceEpoch ?? 0;
  final bTime = b.lastMessageAtUtc?.millisecondsSinceEpoch ?? 0;
  final byTime = bTime.compareTo(aTime);
  return byTime != 0 ? byTime : b.id.compareTo(a.id);
}

IconData? previewMediaIcon(String preview) => switch (preview.trim().toLowerCase()) {
  '[image]' => Icons.image_outlined,
  '[video]' => Icons.videocam_outlined,
  '[audio]' || '[voice]' => Icons.audiotrack_outlined,
  '[document]' => Icons.description_outlined,
  '[sticker]' => Icons.emoji_emotions_outlined,
  _ => null,
};

IconData channelGlyph(int channel) => switch (channel) {
  InboxChannel.whatsapp => Icons.chat_bubble_outline,
  InboxChannel.instagram => Icons.camera_alt_outlined,
  InboxChannel.messenger => Icons.forum_outlined,
  InboxChannel.website => Icons.language,
  _ => Icons.chat_outlined,
};

class ConversationTile extends StatelessWidget {
  const ConversationTile({super.key, required this.item, required this.busy,
    required this.onTap, required this.onLongPress, this.unreadBadge});

  final InboxConversation item;
  final bool busy;
  final VoidCallback onTap, onLongPress;
  final Widget? unreadBadge;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final unread = item.unreadCount > 0;
    final name = conversationDisplayName(item);
    final media = previewMediaIcon(item.preview);
    final time = formatConversationTime(item.lastMessageAtUtc);
    final status = item.status == 2 ? 'Resolved' : item.status == 3 ? 'Pending' : null;
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final compact = MediaQuery.sizeOf(context).width < 340 || textScale > 1.35;
    return MergeSemantics(child: InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Row(children: [
          SizedBox(
            width: compact ? 40 : 48, height: compact ? 40 : 48,
            child: Stack(children: [
              CircleAvatar(radius: compact ? 19 : 23, backgroundColor: colors.primaryContainer,
                child: Text(conversationInitials(name), maxLines: 1,
                  style: TextStyle(color: colors.onPrimaryContainer, fontWeight: FontWeight.w600))),
              Positioned(right: 0, bottom: 0, child: Semantics(
                label: InboxChannel.label(item.channel),
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(color: colors.surface,
                    shape: BoxShape.circle, border: Border.all(color: colors.outlineVariant)),
                  child: Icon(channelGlyph(item.channel), size: 13, color: colors.primary),
                ),
              )),
            ]),
          ),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontSize: 15, fontWeight: unread ? FontWeight.w700 : FontWeight.w600))),
              if (item.isPinned) Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Icon(Icons.push_pin, size: 14, color: colors.primary, semanticLabel: 'Pinned'),
              ),
            ]),
            const SizedBox(height: 3),
            Row(children: [
              if (media != null) Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Icon(media, size: 14, color: colors.onSurfaceVariant),
              ),
              Expanded(child: Text(item.preview.isEmpty ? 'No message preview' : item.preview,
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: unread ? colors.onSurface : colors.onSurfaceVariant))),
            ]),
            if (status != null || item.slaOverdue)
              Text([if (status != null) status, if (item.slaOverdue) 'Overdue'].join(' · '),
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: item.slaOverdue ? colors.error : colors.onSurfaceVariant)),
          ])),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: compact ? 74 : 100),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
              if (time.isNotEmpty) Text(time, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: unread ? colors.primary : colors.onSurfaceVariant)),
              if (busy || unreadBadge != null) const SizedBox(height: 4),
              if (busy) const SizedBox(width: 16, height: 16,
                child: CircularProgressIndicator(strokeWidth: 2))
              else if (unreadBadge != null) unreadBadge!,
            ]),
          ),
        ]),
      ),
    ));
  }
}
