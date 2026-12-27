import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import '../../core/api/api_response.dart';
import 'inbox_media.dart';
import '../../core/api/api_client.dart';
import '../../core/auth/auth_controller.dart';
import 'inbox_models.dart';

const inboxBasePath = '/api/communication/webhooks/whatsapp/conversations';
const unifiedInboxPath = '/api/communication/webhooks/inbox/conversations';
const websitePath = '/api/communication/website-chat/conversations';
const instagramPath = '/api/integrations/instagram/dm/conversations';
const messengerPath = '/api/integrations/facebook/messenger/conversations';

typedef InboxFilter = ({int page, String search, int? status, int? mode, int? channel, bool unreadOnly, int? tagId, String view});

String inboxActionPath(int channel) => switch (channel) {
  InboxChannel.whatsapp => inboxBasePath,
  InboxChannel.website => websitePath,
  InboxChannel.instagram => instagramPath,
  InboxChannel.messenger => messengerPath,
  _ => throw UnsupportedError('Unsupported inbox channel'),
};

final inboxRepositoryProvider = Provider<InboxRepository>(
  (ref) => InboxRepository(ref.watch(apiClientProvider)),
);

class InboxRepository {
  const InboxRepository(this._api);
  final ApiClient _api;

  Future<InboxPageResult> conversations({int page = 1, String search = '', int? status, int? mode, int? channel, bool unreadOnly = false, int? tagId, String view = 'all', CancelToken? cancelToken}) async {
    if (!const ['all', 'mine', 'unassigned'].contains(view)) {
      throw ArgumentError.value(view, 'view');
    }
    final response = await _api.get<InboxPageResult>(
      '$unifiedInboxPath?${Uri(queryParameters: {
        'pageNumber': '$page', 'pageSize': '20', 'view': view, 'sortBy': 'newest',
        'unreadOnly': '$unreadOnly',
        if (channel != null) 'channel': '$channel',
        if (tagId != null) 'tagId': '$tagId',
        if (search.trim().isNotEmpty) 'search': search.trim(),
        if (status != null) 'status': '$status',
        if (mode != null) 'mode': '$mode',
      }).query}',
      InboxPageResult.fromJson, cancelToken: cancelToken,
    );
    if (response.data == null) {
      throw const FormatException('Inbox data missing');
    }
    return response.data!;
  }

  Future<InboxAttachment> uploadAttachment(String name, List<int> bytes) =>
      uploadAttachmentStream(name, bytes.length, Stream.value(bytes));

  Future<InboxAttachment> uploadAttachmentStream(String name, int size,
      Stream<List<int>> stream, {CancelToken? cancelToken, ProgressCallback? onProgress}) async {
    final error = InboxMediaRules.validateFile(name, size);
    if (error != null) throw ArgumentError(error);
    final response = await _api.dio.post<Object?>(
      '/api/communication/uploads/attachment',
      data: FormData.fromMap({'channel': InboxChannel.whatsapp,
        'file': MultipartFile.fromStream(
          () => InboxMediaRules.checkedStream(stream, size), size, filename: name)}),
      cancelToken: cancelToken,
      onSendProgress: onProgress,
    );
    final raw = response.data;
    if (raw is! Map<String, dynamic>) throw const FormatException('Invalid upload response');
    final result = ApiResponse<InboxAttachment>.fromJson(raw, InboxAttachment.fromJson);
    if ((response.statusCode ?? 500) >= 400 || !result.success || result.data == null) {
      throw StateError('Upload not confirmed');
    }
    return result.data!;
  }

  Future<void> reply(int id, String body, {int channel = InboxChannel.whatsapp,
      InboxAttachment? attachment}) async {
    if (attachment != null && channel != InboxChannel.whatsapp) {
      throw UnsupportedError('Attachments are not supported on this channel');
    }
    if (channel == InboxChannel.whatsapp) {
      final error = InboxMediaRules.validateBody(body, attachment?.mime);
      if (error != null) throw ArgumentError(error);
    }
    if (body.trim().isEmpty && attachment == null) throw ArgumentError('Empty reply');
    final response = await _api.mutate<Object?>(
      '${inboxActionPath(channel)}/$id/reply', 'POST', (data) => data,
      payload: {'body': body, if (channel == InboxChannel.whatsapp) ...{
        'hasAttachment': attachment != null, if (attachment != null) ...attachment.toJson(),
      }},
    );
    if (response.data == null) throw const FormatException('Reply response missing');
  }

  Future<InboxConversation> markRead(int id, {int channel = InboxChannel.whatsapp}) async {
    final base = channel == InboxChannel.website ? '$unifiedInboxPath/website' : inboxActionPath(channel);
    final response = await _api.mutate<InboxConversation>(
      '$base/$id/read', 'PATCH', (data) => _parseConversation(data, channel),
    );
    if (response.data == null) throw const FormatException('Read response missing');
    return response.data!;
  }

  InboxConversation _parseConversation(Object? data, int channel) {
    if (data is! Map<String, dynamic>) throw const FormatException('Invalid conversation');
    final parsed = InboxConversation.fromJson({...data, 'channel': data['channel'] ?? channel});
    if (parsed.channel != channel) throw const FormatException('Channel mismatch');
    return parsed;
  }

  Future<Map<int, int>> unreadCounts() async {
    final response = await _api.get<Map<int, int>>('$unifiedInboxPath/unread-counts', (data) {
      if (data is! Map) throw const FormatException('Invalid unread counts');
      return {for (final entry in data.entries)
        if (int.tryParse('${entry.key}') != null && entry.value is num)
          int.parse('${entry.key}'): (entry.value as num).toInt()};
    });
    if (response.data == null) throw const FormatException('Unread counts missing');
    return response.data!;
  }

  Future<List<InboxAssignee>> assignees() async {
    final response = await _api.get<List<InboxAssignee>>(
      '$inboxBasePath/assignees',
      (data) => (data as List<dynamic>)
          .map((value) => InboxAssignee.fromJson(value as Map<String, dynamic>)).toList(),
    );
    return response.data ?? const [];
  }

  Future<List<InboxTag>> tags() async {
    final response = await _api.get<List<InboxTag>>(
      '$inboxBasePath/tags',
      (data) => (data as List<dynamic>)
          .map((value) => InboxTag.fromJson(value as Map<String, dynamic>)).toList(),
    );
    return response.data ?? const [];
  }

  Future<List<InboxQuickReply>> quickReplies() async {
    final response = await _api.get<List<InboxQuickReply>>(
      '$inboxBasePath/quick-replies',
      (data) => (data as List<dynamic>)
          .map((value) => InboxQuickReply.fromJson(value as Map<String, dynamic>)).toList(),
    );
    return response.data ?? const [];
  }

  Future<InboxConversation> setPinned(int id, bool pinned, {required int channel}) {
    if (!const [InboxChannel.whatsapp, InboxChannel.instagram, InboxChannel.messenger].contains(channel)) {
      throw UnsupportedError('Pinning unavailable on this channel');
    }
    return _updateConversation(id, 'pin', {'isPinned': pinned}, channel);
  }

  Future<InboxConversation> updateAssignment(int id, int? assignedUserId, {int channel = InboxChannel.whatsapp}) =>
      _updateConversation(id, 'assignment', {'assignedUserId': assignedUserId}, channel);

  Future<InboxConversation> updateStatus(int id, int status, {int channel = InboxChannel.whatsapp}) =>
      _updateConversation(id, 'status', {'status': status}, channel);

  Future<InboxConversation> updateMode(int id, int mode, {int channel = InboxChannel.whatsapp, InboxConversation? current}) async {
    if (channel == InboxChannel.whatsapp) {
      if (mode == 1) await verifyWhatsAppAiReadiness();
      return _updateConversation(id, 'mode', {'mode': mode}, channel);
    }
    if (current == null || current.id != id || current.channel != channel) throw StateError('Conversation context required');
    final base = inboxActionPath(channel);
    if (channel != InboxChannel.website && mode == 2) {
      final response = await _api.mutate<InboxConversation>(
        '$base/$id/takeover', 'POST', (data) => _parseConversation(data, channel),
      );
      if (response.data == null) throw StateError('Human takeover not confirmed');
      return response.data!;
    }
    final response = await _api.mutate<bool>(
      channel == InboxChannel.website ? '$base/$id/${mode == 2 ? 'takeover' : 'resume-ai'}' : '$base/$id/ai/auto-reply',
      channel == InboxChannel.website ? 'POST' : 'PUT', (data) => data == true,
      payload: channel == InboxChannel.website ? null : {'enabled': mode == 1},
    );
    if (response.data != true) throw StateError('Mode change not confirmed');
    return current.withMode(mode);
  }

  Future<InboxTag> createTag(String name) async {
    final value = name.trim();
    if (value.isEmpty || value.length > 80) throw ArgumentError('Invalid tag name');
    final response = await _api.mutate<InboxTag>('$inboxBasePath/tags', 'POST',
      (raw) => InboxTag.fromJson(Map<String, dynamic>.from(raw as Map)),
      payload: {'name': value});
    if (response.data == null) throw const FormatException('Tag not confirmed');
    return response.data!;
  }

  Future<InboxQuickReply> saveQuickReply({int? id, required String title, required String shortcut, required String body}) async {
    final t = title.trim(), b = body.trim();
    final key = '/${shortcut.trim().replaceFirst(RegExp(r'^/+'), '')}';
    if (t.isEmpty || t.length > 100 || b.isEmpty || b.length > 4096 || key.length < 2 || key.length > 50) {
      throw ArgumentError('Invalid quick reply');
    }
    final response = await _api.mutate<InboxQuickReply>('$inboxBasePath/quick-replies', 'POST',
      (raw) => InboxQuickReply.fromJson(Map<String, dynamic>.from(raw as Map)),
      payload: {if (id != null) 'id': id, 'title': t, 'shortcut': key, 'body': b});
    if (response.data == null) throw const FormatException('Quick reply not confirmed');
    return response.data!;
  }

  Future<InboxConversation> updateInternalNotes(int id, String notes) {
    if (notes.length > 4000) throw ArgumentError('Maximum 4000 characters');
    return _updateConversation(id, 'internal-notes', {'notes': notes}, InboxChannel.whatsapp);
  }

  Future<InboxAssistResult> assist(int id, int channel) async {
    if (!const [InboxChannel.whatsapp, InboxChannel.instagram, InboxChannel.messenger].contains(channel)) {
      throw UnsupportedError('AI assist unavailable for channel');
    }
    final path = '${inboxActionPath(channel)}/$id';
    Map<String, dynamic> parse(Object? raw) => Map<String, dynamic>.from(raw as Map);
    final response = channel == InboxChannel.whatsapp
        ? await _api.get<Map<String, dynamic>>('$path/assist', parse)
        : await _api.mutate<Map<String, dynamic>>('$path/ai/assist', 'POST', parse);
    final data = response.data;
    if (data == null || (channel != InboxChannel.whatsapp &&
        int.tryParse('${data['conversationId']}') != id)) {
      throw const FormatException('AI assist response mismatch');
    }
    final result = InboxAssistResult.fromJson(data);
    if (!result.requiresHumanReview) throw StateError('Human review required');
    return result;
  }

  Future<void> verifyWhatsAppAiReadiness() async {
    Map<String, dynamic> parse(Object? raw) => Map<String, dynamic>.from(raw as Map);
    final settings = await _api.get<Map<String, dynamic>>('/api/ai/krag-settings', parse);
    final approval = await _api.get<Map<String, dynamic>>('/api/ai/krag-settings/managed/status', parse);
    if (settings.data?['autoReplyEnabled'] != true || approval.data?['enabled'] != true ||
        (approval.data?['whatsAppBlocker']?.toString().trim().isNotEmpty ?? false)) {
      throw StateError('Workspace WhatsApp AI is not ready');
    }
  }

  Future<InboxHistoryPage> contactTimeline(int id, {int? beforeMessageId}) async {
    final response = await _api.get<InboxHistoryPage>(
      '$unifiedInboxPath/$id/contact-timeline?${Uri(queryParameters: {
        'pageSize': '50', if (beforeMessageId != null) 'beforeMessageId': '$beforeMessageId',
      }).query}', InboxHistoryPage.fromJson);
    if (response.data == null) throw const FormatException('Customer timeline missing');
    return response.data!;
  }

  Future<InboxConversation> updateTags(int id, List<int> tagIds) =>
      _updateConversation(id, 'tags', {'tagIds': tagIds}, InboxChannel.whatsapp);

  Future<InboxConversation> _updateConversation(
      int id, String path, Map<String, dynamic> payload, int channel) async {
    if (channel == InboxChannel.website) throw UnsupportedError('Website collaboration unavailable');
    final response = await _api.mutate<InboxConversation>(
      '${inboxActionPath(channel)}/$id/$path', 'PUT',
      (data) => _parseConversation(data, channel), payload: payload,
    );
    if (response.data == null) throw const FormatException('Conversation update response missing');
    return response.data!;
  }

  /// Resolve a notification-linked thread from the authorized unified Inbox.
  /// Do not guess the channel or allow replies without real conversation metadata.
  Future<InboxConversation?> findConversationById(int id) async {
    if (id <= 0) return null;
    // This list API has no ID filter/detail endpoint. Bound requests so stale
    // notification taps cannot cause unbounded fetching on large workspaces.
    const maxPages = 100;
    for (var page = 1; page <= maxPages; page++) {
      final result = await conversations(page: page);
      for (final item in result.items) {
        if (item.id == id) return item;
      }
      if (page >= result.totalPages) return null;
    }
    throw StateError('Conversation lookup exceeded the supported page limit.');
  }

  // No dedicated detail endpoint: exact ID matching in the authorized channel search.
  Future<InboxConversation?> findConversation(InboxConversation previous) async {
    final search = previous.phoneNumber.trim().isNotEmpty ? previous.phoneNumber.trim() : previous.contactName.trim();
    if (search.isEmpty) return null;
    for (var page = 1; page <= 5; page++) {
      final result = await conversations(page: page, search: search, channel: previous.channel);
      for (final item in result.items) {
        if (item.id == previous.id) return item;
      }
      if (page >= result.totalPages) break;
    }
    return null;
  }

  Future<InboxHistoryPage> history(int id, {int? beforeMessageId, CancelToken? cancelToken}) async {
    final response = await _api.get<InboxHistoryPage>(
      '$unifiedInboxPath/$id/history?${Uri(queryParameters: {
        'pageSize': '50', if (beforeMessageId != null) 'beforeMessageId': '$beforeMessageId',
      }).query}', InboxHistoryPage.fromJson, cancelToken: cancelToken,
    );
    if (response.data == null) throw const FormatException('Messages missing');
    return response.data!;
  }

  Future<List<InboxMessage>> messages(int id) async => (await history(id)).items;
}

final inboxPageProvider =
    FutureProvider.autoDispose.family<InboxPageResult, int>(
  (ref, page) => ref.watch(inboxRepositoryProvider).conversations(page: page),
);

final inboxMessagesProvider =
    FutureProvider.autoDispose.family<List<InboxMessage>, int>(
  (ref, id) => ref.watch(inboxRepositoryProvider).messages(id),
);

final inboxAssigneesProvider = FutureProvider.autoDispose<List<InboxAssignee>>(
  (ref) => ref.watch(inboxRepositoryProvider).assignees(),
);
final inboxTagsProvider = FutureProvider.autoDispose<List<InboxTag>>(
  (ref) => ref.watch(inboxRepositoryProvider).tags(),
);
final inboxQuickRepliesProvider = FutureProvider.autoDispose<List<InboxQuickReply>>(
  (ref) => ref.watch(inboxRepositoryProvider).quickReplies(),
);

final inboxFilteredProvider = FutureProvider.autoDispose.family<InboxPageResult,
    InboxFilter>(
  (ref, filter) {
    final token = CancelToken();
    ref.onDispose(() => token.cancel('Inbox filter changed'));
    return ref.watch(inboxRepositoryProvider).conversations(
      page: filter.page, search: filter.search, status: filter.status, mode: filter.mode,
      channel: filter.channel, unreadOnly: filter.unreadOnly, tagId: filter.tagId,
      view: filter.view, cancelToken: token);
  },
);

final inboxUnreadCountsProvider = FutureProvider.autoDispose<Map<int, int>>(
  (ref) => ref.watch(inboxRepositoryProvider).unreadCounts(),
);

final inboxHistoryProvider = FutureProvider.autoDispose.family<InboxHistoryPage, int>(
  (ref, id) {
    final token = CancelToken();
    ref.onDispose(() => token.cancel('History replaced'));
    return ref.watch(inboxRepositoryProvider).history(id, cancelToken: token);
  },
);
