import 'package:flutter_test/flutter_test.dart';
import 'package:notiq_mobile/features/inbox/inbox_models.dart';

void main() {
  test('assignment restrictions and notes survive mode change', () {
    final item = InboxConversation.fromJson({
      'id': 1, 'channel': 4, 'mode': 2, 'assignedUserId': 8, 'internalNotes': 'Private',
    });
    expect(item.canReplyAs(8), isTrue);
    expect(item.canReplyAs(9), isFalse);
    expect(item.canReplyAs(null), isFalse);
    expect(item.withMode(1).internalNotes, 'Private');
    expect(item.withMode(1).canReplyAs(8), isFalse);
    expect(item.canUseNotes, isTrue);
    final website = InboxConversation.fromJson({'id':2, 'channel':5});
    expect(website.canUseNotes, isFalse);
    expect(website.canAssist, isFalse);
  });
  test('AI assist requires explicit human review flag', () {
    expect(InboxAssistResult.fromJson({'suggestedReply':'Draft','requiresHumanReview':true}).requiresHumanReview, isTrue);
    expect(InboxAssistResult.fromJson({'suggestedReply':'Draft'}).requiresHumanReview, isFalse);
  });
}
