import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notiq_mobile/features/inbox/inbox_channel_availability.dart';
import 'package:notiq_mobile/features/inbox/widgets/inbox_filter_bar.dart';

void main() {
  test('only enabled and configured WhatsApp providers qualify', () {
    expect(hasConnectedWhatsApp([
      {'channel': 4, 'isEnabled': true, 'isConfigured': false},
      {'channel': 3, 'isEnabled': true, 'isConfigured': true},
    ]), isFalse);
    expect(hasConnectedWhatsApp([
      {'channel': 'WhatsApp', 'isEnabled': true, 'isConfigured': true},
    ]), isTrue);
  });
  test('connection discovery respects tenant roles', () {
    expect(isInboxOwner(1), isTrue);
    expect(isInboxOwner('Owner'), isTrue);
    expect(isInboxOwner(2), isFalse);
    expect(canInspectWebsiteWidgets(2), isTrue);
    expect(canInspectWebsiteWidgets(3), isFalse);
  });
  testWidgets('single and multiple channels show filters and server counts', (tester) async {
    Widget page(List<int> channels) => MaterialApp(home: Scaffold(
      body: InboxChannelFilterBar(channels: channels, counts: const {4: 7, 6: 2},
        selected: null, onSelected: (_) {}),
    ));
    await tester.pumpWidget(page([4]));
    expect(find.byType(ChoiceChip), findsNWidgets(2));
    expect(find.text('WhatsApp · 7'), findsOneWidget);
    await tester.pumpWidget(page([4, 6]));
    expect(find.text('WhatsApp · 7'), findsOneWidget);
    expect(find.text('Instagram · 2'), findsOneWidget);
    expect(find.text('All Channels · 9'), findsOneWidget);
    expect(find.text('Messenger'), findsNothing);
  });
  testWidgets('only supported conversation filters and callback', (tester) async {
    InboxConversationFilter? tapped;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body:
      InboxConversationFilterBar(selected: InboxConversationFilter.all,
        onSelected: (value) => tapped = value),
    )));
    expect(find.text('Groups'), findsNothing);
    expect(find.text('Favourites'), findsNothing);
    await tester.tap(find.text('Assigned to Me'));
    expect(tapped, InboxConversationFilter.mine);
  });
}
