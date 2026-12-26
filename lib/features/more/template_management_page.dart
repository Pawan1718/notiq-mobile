import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_response.dart';
import '../../core/auth/auth_controller.dart';
import '../inbox/approved_template_repository.dart' show positiveId, approvedTextTemplatesProvider;
import '../inbox/widgets/template_composer_sheet.dart' show openTemplatesOnWeb;
import 'readonly_catalog_repository.dart';
import 'mobile_template_editor.dart';
import 'mobile_meta_template_library.dart';

String templateChannel(Object? value) {
  switch (value.toString().toLowerCase()) {
    case '1':
    case 'inapp':
      return 'In-app';
    case '2':
    case 'email':
      return 'Email';
    case '3':
    case 'sms':
      return 'SMS';
    case '4':
    case 'whatsapp':
      return 'WhatsApp';
    default:
      return 'Unknown';
  }
}

bool isMetaCatalogProvider(Map<String, dynamic> row) =>
    positiveId(row['id']) != null &&
    templateChannel(row['channel']) == 'WhatsApp' &&
    const ['4', 'whatsappcloud'].contains(
      row['providerType'].toString().toLowerCase(),
    );

List<Map<String, dynamic>> filterGeneralTemplates(
  List<Map<String, dynamic>> rows, {
  required String query,
  required String channel,
  required String status,
}) {
  final term = query.trim().toLowerCase();
  return rows.where((row) {
    if (channel != 'All' && templateChannel(row['channel']) != channel) {
      return false;
    }
    if (status != 'All' &&
        (status == 'Active' ? row['isActive'] != true : row['isActive'] != false)) {
      return false;
    }
    return term.isEmpty ||
        ['name', 'code', 'subject', 'body', 'whatsAppTemplateName'].any(
          (key) => (row[key]?.toString() ?? '').toLowerCase().contains(term),
        );
  }).toList();
}

List<Map<String, dynamic>> readMetaComponents(Object? raw) {
  try {
    final value = raw is String ? jsonDecode(raw) : raw;
    if (value is! List) return const [];
    return value.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
  } catch (_) {
    return const [];
  }
}

typedef MetaCatalogQuery = ({
  int providerId, int page, String search, String status, String category
});

class MetaCatalogPage {
  const MetaCatalogPage(this.items, this.totalPages);
  final List<Map<String, dynamic>> items;
  final int totalPages;

  factory MetaCatalogPage.parse(Object? value, int providerId) {
    if (value is! Map || value['items'] is! List || value['totalPages'] is! int) {
      throw const FormatException('Invalid Meta template page');
    }
    final items = (value['items'] as List).map((entry) {
      if (entry is! Map || positiveId(entry['providerSettingId']) != providerId) {
        throw const FormatException('Invalid template provider');
      }
      return Map<String, dynamic>.from(entry);
    }).toList();
    final pages = value['totalPages'] as int;
    if (pages < 0 || (pages == 0 && items.isNotEmpty)) {
      throw const FormatException('Invalid page count');
    }
    return MetaCatalogPage(items, pages);
  }
}

final metaCatalogPageProvider = FutureProvider.autoDispose
    .family<MetaCatalogPage, MetaCatalogQuery>((ref, query) async {
  final api = ref.watch(apiClientProvider);
  final uri = Uri(path: '/api/communication/whatsapp/meta-templates', queryParameters: {
    'providerSettingId': query.providerId.toString(),
    'pageNumber': query.page.toString(),
    'pageSize': '25',
    if (query.search.isNotEmpty) 'search': query.search,
    if (query.status != 'All') 'status': query.status,
    if (query.category != 'All') 'category': query.category,
  });
  final response = await api.get<MetaCatalogPage>(
    uri.toString(), (value) => MetaCatalogPage.parse(value, query.providerId),
  );
  return response.data ?? (throw const FormatException('Missing template page'));
});

// Validate mutation identities before showing a successful operation.
Map<String, dynamic> parseMetaMutationResult(
  Object? value, int providerId, {int? templateId}
) {
  if (value is! Map || positiveId(value['providerSettingId']) != providerId ||
      (templateId != null && positiveId(value['id']) != templateId)) {
    throw const FormatException('Unexpected Meta template response');
  }
  return Map<String, dynamic>.from(value);
}

String metaSyncSummary(Object? value, int providerId) {
  final result = parseMetaMutationResult(value, providerId);
  for (final field in ['createdCount', 'updatedCount', 'removedCount']) {
    final count = result[field];
    if (count is! int || count < 0) {
      throw const FormatException('Invalid Meta sync count');
    }
  }
  return 'Meta sync complete: ${result['createdCount']} created, '
      '${result['updatedCount']} updated, ${result['removedCount']} removed.';
}

bool isStandardMetaTemplate(Map<String, dynamic> row) {
  final category = row['category']?.toString().toUpperCase();
  if (category != 'MARKETING' && category != 'UTILITY') return false;
  final remote = readMetaComponents(row['componentsJson']);
  final semantic = readMetaComponents(row['notiqComponentsJson']);
  final components = [...remote, ...semantic];
  if (components.isEmpty) return false;
  return !components.any((component) =>
      component['type']?.toString().toUpperCase() == 'FLOW' ||
      (component['buttons'] is List &&
          (component['buttons'] as List).whereType<Map>().any(
            (button) => button['type']?.toString().toUpperCase() == 'FLOW',
          )));
}

String metaApprovalGuidance(Object? status) {
  switch (status?.toString().trim().toUpperCase()) {
    case 'APPROVED':
      return 'Approved by Meta. Sending still depends on compatibility and connection readiness.';
    case 'PENDING':
    case 'IN_REVIEW':
      return 'Waiting for Meta review. Refresh the status after review.';
    case 'REJECTED':
      return 'Meta rejected this template. Check its content and policy; edit and resubmit if eligible.';
    case 'PAUSED':
      return 'Meta paused delivery. Review template quality before resuming.';
    case 'DISABLED':
      return 'Meta disabled this template. It cannot be sent.';
    default:
      return 'Check Meta for the latest approval status.';
  }
}

class TemplateCatalogPage extends ConsumerStatefulWidget {
  const TemplateCatalogPage({super.key});

  @override
  ConsumerState<TemplateCatalogPage> createState() => _TemplateCatalogPageState();
}

class _TemplateCatalogPageState extends ConsumerState<TemplateCatalogPage> {
  static const _pageSize = 25;
  final _searchController = TextEditingController();
  bool _meta = false;
  bool _library = false;
  String _query = '', _channel = 'All', _status = 'All', _category = 'All';
  int _page = 1;
  int? _providerId;
  bool _mutationBusy = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _changeSource(bool meta) {
    setState(() {
      _meta = meta;
      _library = false;
      _searchController.clear();
      _query = '';
      _status = 'All';
      _page = 1;
    });
  }

  void _invalidateTemplateViews(int providerId) {
    ref.invalidate(metaCatalogPageProvider);
    ref.invalidate(templateCatalogProvider);
    ref.invalidate(approvedTextTemplatesProvider(providerId));
  }

  Future<void> _openEditor(int providerId, {Map<String, dynamic>? existing}) async {
    if (_mutationBusy || existing != null && !canEditOnMobile(existing)) return;
    final epoch = ref.read(sessionEpochProvider);
    final saved = await Navigator.push<bool>(context, MaterialPageRoute(
      builder: (_) => MobileTemplateEditor(providerId: providerId, existing: existing),
    ));
    if (!mounted || epoch != ref.read(sessionEpochProvider)) return;
    if (saved == true) {
      _invalidateTemplateViews(providerId);
      setState(() => _page = 1);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Template submitted to Meta. Check approval status after refresh.'),
      ));
    }
  }

  void _refresh() {
    if (_meta) {
      ref.invalidate(providerCatalogProvider);
      ref.invalidate(metaCatalogPageProvider);
    } else {
      ref.invalidate(templateCatalogProvider);
    }
  }

  Future<void> _performMetaAction(
    String action, int providerId, {Map<String, dynamic>? template}
  ) async {
    if (_mutationBusy || providerId <= 0 || !_meta) return;
    final id = template == null ? null : positiveId(template['id']);
    if (action != 'sync' &&
        (template == null || id == null ||
            positiveId(template['providerSettingId']) != providerId)) {
      return;
    }
    if (!const ['sync', 'refresh', 'delete'].contains(action)) return;
    if (action == 'delete' && !isStandardMetaTemplate(template!)) return;
    final epoch = ref.read(sessionEpochProvider);
    setState(() => _mutationBusy = true);
    try {
      if (action == 'delete') {
        final selectedTemplate = template!;
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Delete Meta template?'),
            content: Text(
              'Delete "${selectedTemplate['name']}" (${selectedTemplate['language']}) from Meta? '
              'It will no longer be available for sending once deleted.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Delete'),
              ),
            ],
          ),
        );
        if (confirmed != true) return;
      }
      if (!mounted || ref.read(sessionEpochProvider) != epoch) return;

      const path = '/api/communication/whatsapp/meta-templates';
      final api = ref.read(apiClientProvider);
      String message;
      if (action == 'sync') {
        final response = await api.post<String>(
          '$path/sync', {'providerSettingId': providerId},
          (value) => metaSyncSummary(value, providerId),
        );
        message = response.data ??
            (throw const FormatException('Missing Meta sync response'));
      } else if (action == 'refresh') {
        final response = await api.post<Map<String, dynamic>>(
          '$path/$id/refresh', <String, dynamic>{},
          (value) => parseMetaMutationResult(value, providerId, templateId: id),
        );
        if (response.data == null) {
          throw const FormatException('Missing refreshed template');
        }
        message = 'Template status refreshed from Meta.';
      } else {
        final response = await api.mutate<bool>(
          '$path/$id', 'DELETE', (value) => value == true,
        );
        if (response.data != true) {
          throw const FormatException('Deletion was not confirmed');
        }
        message = 'Meta template deleted.';
      }

      if (!mounted || ref.read(sessionEpochProvider) != epoch) return;
      ref.invalidate(metaCatalogPageProvider);
      ref.invalidate(templateCatalogProvider);
      ref.invalidate(approvedTextTemplatesProvider(providerId));
      if (action == 'delete') setState(() => _page = 1);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    } catch (error) {
      if (!mounted || ref.read(sessionEpochProvider) != epoch) return;
      // A timeout is not proof that a mutation did not commit server-side.
      // Refresh the catalog rather than automatically retrying a write.
      ref.invalidate(metaCatalogPageProvider);
      ref.invalidate(templateCatalogProvider);
      ref.invalidate(approvedTextTemplatesProvider(providerId));
      final message = error is ApiFailure
          ? error.message
          : 'Could not confirm the Meta operation. Check the refreshed list.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _mutationBusy = false);
    }
  }

  Widget _filter(String value, List<String> options, String label,
      ValueChanged<String> onChanged) => DropdownButton<String>(
    value: value,
    isExpanded: true,
    hint: Text(label),
    items: options.map((option) => DropdownMenuItem(
      value: option,
      child: Text(option == 'All' ? 'All $label' : option, overflow: TextOverflow.ellipsis),
    )).toList(),
    onChanged: (next) {
      if (next != null) setState(() { onChanged(next); _page = 1; });
    },
  );

  Widget _error(Object error, VoidCallback retry) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(error is ApiFailure && (error.statusCode == 403 || error.statusCode == 401)
            ? 'You do not have access to these templates.'
            : 'Unable to load templates. Please try again.',
            textAlign: TextAlign.center),
        TextButton(onPressed: retry, child: const Text('Retry')),
      ]),
    ),
  );

  Widget _rows(List<Map<String, dynamic>> rows, int page, int pages, bool meta) {
    if (rows.isEmpty) {
      return Center(child: Text(_query.isEmpty && _status == 'All'
          ? 'No templates available' : 'No matching templates'));
    }
    return Column(children: [
      Expanded(
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          itemCount: rows.length,
          itemBuilder: (context, index) {
            final item = rows[index];
            final status = meta ? (item['status'] ?? 'Unknown').toString()
                : item['isActive'] == true ? 'Active' : item['isActive'] == false ? 'Inactive' : 'Unknown';
            final detail = meta
                ? [item['language'], item['category'], status].where((v) => v != null).join(' · ')
                : '${templateChannel(item['channel'])} · $status';
            return Card(
              child: ListTile(
                leading: const Icon(Icons.article_outlined),
                title: Text((item['name'] ?? 'Template').toString(),
                    maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: Text(detail),
                trailing: meta
                    ? PopupMenuButton<String>(
                        enabled: !_mutationBusy &&
                            positiveId(item['id']) != null &&
                            positiveId(item['providerSettingId']) != null,
                        tooltip: 'Template actions',
                        onSelected: (action) {
                          final providerId = positiveId(item['providerSettingId']);
                          if (providerId != null) {
                            if (action == 'edit') {
                              _openEditor(providerId, existing: item);
                            } else {
                              _performMetaAction(action, providerId, template: item);
                            }
                          }
                        },
                        itemBuilder: (_) => [
                          const PopupMenuItem(value: 'refresh', child: Text('Refresh status')),
                          if (canEditOnMobile(item))
                            const PopupMenuItem(value: 'edit', child: Text('Edit template')),
                          if (isStandardMetaTemplate(item))
                            const PopupMenuItem(value: 'delete', child: Text('Delete template')),
                        ],
                      )
                    : const Icon(Icons.chevron_right_rounded),
                onTap: () => _preview(item, meta),
              ),
            );
          },
        ),
      ),
      if (pages > 1) Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          IconButton(tooltip: 'Previous page', onPressed: page > 1
              ? () => setState(() => _page = page - 1) : null,
              icon: const Icon(Icons.chevron_left)),
          Text('Page $page of $pages'),
          IconButton(tooltip: 'Next page', onPressed: page < pages
              ? () => setState(() => _page = page + 1) : null,
              icon: const Icon(Icons.chevron_right)),
        ]),
      ),
    ]);
  }

  void _preview(Map<String, dynamic> item, bool meta) {
    final components = readMetaComponents(item['componentsJson']);
    final blocks = components.isEmpty ? readMetaComponents(item['notiqComponentsJson']) : components;
    showModalBottomSheet<void>(
      context: context, isScrollControlled: true, showDragHandle: true,
      builder: (context) => SafeArea(
        top: false,
        child: FractionallySizedBox(
          heightFactor: .72,
          child: ListView(padding: const EdgeInsets.all(20), children: [
            Text((item['name'] ?? 'Template').toString(),
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            if (meta) ...[
              _detail('Approval', item['status']),
              _detail('What this means', metaApprovalGuidance(item['status'])),
              _detail('Language', item['language']),
              _detail('Category', item['category']),
              _detail('Last synced', item['lastSyncedAtUtc']),
              if (item['status']?.toString().toUpperCase() == 'REJECTED')
                _detail('Rejection details', 'The existing API does not expose a rejection reason. Open Meta WhatsApp Manager for the exact reason.'),
              if (item['isSendCompatible'] == false)
                _detail('Send compatibility', item['sendCompatibilityMessage'] ?? 'Requires setup'),
              if (blocks.isEmpty) const Text('Preview unavailable'),
              for (final component in blocks) ...[
                _detail((component['type'] ?? 'Component').toString(),
                    component['text'] ?? component['format']),
                if (component['buttons'] is List)
                  for (final button in (component['buttons'] as List).whereType<Map>())
                    _detail('Button', button['text'] ?? button['type']),
              ],
            ] else ...[
              _detail('Channel', templateChannel(item['channel'])),
              _detail('Status', item['isActive'] == true ? 'Active' : item['isActive'] == false ? 'Inactive' : 'Unknown'),
              _detail('Code', item['code']),
              _detail('Subject', item['subject']),
              _detail('Message', item['body']),
              if (item['hasAttachment'] == true) _detail('Attachment', item['attachmentName']),
              _detail('WhatsApp template', item['whatsAppTemplateName']),
            ],
          ]),
        ),
      ),
    );
  }

  Widget _detail(String title, Object? value) {
    if (value == null || value.toString().trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: Theme.of(context).textTheme.labelMedium),
        SelectableText(value.toString()),
      ]),
    );
  }

  Widget _generalList() => ref.watch(templateCatalogProvider).when(
    loading: () => const Center(child: CircularProgressIndicator()),
    error: (error, _) => _error(error, () => ref.invalidate(templateCatalogProvider)),
    data: (rows) {
      final visible = filterGeneralTemplates(rows, query: _query, channel: _channel, status: _status);
      final pages = (visible.length / _pageSize).ceil();
      final page = pages == 0 ? 1 : _page.clamp(1, pages).toInt();
      return _rows(visible.skip((page - 1) * _pageSize).take(_pageSize).toList(), page, pages, false);
    },
  );

  Widget _metaList() => ref.watch(providerCatalogProvider).when(
    loading: () => const Center(child: CircularProgressIndicator()),
    error: (error, _) => _error(error, () => ref.invalidate(providerCatalogProvider)),
    data: (rows) {
      final providers = rows.where(isMetaCatalogProvider).toList();
      if (providers.isEmpty) return const Center(child: Text('No WhatsApp Cloud providers found.'));
      final ids = providers.map((row) => positiveId(row['id'])!).toSet();
      final selected = ids.contains(_providerId) ? _providerId! : ids.first;
      final query = (providerId: selected, page: _page, search: _query, status: _status, category: _category);
      final result = ref.watch(metaCatalogPageProvider(query));
      return Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: DropdownButton<int>(
            isExpanded: true,
            value: selected,
            items: ids.map((id) => DropdownMenuItem(
              value: id,
              child: Text((providers.firstWhere((row) => positiveId(row['id']) == id)['displayName'] ?? 'WhatsApp $id').toString(),
                  overflow: TextOverflow.ellipsis),
            )).toList(),
            onChanged: _mutationBusy ? null : (id) => setState(() { _providerId = id; _page = 1; }),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _mutationBusy
                  ? null : () => _performMetaAction('sync', selected),
              icon: const Icon(Icons.sync),
              label: const Text('Sync from Meta'),
            ),
          ),
        ),
        if (_mutationBusy) const LinearProgressIndicator(),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(children: [
            Expanded(child: OutlinedButton.icon(
              onPressed: _mutationBusy ? null : () => setState(() => _library = !_library),
              icon: const Icon(Icons.library_books_outlined),
              label: Text(_library ? 'My Templates' : 'Meta Template Library'),
            )),
            const SizedBox(width: 8),
            if (!_library) FilledButton.icon(
              onPressed: _mutationBusy ? null : () => _openEditor(selected),
              icon: const Icon(Icons.add), label: const Text('Create')),
          ])),
        Expanded(child: _library
          ? MobileMetaTemplateLibrary(key: ValueKey(selected), providerId: selected,
              onAdded: () => _invalidateTemplateViews(selected))
          : result.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => _error(error, () => ref.invalidate(metaCatalogPageProvider(query))),
          data: (page) => page.items.isEmpty && _page > 1
              ? Center(child: TextButton(onPressed: () => setState(() => _page = 1), child: const Text('Return to first page')))
              : _rows(page.items, _page, page.totalPages, true),
        )),
      ]);
    },
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Templates'), actions: [
        IconButton(tooltip: 'Manage on Web', onPressed: openTemplatesOnWeb, icon: const Icon(Icons.open_in_new)),
        IconButton(tooltip: 'Refresh templates', onPressed: _refresh, icon: const Icon(Icons.refresh)),
      ]),
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Column(children: [
              Row(children: [
                Expanded(child: ChoiceChip(label: const Text('General'), selected: !_meta,
                  onSelected: (selected) { if (!_mutationBusy && selected && _meta) _changeSource(false); })),
                const SizedBox(width: 8),
                Expanded(child: ChoiceChip(label: const Text('Meta WhatsApp'), selected: _meta,
                  onSelected: (selected) { if (!_mutationBusy && selected && !_meta) _changeSource(true); })),
              ]),
              const SizedBox(height: 8),
              TextField(
                controller: _searchController,
                decoration: InputDecoration(
                  labelText: 'Search templates',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: IconButton(tooltip: 'Search', icon: const Icon(Icons.arrow_forward),
                    onPressed: () => setState(() { _query = _searchController.text.trim(); _page = 1; })),
                  border: const OutlineInputBorder(),
                ),
                textInputAction: TextInputAction.search,
                onSubmitted: (value) => setState(() { _query = value.trim(); _page = 1; }),
                onChanged: (value) {
                  if (!_meta || value.isEmpty) setState(() { _query = value.trim(); _page = 1; });
                },
              ),
              Row(children: [
                Expanded(child: _meta
                  ? _filter(_category, const ['All', 'MARKETING', 'UTILITY', 'AUTHENTICATION'], 'categories', (v) => _category = v)
                  : _filter(_channel, const ['All', 'WhatsApp', 'SMS', 'Email', 'In-app'], 'channels', (v) => _channel = v)),
                const SizedBox(width: 12),
                Expanded(child: _filter(_status, _meta
                  ? const ['All', 'APPROVED', 'PENDING', 'REJECTED', 'PAUSED', 'DISABLED']
                  : const ['All', 'Active', 'Inactive'], 'statuses', (v) => _status = v)),
              ]),
            ]),
          ),
          Expanded(child: _meta ? _metaList() : _generalList()),
        ]),
      ),
    );
  }
}
