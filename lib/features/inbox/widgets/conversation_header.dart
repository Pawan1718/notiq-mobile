import 'package:flutter/material.dart';
import '../inbox_models.dart';
import 'conversation_tile.dart';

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
    final colors = theme.colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Row(children: [
        CircleAvatar(radius: 18, backgroundColor: colors.primaryContainer,
          child: Text(conversationInitials(name), style: TextStyle(
            color: colors.onPrimaryContainer, fontSize: 13, fontWeight: FontWeight.w700))),
        const SizedBox(width: 9),
        Expanded(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          Text([InboxChannel.label(channel), if (mode == 1) 'AI', if (mode == 2) 'Human'].join(' · '),
            maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelSmall),
        ])),
      ]),
    );
  }
}
