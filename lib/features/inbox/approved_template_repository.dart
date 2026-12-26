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

List<String> extractTemplatePlaceholders(String text) {
  final matches = RegExp(r'\{\{(\d+)\}\}').allMatches(text);
  final seen = <String>{};
  final result = <String>[];
  for (final m in matches) {
    final key = m.group(1)!;
    if (seen.add(key)) result.add(key);
  }
  return result;
}

String resolveTemplateText(String text, Map<String, String> values) {
  return text.replaceAllMapped(RegExp(r'\{\{(\d+)\}\}'), (m) {
    final key = m.group(1)!;
    final val = values[key]?.trim() ?? '';
    return val.isEmpty ? '{{$key}}' : val;
  });
}

class TemplateButtonInfo {
  const TemplateButtonInfo({
    required this.type,
    required this.text,
    this.url,
    this.phoneNumber,
    this.urlPlaceholders = const [],
  });

  final String type; // QUICK_REPLY, URL, PHONE_NUMBER, FLOW, etc.
  final String text;
  final String? url;
  final String? phoneNumber;
  final List<String> urlPlaceholders;
}

class ApprovedTextTemplate {
  const ApprovedTextTemplate({
    required this.id,
    required this.name,
    required this.language,
    required this.body,
    required this.category,
    required this.header,
    required this.footer,
    this.headerFormat = 'NONE',
    this.headerPlaceholders = const [],
    this.bodyPlaceholders = const [],
    this.buttons = const [],
    this.isSupportedOnMobile = true,
    this.unsupportedReason,
  });

  final int id;
  final String name, language, body, category, header, footer;
  final String headerFormat; // NONE, TEXT, IMAGE, VIDEO, DOCUMENT
  final List<String> headerPlaceholders;
  final List<String> bodyPlaceholders;
  final List<TemplateButtonInfo> buttons;
  final bool isSupportedOnMobile;
  final String? unsupportedReason;

  bool get requiresHeaderMedia =>
      const ['IMAGE', 'VIDEO', 'DOCUMENT'].contains(headerFormat);

  List<String> get allPlaceholders {
    final seen = <String>{};
    final all = <String>[];
    for (final k in headerPlaceholders) {
      if (seen.add(k)) all.add(k);
    }
    for (final k in bodyPlaceholders) {
      if (seen.add(k)) all.add(k);
    }
    for (final b in buttons) {
      for (final k in b.urlPlaceholders) {
        if (seen.add(k)) all.add(k);
      }
    }
    return all;
  }

  // Fail closed for unapproved, stale (>24h), or out-of-scope (AUTHENTICATION / FLOW) templates.
  static ApprovedTextTemplate? parse(Map<String, dynamic> raw, int providerId,
      {DateTime? now}) {
    final id = positiveId(raw['id']);
    final synced = DateTime.tryParse('${raw['lastSyncedAtUtc']}');
    final time = (now ?? DateTime.now()).toUtc();
    final category = raw['category']?.toString().toUpperCase() ?? '';
    if (id == null ||
        positiveId(raw['providerSettingId']) != providerId ||
        raw['status']?.toString().toUpperCase() != 'APPROVED' ||
        raw['isSendCompatible'] != true ||
        synced == null ||
        time.difference(synced.toUtc()) > const Duration(hours: 24) ||
        synced.toUtc().difference(time) > const Duration(minutes: 5)) {
      return null;
    }

    if (category == 'AUTHENTICATION') {
      return ApprovedTextTemplate(
        id: id,
        name: raw['name']?.toString() ?? '',
        language: raw['language']?.toString() ?? '',
        category: category,
        body: 'Authentication template (one-time passcode)',
        header: '',
        footer: '',
        isSupportedOnMobile: false,
        unsupportedReason: 'Authentication templates must be sent from Notiq Web.',
      );
    }

    if (!const ['UTILITY', 'MARKETING'].contains(category)) return null;

    try {
      final bodies = <String>[];
      var header = '', footer = '', headerFormat = 'NONE';
      final buttons = <TemplateButtonInfo>[];
      var hasFlowButton = false;

      final remote = jsonDecode(raw['componentsJson'] as String);
      if (remote is! List || remote.isEmpty) return null;

      for (final item in remote) {
        if (item is! Map) return null;
        final type = item['type']?.toString().toUpperCase();
        final text = item['text']?.toString() ?? '';
        switch (type) {
          case 'BODY':
            bodies.add(text);
            break;
          case 'HEADER':
            final fmt = item['format']?.toString().toUpperCase() ?? 'TEXT';
            if (!const ['TEXT', 'IMAGE', 'VIDEO', 'DOCUMENT'].contains(fmt)) {
              return null;
            }
            headerFormat = fmt;
            if (fmt == 'TEXT') header = text;
            break;
          case 'FOOTER':
            footer = text;
            break;
          case 'BUTTONS':
            final rawButtons = item['buttons'];
            if (rawButtons is List) {
              for (final b in rawButtons) {
                if (b is! Map) continue;
                final bType = b['type']?.toString().toUpperCase() ?? '';
                if (bType == 'FLOW') hasFlowButton = true;
                final bUrl = b['url']?.toString();
                buttons.add(TemplateButtonInfo(
                  type: bType,
                  text: b['text']?.toString() ?? '',
                  url: bUrl,
                  phoneNumber: b['phone_number']?.toString(),
                  urlPlaceholders:
                      bUrl != null ? extractTemplatePlaceholders(bUrl) : const [],
                ));
              }
            }
            break;
          default:
            return null;
        }
      }

      if (bodies.length != 1 || bodies.single.trim().isEmpty) return null;
      final body = bodies.single;

      if (hasFlowButton) {
        return ApprovedTextTemplate(
          id: id,
          name: raw['name']?.toString() ?? '',
          language: raw['language']?.toString() ?? '',
          category: category,
          body: body,
          header: header,
          footer: footer,
          headerFormat: headerFormat,
          buttons: buttons,
          isSupportedOnMobile: false,
          unsupportedReason: 'WhatsApp Flow templates must be sent from Notiq Web.',
        );
      }

      return ApprovedTextTemplate(
        id: id,
        name: raw['name']?.toString() ?? '',
        language: raw['language']?.toString() ?? '',
        category: category,
        body: body,
        header: header,
        footer: footer,
        headerFormat: headerFormat,
        headerPlaceholders: extractTemplatePlaceholders(header),
        bodyPlaceholders: extractTemplatePlaceholders(body),
        buttons: buttons,
        isSupportedOnMobile: true,
      );
    } catch (_) {
      return null;
    }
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
    if (!template.isSupportedOnMobile) {
      throw StateError(template.unsupportedReason ?? 'Template not supported on mobile');
    }
    final result = await api.mutate<Map<String, dynamic>>(
      '$_metaPath/${template.id}/prepare-send', 'POST',
      (raw) => Map<String, dynamic>.from(raw as Map),
    );
    final data = result.data;
    final bridgeId = positiveId(data?['communicationTemplateId']);
    final body = data?['body']?.toString() ?? '';
    final serverHeaderFmt = data?['headerFormat']?.toString().toUpperCase() ?? 'NONE';
    final expectedFmt = template.headerFormat == 'NONE' ? '' : template.headerFormat;
    if (data == null ||
        bridgeId == null ||
        positiveId(data['metaTemplateId']) != template.id ||
        body.trim() != template.body.trim() ||
        (serverHeaderFmt != expectedFmt &&
            !(serverHeaderFmt == 'NONE' && expectedFmt.isEmpty) &&
            !(serverHeaderFmt.isEmpty && expectedFmt.isEmpty))) {
      throw StateError('Template changed on server. Refresh and try again.');
    }
    return bridgeId;
  }

  Future<int> queue({
    required int providerId,
    required int templateId,
    required ApprovedTextTemplate template,
    required ContactDetail contact,
    Map<String, String> tokens = const {},
    String? headerMediaUrl,
  }) async {
    if (!template.isSupportedOnMobile) {
      throw StateError(template.unsupportedReason ?? 'Template not supported on mobile');
    }
    if (!contact.active ||
        !contact.whatsappAllowed ||
        !validWhatsAppAddress(contact.whatsapp)) {
      throw StateError('Recipient not eligible');
    }
    for (final key in template.headerPlaceholders) {
      if ((tokens['header_$key']?.trim() ?? tokens[key]?.trim() ?? '').isEmpty) {
        throw StateError('Missing required header variable {{$key}}');
      }
    }
    for (final key in template.bodyPlaceholders) {
      if ((tokens[key]?.trim() ?? '').isEmpty) {
        throw StateError('Missing required body variable {{$key}}');
      }
    }
    for (final b in template.buttons) {
      for (final key in b.urlPlaceholders) {
        if ((tokens['url_$key']?.trim() ?? tokens[key]?.trim() ?? '').isEmpty) {
          throw StateError('Missing required button URL variable {{$key}}');
        }
      }
    }
    if (template.requiresHeaderMedia && (headerMediaUrl?.trim() ?? '').isEmpty) {
      throw StateError('Header ${template.headerFormat.toLowerCase()} is required');
    }
    final resolvedBody = resolveTemplateText(template.body, tokens);
    final result = await api.post<Map<String, dynamic>>('/api/communication/queue', {
      'channel': InboxChannel.whatsapp,
      'providerSettingId': providerId,
      'templateId': templateId,
      'recipientName': contact.name,
      'recipientAddress': contact.whatsapp.trim(),
      'subject': '',
      'body': resolvedBody,
      'hasAttachment': template.requiresHeaderMedia,
      if (template.requiresHeaderMedia && headerMediaUrl != null)
        'attachmentUrl': headerMediaUrl.trim(),
      'entityName': 'Contact',
      'entityId': contact.id,
      'tokens': tokens,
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
