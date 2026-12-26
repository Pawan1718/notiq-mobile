import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notiq_mobile/features/inbox/widgets/message_composer.dart';
import 'package:notiq_mobile/features/inbox/approved_template_repository.dart';
import 'package:notiq_mobile/features/inbox/inbox_sync_state.dart';

void main() {
  test('composer refuses empty or blocked sends', () {
    expect(composerCanSend(text: ' ', hasAttachment: false, enabled: true, busy: false, blocked: false), isFalse);
    expect(composerCanSend(text: '', hasAttachment: true, enabled: true, busy: false, blocked: false), isTrue);
    expect(composerCanSend(text: 'Hi', hasAttachment: false, enabled: true, busy: false, blocked: true), isFalse);
  });
  test('emoji replaces selected text', () {
    final c = TextEditingController(text: 'Hello');
    c.selection = const TextSelection(baseOffset: 0, extentOffset: 5);
    insertComposerText(c, '👍');
    expect(c.text, '👍');
    c.dispose();
  });
  testWidgets('sending keeps editor focus and disables another send', (tester) async {
    final controller = TextEditingController(text: 'Reply');
    final focus = FocusNode();
    Widget page(bool sending) => MaterialApp(
      home: Scaffold(
        body: MessageComposer(
          controller: controller,
          focusNode: focus,
          enabled: true,
          busy: sending,
          sending: sending,
          blocked: false,
          dictating: false,
          startingDictation: false,
          hint: 'Message',
          onSend: () {},
        ),
      ),
    );

    await tester.pumpWidget(page(false));
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(focus.hasFocus, isTrue);

    await tester.pumpWidget(page(true));
    expect(focus.hasFocus, isTrue);
    final sendButton = find.byWidgetPredicate(
      (widget) => widget is IconButton && widget.tooltip == 'Sending reply',
    );
    expect(tester.widget<IconButton>(sendButton).onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'Next draft');
    expect(controller.text, 'Next draft');

    await tester.pumpWidget(const SizedBox.shrink());
    focus.dispose();
    controller.dispose();
  });

  test('reply lock settles across reopening and holds only uncertain sends', () async {
    final cache = InboxSessionCache();
    expect(cache.beginReply(1), isTrue);
    final pending = cache.pendingReply(1)!;
    expect(cache.beginReply(1), isFalse);
    expect(cache.unconfirmed, isEmpty);

    cache.finishReply(1, uncertain: false);
    await pending;
    expect(cache.pendingReply(1), isNull);
    expect(cache.beginReply(1), isTrue);

    cache.finishReply(1, uncertain: true);
    expect(cache.pendingReply(1), isNull);
    expect(cache.beginReply(1), isFalse);
    cache.unconfirmed.remove(1);
    expect(cache.beginReply(1), isTrue);
  });

  test('template send lock prevents duplicates', () {
    final cache = InboxSessionCache();
    expect(cache.beginTemplateAttempt(1), isTrue);
    expect(cache.beginTemplateAttempt(2), isFalse);
    cache.finishTemplateAttempt(confirmed: false);
    expect(cache.beginTemplateAttempt(2), isFalse);
    cache.acknowledgeTemplateAttempt();
    expect(cache.beginTemplateAttempt(2), isTrue);
    cache.finishTemplateAttempt(confirmed: true);
    expect(cache.templateAttempt, isNull);
  });
  test('rejects stale or unapproved templates and parses variable templates', () {
    final now = DateTime.utc(2026, 12, 6);
    final raw = <String, dynamic>{
      'id': 1, 'providerSettingId': 2, 'status': 'APPROVED',
      'isSendCompatible': true, 'lastSyncedAtUtc': now.toIso8601String(),
      'category': 'UTILITY', 'componentsJson': '[{"type":"BODY","text":"Hello"}]',
    };
    expect(ApprovedTextTemplate.parse(raw, 2, now: now), isNotNull);
    expect(ApprovedTextTemplate.parse({...raw, 'status': 'PENDING'}, 2, now: now), isNull);
    final withVar = ApprovedTextTemplate.parse({...raw, 'componentsJson': '[{"type":"BODY","text":"Hello {{1}}"}]'}, 2, now: now);
    expect(withVar, isNotNull);
    expect(withVar!.bodyPlaceholders, ['1']);
    expect(ApprovedTextTemplate.parse(raw, 2, now: now.add(const Duration(days: 2))), isNull);
  });
}
