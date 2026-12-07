import 'dart:convert';
import 'dart:typed_data';
import 'campaign_parameter_values.dart';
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

/// Render personalization separately from literal text. Never alters payloads.
TextSpan _formatted(String text, TextStyle base, Map<String, String> values, Color accent) {
  List<InlineSpan> variableSpans(String input, {bool strike = false}) {
    final spans = <InlineSpan>[];
    var offset = 0;
    for (final match in _variablePattern.allMatches(input)) {
      if (match.start > offset) spans.add(TextSpan(text: input.substring(offset, match.start)));
      spans.add(TextSpan(text: values[match.group(1)] ?? match.group(0)!,
        style: TextStyle(color: accent,
          decoration: strike ? TextDecoration.combine([TextDecoration.underline, TextDecoration.lineThrough]) : TextDecoration.underline,
          decorationStyle: TextDecorationStyle.dotted, decorationColor: accent)));
      offset = match.end;
    }
    if (offset < input.length) spans.add(TextSpan(text: input.substring(offset)));
    return spans;
  }
  // Match complete variables first so underscores in parameter names aren't
  // mistaken for italic delimiters.
  final marks = RegExp(r'(\{\{\s*[^{}]+?\s*\}\}|\*[^*\n]+\*|_[^_\n]+_|~[^~\n]+~)');
  final spans = <InlineSpan>[];
  var offset = 0;
  for (final match in marks.allMatches(text)) {
    if (match.start > offset) spans.addAll(variableSpans(text.substring(offset, match.start)));
    final token = match.group(0)!;
    if (token.startsWith('{{')) {
      spans.addAll(variableSpans(token));
    } else {
      spans.add(TextSpan(children: variableSpans(token.substring(1, token.length - 1), strike: token[0] == '~'),
        style: switch (token[0]) {
          '*' => const TextStyle(fontWeight: FontWeight.bold),
          '_' => const TextStyle(fontStyle: FontStyle.italic),
          _ => const TextStyle(decoration: TextDecoration.lineThrough),
        }));
    }
    offset = match.end;
  }
  if (offset < text.length) spans.addAll(variableSpans(text.substring(offset)));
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
    required this.attachment, required this.senderName, this.imageBytes, this.onChooseTemplate, this.onChooseMedia, this.onRemoveMedia, this.loadAttributes, this.editableParameters = const {},
    this.parameterBindings = const {}, this.parameterPreview = const {}, this.onParametersChanged,
    this.editableActionParameters = const {}, this.sampleRecipient,
    this.embedded = false});
  final Set<String> editableParameters, editableActionParameters;
  final Map<String, dynamic>? sampleRecipient;
  final Map<String, CampaignParameterValue> parameterBindings;
  final Map<String, String> parameterPreview;
  final ValueChanged<Map<String, CampaignParameterValue>>? onParametersChanged;
  final Future<List<Map<String, dynamic>>> Function()? loadAttributes;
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
    final savedFallbacks = _savedFallbacks();
    final bodyValues = <String, String>{...bodySamples};
    for (final match in _variablePattern.allMatches(rawBody)) {
      final key = match.group(1)!;
      final fallback = savedFallbacks.entries.where((entry) => entry.key.toLowerCase() == key.toLowerCase() && entry.value.trim().isNotEmpty).firstOrNull;
      if (fallback != null) bodyValues.putIfAbsent(key, () => fallback.value);
    }
    bodyValues.addAll(widget.parameterPreview);
    final hasSamples = headerSamples.isNotEmpty || bodyValues.isNotEmpty;
    final variables = <String>{..._variablePattern.allMatches(headerText).map((m) => m.group(1)!),
      ..._variablePattern.allMatches(rawBody).map((m) => m.group(1)!),
      ..._variablePattern.allMatches(_text(widget.bridge?['body'])).map((m) => m.group(1)!)};
    final displayHeader = showSamples ? _substitute(headerText, headerSamples) : headerText;
    final displayBody = showSamples ? _substitute(rawBody, bodyValues) : rawBody;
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
                  ])))))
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
                      GestureDetector(onTap: widget.onChooseMedia != null && (widget.attachment == null || format != 'VIDEO') ? () => _openAttachment(format) : null, child: _media(format, foreground, muted, separator)),
                      if (widget.onChooseMedia != null) Wrap(alignment: WrapAlignment.end, children: [
                        TextButton.icon(onPressed: widget.onChooseMedia, icon: const Icon(Icons.edit_outlined, size: 16), label: Text(widget.attachment == null ? 'Add media' : 'Replace')),
                        if (widget.attachment != null && widget.onRemoveMedia != null) IconButton(tooltip: 'Remove media', onPressed: widget.onRemoveMedia, icon: const Icon(Icons.close, size: 18)),
                      ]),
                    ])),
                  GestureDetector(behavior: HitTestBehavior.opaque, onTap: widget.onChooseTemplate, child: Padding(padding: const EdgeInsets.all(12), child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (format == 'TEXT' && displayHeader.isNotEmpty) ...[
                        Text.rich(_formatted(headerText, TextStyle(color: foreground, fontSize: 14, fontWeight: FontWeight.w700), showSamples ? headerSamples : const <String, String>{}, actionColor)),
                        const SizedBox(height: 6),
                      ],
                      Text.rich(_formatted(rawBody, TextStyle(color: foreground, fontSize: 13, height: 1.4), showSamples ? bodyValues : const <String, String>{}, actionColor)),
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
        const SizedBox(height: 8),
        _configRow(icon: Icons.attach_file_outlined, title: 'Attachment',
          value: ['IMAGE','VIDEO','DOCUMENT'].contains(format)
              ? (widget.attachment == null ? '' : 'Attached') : '',
          onTap: ['IMAGE','VIDEO','DOCUMENT'].contains(format)
              ? (widget.onChooseMedia == null ? null : () => _openAttachment(format)) : () => _missingComponent('Attachment',
                  'Choose an approved image, video or document header template to attach media.')),
        _configRow(icon: Icons.data_object_rounded, title: 'Variables & fallback',
          value: variables.isEmpty ? '' : !widget.parameterBindings.keys.any(variables.contains) ? '${variables.length}' : '${widget.parameterBindings.keys.where(variables.contains).length}/${variables.length}',
          onTap: variables.isEmpty ? () => _missingComponent('Variables & fallback',
            'Choose a template with personalization variables. Attributes and saved fallbacks are managed in Notiq.')
              : () => _showVariables(variables, headerSamples, bodySamples, hasSamples)),
        _configRow(icon: Icons.touch_app_outlined, title: 'Action buttons',
          value: buttons.isEmpty ? '' : '${buttons.length}',
          onTap: buttons.isEmpty ? () => _missingComponent('Action buttons',
            'Choose an approved template containing the desired action buttons.') : () => _showButtons(buttons)),
        if (_variablePattern.hasMatch(displayBody) || _variablePattern.hasMatch(displayHeader))
          Padding(padding: const EdgeInsets.only(top: 4),
            child: Text('Unresolved placeholders remain visible.', style: theme.textTheme.bodySmall)),
      ],
    ]);
  }

  Widget _configRow({required IconData icon, required String title, required String value,
    required VoidCallback? onTap}) {
    final theme = Theme.of(context);
    return Material(color: Colors.transparent, child: InkWell(
      onTap: onTap, borderRadius: BorderRadius.circular(8),
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
        child: Row(children: [
          Icon(icon, size: 19, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 9),
          Expanded(child: Text(title, style: theme.textTheme.bodyMedium)),
          if (value.isEmpty)
            Tooltip(message: 'Not configured', child: Container(width: 6, height: 6,
              decoration: BoxDecoration(shape: BoxShape.circle,
                color: theme.colorScheme.onSurfaceVariant.withValues(alpha: .45))))
          else
            Text(value, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          const SizedBox(width: 8),
          Icon(Icons.chevron_right, size: 17, color: theme.colorScheme.onSurfaceVariant),
        ])),
    ));
  }

  Map<String, String> _savedFallbacks() {
    final saved = _component(_components(widget.template?['notiqComponentsJson']), 'BODY');
    return _record(saved['bodyFallbackValues']).map((key, value) => MapEntry(key, _text(value)));
  }

  Future<void> _configurationSheet(String title, List<Widget> children) async {
    await showModalBottomSheet<void>(
      context: context, isScrollControlled: true, useSafeArea: true, showDragHandle: true,
      builder: (ctx) => SafeArea(top: false, child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * .76),
        child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Expanded(child: Text(title, style: Theme.of(ctx).textTheme.titleMedium)),
              IconButton(tooltip: 'Close', onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close)),
            ]),
            ...children,
          ])),
      )),
    );
  }

  Future<void> _missingComponent(String title, String explanation) async {
    final change = await showModalBottomSheet<bool>(context: context, showDragHandle: true,
      useSafeArea: true, builder: (ctx) => SafeArea(top: false,
        child: Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: Theme.of(ctx).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(explanation),
            const SizedBox(height: 12),
            FilledButton(onPressed: widget.onChooseTemplate == null ? null : () => Navigator.pop(ctx, true),
              child: const Text('Choose template')),
          ]))));
    if (change == true && mounted) widget.onChooseTemplate?.call();
  }

  Future<void> _showVariables(Set<String> variables, Map<String, String> headerSamples,
      Map<String, String> bodySamples, bool hasSamples) async {
    final fallbacks = _savedFallbacks();
    final samples = {...headerSamples, ...bodySamples};
    String savedFallback(String variable) {
      final key = fallbacks.keys.where((key) => key.toLowerCase() == variable.toLowerCase()).firstOrNull;
      return key == null || fallbacks[key]!.trim().isEmpty ? 'Not set' : fallbacks[key]!;
    }
    await _configurationSheet('Variables & fallback', [
      Text('Current template parameters. Values and saved fallbacks are resolved by the server.',
        style: Theme.of(context).textTheme.bodySmall),
      const SizedBox(height: 10),
      if (widget.loadAttributes != null)
        FutureBuilder<List<Map<String, dynamic>>>(future: widget.loadAttributes!(), builder: (ctx, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) return const LinearProgressIndicator();
          if (snapshot.hasError) return const Text('Attribute catalog unavailable. Saved template remains unchanged.');
          final fields = (snapshot.data ?? const <Map<String, dynamic>>[]).where((field) => field['isActive'] == true && field['hasKeyConflict'] != true).toList();
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final variable in variables) ...[
              for (final field in fields.where((field) => _text(field['key']).toLowerCase() == variable.toLowerCase()))
                Text('$variable · ${field['displayName'] ?? field['key']}', style: Theme.of(ctx).textTheme.bodySmall),
            ],
          ]);
        }),
      for (final variable in variables) ...[
        Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Column(
          crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('{{$variable}}', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 4),
            Text('Parameter: $variable'),
            if (samples.containsKey(variable)) Text('Example: ${samples[variable]}'),
            Text('Saved fallback: ${savedFallback(variable)}'),
          ])),
        const Divider(height: 1),
      ],
      const SizedBox(height: 10),
      Text(widget.editableParameters.isEmpty
        ? 'Saved contacts and groups use the server-managed template values. Manage missing defaults in Notiq.'
        : 'Named body parameters can be configured for manual or CSV recipients. Existing saved templates remain unchanged.',
        style: Theme.of(context).textTheme.bodySmall),
      if (widget.editableParameters.isNotEmpty && widget.onParametersChanged != null)
        FilledButton(onPressed: () => _openParameterEditor(), child: const Text('Configure imported recipient values')),
      if (hasSamples) TextButton(
        onPressed: () {
          if (!mounted) return;
          setState(() => showSamples = !showSamples);
          // Preview switches immediately; close the sheet with its Close button.
        },
        child: const Text('Switch examples / placeholders')),
    ]);
  }

  Future<void> _openParameterEditor() async {
    final result = await showModalBottomSheet<Map<String, CampaignParameterValue>>(
      context: context, isScrollControlled: true, useSafeArea: true, showDragHandle: true,
      builder: (_) => _ParameterEditor(parameters: widget.editableParameters,
        existing: widget.parameterBindings, fallbacks: _savedFallbacks()));
    if (!mounted || result == null) return;
    widget.onParametersChanged?.call({...widget.parameterBindings}..removeWhere((key, _) => widget.editableParameters.contains(key))..addAll(result));
    setState(() => showSamples = true);
  }

  Future<void> _showButtons(List<Map<String, dynamic>> buttons) async {
    // Read the raw ordered list, not the filtered preview list, to preserve
    // provider button positions when matching semantic metadata.
    final raw = _records(_component(_components(widget.template?['componentsJson']), 'BUTTONS')['buttons']);
    final bindings = campaignDynamicUrlBindings(widget.template);
    final editable = bindings.values.where(widget.editableActionParameters.contains).toSet();
    final result = await showModalBottomSheet<Map<String, CampaignParameterValue>>(
      context: context, isScrollControlled: true, showDragHandle: true, useSafeArea: true,
      builder: (_) => _ActionParameterEditor(
        buttons: raw, bindings: bindings, editable: widget.onParametersChanged == null ? const <String>{} : editable,
        existing: widget.parameterBindings, recipient: widget.sampleRecipient,
        resolved: widget.parameterPreview, bodyParameters: widget.editableParameters),
    );
    if (!mounted || result == null) return;
    widget.onParametersChanged?.call({...widget.parameterBindings}
      ..removeWhere((key, _) => editable.contains(key))..addAll(result));
  }

  String _attachmentSizeLabel() {
    final raw = widget.attachment?['attachmentSize'];
    final bytes = raw is num ? raw.toDouble() : double.tryParse(raw.toString());
    if (bytes == null || !bytes.isFinite || bytes <= 0) return '';
    if (bytes >= 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${bytes.toInt()} B';
  }

  Future<void> _openAttachment(String format) async {
    if (widget.onChooseMedia == null) return;
    // No type-selection sheet before the native picker.
    if (widget.attachment == null) {
      widget.onChooseMedia?.call();
      return;
    }
    final action = await showModalBottomSheet<String>(
      context: context, useSafeArea: true, showDragHandle: true,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final color = theme.colorScheme;
        final size = _attachmentSizeLabel();
        return SafeArea(top: false, child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Attachment', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            _media(format, color.onSurface, color.onSurfaceVariant, color.surfaceContainerHighest),
            if (size.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(size, style: theme.textTheme.bodySmall)),
            const SizedBox(height: 8),
            ListTile(contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.swap_horiz), title: const Text('Replace attachment'),
              onTap: () => Navigator.pop(ctx, 'replace')),
            if (widget.onRemoveMedia != null)
              ListTile(contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.delete_outline, color: color.error),
                title: Text('Remove attachment', style: TextStyle(color: color.error)),
                onTap: () => Navigator.pop(ctx, 'remove')),
          ]),
        ));
      });
    if (!mounted) return;
    if (action == 'replace') widget.onChooseMedia?.call();
    if (action == 'remove') widget.onRemoveMedia?.call();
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
      attachment == null ? '' : [uri != null ? 'Tap to play preview' : format == 'DOCUMENT' ? 'Document attachment' : 'Media attached', _attachmentSizeLabel()].where((part) => part.isNotEmpty).join(' · '),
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

class _ActionParameterEditor extends StatefulWidget {
  const _ActionParameterEditor({required this.buttons, required this.bindings,
    required this.editable, required this.existing, required this.recipient,
    required this.resolved, required this.bodyParameters});
  final List<Map<String, dynamic>> buttons;
  final Map<int, String> bindings;
  final Set<String> editable, bodyParameters;
  final Map<String, CampaignParameterValue> existing;
  final Map<String, dynamic>? recipient;
  final Map<String, String> resolved;
  @override
  State<_ActionParameterEditor> createState() => _ActionParameterEditorState();
}

class _ActionParameterEditorState extends State<_ActionParameterEditor> {
  final form = GlobalKey<FormState>();
  final sources = <String, String>{};
  final values = <String, TextEditingController>{};
  @override
  void initState() {
    super.initState();
    for (final key in widget.editable) {
      sources[key] = widget.existing[key]?.source ?? '';
      values[key] = TextEditingController(text: widget.existing[key]?.fallback ?? '');
    }
  }
  @override
  void dispose() {
    for (final value in values.values) { value.dispose(); }
    super.dispose();
  }
  String _preview(String url, String? key) {
    if (key == null) return url;
    String? value;
    if (widget.editable.contains(key)) {
      final source = sources[key] ?? '';
      if (source.isNotEmpty) {
        value = CampaignParameterValue(source: source, fallback: values[key]!.text)
          .resolve(widget.recipient ?? const <String, dynamic>{});
      }
    } else {
      value = widget.resolved[key];
    }
    if (value == null || value.isEmpty) return url;
    return url.replaceFirst(RegExp(r'\{\{\s*[A-Za-z0-9_.-]+\s*\}\} {
  const _ParameterEditor({required this.parameters, required this.existing, required this.fallbacks});
  final Set<String> parameters;
  final Map<String, CampaignParameterValue> existing;
  final Map<String, String> fallbacks;
  @override
  State<_ParameterEditor> createState() => _ParameterEditorState();
}

class _ParameterEditorState extends State<_ParameterEditor> {
  final form = GlobalKey<FormState>();
  final sources = <String, String>{};
  final values = <String, TextEditingController>{};
  @override
  void initState() {
    super.initState();
    for (final key in widget.parameters) {
      sources[key] = widget.existing[key]?.source ?? '';
      values[key] = TextEditingController(text: widget.existing[key]?.fallback ??
        widget.fallbacks[key] ?? '');
    }
  }

  @override
  void dispose() {
    for (final controller in values.values) { controller.dispose(); }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(top: false, child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .70),
        child: Form(key: form, child: Column(children: [
          Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Row(children: [
            Expanded(child: Text('Configure variables', style: theme.textTheme.titleMedium)),
            IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close), tooltip: 'Cancel'),
          ])),
          Expanded(child: ListView(padding: const EdgeInsets.all(16), children: [
            const Text('Values are sent for manual or CSV recipients only. Template defaults are unchanged.'),
            const SizedBox(height: 14),
            for (final key in widget.parameters) ...[
              Text('{{$key}}', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: sources[key], isExpanded: true,
                decoration: const InputDecoration(labelText: 'Attribute'),
                items: [const DropdownMenuItem(value: '', child: Text('Use template default')),
                  for (final source in CampaignParameterValue.sources.entries)
                    DropdownMenuItem(value: source.key, child: Text(source.value))],
                onChanged: (value) => setState(() => sources[key] = value ?? '')),
              if (sources[key]!.isNotEmpty) ...[
                const SizedBox(height: 8),
                TextFormField(controller: values[key], maxLength: 100,
                  decoration: InputDecoration(labelText: sources[key] == 'static' ? 'Value' : 'Fallback'),
                  validator: (value) => sources[key] == 'static' && (value ?? '').trim().isEmpty ? 'Enter a value' : null),
              ],
              const Divider(height: 24),
            ],
          ])),
          Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: SizedBox(width: double.infinity, child: FilledButton(
              onPressed: () {
                if (form.currentState?.validate() != true) return;
                Navigator.pop(context, <String, CampaignParameterValue>{
                  for (final key in widget.parameters)
                    if (sources[key]!.isNotEmpty)
                      key: CampaignParameterValue(source: sources[key]!, fallback: values[key]!.text.trim()),
                });
              }, child: const Text('Apply changes')))),
        ])),
      )));
  }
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
), value);
  }
  IconData _icon(String type) => switch (type) {
    'URL' => Icons.open_in_new, 'PHONE_NUMBER' || 'PHONE' => Icons.call_outlined,
    'QUICK_REPLY' => Icons.reply_rounded, 'FLOW' => Icons.dynamic_form_outlined,
    'COPY_CODE' => Icons.copy_outlined, _ => Icons.touch_app_outlined,
  };
  String _label(String type) => switch (type) {
    'URL' => 'Website', 'PHONE_NUMBER' || 'PHONE' => 'Call',
    'QUICK_REPLY' => 'Quick reply', 'FLOW' => 'WhatsApp Flow',
    'COPY_CODE' => 'Copy code', _ => type,
  };
  Widget _button(int index, ThemeData theme, Set<String> shown) {
    final button = widget.buttons[index];
    final label = _text(button['text']);
    if (label.trim().isEmpty) return const SizedBox.shrink();
    final type = _text(button['type']).toUpperCase();
    final url = _text(button['url']);
    final phone = _text(button['phone_number']);
    final key = widget.bindings[index];
    final canEdit = key != null && widget.editable.contains(key);
    final editHere = key != null && canEdit && shown.add(key);
    final preview = _preview(url, key);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Icon(_icon(type), size: 20, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: theme.textTheme.titleSmall),
          Text(_label(type), style: theme.textTheme.bodySmall),
        ])),
        if (!canEdit) Icon(Icons.lock_outline, size: 16, color: theme.colorScheme.onSurfaceVariant),
      ]),
      if (url.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text(url, style: theme.textTheme.bodySmall, maxLines: 3, overflow: TextOverflow.ellipsis),
      ],
      if (phone.isNotEmpty) Text(phone, style: theme.textTheme.bodySmall),
      if (key != null && !canEdit)
        Text('Managed by the saved template', style: theme.textTheme.bodySmall),
      if (editHere) ...[
        const SizedBox(height: 10),
        Text('Parameter: {{$key}}', style: theme.textTheme.labelMedium),
        if (widget.bodyParameters.contains(key))
          Text('Shared with message variables', style: theme.textTheme.bodySmall),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          value: sources[key], isExpanded: true,
          decoration: const InputDecoration(labelText: 'URL parameter source'),
          items: [const DropdownMenuItem(value: '', child: Text('Use template default')),
            for (final source in CampaignParameterValue.sources.entries)
              DropdownMenuItem(value: source.key, child: Text(source.value))],
          onChanged: (value) => setState(() => sources[key] = value ?? '')),
        if (sources[key]!.isNotEmpty) ...[
          const SizedBox(height: 8),
          TextFormField(controller: values[key], maxLength: 100,
            decoration: InputDecoration(labelText: sources[key] == 'static' ? 'Value' : 'Fallback'),
            onChanged: (_) => setState(() {}),
            validator: (value) {
              final text = (value ?? '').trim();
              if (sources[key] == 'static' && text.isEmpty) return 'Enter a value';
              if (text.contains('{') || text.contains('}') || text.contains('\n') || text.contains('\r')) return 'Enter a literal URL parameter';
              return null;
            }),
        ],
      ] else if (canEdit)
        Text('Uses the same parameter {{$key}}', style: theme.textTheme.bodySmall),
      if (key != null && preview != url) ...[
        const SizedBox(height: 8),
        Text('URL preview', style: theme.textTheme.labelSmall),
        SelectableText(preview, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.primary)),
      ],
      const Divider(height: 24),
    ]);
  }
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shown = <String>{};
    final children = <Widget>[
      for (var i = 0; i < widget.buttons.length; i++) _button(i, theme, shown),
    ];
    return Padding(padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(top: false, child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .70),
        child: Form(key: form, child: Column(children: [
          Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Row(children: [
            Expanded(child: Text('Action buttons', style: theme.textTheme.titleMedium)),
            IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close), tooltip: 'Close'),
          ])),
          Expanded(child: ListView(padding: const EdgeInsets.all(16), children: [
            Text(widget.editable.isEmpty
              ? 'Approved buttons are managed by the template. Fixed destinations cannot be edited.'
              : 'Configure URL parameters for manual or CSV recipients. Preview uses the first recipient when available.',
              style: theme.textTheme.bodySmall),
            const SizedBox(height: 16),
            ...children,
          ])),
          if (widget.editable.isNotEmpty)
            Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: SizedBox(width: double.infinity, child: FilledButton(
                onPressed: () {
                  if (form.currentState?.validate() != true) return;
                  Navigator.pop(context, <String, CampaignParameterValue>{
                    for (final key in widget.editable)
                      if (sources[key]!.isNotEmpty)
                        key: CampaignParameterValue(source: sources[key]!, fallback: values[key]!.text.trim()),
                  });
                }, child: const Text('Apply changes')))),
        ])),
      )));
  }
}

class _ParameterEditor extends StatefulWidget {
  const _ParameterEditor({required this.parameters, required this.existing, required this.fallbacks});
  final Set<String> parameters;
  final Map<String, CampaignParameterValue> existing;
  final Map<String, String> fallbacks;
  @override
  State<_ParameterEditor> createState() => _ParameterEditorState();
}

class _ParameterEditorState extends State<_ParameterEditor> {
  final form = GlobalKey<FormState>();
  final sources = <String, String>{};
  final values = <String, TextEditingController>{};
  @override
  void initState() {
    super.initState();
    for (final key in widget.parameters) {
      sources[key] = widget.existing[key]?.source ?? '';
      values[key] = TextEditingController(text: widget.existing[key]?.fallback ??
        widget.fallbacks[key] ?? '');
    }
  }

  @override
  void dispose() {
    for (final controller in values.values) { controller.dispose(); }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(top: false, child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .70),
        child: Form(key: form, child: Column(children: [
          Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Row(children: [
            Expanded(child: Text('Configure variables', style: theme.textTheme.titleMedium)),
            IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close), tooltip: 'Cancel'),
          ])),
          Expanded(child: ListView(padding: const EdgeInsets.all(16), children: [
            const Text('Values are sent for manual or CSV recipients only. Template defaults are unchanged.'),
            const SizedBox(height: 14),
            for (final key in widget.parameters) ...[
              Text('{{$key}}', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: sources[key], isExpanded: true,
                decoration: const InputDecoration(labelText: 'Attribute'),
                items: [const DropdownMenuItem(value: '', child: Text('Use template default')),
                  for (final source in CampaignParameterValue.sources.entries)
                    DropdownMenuItem(value: source.key, child: Text(source.value))],
                onChanged: (value) => setState(() => sources[key] = value ?? '')),
              if (sources[key]!.isNotEmpty) ...[
                const SizedBox(height: 8),
                TextFormField(controller: values[key], maxLength: 100,
                  decoration: InputDecoration(labelText: sources[key] == 'static' ? 'Value' : 'Fallback'),
                  validator: (value) => sources[key] == 'static' && (value ?? '').trim().isEmpty ? 'Enter a value' : null),
              ],
              const Divider(height: 24),
            ],
          ])),
          Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: SizedBox(width: double.infinity, child: FilledButton(
              onPressed: () {
                if (form.currentState?.validate() != true) return;
                Navigator.pop(context, <String, CampaignParameterValue>{
                  for (final key in widget.parameters)
                    if (sources[key]!.isNotEmpty)
                      key: CampaignParameterValue(source: sources[key]!, fallback: values[key]!.text.trim()),
                });
              }, child: const Text('Apply changes')))),
        ])),
      )));
  }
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
