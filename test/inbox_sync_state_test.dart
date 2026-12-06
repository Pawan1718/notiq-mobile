import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notiq_mobile/core/auth/auth_controller.dart';
import 'package:notiq_mobile/features/inbox/inbox_models.dart';
import 'package:notiq_mobile/features/inbox/inbox_sync_state.dart';

void main() {
  test('session epoch clears old drafts, history and unconfirmed sends', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final old = container.read(inboxSessionCacheProvider);
    old.saveDraft(1, 'draft');
    old.saveHistory(1, const InboxHistoryPage(items: [], hasMore: false));
    old.unconfirmed.add(1);
    container.read(sessionEpochProvider.notifier).state++;
    final fresh = container.read(inboxSessionCacheProvider);
    expect(fresh.drafts, isEmpty);
    expect(fresh.histories, isEmpty);
    expect(fresh.unconfirmed, isEmpty);
    expect(old.drafts, isEmpty);
    old.saveDraft(1, 'late write');
    expect(old.drafts, isEmpty);
  });

  test('history cache is bounded', () {
    final cache = InboxSessionCache();
    for (var i = 0; i < 25; i++) {
      cache.saveHistory(i, const InboxHistoryPage(items: [], hasMore: false));
    }
    expect(cache.histories.length, 20);
    expect(cache.histories.containsKey(0), isFalse);
  });

  test('delivery labels follow Web enum', () {
    expect(inboxDeliveryLabel(4), 'Sent');
    expect(inboxDeliveryLabel('Delivered'), 'Delivered');
    expect(inboxDeliveryLabel(8), 'Read');
    expect(inboxDeliveryLabel(6), 'Failed');
    expect(inboxDeliveryLabel(null), isNull);
  });
}
