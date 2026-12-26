import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/api/api_config.dart';
import '../approved_template_repository.dart';
import '../inbox_media.dart';
import '../inbox_repository.dart';

class TemplateSendInput {
  const TemplateSendInput({
    required this.tokens,
    this.headerMediaUrl,
  });

  final Map<String, String> tokens;
  final String? headerMediaUrl;
}

Future<bool> openTemplatesOnWeb() async {
  try {
    return await launchUrl(
      Uri.parse(ApiConfig.baseUrl).resolve('/templates'),
      mode: LaunchMode.externalApplication,
    );
  } catch (_) {
    return false;
  }
}

class TemplateComposerSheet extends ConsumerStatefulWidget {
  const TemplateComposerSheet({
    super.key,
    required this.template,
    required this.recipientLabel,
  });

  final ApprovedTextTemplate template;
  final String recipientLabel;

  @override
  ConsumerState<TemplateComposerSheet> createState() =>
      _TemplateComposerSheetState();
}

class _TemplateComposerSheetState extends ConsumerState<TemplateComposerSheet> {
  final _formKey = GlobalKey<FormState>();
  late final Map<String, TextEditingController> _headerControllers;
  late final Map<String, TextEditingController> _bodyControllers;
  late final Map<String, TextEditingController> _urlControllers;
  final _mediaController = TextEditingController();
  bool _uploading = false;
  String? _uploadError;

  @override
  void initState() {
    super.initState();
    _headerControllers = {
      for (final key in widget.template.headerPlaceholders)
        key: TextEditingController()..addListener(() => setState(() {})),
    };
    _bodyControllers = {
      for (final key in widget.template.bodyPlaceholders)
        key: TextEditingController()..addListener(() => setState(() {})),
    };
    _urlControllers = {
      for (final b in widget.template.buttons)
        for (final key in b.urlPlaceholders)
          key: TextEditingController()..addListener(() => setState(() {})),
    };
    _mediaController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    for (final c in _headerControllers.values) {
      c.dispose();
    }
    for (final c in _bodyControllers.values) {
      c.dispose();
    }
    for (final c in _urlControllers.values) {
      c.dispose();
    }
    _mediaController.dispose();
    super.dispose();
  }

  Map<String, String> get _tokens => {
        for (final e in _headerControllers.entries)
          'header_${e.key}': e.value.text.trim(),
        for (final e in _bodyControllers.entries) e.key: e.value.text.trim(),
        for (final e in _urlControllers.entries)
          'url_${e.key}': e.value.text.trim(),
      };

  Future<void> _pickAndUploadMedia() async {
    if (_uploading) return;
    setState(() => _uploadError = null);
    final fmt = widget.template.headerFormat;
    final allowed = switch (fmt) {
      'IMAGE' => ['jpg', 'jpeg', 'png'],
      'VIDEO' => ['mp4'],
      _ => ['pdf', 'docx'],
    };
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: allowed,
        withData: false,
        withReadStream: true,
      );
      final file = picked?.files.singleOrNull;
      if (file == null) return;
      final validation = InboxMediaRules.validateFile(file.name, file.size);
      if (validation != null) {
        if (mounted) setState(() => _uploadError = validation);
        return;
      }
      final stream = file.readStream;
      if (stream == null) {
        if (mounted) setState(() => _uploadError = 'Unable to read selected file.');
        return;
      }
      setState(() => _uploading = true);
      final uploaded = await ref.read(inboxRepositoryProvider).uploadAttachmentStream(
            file.name,
            file.size,
            InboxMediaRules.checkedStream(stream, file.size),
          );
      if (!mounted) return;
      _mediaController.text = uploaded.url;
    } catch (_) {
      if (mounted) setState(() => _uploadError = 'Media upload failed. Try again.');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.template;
    final theme = Theme.of(context);
    final headerValues = {
      for (final e in _headerControllers.entries) e.key: e.value.text.trim(),
    };
    final bodyValues = {
      for (final e in _bodyControllers.entries) e.key: e.value.text.trim(),
    };
    final previewHeader =
        t.header.isEmpty ? '' : resolveTemplateText(t.header, headerValues);
    final previewBody = resolveTemplateText(t.body, bodyValues);

    return AlertDialog(
      title: Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      content: SizedBox(
        width: 340,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'To: ${widget.recipientLabel} · ${t.category} (${t.language})',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                if (!t.isSupportedOnMobile) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.errorContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          t.unsupportedReason ??
                              'This template type must be sent from Notiq Web.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onErrorContainer,
                          ),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: openTemplatesOnWeb,
                          icon: const Icon(Icons.open_in_new_rounded, size: 16),
                          label: const Text('Manage on Web'),
                        ),
                      ],
                    ),
                  ),
                ] else ...[
                  if (t.requiresHeaderMedia) ...[
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _uploading ? null : _pickAndUploadMedia,
                            icon: _uploading
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Icon(Icons.upload_file_rounded, size: 18),
                            label: Text(_uploading
                                ? 'Uploading...'
                                : 'Upload ${t.headerFormat.toLowerCase()}'),
                          ),
                        ),
                      ],
                    ),
                    if (_uploadError != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          _uploadError!,
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: theme.colorScheme.error),
                        ),
                      ),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: _mediaController,
                      decoration: InputDecoration(
                        labelText: '${t.headerFormat} Header URL *',
                        hintText: 'https://...',
                        border: const OutlineInputBorder(),
                      ),
                      validator: (v) {
                        final val = v?.trim() ?? '';
                        if (val.isEmpty) {
                          return 'Header ${t.headerFormat.toLowerCase()} is required';
                        }
                        if (InboxMediaRules.safeUri(val) == null) {
                          return 'Enter a valid https:// URL';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 10),
                  ],
                  for (final key in t.headerPlaceholders) ...[
                    TextFormField(
                      controller: _headerControllers[key],
                      decoration: InputDecoration(
                        labelText: 'Header Variable {{$key}} *',
                        border: const OutlineInputBorder(),
                      ),
                      validator: (v) =>
                          (v?.trim() ?? '').isEmpty ? 'Required' : null,
                    ),
                    const SizedBox(height: 10),
                  ],
                  for (final key in t.bodyPlaceholders) ...[
                    TextFormField(
                      controller: _bodyControllers[key],
                      decoration: InputDecoration(
                        labelText: 'Body Variable {{$key}} *',
                        border: const OutlineInputBorder(),
                      ),
                      validator: (v) =>
                          (v?.trim() ?? '').isEmpty ? 'Required' : null,
                    ),
                    const SizedBox(height: 10),
                  ],
                  for (final key in _urlControllers.keys) ...[
                    TextFormField(
                      controller: _urlControllers[key],
                      decoration: InputDecoration(
                        labelText: 'Button URL Variable {{$key}} *',
                        border: const OutlineInputBorder(),
                      ),
                      validator: (v) =>
                          (v?.trim() ?? '').isEmpty ? 'Required' : null,
                    ),
                    const SizedBox(height: 10),
                  ],
                  Text('Live Preview', style: theme.textTheme.labelMedium),
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (t.requiresHeaderMedia)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(
                              '[${t.headerFormat} Header]',
                              style: theme.textTheme.labelSmall,
                            ),
                          ),
                        if (previewHeader.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(
                              previewHeader,
                              style: theme.textTheme.titleSmall,
                            ),
                          ),
                        Text(previewBody, style: theme.textTheme.bodyMedium),
                        if (t.footer.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              t.footer,
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                        if (t.buttons.isNotEmpty) ...[
                          const Divider(height: 16),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final b in t.buttons)
                                Chip(
                                  label: Text(b.text,
                                      style: theme.textTheme.labelSmall),
                                  visualDensity: VisualDensity.compact,
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _uploading ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        if (t.isSupportedOnMobile)
          FilledButton(
            onPressed: _uploading
                ? null
                : () {
                    if (_formKey.currentState?.validate() ?? false) {
                      Navigator.pop(
                        context,
                        TemplateSendInput(
                          tokens: _tokens,
                          headerMediaUrl: t.requiresHeaderMedia
                              ? _mediaController.text.trim()
                              : null,
                        ),
                      );
                    }
                  },
            child: const Text('Queue message'),
          ),
      ],
    );
  }
}
