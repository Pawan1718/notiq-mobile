import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notiq_mobile/core/theme/notiq_theme.dart';
import 'package:notiq_mobile/core/router/notiq_bottom_navigation.dart';
import 'package:notiq_mobile/features/inbox/widgets/message_composer.dart';
import 'package:notiq_mobile/features/inbox/widgets/conversation_tile.dart';
import 'package:notiq_mobile/features/inbox/inbox_models.dart';

double contrast(Color a, Color b) {
  final l1 = a.computeLuminance(), l2 = b.computeLuminance();
  return l1 > l2 ? (l1 + .05) / (l2 + .05) : (l2 + .05) / (l1 + .05);
}

void main() {
  test('outgoing bubble text and read receipt contrast', () {
    for (final theme in [NotiqTheme.light(), NotiqTheme.darkTheme()]) {
      final colors = theme.colorScheme;
      expect(contrast(NotiqTheme.outgoingText(colors), NotiqTheme.outgoingBubble(colors)), greaterThanOrEqualTo(4.5));
      expect(contrast(NotiqTheme.readReceipt(colors), NotiqTheme.outgoingBubble(colors)), greaterThanOrEqualTo(3));
    }
  });
  testWidgets('narrow composer keeps send and tools at increased text scale', (tester) async {
    final controller = TextEditingController(text: 'Hello');
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(theme: NotiqTheme.light(), home: MediaQuery(
      data: const MediaQueryData(size: Size(320, 640), textScaler: TextScaler.linear(1.5)),
      child: Scaffold(body: Center(child: SizedBox(width: 320, child: MessageComposer(
        controller: controller, enabled: true, busy: false, sending: false, blocked: false,
        dictating: false, startingDictation: false, hint: 'Message', onSend: () {}, onAttachment: () {},
      )))),
    )));
    expect(find.byTooltip('Send reply'), findsOneWidget);
    expect(find.byTooltip('Message tools'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
