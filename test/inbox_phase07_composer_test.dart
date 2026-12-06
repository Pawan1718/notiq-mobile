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
  test('rejects stale, variable or unapproved templates', () {
    final now = DateTime.utc(2026, 12, 6);
    final raw = <String, dynamic>{
      'id': 1, 'providerSettingId': 2, 'status': 'APPROVED',
      'isSendCompatible': true, 'lastSyncedAtUtc': now.toIso8601String(),
      'category': 'UTILITY', 'componentsJson': '[{"type":"BODY","text":"Hello"}]',
    };
    expect(ApprovedTextTemplate.parse(raw, 2, now: now), isNotNull);
    expect(ApprovedTextTemplate.parse({...raw, 'status': 'PENDING'}, 2, now: now), isNull);
    expect(ApprovedTextTemplate.parse({...raw, 'componentsJson': '[{"type":"BODY","text":"Hello {{1}}"}]'}, 2, now: now), isNull);
    expect(ApprovedTextTemplate.parse(raw, 2, now: now.add(const Duration(days: 2))), isNull);
  });
}
