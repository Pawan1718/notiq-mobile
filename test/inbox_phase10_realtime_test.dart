import 'package:flutter_test/flutter_test.dart';
import 'package:notiq_mobile/core/realtime/inbox_realtime_service.dart';
import 'package:notiq_mobile/features/inbox/inbox_models.dart';

void main() {
  test('event deduplication expires and resets', () {
    final dedupe = InboxEventDeduplicator();
    final now = DateTime.utc(2026, 12, 6);
    expect(dedupe.accept('message:1', now: now), isTrue);
    expect(dedupe.accept('message:1', now: now), isFalse);
    expect(dedupe.accept('message:2', now: now), isTrue);
    expect(dedupe.accept('message:1', now: now.add(const Duration(seconds: 3))), isTrue);
    dedupe.clear();
    expect(dedupe.accept('message:1', now: now), isTrue);
  });
  test('typing and delivery-only events do not refresh unread counts', () {
    expect(const InboxRealtimeEvent(1, requiresSync: false, typing: true).affectsUnread, isFalse);
    expect(const InboxRealtimeEvent(1, messageId: 2, messageStatus: 8).affectsUnread, isFalse);
    expect(const InboxRealtimeEvent(1, messageId: 2, messageChanged: true).affectsUnread, isTrue);
    expect(const InboxRealtimeEvent(null).affectsUnread, isTrue);
  });
  test('confirmed delivery and read cannot regress from stale event', () {
    expect(mergeInboxDeliveryStatus(8, 5), 8);
    expect(mergeInboxDeliveryStatus(5, 4), 5);
    expect(mergeInboxDeliveryStatus(4, 2), 4);
    expect(mergeInboxDeliveryStatus(5, 8), 8);
    expect(mergeInboxDeliveryStatus(6, 4), 4);
    expect(mergeInboxDeliveryStatus(null, 'unknown'), isNull);
  });
}
