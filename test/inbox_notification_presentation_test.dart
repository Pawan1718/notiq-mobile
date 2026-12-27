import 'package:flutter_test/flutter_test.dart';
import 'package:notiq_mobile/core/notifications/inbox_notification_presentation.dart';
import 'package:notiq_mobile/core/notifications/inbox_notification_avatar.dart';

void main() {
  test('sender initials avoid fetching profile photos', () {
    expect(InboxNotificationAvatar.initials('Pawan Mohokar'), 'PM');
    expect(InboxNotificationAvatar.initials(' Rahul  Sharma '), 'RS');
    expect(InboxNotificationAvatar.initials(''), '?');
  });

  group('Inbox notification identity', () {
    test('same conversation produces stable ID and tag', () {
      const data = {
        'entityName': 'Conversation',
        'entityId': '42',
        'notificationTag': 'notiq-conversation-7-42',
      };
      final key = InboxNotificationPresentation.conversationKey(data);
      expect(key, 'notiq-conversation-7-42');
      expect(InboxNotificationPresentation.stableId(key!),
          InboxNotificationPresentation.stableId(key));
      expect(InboxNotificationPresentation.stableId(key), isNonNegative);
    });

    test('unrelated and invalid entities are not grouped', () {
      expect(InboxNotificationPresentation.conversationKey({
        'entityName': 'CommunicationCampaign', 'entityId': '42',
      }), isNull);
      expect(InboxNotificationPresentation.conversationKey({
        'entityName': 'Conversation', 'entityId': '-1',
      }), isNull);
      expect(InboxNotificationPresentation.conversationKey({
        'entityName': 'Conversation', 'entityId': '42',
      }), 'notiq-conversation-42');
    });

    test('channel icons allow known sender titles only', () {
      expect(InboxNotificationPresentation.channelIcon('Pawan · WhatsApp'),
          'ic_noti_whatsapp');
      expect(InboxNotificationPresentation.channelIcon('Pawan · Instagram'),
          'ic_noti_instagram');
      expect(InboxNotificationPresentation.channelIcon('Pawan · Messenger'),
          'ic_noti_messenger');
      expect(InboxNotificationPresentation.channelIcon('Pawan · Website Chat'),
          'ic_noti_website');
      expect(InboxNotificationPresentation.channelIcon('Campaign finished'), isNull);
    });

    test('privacy hides sender and message for foreground conversations', () {
      final hidden = InboxNotificationPresentation.displayText(
        title: 'Pawan Mohokar · WhatsApp',
        body: 'Secret client message',
        isConversation: true,
        hiddenPreview: true,
      );
      expect(hidden.title, 'Notiq · WhatsApp');
      expect(hidden.body, 'New message · Open Notiq to view');
      expect(hidden.title, isNot(contains('Pawan')));
      expect(hidden.body, isNot(contains('Secret')));
    });

    test('privacy never alters non-chat alerts', () {
      final output = InboxNotificationPresentation.displayText(
        title: 'Campaign completed',
        body: 'Sent to 50 recipients',
        isConversation: false,
        hiddenPreview: true,
      );
      expect(output.title, 'Campaign completed');
      expect(output.body, 'Sent to 50 recipients');
    });

    test('visible foreground notifications preserve real sender', () {
      final output = InboxNotificationPresentation.displayText(
        title: 'Rahul · Messenger',
        body: 'Hello',
        isConversation: true,
        hiddenPreview: false,
      );
      expect(output.title, 'Rahul · Messenger');
      expect(output.body, 'Hello');
    });

    test('memory is bounded', () {
      expect(InboxNotificationPresentation.maxConversationMessages, 5);
      expect(InboxNotificationPresentation.maxTrackedConversations, 24);
    });
  });
}
