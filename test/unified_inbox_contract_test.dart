import 'package:flutter_test/flutter_test.dart';
import 'package:notiq_mobile/features/inbox/inbox_models.dart';
import 'package:notiq_mobile/features/inbox/inbox_repository.dart';

void main() {
  test('channel identifiers match the existing web contract', () {
    expect(InboxChannel.parse('WhatsApp'), 4);
    expect(InboxChannel.parse('Website'), 5);
    expect(InboxChannel.parse('InstagramDm'), 6);
    expect(InboxChannel.parse('FacebookMessenger'), 8);
    expect(InboxChannel.parse(null), 0);
    expect(() => inboxActionPath(0), throwsUnsupportedError);
    expect(inboxActionPath(4), inboxBasePath);
    expect(inboxActionPath(5), websitePath);
    expect(inboxActionPath(6), instagramPath);
    expect(inboxActionPath(8), messengerPath);
  });

  test('history reads the page envelope and preserves chronological id order', () {
    final page = InboxHistoryPage.fromJson({
      'items': [{'id': 4}, {'id': 2}],
      'hasMore': true, 'nextBeforeMessageId': 2,
    });
    expect(page.items.map((m) => m.id), [2, 4]);
    expect(page.hasMore, isTrue);
    expect(page.nextBeforeMessageId, 2);
  });
}
