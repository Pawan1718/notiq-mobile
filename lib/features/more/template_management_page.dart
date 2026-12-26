import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_response.dart';
import '../../core/auth/auth_controller.dart';
import '../inbox/approved_template_repository.dart' show positiveId;
import '../inbox/widgets/template_composer_sheet.dart' show openTemplatesOnWeb;
import 'readonly_catalog_repository.dart';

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

class TemplateCatalogPage extends ConsumerStatefulWidget {
  const TemplateCatalogPage({super.key});

  @override
  ConsumerState<TemplateCatalogPage> createState() => _TemplateCatalogPageState();
}

class _TemplateCatalogPageState extends ConsumerState<TemplateCatalogPage> {
  static const _pageSize = 25;
  final _searchController = TextEditingController();
  bool _meta = false;
  String _query = '', _channel = 'All', _status = 'All', _category = 'All';
  int _page = 1;
  int? _providerId;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _changeSource(bool meta) {
    setState(() {
      _meta = meta;
      _searchController.clear();
      _query = '';
      _status = 'All';
      _page = 1;
    });
  }

  void _refresh() {
    if (_meta) {
      ref.invalidate(providerCatalogProvider);
      ref.invalidate(metaCatalogPageProvider);
    } else {
      ref.invalidate(templateCatalogProvider);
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
                trailing: const Icon(Icons.chevron_right_rounded),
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
              _detail('Language', item['language']),
              _detail('Category', item['category']),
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
            onChanged: (id) => setState(() { _providerId = id; _page = 1; }),
          ),
        ),
        Expanded(child: result.when(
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
                  onSelected: (selected) { if (selected && _meta) _changeSource(false); })),
                const SizedBox(width: 8),
                Expanded(child: ChoiceChip(label: const Text('Meta WhatsApp'), selected: _meta,
                  onSelected: (selected) { if (selected && !_meta) _changeSource(true); })),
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
