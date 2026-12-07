import 'dart:convert';
import 'package:flutter/material.dart';
import 'campaign_repository.dart';

Map<String, dynamic> _map(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};
List<Map<String, dynamic>> _components(Object? value) {
  final raw = value is String ? jsonDecode(value) : value;
  if (raw is! List || raw.any((entry) => entry is! Map)) {
    throw const FormatException('Template components are invalid.');
  }
  return raw.map(_map).toList();
}
String _str(Object? value) => (value ?? '').toString();
String _type(Map<String, dynamic> value) => _str(value['type']).toUpperCase();
Map<String, dynamic> _find(List<Map<String, dynamic>> list, String type) =>
    list.where((item) => _type(item) == type).firstOrNull ?? {};
final _token = RegExp(r'\{\{\s*([^{}]+?)\s*\}\}');

/// Build typed input for the existing Meta create API. Fail closed for
/// components that cannot be cloned without losing their semantic bindings.
class CampaignActionTemplateSource {
  CampaignActionTemplateSource(this.components, this.buttons);
  final List<Map<String, dynamic>> components;
  final List<Map<String, dynamic>> buttons;

  factory CampaignActionTemplateSource.fromTemplate(Map<String, dynamic> template) {
    final remote = _components(template['componentsJson']);
    final semantic = _components(template['notiqComponentsJson'] ?? '[]');
    final components = <Map<String, dynamic>>[];
    final buttons = <Map<String, dynamic>>[];
    for (final raw in remote) {
      final type = _type(raw);
      final local = _find(semantic, type);
      final text = _str(raw['text']);
      final example = _map(raw['example']);
      switch (type) {
        case 'HEADER':
          final format = _str(raw['format']).toUpperCase();
          if (format == 'TEXT') {
            if (_token.hasMatch(text)) {
              throw const FormatException('A text header with variables needs the full template editor.');
            }
            components.add({'type': type, 'format': format, 'text': text});
          } else if (['IMAGE', 'VIDEO', 'DOCUMENT'].contains(format)) {
            final handles = local['headerExampleHandles'] ?? example['header_handle'];
            if (handles is! List || handles.isEmpty || handles.any((v) => v is! String || v.trim().isEmpty)) {
              throw const FormatException('The source media header needs a valid sample media handle.');
            }
            components.add({'type': type, 'format': format, 'headerExampleHandles': handles});
          } else {
            throw const FormatException('This header requires the full template editor.');
          }
          break;
        case 'BODY':
          final keys = _token.allMatches(text).map((m) => m.group(1)!).toSet().toList();
          final localText = _str(local['text']);
          if (localText.isNotEmpty && localText != text) {
            throw const FormatException('The source body mapping cannot be cloned safely.');
          }
          final body = <String, dynamic>{'type': type, 'text': text};
          if (keys.isNotEmpty) {
            final named = example['body_text_named_params'];
            final positional = example['body_text'];
            final samples = local['bodyExampleValues'];
            if (samples is List && samples.isNotEmpty) {
              body['bodyExampleValues'] = samples;
            } else if (named is List) {
              final byName = {for (final entry in named.whereType<Map>()) _str(entry['param_name']): _str(entry['example'])};
              body['bodyExampleValues'] = [keys.map((key) => byName[key] ?? '').toList()];
            } else if (positional is List) {
              body['bodyExampleValues'] = positional;
            } else {
              throw const FormatException('The source body is missing review examples.');
            }
            final rows = body['bodyExampleValues'];
            if (rows is! List || rows.isEmpty || rows.any((row) => row is! List || row.length != keys.length || row.any((v) => v is! String || v.trim().isEmpty))) {
              throw const FormatException('The source body review examples are incomplete.');
            }
          }
          final fallbacks = local['bodyFallbackValues'];
          if (fallbacks is Map && fallbacks.isNotEmpty) body['bodyFallbackValues'] = fallbacks;
          components.add(body);
          break;
        case 'FOOTER':
          components.add({'type': type, 'text': text});
          break;
        case 'BUTTONS':
          final original = raw['buttons'];
          final mapped = local['buttons'];
          if (original is! List) throw const FormatException('Invalid source buttons.');
          for (var i = 0; i < original.length; i++) {
            final button = _map(original[i]);
            final semanticButton = mapped is List && i < mapped.length ? _map(mapped[i]) : <String,dynamic>{};
            final type = _type(button);
            final label = _str(button['text']);
            final result = <String,dynamic>{'type': type, 'text': label};
            switch (type) {
              case 'URL':
                final url = _str(button['url']);
                if (_token.hasMatch(url)) {
                  final bound = _str(semanticButton['url']);
                  final sample = _str(semanticButton['urlExample']);
                  final matches = _token.allMatches(bound).toList();
                  if (_type(semanticButton) != 'URL' || _str(semanticButton['text']) != label ||
                      matches.length != 1 || matches.single.end != bound.length ||
                      sample.isEmpty || !sample.startsWith(bound.substring(0, matches.single.start))) {
                    throw const FormatException('The source dynamic website button needs its original binding and example.');
                  }
                  result.addAll({'url': bound, 'urlExample': sample});
                } else {
                  result['url'] = url;
                }
                break;
              case 'PHONE_NUMBER':
                result['phoneNumber'] = _str(button['phone_number']);
                break;
              case 'QUICK_REPLY':
                break;
              case 'FLOW':
                if (_type(semanticButton) != 'FLOW' || _str(semanticButton['text']) != label || number(semanticButton['whatsAppFlowId']) <= 0) {
                  throw const FormatException('The source Flow button is missing its published Flow binding.');
                }
                result.addAll({
                  'whatsAppFlowId': number(semanticButton['whatsAppFlowId']),
                  'flowAction': semanticButton['flowAction'] ?? 'navigate',
                  'navigateScreen': semanticButton['navigateScreen'] ?? '',
                });
                break;
              default:
                throw FormatException('The source $type button needs the full template editor.');
            }
            buttons.add(result);
          }
          break;
        default:
          throw FormatException('The source $type component cannot be cloned safely.');
      }
    }
    if (!components.any((value) => _type(value) == 'BODY' && _str(value['text']).trim().isNotEmpty)) {
      throw const FormatException('The source template has no message body.');
    }
    return CampaignActionTemplateSource(components, buttons);
  }

  List<Map<String, dynamic>> withButtons(List<Map<String, dynamic>> buttons) =>
      [...components, if (buttons.isNotEmpty) {'type': 'BUTTONS', 'buttons': buttons}];
}

/// Local editor only. Submitting to Meta is a separate explicit action.
class CampaignActionTemplateEditor extends StatefulWidget {
  const CampaignActionTemplateEditor({super.key, required this.source,
    required this.initialButtons, required this.loadFlows});
  final CampaignActionTemplateSource source;
  final List<Map<String, dynamic>> initialButtons;
  final Future<List<Map<String,dynamic>>> Function() loadFlows;
  @override
  State<CampaignActionTemplateEditor> createState() => _CampaignActionTemplateEditorState();
}

class _CampaignActionTemplateEditorState extends State<CampaignActionTemplateEditor> {
  late final List<Map<String,dynamic>> buttons =
      widget.initialButtons.map((item) => Map<String,dynamic>.of(item)).toList();
  Future<void> _edit([int? index]) async {
    final value = await showModalBottomSheet<Map<String,dynamic>>(
      context: context, isScrollControlled: true, useSafeArea: true, showDragHandle: true,
      builder: (_) => _ButtonEditor(initial: index == null ? null : buttons[index], loadFlows: widget.loadFlows));
    if (!mounted || value == null) return;
    setState(() {
      if (index == null) { buttons.add(value); } else { buttons[index] = value; }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final body = _str(_find(widget.source.components, 'BODY')['text']);
    return SafeArea(top: false, child: SizedBox(height: MediaQuery.sizeOf(context).height * .76,
      child: Column(children: [
        Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Row(children: [
          Expanded(child: Text('Action buttons', style: theme.textTheme.titleMedium)),
          IconButton(tooltip: 'Close', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
        ])),
        Expanded(child: ListView(padding: const EdgeInsets.all(16), children: [
          Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(body),
              for (final button in buttons) ...[
                const Divider(height: 20),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(_buttonIcon(_type(button)), size: 16, color: theme.colorScheme.primary),
                  const SizedBox(width: 6),
                  Flexible(child: Text(_str(button['text']), style: TextStyle(color: theme.colorScheme.primary))),
                ]),
              ],
            ])),
          const SizedBox(height: 12),
          for (var i = 0; i < buttons.length; i++)
            ListTile(contentPadding: EdgeInsets.zero, dense: true,
              leading: Icon(_buttonIcon(_type(buttons[i]))),
              title: Text(_str(buttons[i]['text'])),
              subtitle: Text(_buttonLabel(_type(buttons[i]))),
              onTap: () => _edit(i),
              trailing: IconButton(tooltip: 'Remove button', icon: const Icon(Icons.delete_outline),
                onPressed: () => setState(() => buttons.removeAt(i)))),
          if (buttons.length < 10)
            OutlinedButton.icon(onPressed: () => _edit(), icon: const Icon(Icons.add), label: const Text('Add button')),
          Text('Changes need Meta approval. The existing approved template stays unchanged.', style: theme.textTheme.bodySmall),
        ])),
        Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 12), child: SizedBox(width: double.infinity,
          child: FilledButton(onPressed: () => Navigator.pop(context, buttons), child: const Text('Apply to preview')))),
      ]),
    ));
  }
}

IconData _buttonIcon(String type) => switch (type) {
  'URL' => Icons.open_in_new, 'PHONE_NUMBER' => Icons.call_outlined,
  'QUICK_REPLY' => Icons.reply_rounded, 'FLOW' => Icons.dynamic_form_outlined,
  _ => Icons.touch_app_outlined,
};
String _buttonLabel(String type) => switch (type) {
  'URL' => 'Visit website', 'PHONE_NUMBER' => 'Call phone number',
  'QUICK_REPLY' => 'Quick reply', 'FLOW' => 'WhatsApp Flow', _ => type,
};

class _ButtonEditor extends StatefulWidget {
  const _ButtonEditor({required this.initial, required this.loadFlows});
  final Map<String,dynamic>? initial;
  final Future<List<Map<String,dynamic>>> Function() loadFlows;
  @override
  State<_ButtonEditor> createState() => _ButtonEditorState();
}
class _ButtonEditorState extends State<_ButtonEditor> {
  final form = GlobalKey<FormState>();
  late String type = _str(widget.initial?['type']).isEmpty ? 'URL' : _str(widget.initial?['type']);
  late final label = TextEditingController(text: _str(widget.initial?['text']));
  late final url = TextEditingController(text: _str(widget.initial?['url']));
  late final example = TextEditingController(text: _str(widget.initial?['urlExample']));
  late final phone = TextEditingController(text: _str(widget.initial?['phoneNumber']));
  late final screen = TextEditingController(text: _str(widget.initial?['navigateScreen']));
  late int? flowId = number(widget.initial?['whatsAppFlowId']) > 0 ? number(widget.initial?['whatsAppFlowId']) : null;
  late String flowAction = widget.initial?['flowAction'] == 'data_exchange' ? 'data_exchange' : 'navigate';
  Future<List<Map<String,dynamic>>>? flows;
  @override
  void initState() {
    super.initState();
    if (type == 'FLOW') flows = widget.loadFlows();
  }
  @override
  void dispose() {
    for (final controller in [label, url, example, phone, screen]) { controller.dispose(); }
    super.dispose();
  }
  bool _validUrl(String text) {
    final uri = Uri.tryParse(text);
    return uri != null && ['http','https'].contains(uri.scheme) && uri.host.isNotEmpty &&
        uri.userInfo.isEmpty && !RegExp(r'\s').hasMatch(text);
  }
  String? _validateUrl(String? value) {
    final text = (value ?? '').trim();
    final matches = _token.allMatches(text).toList();
    if (matches.isEmpty) return _validUrl(text) && !text.contains('{') && !text.contains('}') ? null : 'Enter a valid website URL';
    if (matches.length != 1 || matches.single.end != text.length ||
        !RegExp(r'^[A-Za-z][A-Za-z0-9_.-]{0,99}$').hasMatch(matches.single.group(1)!) ||
        !_validUrl(text.substring(0, matches.single.start))) return 'Use one named parameter at the end of a valid URL';
    return null;
  }
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(top: false, child: Form(key: form, child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), child: Column(mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.initial == null ? 'Add button' : 'Edit button', style: theme.textTheme.titleMedium),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(value: type, isExpanded: true,
            decoration: const InputDecoration(labelText: 'Button type'),
            items: [for (final option in ['URL','PHONE_NUMBER','QUICK_REPLY','FLOW'])
              DropdownMenuItem(value: option, child: Text(_buttonLabel(option)))],
            onChanged: (value) => setState(() { type = value!; if (type == 'FLOW') flows ??= widget.loadFlows(); })),
          const SizedBox(height: 10),
          TextFormField(controller: label, maxLength: 25, decoration: const InputDecoration(labelText: 'Button label'),
            validator: (value) => (value ?? '').trim().isEmpty ? 'Enter a label' : null),
          if (type == 'URL') ...[
            TextFormField(controller: url, decoration: const InputDecoration(labelText: 'Website URL', hintText: 'https://example.com/{{code}}'),
              keyboardType: TextInputType.url, validator: _validateUrl, onChanged: (_) => setState(() {})),
            if (_token.hasMatch(url.text)) ...[
              const SizedBox(height: 8),
              TextFormField(controller: example, decoration: const InputDecoration(labelText: 'Full review example URL'),
                validator: (value) {
                  final sample = (value ?? '').trim();
                  final match = _token.firstMatch(url.text.trim());
                  final prefix = match == null ? '' : url.text.trim().substring(0, match.start);
                  return _validUrl(sample) && sample.startsWith(prefix) && sample.length > prefix.length &&
                      !sample.contains('{') && !sample.contains('}') ? null : 'Enter a full sample URL matching the prefix';
                }),
            ],
          ],
          if (type == 'PHONE_NUMBER') TextFormField(controller: phone,
            decoration: const InputDecoration(labelText: 'Phone number', hintText: '+919876543210'),
            keyboardType: TextInputType.phone,
            validator: (value) => RegExp(r'^\+[1-9]\d{7,14}$').hasMatch((value ?? '').trim()) ? null : 'Enter number with country code'),
          if (type == 'FLOW') ...[
            FutureBuilder<List<Map<String,dynamic>>>(future: flows, builder: (ctx, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) return const LinearProgressIndicator();
              if (snapshot.hasError) return TextButton(onPressed: () => setState(() => flows = widget.loadFlows()), child: const Text('Retry published flows'));
              final entries = {for (final item in snapshot.data ?? <Map<String,dynamic>>[]) number(item['id']): item};
              return DropdownButtonFormField<int>(isExpanded: true, value: entries.containsKey(flowId) ? flowId : null,
                decoration: const InputDecoration(labelText: 'Published Flow'),
                items: [for (final entry in entries.entries) DropdownMenuItem(value: entry.key, child: Text(_str(entry.value['name']), overflow: TextOverflow.ellipsis))],
                onChanged: (value) => setState(() => flowId = value),
                validator: (value) => value == null ? 'Select a published Flow' : null);
            }),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(value: flowAction, decoration: const InputDecoration(labelText: 'Flow action'),
              items: const [DropdownMenuItem(value: 'navigate', child: Text('Navigate')), DropdownMenuItem(value: 'data_exchange', child: Text('Data exchange'))],
              onChanged: (value) => setState(() => flowAction = value!)),
            if (flowAction == 'navigate') TextFormField(controller: screen, decoration: const InputDecoration(labelText: 'Start screen (optional)')),
          ],
          const SizedBox(height: 16),
          FilledButton(onPressed: () {
            if (form.currentState?.validate() != true) return;
            if (type == 'FLOW' && flowId == null) return;
            Navigator.pop(context, <String,dynamic>{
              'type': type, 'text': label.text.trim(),
              if (type == 'URL') 'url': url.text.trim(),
              if (type == 'URL' && _token.hasMatch(url.text)) 'urlExample': example.text.trim(),
              if (type == 'PHONE_NUMBER') 'phoneNumber': phone.text.trim(),
              if (type == 'FLOW') ...{'whatsAppFlowId': flowId, 'flowAction': flowAction, 'navigateScreen': flowAction == 'navigate' ? screen.text.trim() : ''},
            });
          }, child: const Text('Save button')),
        ])))));
  }
}
