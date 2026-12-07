import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import '../../core/api/api_config.dart';
import '../inbox/widgets/channel_badge.dart';

Map<String, dynamic> _record(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : const {};
List<Map<String, dynamic>> _records(Object? value) =>
    value is List ? value.whereType<Map>().map(_record).toList() : const [];
String _text(Object? value) => value is String ? value : '';
List<Map<String, dynamic>> _components(Object? raw) {
  try { return _records(raw is String ? jsonDecode(raw) : raw); }
  catch (_) { return const []; }
}
Map<String, dynamic> _component(List<Map<String, dynamic>> components, String type) =>
    components.where((item) => _text(item['type']).toUpperCase() == type).firstOrNull ?? const {};
final _variablePattern = RegExp(r'\{\{\s*([^{}]+?)\s*\}\}');

Map<String, String> _samples(Map<String, dynamic> component, String prefix, String text) {
  final example = _record(component['example']);
  final keys = _variablePattern.allMatches(text).map((match) => match.group(1)!).toSet();
  final values = <String, String>{};
  final positional = example['${prefix}_text'];
  final row = prefix == 'body' && positional is List && positional.isNotEmpty ? positional.first : positional;
  if (row is List) {
    for (final key in keys) {
      final index = (int.tryParse(key) ?? 0) - 1;
      if (index >= 0 && index < row.length && _text(row[index]).trim().isNotEmpty) {
        values[key] = _text(row[index]);
      }
    }
  }
  for (final item in _records(example['${prefix}_text_named_params'])) {
    final key = _text(item['param_name']);
    final value = _text(item['example']);
    if (keys.contains(key) && value.trim().isNotEmpty) values[key] = value;
  }
  return values;
}

String _substitute(String text, Map<String, String> samples) =>
    text.replaceAllMapped(_variablePattern, (match) => samples[match.group(1)] ?? match.group(0)!);

/// Preview-only formatting; never modifies the message sent to the server.
TextSpan _formatted(String text, TextStyle base) {
  final marks = RegExp(r'(\*[^*\n]+\*|_[^_\n]+_|~[^~\n]+~)');
  final spans = <TextSpan>[];
  var offset = 0;
  for (final match in marks.allMatches(text)) {
    if (match.start > offset) spans.add(TextSpan(text: text.substring(offset, match.start)));
    final token = match.group(0)!;
    spans.add(TextSpan(text: token.substring(1, token.length - 1), style: switch (token[0]) {
      '*' => const TextStyle(fontWeight: FontWeight.bold),
      '_' => const TextStyle(fontStyle: FontStyle.italic),
      _ => const TextStyle(decoration: TextDecoration.lineThrough),
    }));
    offset = match.end;
  }
  if (offset < text.length) spans.add(TextSpan(text: text.substring(offset)));
  return TextSpan(style: base, children: spans);
}

Uri? _safeVideoUri(Object? value) {
  try {
    final raw = _text(value).trim();
    if (raw.isEmpty) return null;
    final base = Uri.parse(ApiConfig.baseUrl);
    final uri = base.resolve(raw);
    if (uri.origin != base.origin || uri.userInfo.isNotEmpty ||
        !['https', 'http'].contains(uri.scheme)) return null;
    return uri;
  } catch (_) { return null; }
}

class CampaignWhatsAppPreview extends StatefulWidget {
  const CampaignWhatsAppPreview({super.key, required this.template, required this.bridge,
    required this.attachment, required this.senderName, this.imageBytes, this.onChooseTemplate, this.onChooseMedia, this.onRemoveMedia, this.embedded = false});
  final VoidCallback? onChooseTemplate, onChooseMedia, onRemoveMedia;
  final bool embedded;
  final Map<String, dynamic>? template, bridge, attachment;
  final String senderName;
  final Uint8List? imageBytes;

  @override
  State<CampaignWhatsAppPreview> createState() => _CampaignWhatsAppPreviewState();
}

class _CampaignWhatsAppPreviewState extends State<CampaignWhatsAppPreview> {
  bool showSamples = true;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final components = _components(widget.template?['componentsJson']);
    final header = _component(components, 'HEADER');
    final body = _component(components, 'BODY');
    final footer = _text(_component(components, 'FOOTER')['text']);
    final buttons = _records(_component(components, 'BUTTONS')['buttons'])
        .where((button) => _text(button['text']).trim().isNotEmpty).toList();
    final headerText = _text(header['text']);
    final rawBody = _text(body['text']).isNotEmpty ? _text(body['text']) : _text(widget.bridge?['body']);
    final headerSamples = _samples(header, 'header', headerText);
    final bodySamples = _samples(body, 'body', rawBody);
    final hasSamples = headerSamples.isNotEmpty || bodySamples.isNotEmpty;
    final displayHeader = showSamples ? _substitute(headerText, headerSamples) : headerText;
    final displayBody = showSamples ? _substitute(rawBody, bodySamples) : rawBody;
    final format = (_text(widget.bridge?['headerFormat']).isNotEmpty
        ? _text(widget.bridge?['headerFormat']) : _text(header['format'])).toUpperCase();
    final foreground = dark ? const Color(0xffe9edef) : const Color(0xff111b21);
    final muted = dark ? const Color(0xffaebac1) : const Color(0xff667781);
    final bubble = dark ? const Color(0xff202c33) : Colors.white;
    final separator = dark ? const Color(0xff34474d) : const Color(0xffe5e9e6);
    final actionColor = dark ? const Color(0xff65c6ed) : const Color(0xff0876a3);
    final selected = widget.template != null && widget.bridge != null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [

      Container(
        decoration: BoxDecoration(
          color: widget.embedded ? Colors.transparent : dark ? const Color(0xff0b141a) : const Color(0xffece5dd),
          borderRadius: BorderRadius.circular(12),
        ),
        padding: EdgeInsets.all(widget.embedded ? 0 : 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (!widget.embedded) Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: bubble, borderRadius: BorderRadius.circular(8)),
            child: Row(children: [
              const ChannelBadge(channel: 4, size: 32),
              const SizedBox(width: 8),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(widget.senderName.isEmpty ? 'Your business' : widget.senderName,
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: foreground)),
                Text('WhatsApp Business', style: TextStyle(fontSize: 11, color: muted)),
              ])),
            ]),
          ),
          const SizedBox(height: 8),
          if (!selected)
            Align(alignment: Alignment.centerLeft, child: Material(
              color: bubble, borderRadius: BorderRadius.circular(12),
              child: InkWell(borderRadius: BorderRadius.circular(12), onTap: widget.onChooseTemplate,
                child: Padding(padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 36),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.add_comment_outlined, size: 28, color: muted),
                    const SizedBox(height: 8),
                    Text('Choose a template', style: TextStyle(color: foreground, fontWeight: FontWeight.w600)),
                  ]))))))
          else
            Align(alignment: Alignment.centerLeft, child: FractionallySizedBox(widthFactor: .94,
              child: Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(color: bubble, borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(3), topRight: Radius.circular(12),
                  bottomLeft: Radius.circular(12), bottomRight: Radius.circular(12))),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (['IMAGE','VIDEO','DOCUMENT'].contains(format))
                    Padding(padding: const EdgeInsets.all(5), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      GestureDetector(onTap: widget.attachment == null || format != 'VIDEO' ? widget.onChooseMedia : null, child: _media(format, foreground, muted, separator)),
                      if (widget.onChooseMedia != null) Wrap(alignment: WrapAlignment.end, children: [
                        TextButton.icon(onPressed: widget.onChooseMedia, icon: const Icon(Icons.edit_outlined, size: 16), label: Text(widget.attachment == null ? 'Add media' : 'Replace')),
                        if (widget.attachment != null && widget.onRemoveMedia != null) IconButton(tooltip: 'Remove media', onPressed: widget.onRemoveMedia, icon: const Icon(Icons.close, size: 18)),
                      ]),
                    ])),
                  GestureDetector(behavior: HitTestBehavior.opaque, onTap: widget.onChooseTemplate, child: Padding(padding: const EdgeInsets.all(12), child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (format == 'TEXT' && displayHeader.isNotEmpty) ...[
                        Text.rich(_formatted(displayHeader, TextStyle(color: foreground, fontSize: 14, fontWeight: FontWeight.w700))),
                        const SizedBox(height: 6),
                      ],
                      Text.rich(_formatted(displayBody, TextStyle(color: foreground, fontSize: 13, height: 1.4))),
                      if (footer.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(footer, style: TextStyle(color: muted, fontSize: 11)),
                      ],
                      const SizedBox(height: 4),
                      Align(alignment: Alignment.centerRight, child: Text('Preview only', style: TextStyle(fontSize: 10, color: muted))),
                    ],
                  ))),
                  for (final button in buttons) Container(
                    decoration: BoxDecoration(border: Border(top: BorderSide(color: separator))),
                    padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 8),
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(switch (_text(button['type']).toUpperCase()) {
                        'URL' => Icons.open_in_new,
                        'PHONE_NUMBER' || 'PHONE' => Icons.call_outlined,
                        'FLOW' => Icons.dynamic_form_outlined,
                        'QUICK_REPLY' => Icons.reply_rounded,
                        _ => Icons.touch_app_outlined,
                      }, size: 16, color: actionColor),
                      const SizedBox(width: 6),
                      Flexible(child: Text(_text(button['text']), textAlign: TextAlign.center,
                        style: TextStyle(color: actionColor, fontSize: 12, fontWeight: FontWeight.w600))),
                    ]),
                  ),
                ]),
              ),
            )),
        ]),
      ),
      if (selected) ...[
        if (hasSamples) Align(alignment: Alignment.centerRight, child: TextButton(
          onPressed: () => setState(() => showSamples = !showSamples),
          child: Text(showSamples ? 'Show variables' : 'Show samples'))),
        const SizedBox(height: 4),
        Text(showSamples && hasSamples
          ? 'Saved template examples only. Actual recipient values are resolved by the server.'
          : 'Original template text. Actual recipient values are resolved by the server.',
          style: theme.textTheme.bodySmall),
        if (_variablePattern.hasMatch(displayBody) || _variablePattern.hasMatch(displayHeader))
          Text('Unresolved placeholders remain visible.', style: theme.textTheme.bodySmall),
      ],
    ]);
  }

  Widget _media(String format, Color foreground, Color muted, Color background) {
    final attachment = widget.attachment;
    final icon = switch (format) { 'IMAGE' => Icons.image_outlined, 'VIDEO' => Icons.play_circle_outline, _ => Icons.description_outlined };
    final name = _text(attachment?['attachmentName']);
    if (attachment != null && format == 'IMAGE' && widget.imageBytes != null) {
      return ClipRRect(borderRadius: BorderRadius.circular(8), child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 220),
        child: Image.memory(widget.imageBytes!, fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => _mediaLabel(icon, 'Image preview unavailable', name, foreground, muted, background))));
    }
    final uri = format == 'VIDEO' && attachment != null ? _safeVideoUri(attachment['attachmentUrl']) : null;
    final label = _mediaLabel(icon, attachment == null ? 'Upload ${format.toLowerCase()} to preview'
      : name.isEmpty ? 'Header media' : name,
      attachment == null ? '' : uri != null ? 'Tap to play preview' : format == 'DOCUMENT' ? 'Document attachment' : 'Media attached',
      foreground, muted, background);
    if (uri == null) return label;
    return InkWell(borderRadius: BorderRadius.circular(8), onTap: () => showDialog<void>(
      context: context, builder: (_) => _VideoPreviewDialog(uri: uri)), child: label);
  }

  Widget _mediaLabel(IconData icon, String title, String subtitle, Color foreground, Color muted, Color background) =>
    Container(padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(8)),
      child: Row(children: [
        Icon(icon, size: 28, color: muted), const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: foreground, fontWeight: FontWeight.w600)),
          if (subtitle.isNotEmpty) Text(subtitle, style: TextStyle(fontSize: 11, color: muted)),
        ])),
      ]));
}

class _VideoPreviewDialog extends StatefulWidget {
  const _VideoPreviewDialog({required this.uri});
  final Uri uri;
  @override
  State<_VideoPreviewDialog> createState() => _VideoPreviewDialogState();
}
class _VideoPreviewDialogState extends State<_VideoPreviewDialog> {
  late final VideoPlayerController controller;
  late final Future<void> initialization;
  @override
  void initState() {
    super.initState();
    controller = VideoPlayerController.networkUrl(widget.uri);
    initialization = controller.initialize();
  }
  @override
  void dispose() { controller.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Video preview'),
    content: SizedBox(width: 320, child: FutureBuilder<void>(future: initialization, builder: (context, snapshot) {
      if (snapshot.hasError) return const Text('Video preview unavailable. The attachment remains selected.');
      if (snapshot.connectionState != ConnectionState.done) return const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()));
      return Column(mainAxisSize: MainAxisSize.min, children: [
        AspectRatio(aspectRatio: controller.value.aspectRatio, child: VideoPlayer(controller)),
        ValueListenableBuilder<VideoPlayerValue>(valueListenable: controller, builder: (_, value, __) =>
          IconButton(tooltip: value.isPlaying ? 'Pause' : 'Play',
            onPressed: () { if (value.isPlaying) { controller.pause(); } else { controller.play(); } },
            icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow))),
      ]);
    })),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
  );
}
