import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notiq_mobile/features/inbox/inbox_models.dart';
import 'package:notiq_mobile/features/inbox/widgets/inbox_message_bubble.dart';
import 'package:notiq_mobile/features/inbox/widgets/conversation_header.dart';

void main() {
  test('server quote, agent and campaign metadata survive status update', () {
    final message = InboxMessage.fromJson({
      'id': 1, 'direction': 2, 'senderType': 3, 'replyAgentName': 'Agent A',
      'quotedCampaign': {'messageId': 9, 'name': 'Offer', 'preview': 'Hello'},
      'campaignHeader': 'Header', 'campaignButtons': [{'label': 'View'}],
    }).withStatus(8);
    expect(message.senderLabel, 'Agent A');
    expect(message.quotedMessage?.isCampaign, isTrue);
    expect(message.quotedMessage?.label, 'Offer');
    expect(message.campaignButtons, ['View']);
    expect(inboxDeliveryIcon(message.status), Icons.done_all);
    expect(inboxDeliveryIcon(null), isNull);
  });
  testWidgets('message bubble shows quote and AI label without invented status', (tester) async {
    final message = InboxMessage.fromJson({'id': 2, 'direction': 2, 'senderType': 'Bot',
      'content': 'Reply', 'quotedMessage': {'messageId': 1, 'preview': 'Question'}});
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: InboxMessageBubble(message: message))));
    expect(find.text('AI Assistant'), findsOneWidget);
    expect(find.text('Question'), findsOneWidget);
    expect(find.byIcon(Icons.done_all), findsNothing);
    expect(find.byIcon(Icons.done), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('header opens customer details through callback', (tester) async {
    var tapped = false;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ConversationHeader(
      name: 'Customer', channel: 4, mode: 2, onTap: () => tapped = true,
    ))));
    await tester.tap(find.text('Customer'));
    expect(tapped, isTrue);
  });
}
