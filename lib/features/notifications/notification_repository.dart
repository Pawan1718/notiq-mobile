import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/api/api_client.dart';
import '../../core/auth/auth_controller.dart';

enum NotificationDestination { campaigns, webLogs, none }

class NotiqNotification {
  const NotiqNotification({required this.id, required this.type, required this.title,
    required this.message, required this.entityName, this.entityId,
    required this.isRead, this.createdAt});
  final int id;
  final Object? type;
  final String title, message, entityName;
  final int? entityId;
  final bool isRead;
  final DateTime? createdAt;

  factory NotiqNotification.fromJson(Object? raw) {
    if (raw is! Map || raw['id'] is! num || raw['isRead'] is! bool) {
      throw const FormatException('Invalid notification');
    }
    return NotiqNotification(id: (raw['id'] as num).toInt(), type: raw['type'],
      title: raw['title']?.toString() ?? '', message: raw['message']?.toString() ?? '',
      entityName: raw['entityName']?.toString() ?? '', entityId: (raw['entityId'] as num?)?.toInt(),
      isRead: raw['isRead'] as bool, createdAt: DateTime.tryParse(raw['createdAt']?.toString() ?? ''));
  }

  NotificationDestination get destination => switch (entityName) {
    'CommunicationCampaign' => NotificationDestination.campaigns,
    'CommunicationLog' || 'WhatsAppWebhook' => NotificationDestination.webLogs,
    _ => NotificationDestination.none,
  };
  NotiqNotification read() => NotiqNotification(id: id, type: type, title: title,
    message: message, entityName: entityName, entityId: entityId, isRead: true, createdAt: createdAt);
}

class NotificationPageData {
  const NotificationPageData(this.items, this.totalPages);
  final List<NotiqNotification> items;
  final int totalPages;
  factory NotificationPageData.fromJson(Object? raw) {
    if (raw is! Map || raw['items'] is! List || raw['totalCount'] is! num) {
      throw const FormatException('Invalid notification page');
    }
    final pages = raw['totalPages'] is num ? (raw['totalPages'] as num).toInt()
        : ((raw['totalCount'] as num) / 20).ceil();
    return NotificationPageData((raw['items'] as List).map(NotiqNotification.fromJson).toList(), pages);
  }
}

class WorkspaceAlertSettings {
  const WorkspaceAlertSettings(this.failed, this.campaign, this.webhook);
  final bool failed, campaign, webhook;
  factory WorkspaceAlertSettings.fromJson(Object? raw) {
    if (raw is! Map || raw['messageFailedAlertsEnabled'] is! bool ||
        raw['campaignCompletedAlertsEnabled'] is! bool || raw['providerWebhookIssueAlertsEnabled'] is! bool) {
      throw const FormatException('Notification settings missing');
    }
    return WorkspaceAlertSettings(raw['messageFailedAlertsEnabled'] as bool,
      raw['campaignCompletedAlertsEnabled'] as bool, raw['providerWebhookIssueAlertsEnabled'] as bool);
  }
  Map<String, dynamic> toJson() => {
    'messageFailedAlertsEnabled': failed, 'campaignCompletedAlertsEnabled': campaign,
    'providerWebhookIssueAlertsEnabled': webhook,
  };
}

bool canEditWorkspaceAlerts(Object? role) =>
  const ['1', '2', 'owner', 'admin'].contains(role.toString().toLowerCase());

final notificationRepositoryProvider = Provider<NotificationRepository>(
  (ref) => NotificationRepository(ref.watch(apiClientProvider)));
final unreadNotificationsProvider = FutureProvider.autoDispose<int>((ref) =>
  ref.watch(notificationRepositoryProvider).unreadCount());
final workspaceAlertsProvider = FutureProvider.autoDispose<WorkspaceAlertSettings>((ref) =>
  ref.watch(notificationRepositoryProvider).settings());

class NotificationRepository {
  const NotificationRepository(this.api);
  final ApiClient api;
  Future<NotificationPageData> page(int number) async {
    final r = await api.get<NotificationPageData>('/api/notifications?pageNumber=$number&pageSize=20',
      NotificationPageData.fromJson);
    return r.data ?? (throw const FormatException('Notification page missing'));
  }
  Future<int> unreadCount() async {
    final r = await api.get<int>('/api/notifications/unread-count', (raw) {
      if (raw is! num || raw < 0) throw const FormatException('Invalid unread count');
      return raw.toInt();
    });
    return r.data ?? (throw const FormatException('Unread count missing'));
  }
  Future<void> markRead(int id) async {
    final r = await api.mutate<bool>('/api/notifications/$id/read', 'PATCH', (raw) => raw == true);
    if (r.data != true) throw StateError('Read not confirmed');
  }
  Future<WorkspaceAlertSettings> settings() async {
    final r = await api.get<WorkspaceAlertSettings>('/api/settings/notifications', WorkspaceAlertSettings.fromJson);
    return r.data ?? (throw const FormatException('Settings missing'));
  }
  Future<WorkspaceAlertSettings> saveSettings(WorkspaceAlertSettings settings) async {
    final r = await api.mutate<WorkspaceAlertSettings>('/api/settings/notifications', 'PUT',
      WorkspaceAlertSettings.fromJson, payload: settings.toJson());
    return r.data ?? (throw const FormatException('Settings save unconfirmed'));
  }
}
