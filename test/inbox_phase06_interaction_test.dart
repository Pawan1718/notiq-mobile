import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notiq_mobile/features/inbox/inbox_models.dart';
import 'package:notiq_mobile/features/inbox/widgets/conversation_timeline.dart';
import 'package:notiq_mobile/features/inbox/widgets/inbox_message_bubble.dart';

InboxMessage msg(int id, {int direction = 1}) => InboxMessage(
  id: id, direction: direction, content: 'Message $id',
  createdAt: DateTime(2026, 12, 6, 10),
);

void main() {
  test('unread boundary counts only known inbound rows', () {
    final items = [msg(1), msg(2, direction: 2), msg(3), msg(4)];
    expect(initialUnreadBoundary(items, 2), 3);
    expect(initialUnreadBoundary(items, 4), isNull);
    expect(initialUnreadBoundary(items, 0), isNull);
  });
  test('local day labels', () {
    final now = DateTime(2026, 12, 6);
    expect(messageDayLabel(now, now: now), 'Today');
    expect(messageDayLabel(DateTime(2026, 12, 5), now: now), 'Yesterday');
    expect(sameMessageDay(now, DateTime(2026, 12, 6, 22)), isTrue);
    expect(sameMessageDay(now, DateTime(2026, 12, 5)), isFalse);
  });
  testWidgets('timeline opens at latest and displays unread boundary', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ConversationTimeline(
      messages: List.generate(30, (i) => msg(i + 1)),
      hasMore: true, loadingOlder: false, searching: false,
      unreadBoundaryId: 29, unreadBoundaryIncomplete: false, jumpRequest: 0,
      hasFreshHistory: true, historyGap: false,
      onLoadOlder: () async {}, onLatestVisible: () {},
    ))));
    await tester.pumpAndSettle();
    expect(find.text('Message 30'), findsOneWidget);
    expect(find.text('Unread messages'), findsOneWidget);
    expect(tester.widget<ListView>(find.byType(ListView)).reverse, isTrue);
  });
  testWidgets('long press exposes copy', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: InboxMessageBubble(message: msg(1)))));
    await tester.longPress(find.text('Message 1'));
    await tester.pumpAndSettle();
    expect(find.text('Copy message'), findsOneWidget);
  });
}
