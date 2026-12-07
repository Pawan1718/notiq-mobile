import 'package:dio/dio.dart';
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
    final result = await _api.get<Map<String, dynamic>>(
      '/api/settings/messaging',
      (value) => Map<String, dynamic>.from(value as Map),
    );
    final zone = (result.data?['defaultCampaignTimeZoneId'] ?? '')
        .toString()
        .trim();
    if (zone.isEmpty) {
      throw const FormatException('Campaign time zone not configured');
    }
    return zone;
  }

  Future<List<CampaignMetaTemplate>> approvedMetaTemplates(
    int providerId,
  ) async {
    final rows = <CampaignMetaTemplate>[];
    for (var page = 1; page <= 100; page++) {
      final query = Uri(
        queryParameters: {
          'providerSettingId': '$providerId',
          'status': 'APPROVED',
          'pageNumber': '$page',
          'pageSize': '50',
        },
      ).query;
      final result = await _api.get<Map<String, dynamic>>(
        '/api/communication/whatsapp/meta-templates?$query',
        (value) => Map<String, dynamic>.from(value as Map),
      );
      final data = result.data;
      if (data == null ||
          data['items'] is! List ||
          data['totalPages'] is! num) {
        throw const FormatException(
          'Approved WhatsApp templates are unavailable',
        );
      }
      final items = data['items'] as List;
      for (final item in items) {
        if (item is Map) {
          final template = CampaignMetaTemplate.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (template.isUsableForCampaign) rows.add(template);
        }
      }
      if (page >= (data['totalPages'] as num)) return rows;
      if (items.isEmpty)
        throw const FormatException('Incomplete template list');
    }
    throw const FormatException('Template list is too large for mobile');
  }

  Future<Map<String, dynamic>> prepareMetaTemplate(int id) async {
    final result = await _api.mutate<Map<String, dynamic>>(
      '/api/communication/whatsapp/meta-templates/$id/prepare-send',
      'POST',
      (value) => Map<String, dynamic>.from(value as Map),
    );
    if (result.data == null)
      throw const FormatException('Template could not be prepared');
    return result.data!;
  }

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

  Future<RecipientReport> recipients(int id, {int page = 1, String search = '', int? status}) async {
    final query = Uri(queryParameters: {'pageNumber': '$page', 'pageSize': '20', if (search.trim().isNotEmpty) 'search': search.trim(), if (status != null) 'status': '$status'}).query;
    final result = await _api.get<RecipientReport>(
        '$campaignBase/campaigns/$id/recipients?$query',
        RecipientReport.fromJson);
    if (result.data == null) throw const FormatException('Recipients missing');
    return result.data!;
  }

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
  }) async {
    final file = MultipartFile.fromBytes(bytes, filename: name);
    final response = await _api.dio.post<Object?>(
      '/api/communication/uploads/attachment',
      data: FormData.fromMap({'channel': channel, 'file': file}),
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

class CampaignMetaTemplate {
  const CampaignMetaTemplate(this.raw);
  final Map<String, dynamic> raw;
  int get id => number(raw['id']);
  int get providerSettingId => number(raw['providerSettingId']);
  String get name => (raw['name'] ?? 'Template').toString();
  String get language => (raw['language'] ?? '').toString();
  String get category => (raw['category'] ?? '').toString();
  String get status => (raw['status'] ?? '').toString();
  DateTime? get lastSyncedAt => DateTime.tryParse('${raw['lastSyncedAtUtc']}');
  bool get isUsableForCampaign {
    final syncedAt = lastSyncedAt?.toUtc();
    final age = syncedAt == null
        ? null
        : DateTime.now().toUtc().difference(syncedAt);
    return id > 0 &&
        providerSettingId > 0 &&
        status.toUpperCase() == 'APPROVED' &&
        raw['isSendCompatible'] == true &&
        category.toUpperCase() != 'AUTHENTICATION' &&
        age != null &&
        age <= const Duration(hours: 24) &&
        age >= const Duration(minutes: -5);
  }

  factory CampaignMetaTemplate.fromJson(Map<String, dynamic> value) =>
      CampaignMetaTemplate(value);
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
final campaignMetaTemplatesProvider = FutureProvider.autoDispose
    .family<List<CampaignMetaTemplate>, int>(
  (ref, providerId) => ref.watch(campaignRepositoryProvider)
      .approvedMetaTemplates(providerId),
);

final campaignTimeZoneProvider = FutureProvider.autoDispose<String>(
  (ref) => ref.watch(campaignRepositoryProvider).campaignTimeZone(),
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
