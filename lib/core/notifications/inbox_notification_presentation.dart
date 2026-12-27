/// Pure presentation logic for Android conversation notifications.
///
/// Keep these keys deterministic across app starts. Android will update
/// notifications only when both ID and tag match.
class InboxNotificationPresentation {
  const InboxNotificationPresentation._();

  static const maxConversationMessages = 5;
  static const maxTrackedConversations = 24;

  static String? conversationKey(Map<String, dynamic> data) {
    if (data['entityName']?.toString().toLowerCase() != 'conversation') {
      return null;
    }
    final id = int.tryParse(data['entityId']?.toString() ?? '');
    if (id == null || id <= 0) return null;
    final tag = data['notificationTag']?.toString();
    if (tag != null && tag.startsWith('notiq-conversation-') &&
        tag.length <= 120) {
      return tag;
    }
    return 'notiq-conversation-$id';
  }

  static String? channelIcon(String? title) {
    if (title == null) return null;
    if (title.endsWith(' · WhatsApp')) return 'ic_noti_whatsapp';
    if (title.endsWith(' · Instagram')) return 'ic_noti_instagram';
    if (title.endsWith(' · Messenger')) return 'ic_noti_messenger';
    if (title.endsWith(' · Website Chat')) return 'ic_noti_website';
    return null;
  }

  /// Keeps customer identities and message text out of foreground alerts
  /// when a device opts to hide previews. Does not affect OS-rendered FCM.
  static ({String? title, String? body}) displayText({
    required String? title,
    required String? body,
    required bool isConversation,
    required bool hiddenPreview,
  }) {
    if (!isConversation || !hiddenPreview) {
      return (title: title, body: body);
    }
    final suffix = (title ?? '').split(' · ').last;
    final channel = const ['WhatsApp', 'Instagram', 'Messenger', 'Website Chat']
            .contains(suffix)
        ? suffix
        : 'Inbox';
    return (
      title: 'Notiq · $channel',
      body: 'New message · Open Notiq to view',
    );
  }

  static int stableId(String key) {
    var hash = 0x811c9dc5;
    for (final unit in key.codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0x7fffffff;
    }
    return hash;
  }
}
