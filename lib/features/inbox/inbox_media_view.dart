import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'inbox_media.dart';
import 'inbox_models.dart';
import 'inbox_inline_player.dart';

/// Media is never fetched automatically from a customer-provided remote URL.
/// Open only on an explicit user action; never attach the API bearer token.
class InboxMediaView extends StatelessWidget {
  const InboxMediaView({super.key, required this.message, required this.foreground});
  final InboxMessage message;
  final Color foreground;

  Future<void> open(BuildContext context, Uri uri) async {
    final confirmed = await showDialog<bool>(context: context, builder: (ctx) =>
      AlertDialog(title: const Text('Open attachment?'),
        content: Text('Open media from ${uri.host}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Open')),
        ]));
    if (confirmed != true || !context.mounted) return;
    try {
      if (message.attachmentMimeType.toLowerCase().startsWith('image/')) {
        await showDialog<void>(context: context, builder: (ctx) => Dialog(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Align(alignment: Alignment.centerRight, child: IconButton(
              tooltip: 'Close preview', onPressed: () => Navigator.pop(ctx),
              icon: const Icon(Icons.close))),
            Flexible(child: InteractiveViewer(child: Image.network(uri.toString(),
              fit: BoxFit.contain, errorBuilder: (_, __, ___) =>
                const Padding(padding: EdgeInsets.all(24), child: Text('Image unavailable'))))),
          ])));
      } else if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw StateError('No media viewer');
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open attachment')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final uri = InboxMediaRules.safeUri(message.attachmentUrl);
    final mime = message.attachmentMimeType.toLowerCase();
    if (uri != null && (mime.startsWith('audio/') || mime.startsWith('video/'))) {
      return InboxInlinePlayer(key: ValueKey('${message.id}:${uri.toString()}'),
        uri: uri, isVideo: mime.startsWith('video/'), foreground: foreground);
    }
    final icon = mime.startsWith('image/') ? Icons.image_outlined :
      mime.startsWith('video/') ? Icons.play_circle_outline :
      mime.startsWith('audio/') ? Icons.headphones : Icons.description_outlined;
    return TextButton.icon(
      style: TextButton.styleFrom(foregroundColor: foreground),
      onPressed: uri == null ? null : () => open(context, uri),
      icon: Icon(icon),
      label: Text(uri == null ? 'Attachment unavailable' :
        message.attachmentName.isEmpty ? 'Open attachment' : message.attachmentName,
        maxLines: 2, overflow: TextOverflow.ellipsis),
    );
  }
}
