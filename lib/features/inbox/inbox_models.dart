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
      required this.unreadCount, required this.status, required this.mode, required this.assignedUserId, required this.assignedUserName, required this.tags, required this.lastMessageAtUtc, this.isPinned = false, this.slaOverdue = false, this.contactId, this.providerSettingId, this.internalNotes});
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
  final bool isPinned, slaOverdue;
  final int? contactId, providerSettingId;
  final String? internalNotes;
  bool get canUseNotes => channel == InboxChannel.whatsapp;
  bool get canAssist => canCollaborate;
  bool assignedToAnother(int? userId) => assignedUserId != null && assignedUserId != userId;
  bool canReplyAs(int? userId) => canReply && !assignedToAnother(userId);
  bool get canPin => canCollaborate;

  InboxConversation withMode(int value) => InboxConversation(id: id, channel: channel, contactName: contactName, phoneNumber: phoneNumber, preview: preview, unreadCount: unreadCount, status: status, mode: value, assignedUserId: assignedUserId, assignedUserName: assignedUserName, tags: tags, lastMessageAtUtc: lastMessageAtUtc, isPinned: isPinned, slaOverdue: slaOverdue, contactId: contactId, providerSettingId: providerSettingId, internalNotes: internalNotes);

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
      isPinned: data['isPinned'] == true,
      slaOverdue: data['slaOverdue'] == true,
      contactId: int.tryParse('${data['contactId']}'),
      providerSettingId: int.tryParse('${data['providerSettingId']}'),
      internalNotes: data['internalNotes'] is String ? data['internalNotes'] as String : null,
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

class InboxQuotedMessage {
  const InboxQuotedMessage({required this.messageId, required this.label,
    required this.preview, required this.isCampaign});
  final int? messageId;
  final String label, preview;
  final bool isCampaign;
  static InboxQuotedMessage? parse(Object? raw, {bool campaign = false}) {
    if (raw is! Map) return null;
    return InboxQuotedMessage(
      messageId: int.tryParse('${raw['messageId']}'),
      label: (raw['label'] ?? raw['name'] ?? '').toString(),
      preview: (raw['preview'] ?? '').toString(),
      isCampaign: campaign || raw['isCampaign'] == true,
    );
  }
}

class InboxMessage {
  const InboxMessage({
    required this.id, required this.content, required this.direction,
    this.createdAt, this.status, this.messageType = '', this.hasAttachment = false,
    this.attachmentName = '', this.attachmentUrl = '', this.attachmentMimeType = '',
    this.senderType, this.replyAgentName = '', this.quotedMessage,
    this.campaignName = '', this.campaignHeader = '', this.campaignFooter = '',
    this.campaignButtons = const [], this.campaignSentAtUtc,
    this.campaignDeliveredAtUtc, this.campaignReadAtUtc,
  });
  final int id;
  final String content;
  final Object? direction, status, senderType;
  final DateTime? createdAt;
  final String messageType;
  final bool hasAttachment;
  final String attachmentName, attachmentUrl, attachmentMimeType;
  final String replyAgentName, campaignName, campaignHeader, campaignFooter;
  final InboxQuotedMessage? quotedMessage;
  final List<String> campaignButtons;
  final DateTime? campaignSentAtUtc, campaignDeliveredAtUtc, campaignReadAtUtc;
  bool get outbound => const ['2', 'outbound'].contains(direction.toString().toLowerCase());
  bool get isCampaign => messageType.toLowerCase() == 'campaign';
  String? get senderLabel {
    if (isCampaign) return campaignName.isEmpty ? 'Campaign' : 'Campaign · $campaignName';
    return switch (senderType.toString().toLowerCase()) {
      '2' || 'bot' => 'AI Assistant',
      '3' || 'agent' => replyAgentName.trim().isEmpty ? 'Human agent' : replyAgentName,
      '4' || 'system' => 'System',
      _ => null,
    };
  }
  InboxMessage withStatus(Object? value) => InboxMessage(
    id: id, content: content, direction: direction, createdAt: createdAt,
    status: value, messageType: messageType, hasAttachment: hasAttachment,
    attachmentName: attachmentName, attachmentUrl: attachmentUrl,
    attachmentMimeType: attachmentMimeType, senderType: senderType,
    replyAgentName: replyAgentName, quotedMessage: quotedMessage,
    campaignName: campaignName, campaignHeader: campaignHeader, campaignFooter: campaignFooter,
    campaignButtons: campaignButtons, campaignSentAtUtc: campaignSentAtUtc,
    campaignDeliveredAtUtc: campaignDeliveredAtUtc, campaignReadAtUtc: campaignReadAtUtc,
  );

  factory InboxMessage.fromJson(Object? data) {
    if (data is! Map<String, dynamic>) throw const FormatException('Invalid message');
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
      senderType: data['senderType'],
      replyAgentName: data['replyAgentName']?.toString() ?? '',
      quotedMessage: InboxQuotedMessage.parse(data['quotedMessage']) ??
          InboxQuotedMessage.parse(data['quotedCampaign'], campaign: true),
      campaignName: data['campaignName']?.toString() ?? '',
      campaignHeader: data['campaignHeader']?.toString() ?? '',
      campaignFooter: data['campaignFooter']?.toString() ?? '',
      campaignButtons: data['campaignButtons'] is List ? [
        for (final item in data['campaignButtons'] as List)
          if (item is Map && (item['label']?.toString().trim().isNotEmpty ?? false)) item['label'].toString(),
      ] : const [],
      campaignSentAtUtc: DateTime.tryParse(data['campaignSentAtUtc']?.toString() ?? ''),
      campaignDeliveredAtUtc: DateTime.tryParse(data['campaignDeliveredAtUtc']?.toString() ?? ''),
      campaignReadAtUtc: DateTime.tryParse(data['campaignReadAtUtc']?.toString() ?? ''),
    );
  }
}

class InboxAssistResult {
  const InboxAssistResult({required this.suggestedReply, required this.summary,
    required this.intent, required this.nextAction, required this.unavailableReason,
    required this.requiresHumanReview});
  final String suggestedReply, summary, intent, nextAction, unavailableReason;
  final bool requiresHumanReview;
  factory InboxAssistResult.fromJson(Object? raw) {
    if (raw is! Map) throw const FormatException('AI assist response missing');
    return InboxAssistResult(
      suggestedReply: raw['suggestedReply']?.toString() ?? '',
      summary: raw['conversationSummary']?.toString() ?? '',
      intent: raw['customerIntent']?.toString() ?? '',
      nextAction: raw['nextAction']?.toString() ?? '',
      unavailableReason: raw['unavailableReason']?.toString() ?? '',
      requiresHumanReview: raw['requiresHumanReview'] == true,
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
  const InboxQuickReply({required this.id, required this.title, required this.body, this.shortcut = ''});
  final int id;
  final String title;
  final String body;
  final String shortcut;
  factory InboxQuickReply.fromJson(Map<String, dynamic> data) => InboxQuickReply(
    id: (data['id'] as num).toInt(),
    title: data['title']?.toString() ?? '',
    body: data['body']?.toString() ?? '',
    shortcut: data['shortcut']?.toString() ?? '',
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

String? inboxDeliveryLabel(Object? value) => switch (value.toString().toLowerCase()) {
  '1' || 'draft' => 'Draft',
  '2' || 'queued' => 'Queued',
  '3' || 'scheduled' => 'Scheduled',
  '4' || 'sent' => 'Sent',
  '5' || 'delivered' => 'Delivered',
  '6' || 'failed' => 'Failed',
  '7' || 'cancelled' => 'Cancelled',
  '8' || 'read' => 'Read',
  '9' || 'processing' => 'Processing',
  _ => null,
};

/// Ignore stale delivery regressions; a failed/cancelled message may later
/// succeed through the existing server retry flow.
Object? mergeInboxDeliveryStatus(Object? current, Object? incoming) {
  final old = inboxDeliveryLabel(current);
  final next = inboxDeliveryLabel(incoming);
  if (next == null) return current;
  if (old == 'Read') return current;
  if (old == 'Delivered' && next != 'Read') return current;
  if (old == 'Sent' && const ['Draft', 'Queued', 'Scheduled', 'Processing'].contains(next)) return current;
  return incoming;
}

/// Merge only matching, server-supplied collaboration fields.
InboxConversation? applyInboxConversationUpdate(InboxConversation old, Map<String, dynamic> raw) {
  final p = {for (final e in raw.entries) e.key.toLowerCase(): e.value};
  if (int.tryParse('${p['conversationid']}') != old.id) return null;
  try {
    return InboxConversation(
      id: old.id, channel: old.channel,
      contactName: p['contactname']?.toString() ?? old.contactName,
      phoneNumber: p['phonenumber']?.toString() ?? old.phoneNumber,
      preview: p['lastmessagepreview']?.toString() ?? old.preview,
      unreadCount: int.tryParse('${p['unreadcount']}') ?? old.unreadCount,
      status: _enumNumber(p['status'], {'open':1,'resolved':2,'pending':3}, old.status),
      mode: _enumNumber(p['mode'], {'bot':1,'human':2}, old.mode),
      assignedUserId: p.containsKey('assigneduserid') ? int.tryParse('${p['assigneduserid']}') : old.assignedUserId,
      assignedUserName: p.containsKey('assignedusername') ? p['assignedusername']?.toString() : old.assignedUserName,
      tags: p['tags'] is List ? (p['tags'] as List).map((v) {
        final t = {for (final e in (v as Map).entries) e.key.toString().toLowerCase(): e.value};
        return InboxTag.fromJson(t);
      }).toList() : old.tags,
      lastMessageAtUtc: DateTime.tryParse('${p['lastmessageatutc']}') ?? old.lastMessageAtUtc,
      isPinned: p['ispinned'] is bool ? p['ispinned'] as bool : old.isPinned,
      slaOverdue: p['slaoverdue'] is bool ? p['slaoverdue'] as bool : old.slaOverdue,
      contactId: int.tryParse('${p['contactid']}') ?? old.contactId,
      providerSettingId: int.tryParse('${p['providersettingid']}') ?? old.providerSettingId,
      internalNotes: p['internalnotes'] is String ? p['internalnotes'] as String : old.internalNotes,
    );
  } catch (_) { return null; }
}
