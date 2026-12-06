import 'package:flutter/material.dart';
import '../inbox_media.dart';

bool composerCanSend({required String text, required bool hasAttachment,
  required bool enabled, required bool busy, required bool blocked}) =>
    enabled && !busy && !blocked && (text.trim().isNotEmpty || hasAttachment);

void insertComposerText(TextEditingController controller, String value) {
  final text = controller.text;
  final selection = controller.selection;
  final valid = selection.isValid && selection.start <= text.length && selection.end <= text.length;
  final start = valid ? selection.start : text.length;
  final end = valid ? selection.end : text.length;
  controller.value = TextEditingValue(text: text.replaceRange(start, end, value),
    selection: TextSelection.collapsed(offset: start + value.length));
}

class MessageComposer extends StatelessWidget {
  const MessageComposer({super.key, required this.controller, required this.enabled,
    required this.busy, required this.sending, required this.blocked,
    required this.dictating, required this.startingDictation,
    required this.hint, required this.onSend, this.attachment, this.focusNode,
    this.onAttachment, this.onRemoveAttachment, this.onQuickReplies,
    this.onTemplate, this.onDictation});
  final TextEditingController controller;
  final FocusNode? focusNode;
  final bool enabled, busy, sending, blocked, dictating, startingDictation;
  final String hint;
  final InboxAttachment? attachment;
  final VoidCallback onSend;
  final VoidCallback? onAttachment, onRemoveAttachment, onQuickReplies, onTemplate, onDictation;

  Future<void> _emoji(BuildContext context) async {
    final value = await showModalBottomSheet<String>(
      context: context, showDragHandle: true,
      builder: (sheet) => SafeArea(child: Padding(padding: const EdgeInsets.all(16),
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          for (final emoji in ['😀', '😊', '😂', '🙏', '👍', '❤️', '🎉', '✅', '👋', '🙂', '🙌', '✨', '📞', '📦', '📅', '💬'])
            TextButton(onPressed: () => Navigator.pop(sheet, emoji),
              child: Text(emoji, style: const TextStyle(fontSize: 26))),
        ]),
      )),
    );
    if (value != null && context.mounted && enabled && !busy && !blocked) insertComposerText(controller, value);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final allowed = enabled && !busy && !blocked && !dictating && !startingDictation;
    return Material(
      color: colors.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 5, 8, 8),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (attachment != null)
            ListTile(dense: true, contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.attach_file),
              title: Text(attachment!.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text('${(attachment!.size / InboxMediaRules.mb).toStringAsFixed(2)} MB · Ready to send'),
              trailing: IconButton(tooltip: 'Remove attachment', onPressed: busy || blocked ? null : onRemoveAttachment,
                icon: const Icon(Icons.close)),
            ),
          if (!enabled && onTemplate != null)
            Align(alignment: Alignment.centerLeft, child: TextButton.icon(
              onPressed: busy || blocked ? null : onTemplate,
              icon: const Icon(Icons.article_outlined), label: const Text('Send approved template'),
            )),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            if (onAttachment != null || onQuickReplies != null || onTemplate != null || onDictation != null)
              PopupMenuButton<String>(
                tooltip: 'Message tools',
                icon: const Icon(Icons.add_circle_outline),
                enabled: !busy && !blocked && !dictating && !startingDictation && (enabled || onTemplate != null),
                onSelected: (action) {
                  switch (action) {
                    case 'attachment': onAttachment?.call(); break;
                    case 'quick': onQuickReplies?.call(); break;
                    case 'template': onTemplate?.call(); break;
                    case 'dictation': onDictation?.call(); break;
                  }
                },
                itemBuilder: (_) => [
                  if (enabled && onAttachment != null) const PopupMenuItem(value: 'attachment', child: Text('Attach file')),
                  if (enabled && onQuickReplies != null) const PopupMenuItem(value: 'quick', child: Text('Quick replies')),
                  if (onTemplate != null) const PopupMenuItem(value: 'template', child: Text('Approved templates')),
                  if (enabled && onDictation != null) const PopupMenuItem(value: 'dictation', child: Text('Voice typing')),
                ],
              ),
            Expanded(child: TextField(
              focusNode: focusNode,
              controller: controller, enabled: enabled && !sending && !blocked,
              minLines: 1, maxLines: 5, textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: hint, isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                suffixIcon: IconButton(
                  tooltip: 'Emoji', onPressed: allowed ? () => _emoji(context) : null,
                  icon: const Icon(Icons.emoji_emotions_outlined),
                ),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
              ),
            )),
            const SizedBox(width: 6),
            ValueListenableBuilder<TextEditingValue>(valueListenable: controller,
              builder: (context, value, _) => IconButton.filled(
                tooltip: sending ? 'Sending reply' : 'Send reply',
                onPressed: composerCanSend(text: value.text, hasAttachment: attachment != null,
                  enabled: enabled, busy: busy || dictating || startingDictation, blocked: blocked) ? onSend : null,
                icon: sending ? SizedBox(width: 18, height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: colors.onPrimary))
                    : const Icon(Icons.send_rounded),
              ),
            ),
          ]),
          if (dictating) TextButton.icon(onPressed: onDictation, icon: const Icon(Icons.mic),
            label: const Text('Stop voice typing')),
        ]),
      ),
    );
  }
}
