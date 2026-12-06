import 'package:flutter/material.dart';
import '../inbox_models.dart';
import 'conversation_tile.dart';
import 'channel_badge.dart';

class ConversationHeader extends StatelessWidget {
  const ConversationHeader({super.key, required this.name, required this.channel,
    this.mode, this.onTap});
  final String name;
  final int channel;
  final int? mode;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final modeIndicator = switch (mode) {
      1 => (icon: Icons.smart_toy_outlined, label: 'AI mode'),
      2 => (icon: Icons.person_outline_rounded, label: 'Human mode'),
      _ => null,
    };
    final compact = MediaQuery.sizeOf(context).width < 340;
    return Semantics(button: onTap != null, hint: onTap == null ? null : 'Open customer details', child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Row(children: [
        ChannelAvatar(initials: conversationInitials(name), channel: channel,
          size: compact ? 32 : 38, badgeSize: compact ? 16 : 18),
        SizedBox(width: compact ? 6 : 9),
        Expanded(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall?.copyWith(fontSize: 16, fontWeight: FontWeight.w700)),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(child: Text(InboxChannel.label(channel),
              maxLines: 1, overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall)),
            if (modeIndicator != null) ...[
              const SizedBox(width: 5),
              Tooltip(
                message: modeIndicator.label,
                child: Icon(modeIndicator.icon, size: 14,
                  color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ]),
        ])),
      ]),
    ));
  }
}
