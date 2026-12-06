import 'package:flutter/material.dart';
import '../inbox_models.dart';
import '../inbox_media_view.dart';
import '../inbox_inline_player.dart';

List<InboxMessage> filterGallery(List<InboxMessage> messages, InboxMediaKind? kind) =>
  messages.where((m) => m.hasAttachment && (kind == null || mediaKind(m) == kind)).toList();

class InboxMediaGallery extends StatefulWidget {
  const InboxMediaGallery({super.key, required this.messages});
  final List<InboxMessage> messages;
  @override
  State<InboxMediaGallery> createState() => _InboxMediaGalleryState();
}

class _InboxMediaGalleryState extends State<InboxMediaGallery> {
  InboxMediaKind? selected;
  @override
  void dispose() {
    InboxPlaybackCoordinator.stop();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    final items = filterGallery(widget.messages, selected);
    final color = Theme.of(context).colorScheme.onSurface;
    return Scaffold(
      appBar: AppBar(title: const Text('Media & documents')),
      body: SafeArea(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Padding(padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text('From loaded messages. Load older history for more attachments.')),
        SingleChildScrollView(scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(children: [
            for (final kind in <InboxMediaKind?>[null, ...InboxMediaKind.values])
              Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(
                label: Text(switch (kind) {
                  null => 'All',
                  InboxMediaKind.image => 'Photos',
                  InboxMediaKind.video => 'Videos',
                  InboxMediaKind.audio => 'Audio',
                  InboxMediaKind.document => 'Docs',
                }),
                selected: selected == kind,
                onSelected: (_) {
                  InboxPlaybackCoordinator.stop();
                  setState(() => selected = kind);
                },
              )),
          ])),
        Expanded(child: items.isEmpty ? const Center(child: Text('No attachments found.')) :
          ListView.separated(itemCount: items.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final message = items[index];
              return Padding(key: ValueKey(message.id),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: InboxMediaView(message: message, foreground: color));
            })),
      ])),
    );
  }
}
