import 'package:flutter_test/flutter_test.dart';
import 'package:notiq_mobile/features/notifications/notification_repository.dart';

void main() {
  test('notification routing follows known entity types only', () {
    NotiqNotification item(String entity) => NotiqNotification.fromJson({'id':1,'type':2,'entityName':entity,'isRead':false});
    expect(item('CommunicationCampaign').destination, NotificationDestination.campaigns);
    expect(item('CommunicationLog').destination, NotificationDestination.webLogs);
    expect(item('WhatsAppWebhook').destination, NotificationDestination.webLogs);
    expect(item('Unknown').destination, NotificationDestination.none);
    expect(item('Unknown').read().isRead, isTrue);
  });
  test('workspace settings role and full payload', () {
    expect(canEditWorkspaceAlerts(1), isTrue);
    expect(canEditWorkspaceAlerts('Admin'), isTrue);
    expect(canEditWorkspaceAlerts(3), isFalse);
    expect(canEditWorkspaceAlerts(null), isFalse);
    final settings = WorkspaceAlertSettings.fromJson({'messageFailedAlertsEnabled':true,'campaignCompletedAlertsEnabled':false,'providerWebhookIssueAlertsEnabled':true});
    expect(settings.toJson()['campaignCompletedAlertsEnabled'], isFalse);
    expect(() => WorkspaceAlertSettings.fromJson({}), throwsFormatException);
  });
}
