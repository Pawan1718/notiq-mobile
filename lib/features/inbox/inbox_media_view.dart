import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'inbox_media.dart';
import 'inbox_models.dart';
import 'inbox_inline_player.dart';

enum InboxMediaKind { image, video, audio, document }

InboxMediaKind mediaKind(InboxMessage message) {
  final mime = message.attachmentMimeType.trim().toLowerCase();
  if (mime.startsWith('image/')) return InboxMediaKind.image;
  if (mime.startsWith('video/')) return InboxMediaKind.video;
  if (mime.startsWith('audio/')) return InboxMediaKind.audio;
  return InboxMediaKind.document;
}

IconData mediaIcon(InboxMediaKind kind) => switch (kind) {
  InboxMediaKind.image => Icons.image_outlined,
  InboxMediaKind.video => Icons.play_circle_outline,
  InboxMediaKind.audio => Icons.headphones,
  InboxMediaKind.document => Icons.description_outlined,
};

/// Never fetch media automatically from a customer URL. Explicit confirmation,
/// HTTPS only, and no API bearer token forwarded to external media hosts.
class InboxMediaView extends StatelessWidget {
  const InboxMediaView({super.key, required this.message, required this.foreground});
  final InboxMessage message;
  final Color foreground;

  Future<void> open(BuildContext context, Uri uri) async {
    final kind = mediaKind(message);
    InboxPlaybackCoordinator.stop();
    if (kind == InboxMediaKind.audio || kind == InboxMediaKind.video) {
      await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => _PlaybackPage(uri: uri, name: message.attachmentName,
          isVideo: kind == InboxMediaKind.video),
      ));
      return;
    }
    final confirmed = await showDialog<bool>(context: context, builder: (ctx) =>
      AlertDialog(title: const Text('Open attachment?'),
        content: Text('Open media from ${uri.host}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Open')),
        ]));
    if (confirmed != true || !context.mounted) return;
    try {
      if (kind == InboxMediaKind.image) {
        await Navigator.of(context).push<void>(MaterialPageRoute(
          builder: (_) => _ImagePage(uri: uri, name: message.attachmentName),
        ));
      } else if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw StateError('No document viewer');
      }
    } catch (_) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open attachment')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final uri = InboxMediaRules.safeUri(message.attachmentUrl);
    final kind = mediaKind(message);
    final name = message.attachmentName.isEmpty ? kind.name : message.attachmentName;
    if (uri != null && kind == InboxMediaKind.image) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () => open(context, uri),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.network(
                uri.toString(),
                width: 250,
                height: 220,
                fit: BoxFit.cover,
                loadingBuilder: (context, child, progress) => progress == null
                    ? child
                    : SizedBox(
                        width: 250,
                        height: 220,
                        child: Center(
                          child: CircularProgressIndicator(
                            value: (progress.expectedTotalBytes ?? 0) <= 0
                                ? null
                                : (progress.cumulativeBytesLoaded /
                                        progress.expectedTotalBytes!)
                                    .clamp(0.0, 1.0)
                                    .toDouble(),
                          ),
                        ),
                      ),
                errorBuilder: (_, __, ___) => Container(
                  width: 250,
                  height: 120,
                  color: foreground.withValues(alpha: .08),
                  alignment: Alignment.center,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.broken_image_outlined, color: foreground),
                      const SizedBox(height: 4),
                      Text('Image preview unavailable',
                          style: TextStyle(color: foreground, fontSize: 12)),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: foreground, fontSize: 12)),
          ),
        ],
      );
    }
    if (uri != null && (kind == InboxMediaKind.audio || kind == InboxMediaKind.video)) {
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: foreground, fontSize: 12)),
        InboxInlinePlayer(key: ValueKey('${message.id}:${uri.toString()}'),
          uri: uri, isVideo: kind == InboxMediaKind.video, foreground: foreground),
        if (kind == InboxMediaKind.video) TextButton.icon(
          style: TextButton.styleFrom(foregroundColor: foreground),
          onPressed: () => open(context, uri), icon: const Icon(Icons.fullscreen),
          label: const Text('Fullscreen'),
        ),
      ]);
    }
    return TextButton.icon(
      style: TextButton.styleFrom(foregroundColor: foreground),
      onPressed: uri == null ? null : () => open(context, uri),
      icon: Icon(mediaIcon(kind)),
      label: Text(uri == null ? 'Attachment unavailable' : name,
        maxLines: 2, overflow: TextOverflow.ellipsis),
    );
  }
}

class _PlaybackPage extends StatelessWidget {
  const _PlaybackPage({required this.uri, required this.name, required this.isVideo});
  final Uri uri;
  final String name;
  final bool isVideo;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(name.isEmpty ? (isVideo ? 'Video' : 'Audio') : name,
      maxLines: 1, overflow: TextOverflow.ellipsis)),
    body: SafeArea(child: Center(child: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: InboxInlinePlayer(uri: uri, isVideo: isVideo,
        foreground: Theme.of(context).colorScheme.onSurface,
        maxVideoHeight: MediaQuery.sizeOf(context).height * .7),
    ))),
  );
}

class _ImagePage extends StatefulWidget {
  const _ImagePage({required this.uri, required this.name});
  final Uri uri;
  final String name;
  @override
  State<_ImagePage> createState() => _ImagePageState();
}

class _ImagePageState extends State<_ImagePage> {
  late final ImageProvider _image = ResizeImage(
    NetworkImage(widget.uri.toString()), width: 1600, height: 1600,
    policy: ResizeImagePolicy.fit, allowUpscaling: false,
  );
  final _transform = TransformationController();
  int _retry = 0;

  @override
  void dispose() {
    _transform.dispose();
    _image.evict();
    super.dispose();
  }

  Future<void> retry() async {
    await _image.evict();
    if (mounted) setState(() => _retry++);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black, foregroundColor: Colors.white,
      title: Text(widget.name.isEmpty ? 'Image' : widget.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      actions: [
        IconButton(tooltip: 'Reset zoom', onPressed: () => _transform.value = Matrix4.identity(),
          icon: const Icon(Icons.zoom_out_map)),
      ],
    ),
    body: SafeArea(child: Center(child: InteractiveViewer(
      transformationController: _transform, minScale: 1, maxScale: 4,
      child: Image(image: _image, key: ValueKey(_retry), fit: BoxFit.contain,
        loadingBuilder: (context, child, progress) => progress == null ? child : Center(
          child: CircularProgressIndicator(value: (progress.expectedTotalBytes ?? 0) <= 0 ? null :
            (progress.cumulativeBytesLoaded / progress.expectedTotalBytes!).clamp(0.0, 1.0).toDouble()),
        ),
        errorBuilder: (_, __, ___) => Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Image unavailable', style: TextStyle(color: Colors.white)),
          TextButton(onPressed: retry, child: const Text('Retry')),
        ]),
      ),
    ))),
  );
}
