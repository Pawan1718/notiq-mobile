import 'package:dio/dio.dart';
import 'campaign_attachment_rules.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_response.dart';

const campaignBase = '/api/communication/bulk';

Map<String, dynamic> objectMap(Object? value) =>
    Map<String, dynamic>.from(value as Map);

int number(Object? value) =>
    value is num ? value.toInt() : int.tryParse('$value') ?? 0;
bool flag(Map<String, dynamic> json, String key) => json[key] == true;
int campaignChannelNumber(Object? value) => switch ('$value'.toLowerCase()) {'email' => 2, 'sms' => 3, 'whatsapp' => 4, _ => number(value)};
int campaignAudienceNumber(Object? value) => switch ('$value'.toLowerCase()) {'selectedrecipients' => 1, 'allcontacts' => 2, 'contactgroup' => 3, 'importedcsv' => 4, _ => number(value)};

class CampaignItem {
  const CampaignItem(this.raw);
  final Map<String, dynamic> raw;
  int get id => number(raw['id']);
  String get name => (raw['name'] ?? 'Campaign').toString();
  String get status => (raw['status'] ?? 'Unknown').toString();
  int get channel => campaignChannelNumber(raw['channel']);
  bool get isDraft => flag(raw, 'isDraft') || status.toLowerCase() == 'draft';
  DateTime? get scheduledAt => DateTime.tryParse('${raw['scheduledAtUtc']}');
  DateTime? get createdAt => DateTime.tryParse('${raw['createdAt']}');
  int get total => number(raw['totalRecipients']);
  int get sent => number(raw['sentCount']);
  int get failed => number(raw['failedCount']);
  factory CampaignItem.fromJson(Object? value) =>
      CampaignItem(objectMap(value));
}

class CampaignPage {
  const CampaignPage(this.items, this.totalPages);
  final List<CampaignItem> items;
  final int totalPages;
  factory CampaignPage.fromJson(Object? value) {
    final raw = objectMap(value);
    return CampaignPage(
      (raw['items'] as List? ?? const []).map(CampaignItem.fromJson).toList(),
      number(raw['totalPages']),
    );
  }
}

class CampaignDetail {
  const CampaignDetail(this.raw);
  final Map<String, dynamic> raw;
  int get id => number(raw['id']);
  String get name => (raw['name'] ?? '').toString();
  String get status => (raw['status'] ?? '').toString();
  bool get isDraft => flag(raw, 'isDraft');
  bool get canPublish => flag(raw, 'canPublishDraft');
  bool get canEditDraft => flag(raw, 'canEditDraft');
  bool get canDeleteDraft => flag(raw, 'canDeleteDraft');
  bool get canDuplicate => flag(raw, 'canDuplicate');
  bool get canCancel => flag(raw, 'canCancel');
  bool get canRetry => flag(raw, 'canRetryFailed');
  bool get canReschedule => flag(raw, 'canReschedule');
  factory CampaignDetail.fromJson(Object? value) =>
      CampaignDetail(objectMap(value));
}

class RecipientReport {
  const RecipientReport(this.raw);
  final Map<String, dynamic> raw;
  Map<String, dynamic> get summary => objectMap(raw['summary']);
  List<Map<String, dynamic>> get recipients =>
      (objectMap(raw['recipients'])['items'] as List? ?? const [])
          .map(objectMap)
          .toList();
  int get totalPages => number(objectMap(raw['recipients'])['totalPages']);
  int? get totalCount {
    final value = objectMap(raw['recipients'])['totalCount'];
    return value is num ? value.toInt() : int.tryParse('$value');
  }
  factory RecipientReport.fromJson(Object? value) =>
      RecipientReport(objectMap(value));
}

class CampaignRepository {
  CampaignRepository(this._api);
  final ApiClient _api;
  Future<List<Map<String, dynamic>>> lookup(String path) async {
    final result = await _api.get<List<Map<String, dynamic>>>(
      path,
      (value) => (value as List<dynamic>)
          .map((entry) => Map<String, dynamic>.from(entry as Map))
          .toList(),
    );
    return result.data ?? const [];
  }

  Future<String> campaignTimeZone() async {
    final result = await _api.get<Map<String, dynamic>>('/api/settings/messaging', objectMap);
    final zone = (result.data?['defaultCampaignTimeZoneId'] ?? '').toString().trim();
    if (zone.isEmpty) throw const FormatException('Campaign time zone not configured');
    return zone;
  }

  Future<Map<String, dynamic>> approvedMetaTemplates(int providerId, {int page = 1, String search = ''}) async {
    final query = Uri(queryParameters: {
      'providerSettingId': '$providerId', 'status': 'APPROVED',
      'pageNumber': '$page', 'pageSize': '30',
      if (search.trim().isNotEmpty) 'search': search.trim(),
    }).query;
    final result = await _api.get<Map<String, dynamic>>(
      '/api/communication/whatsapp/meta-templates?$query', objectMap);
    if (result.data == null) throw const FormatException('Approved templates missing');
    return result.data!;
  }

  Future<Map<String, dynamic>> syncMetaTemplates(int providerId) =>
      request('/api/communication/whatsapp/meta-templates/sync', {'providerSettingId': providerId});

  Future<List<Map<String, dynamic>>> personalizationCatalog() =>
      lookup('/api/personalization/dynamic-fields/catalog');

  Future<Map<String, dynamic>> prepareMetaTemplate(int id) =>
      request('/api/communication/whatsapp/meta-templates/$id/prepare-send', {});

  Future<CampaignPage> list({int page = 1, String search = '', int? status, int? channel}) async {
    final query = Uri(queryParameters: {
      'pageNumber': '$page',
      'pageSize': '20',
      if (status != null) 'status': '$status',
      if (channel != null) 'channel': '$channel',
      if (search.trim().isNotEmpty) 'search': search.trim(),
    }).query;
    final result = await _api.get<CampaignPage>(
        '$campaignBase/campaigns?$query', CampaignPage.fromJson);
    if (result.data == null) {
      throw const FormatException('Campaign list missing');
    }
    return result.data!;
  }

  Future<CampaignDetail> detail(int id) async {
    final result = await _api.get<CampaignDetail>(
        '$campaignBase/campaigns/$id', CampaignDetail.fromJson);
    if (result.data == null) {
      throw const FormatException('Campaign detail missing');
    }
    return result.data!;
  }

  Future<RecipientReport> recipients(int id, {int page = 1, String search = '', int? status, String? funnelStage, int pageSize = 20}) async {
    final query = Uri(queryParameters: {'pageNumber': '$page', 'pageSize': '$pageSize', if (search.trim().isNotEmpty) 'search': search.trim(), if (status != null && funnelStage == null) 'status': '$status', if (funnelStage != null) 'funnelStage': funnelStage}).query;
    final result = await _api.get<RecipientReport>(
        '$campaignBase/campaigns/$id/recipients?$query',
        RecipientReport.fromJson);
    if (result.data == null) throw const FormatException('Recipients missing');
    return result.data!;
  }

  Future<Map<String, dynamic>> campaignCosts(int id) async {
    final result = await _api.get<Map<String, dynamic>>(
      '$campaignBase/campaigns/$id/costs', objectMap);
    if (result.data == null) throw const FormatException('Campaign costs unavailable');
    return result.data!;
  }

  Future<Map<String, dynamic>> insightFunnel(int id) async {
    final result = await _api.get<Map<String, dynamic>>(
      '/api/communication/insights/campaigns/$id/funnel', objectMap);
    if (result.data == null) throw const FormatException('Campaign funnel unavailable');
    return result.data!;
  }

  Future<Map<String, dynamic>> linkedConversations(int id, {int page = 1, int size = 20}) async {
    final result = await _api.get<Map<String, dynamic>>(
      '/api/communication/insights/campaigns/$id/linked-conversations?page=$page&size=$size',
      objectMap);
    if (result.data == null) throw const FormatException('Linked conversations unavailable');
    return result.data!;
  }

  Future<Set<int>> resolveRecipientContacts(
    int campaignId, {
    required Iterable<int> recipientIds,
    Iterable<int> contactIds = const [],
    bool excludeOptedOut = false,
  }) async {
    final rIds = recipientIds.where((e) => e > 0).toSet().toList()..sort();
    final cIds = contactIds.where((e) => e > 0).toSet().toList()..sort();
    if (rIds.isEmpty) return cIds.toSet();
    final result = await _api.post<Map<String, dynamic>>(
      '/api/communication/insights/campaigns/$campaignId/resolve-contacts',
      {
        'recipientIds': rIds,
        'contactIds': cIds,
        'excludeOptedOut': excludeOptedOut,
      },
      objectMap,
    );
    final raw = result.data?['contactIds'];
    if (raw is! List) throw const FormatException('Unable to link selected recipients to contacts.');
    return raw.map(number).where((e) => e > 0).toSet();
  }

  Future<Map<String, dynamic>> retryAllFailed(int id) =>
      request('$campaignBase/campaigns/$id/retry-failed', {});

  Future<void> action(int id, String suffix,
      {Map<String, dynamic>? body, String method = 'POST'}) async {
    await _api.mutate<Object?>(
        '$campaignBase/campaigns/$id/$suffix', method, (v) => v,
        payload: body);
  }

  Future<Map<String, dynamic>> uploadAttachment({
    required int channel,
    required String name,
    required List<int> bytes,
    void Function(int, int)? onProgress,
  }) async {
    final mime = CampaignAttachmentRules.mimeFor(name);
    final file = MultipartFile.fromBytes(bytes, filename: name,
      contentType: mime.isEmpty ? null : DioMediaType.parse(mime));
    final response = await _api.dio.post<Object?>(
      '/api/communication/uploads/attachment',
      data: FormData.fromMap({'channel': channel, 'file': file}),
      onSendProgress: onProgress,
    );
    if (response.data is! Map<String, dynamic>) {
      throw const ApiFailure('Unexpected upload response');
    }
    final result = ApiResponse<Map<String, dynamic>>.fromJson(
      response.data! as Map<String, dynamic>,
      (value) => Map<String, dynamic>.from(value as Map),
    );
    if ((response.statusCode ?? 500) >= 400 || !result.success ||
        result.data == null) {
      throw ApiFailure(result.message.isNotEmpty
          ? result.message : 'Attachment upload failed');
    }
    return result.data!;
  }

  Future<Map<String,dynamic>> request(String path, Map<String,dynamic> payload, {String method = 'POST'}) async {
    final result = await _api.mutate<Map<String,dynamic>>(path, method, objectMap, payload: payload);
    if (result.data == null) throw const FormatException('Campaign response missing');
    return result.data!;
  }
  /// Queues one test message, never a bulk campaign or draft.
  Future<Map<String,dynamic>> queueTestMessage(Map<String,dynamic> payload) =>
      request('/api/communication/queue', payload);
  Future<Map<String,dynamic>> preflight(Map<String,dynamic> payload) => request('$campaignBase/preflight', payload);
  Future<Map<String,dynamic>> schedulePreview(Map<String,dynamic> payload) => request('$campaignBase/schedule/preview', payload);
  Future<Map<String,dynamic>> launch(Map<String,dynamic> payload) => request(campaignBase, payload);
  Future<Map<String,dynamic>> duplicate(int id) async {
    final data = await request('$campaignBase/campaigns/$id/duplicate', {'campaignName': null});
    return objectMap(data['campaign']);
  }
  Future<void> saveDraft(Map<String, dynamic> payload, {int? id}) async {
    await _api.mutate<Object?>(
        id == null
            ? '$campaignBase/drafts'
            : '$campaignBase/campaigns/$id/draft',
        id == null ? 'POST' : 'PUT',
        (v) => v,
        payload: payload);
  }
}

final campaignRepositoryProvider = Provider<CampaignRepository>(
  (ref) => CampaignRepository(ref.watch(apiClientProvider)),
);
final campaignsProvider = FutureProvider.autoDispose
    .family<CampaignPage, ({int page, String search})>(
  (ref, filter) => ref
      .watch(campaignRepositoryProvider)
      .list(page: filter.page, search: filter.search),
);
final campaignDetailProvider =
    FutureProvider.autoDispose.family<CampaignDetail, int>(
  (ref, id) => ref.watch(campaignRepositoryProvider).detail(id),
);
final campaignRecipientsProvider =
    FutureProvider.autoDispose.family<RecipientReport, ({int id, int page})>(
  (ref, args) =>
      ref.watch(campaignRepositoryProvider).recipients(args.id, page: args.page),
);

final campaignGroupsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>(
  (ref) => ref.watch(campaignRepositoryProvider).lookup('/api/communication/contacts/groups'),
);
final campaignProvidersProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>(
  (ref) => ref.watch(campaignRepositoryProvider).lookup('/api/communication/provider-settings'),
);
final campaignTemplatesProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>(
  (ref) => ref.watch(campaignRepositoryProvider).lookup('/api/communication/templates'),
);

const campaignStatusFilters = <String, int?>{
  'All': null,
  'Draft': 1,
  'Queued': 2,
  'Scheduled': 3,
  'Running': 4,
  'Done': 5,
  'Partial': 6,
  'Has failures': 7,
  'Cancelled': 8,
};

final filteredCampaignsProvider = FutureProvider.autoDispose.family<CampaignPage,
    ({int page, String search, int? status, int? channel})>(
  (ref, f) => ref.watch(campaignRepositoryProvider).list(page: f.page,
    search: f.search, status: f.status, channel: f.channel),
);
final filteredRecipientsProvider = FutureProvider.autoDispose.family<RecipientReport,
    ({int id, int page, String search, int? status})>(
  (ref, f) => ref.watch(campaignRepositoryProvider).recipients(f.id, page: f.page,
    search: f.search, status: f.status),
);

final campaignTimeZoneProvider = FutureProvider.autoDispose<String>(
  (ref) => ref.watch(campaignRepositoryProvider).campaignTimeZone(),
);

enum CampaignInsightFilter {
  all('All recipients', null),
  sent('Sent', 'sent'),
  delivered('Delivered', 'delivered'),
  read('Read', 'read'),
  unread('Not read', 'unread'),
  failed('Failed', 'failed'),
  replies('Verified replies', null);

  const CampaignInsightFilter(this.label, this.funnelStage);
  final String label;
  final String? funnelStage;
}

final campaignFunnelProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, int>(
  (ref, id) => ref.watch(campaignRepositoryProvider).insightFunnel(id),
);

final campaignInsightRecipientsProvider = FutureProvider.autoDispose.family<RecipientReport,
    ({int id, int page, String search, CampaignInsightFilter filter, int? status})>(
  (ref, f) => ref.watch(campaignRepositoryProvider).recipients(f.id,
      page: f.page, search: f.search, funnelStage: f.filter.funnelStage,
      status: f.filter == CampaignInsightFilter.all ? f.status : null),
);

final campaignLinkedConversationsProvider = FutureProvider.autoDispose.family<Map<String, dynamic>,
    ({int id, int page})>(
  (ref, f) => ref.watch(campaignRepositoryProvider).linkedConversations(f.id, page: f.page),
);

final campaignCostsProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, int>(
  (ref, id) => ref.watch(campaignRepositoryProvider).campaignCosts(id),
);

 /// The recipient report summary uses the same effective-status predicate as
 /// the audience list, including blocked recipients without a dispatch log.
 final campaignAudienceCountsProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, int>(
   (ref, id) async {
     final report = await ref.watch(campaignRepositoryProvider).recipients(id, pageSize: 1);
     final s = report.summary;
     int requiredCount(String key) {
       final v = s[key];
       if (v is! num || v < 0) throw const FormatException('Invalid recipient summary');
       return v.toInt();
     }
     final sent = requiredCount('sent'), delivered = requiredCount('delivered'), read = requiredCount('read');
     return {'targeted': requiredCount('total'), 'sent': sent + delivered + read,
       'delivered': delivered + read, 'read': read, 'notRead': delivered,
       'failed': requiredCount('failed')};
   },
 );
