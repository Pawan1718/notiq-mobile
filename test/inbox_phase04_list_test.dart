import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notiq_mobile/features/inbox/inbox_models.dart';
import 'package:notiq_mobile/features/inbox/widgets/conversation_tile.dart';

InboxConversation item(int id, {bool pinned = false, String? time, int channel = 4}) =>
    InboxConversation.fromJson({'id': id, 'channel': channel, 'contactName': 'Long Customer Name',
      'lastMessageAtUtc': time, 'isPinned': pinned, 'unreadCount': 2, 'lastMessagePreview': '[image]'});

void main() {
  test('pin survives model copies and realtime patch', () {
    final original = item(1, pinned: true);
    expect(original.withMode(2).isPinned, isTrue);
    expect(applyInboxConversationUpdate(original, {'conversationId': 1, 'unreadCount': 3})?.isPinned, isTrue);
    expect(item(2, channel: 5).canPin, isFalse);
  });
  test('pinned first, then latest, stable ID tie-breaker', () {
    final rows = [item(1, pinned: true, time: '2026-12-01T10:00:00Z'),
      item(2, time: '2026-12-05T10:00:00Z'), item(3, time: '2026-12-05T10:00:00Z')];
    rows.sort(compareInboxConversations);
    expect(rows.map((row) => row.id), [1, 3, 2]);
  });
  test('relative dates use local calendar days', () {
    final now = DateTime(2026, 12, 6, 20);
    expect(formatConversationTime(DateTime(2026, 12, 6, 17, 30), now: now), '5:30 PM');
    expect(formatConversationTime(DateTime(2026, 12, 5), now: now), 'Yesterday');
    expect(formatConversationTime(DateTime(2026, 11, 30), now: now), 'Monday');
    expect(formatConversationTime(DateTime(2026, 11, 28), now: now), '28/11/2026');
  });
  testWidgets('compact row fits narrow width and large text', (tester) async {
    for (final dark in [false, true]) {
      await tester.pumpWidget(MaterialApp(theme: dark ? ThemeData.dark() : ThemeData.light(),
        home: Scaffold(body: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: SizedBox(width: 320, child: ConversationTile(
            item: item(1, pinned: true), busy: false, onTap: () {}, onLongPress: () {},
            unreadBadge: const Text('2'),
          )),
        )),
      ));
      expect(tester.takeException(), isNull);
      expect(find.byIcon(Icons.push_pin), findsOneWidget);
      expect(find.byIcon(Icons.image_outlined), findsOneWidget);
    }
  });
}
