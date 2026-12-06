import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/api/api_client.dart';
import '../../core/auth/auth_controller.dart';
import '../contacts/contact_models.dart';
import 'inbox_models.dart';

const _metaPath = '/api/communication/whatsapp/meta-templates';

int? positiveId(Object? value) {
  final id = int.tryParse('$value');
  return id != null && id > 0 ? id : null;
}

String normalizedWhatsAppAddress(String value) => value.replaceAll(RegExp(r'[ +()\-]'), '');
bool validWhatsAppAddress(String value) =>
    RegExp(r'^[1-9][0-9]{6,14}$').hasMatch(normalizedWhatsAppAddress(value));

bool readyCloudProvider(Map<String, dynamic> value) =>
    positiveId(value['id']) != null &&
    InboxChannel.parse(value['channel']) == InboxChannel.whatsapp &&
    const ['4', 'whatsappcloud'].contains(value['providerType'].toString().toLowerCase()) &&
    value['isEnabled'] == true && value['isConfigured'] == true;

bool hasTemplateVariables(String value) => value.contains('{{') || value.contains('}}');

class ApprovedTextTemplate {
  const ApprovedTextTemplate({required this.id, required this.name,
    required this.language, required this.body, required this.category,
    required this.header, required this.footer});
  final int id;
  final String name, language, body, category, header, footer;

  // Fail closed for unsupported components, variables, dynamic buttons,
  // authentication, flows and media headers. Web handles those variants.
  static ApprovedTextTemplate? parse(Map<String, dynamic> raw, int providerId,
      {DateTime? now}) {
    final id = positiveId(raw['id']);
    final synced = DateTime.tryParse('${raw['lastSyncedAtUtc']}');
    final time = (now ?? DateTime.now()).toUtc();
    final category = raw['category']?.toString().toUpperCase() ?? '';
    if (id == null || positiveId(raw['providerSettingId']) != providerId ||
        raw['status']?.toString().toUpperCase() != 'APPROVED' ||
        raw['isSendCompatible'] != true || synced == null ||
        time.difference(synced.toUtc()) > const Duration(hours: 24) ||
        synced.toUtc().difference(time) > const Duration(minutes: 5) ||
        !const ['UTILITY', 'MARKETING'].contains(category)) return null;
    try {
      final bodies = <String>[];
      var header = '', footer = '';
      final remote = jsonDecode(raw['componentsJson'] as String);
      final local = jsonDecode((raw['notiqComponentsJson'] ?? '[]') as String);
      if (remote is! List || local is! List || remote.isEmpty) return null;
      for (final components in [remote, local]) {
        for (final item in components) {
          if (item is! Map) return null;
          final type = item['type']?.toString().toUpperCase();
          final text = item['text']?.toString() ?? '';
          if (hasTemplateVariables(text)) return null;
          switch (type) {
            case 'BODY':
              if (identical(components, remote)) bodies.add(text);
              break;
            case 'HEADER':
              if (item['format']?.toString().toUpperCase() != 'TEXT') return null;
              if (identical(components, remote)) header = text;
              break;
            case 'FOOTER':
              if (identical(components, remote)) footer = text;
              break;
            default:
              return null;
          }
        }
      }
      if (bodies.length != 1 || bodies.single.trim().isEmpty) return null;
      return ApprovedTextTemplate(id: id, name: raw['name']?.toString() ?? '',
        language: raw['language']?.toString() ?? '', category: category,
        body: bodies.single, header: header, footer: footer);
    } catch (_) { return null; }
  }
}

final approvedTemplateRepositoryProvider = Provider<ApprovedTemplateRepository>(
  (ref) => ApprovedTemplateRepository(ref.watch(apiClientProvider)),
);

class ApprovedTemplateRepository {
  const ApprovedTemplateRepository(this.api);
  final ApiClient api;

  Future<List<ApprovedTextTemplate>> templates(int providerId) async {
    final rows = <ApprovedTextTemplate>[];
    final seen = <int>{};
    for (var page = 1; page <= 100; page++) {
      final result = await api.get<Map<String, dynamic>>(
        '$_metaPath?providerSettingId=$providerId&status=APPROVED&pageNumber=$page&pageSize=50',
        (raw) => Map<String, dynamic>.from(raw as Map),
      );
      final data = result.data;
      if (data == null || data['items'] is! List || data['totalPages'] is! num) {
        throw const FormatException('Template list missing');
      }
      final items = data['items'] as List;
      for (final raw in items) {
        if (raw is! Map) continue;
        final item = ApprovedTextTemplate.parse(Map<String, dynamic>.from(raw), providerId);
        if (item != null && seen.add(item.id)) rows.add(item);
      }
      if (page >= (data['totalPages'] as num)) return rows;
      if (items.isEmpty) throw const FormatException('Incomplete template list');
    }
    throw const FormatException('Template list too large for mobile');
  }

  Future<int> prepare(ApprovedTextTemplate template) async {
    final result = await api.mutate<Map<String, dynamic>>(
      '$_metaPath/${template.id}/prepare-send', 'POST',
      (raw) => Map<String, dynamic>.from(raw as Map),
    );
    final data = result.data;
    final bridgeId = positiveId(data?['communicationTemplateId']);
    final body = data?['body']?.toString() ?? '';
    if (data == null || bridgeId == null || positiveId(data['metaTemplateId']) != template.id ||
        data['requiresHeaderMedia'] != false || !const ['', 'TEXT'].contains(
          data['headerFormat']?.toString().toUpperCase() ?? '') ||
        body.trim() != template.body.trim() || hasTemplateVariables(body)) {
      throw StateError('Template changed or needs unsupported inputs');
    }
    return bridgeId;
  }

  Future<int> queue({required int providerId, required int templateId,
      required ApprovedTextTemplate template, required ContactDetail contact}) async {
    if (!contact.active || !contact.whatsappAllowed ||
        !validWhatsAppAddress(contact.whatsapp)) throw StateError('Recipient not eligible');
    final result = await api.post<Map<String, dynamic>>('/api/communication/queue', {
      'channel': InboxChannel.whatsapp, 'providerSettingId': providerId,
      'templateId': templateId, 'recipientName': contact.name,
      'recipientAddress': contact.whatsapp.trim(), 'subject': '', 'body': template.body,
      'hasAttachment': false, 'entityName': 'Contact', 'entityId': contact.id,
      'tokens': <String, String>{},
    }, (raw) => Map<String, dynamic>.from(raw as Map));
    final id = positiveId(result.data?['id']);
    if (id == null) throw const FormatException('Queue response not confirmed');
    return id;
  }

  Future<List<Map<String, dynamic>>> recentLogs(int contactId, DateTime since) async {
    final query = Uri(queryParameters: {
      'entityName': 'Contact', 'entityId': '$contactId', 'channel': '4',
      'fromUtc': since.subtract(const Duration(minutes: 2)).toIso8601String(),
      'pageNumber': '1', 'pageSize': '20', 'queueOnly': 'false',
    }).query;
    final result = await api.get<Map<String, dynamic>>('/api/communication/logs?$query',
      (raw) => Map<String, dynamic>.from(raw as Map));
    final items = result.data?['items'];
    if (items is! List) throw const FormatException('Logs unavailable');
    return items.map((item) => Map<String, dynamic>.from(item as Map)).toList();
  }
}

final approvedTextTemplatesProvider = FutureProvider.autoDispose.family<List<ApprovedTextTemplate>, int>(
  (ref, providerId) => ref.watch(approvedTemplateRepositoryProvider).templates(providerId),
);
