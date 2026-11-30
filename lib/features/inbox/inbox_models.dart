class InboxChannel {
  static const whatsapp = 4, website = 5, instagram = 6, messenger = 8;
  static const supported = [whatsapp, website, instagram, messenger];
  static int parse(Object? value) => switch (value.toString().toLowerCase()) {
    '4' || 'whatsapp' => whatsapp,
    '5' || 'website' || 'websitechat' => website,
    '6' || 'instagramdm' || 'instagram' => instagram,
    '8' || 'facebookmessenger' || 'messenger' => messenger,
    _ => int.tryParse('$value') ?? 0,
  };
  static String label(int? value) => switch (value) {
    null => 'All', whatsapp => 'WhatsApp', website => 'Website Chatbox',
    instagram => 'Instagram', messenger => 'Messenger', _ => 'Unknown channel',
  };
}

int _enumNumber(Object? value, Map<String, int> names, int fallback) =>
    int.tryParse('$value') ?? names[value.toString().toLowerCase()] ?? fallback;

class InboxConversation {
  const InboxConversation(
      {required this.id,
      this.channel = InboxChannel.whatsapp,
      required this.contactName,
      required this.phoneNumber,
      required this.preview,
      required this.unreadCount, required this.status, required this.mode, required this.assignedUserId, required this.assignedUserName, required this.tags, required this.lastMessageAtUtc});
  final int id;
  final int channel;
  final String contactName;
  bool get canReply => InboxChannel.supported.contains(channel) && mode == 2;
  bool get canCollaborate => channel != InboxChannel.website && InboxChannel.supported.contains(channel);
  bool get canTag => channel == InboxChannel.whatsapp;
  final String phoneNumber;
  final String preview;
  final int unreadCount;
  final int status;
  final int mode;
  final int? assignedUserId;
  final String? assignedUserName;
  final List<InboxTag> tags;
  final DateTime? lastMessageAtUtc;

  InboxConversation withMode(int value) => InboxConversation(id: id, channel: channel, contactName: contactName, phoneNumber: phoneNumber, preview: preview, unreadCount: unreadCount, status: status, mode: value, assignedUserId: assignedUserId, assignedUserName: assignedUserName, tags: tags, lastMessageAtUtc: lastMessageAtUtc);

  factory InboxConversation.fromJson(Object? data) {
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Invalid conversation');
    }
    return InboxConversation(
      id: (data['id'] as num).toInt(),
      channel: InboxChannel.parse(data['channel']),
      contactName: data['contactName']?.toString() ?? '',
      phoneNumber: data['phoneNumber']?.toString() ?? '',
      preview: data['lastMessagePreview']?.toString() ?? '',
      unreadCount: (data['unreadCount'] as num?)?.toInt() ?? 0,
      status: _enumNumber(data['status'], {'open': 1, 'resolved': 2, 'pending': 3}, 1),
      mode: _enumNumber(data['mode'], {'bot': 1, 'human': 2}, 1),
      assignedUserId: (data['assignedUserId'] as num?)?.toInt(),
      assignedUserName: data['assignedUserName']?.toString(),
      tags: ((data['tags'] as List<dynamic>?) ?? const []).map((v) => InboxTag.fromJson(v as Map<String, dynamic>)).toList(),
      lastMessageAtUtc: DateTime.tryParse(data['lastMessageAtUtc']?.toString() ?? ''),
    );
  }
}

class InboxPageResult {
  const InboxPageResult({required this.items, required this.totalPages});
  final List<InboxConversation> items;
  final int totalPages;
  factory InboxPageResult.fromJson(Object? data) {
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Invalid inbox page');
    }
    return InboxPageResult(
      items: (data['items'] as List<dynamic>)
          .map(InboxConversation.fromJson)
          .toList(),
      totalPages: (data['totalPages'] as num).toInt(),
    );
  }
}

class InboxMessage {
  const InboxMessage(
      {required this.id, required this.content, required this.direction, this.createdAt, this.status, this.messageType = '', this.hasAttachment = false,
        this.attachmentName = '', this.attachmentUrl = '', this.attachmentMimeType = ''});
  final int id;
  final String content;
  final Object? direction;
  final DateTime? createdAt;
  final Object? status;
  final String messageType;
  final bool hasAttachment;
  final String attachmentName, attachmentUrl, attachmentMimeType;
  factory InboxMessage.fromJson(Object? data) {
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Invalid message');
    }
    return InboxMessage(
      id: (data['id'] as num).toInt(),
      content: data['content']?.toString() ?? '',
      direction: data['direction'],
      createdAt: DateTime.tryParse(data['createdAt']?.toString() ?? ''),
      status: data['status'],
      messageType: data['messageType']?.toString() ?? '',
      hasAttachment: data['hasAttachment'] == true,
      attachmentName: data['attachmentName']?.toString() ?? '',
      attachmentUrl: data['attachmentUrl']?.toString() ?? '',
      attachmentMimeType: data['attachmentMimeType']?.toString() ?? '',
    );
  }
}

class InboxTag {
  const InboxTag({required this.id, required this.name});
  final int id;
  final String name;
  factory InboxTag.fromJson(Map<String, dynamic> data) => InboxTag(
    id: (data['id'] as num).toInt(),
    name: data['name']?.toString() ?? '',
  );
}

class InboxAssignee {
  const InboxAssignee({required this.id, required this.name});
  final int id;
  final String name;
  factory InboxAssignee.fromJson(Map<String, dynamic> data) => InboxAssignee(
    id: (data['id'] as num).toInt(),
    name: data['name']?.toString() ?? '',
  );
}

class InboxQuickReply {
  const InboxQuickReply({required this.id, required this.title, required this.body});
  final int id;
  final String title;
  final String body;
  factory InboxQuickReply.fromJson(Map<String, dynamic> data) => InboxQuickReply(
    id: (data['id'] as num).toInt(),
    title: data['title']?.toString() ?? '',
    body: data['body']?.toString() ?? '',
  );
}

class InboxHistoryPage {
  const InboxHistoryPage({required this.items, required this.hasMore, this.nextBeforeMessageId});
  final List<InboxMessage> items;
  final bool hasMore;
  final int? nextBeforeMessageId;
  factory InboxHistoryPage.fromJson(Object? data) {
    if (data is! Map || data['items'] is! List) throw const FormatException('Invalid history');
    final items = (data['items'] as List).map(InboxMessage.fromJson).toList();
    items.sort((a, b) => a.id.compareTo(b.id));
    return InboxHistoryPage(items: items, hasMore: data['hasMore'] == true,
      nextBeforeMessageId: (data['nextBeforeMessageId'] as num?)?.toInt());
  }
}
