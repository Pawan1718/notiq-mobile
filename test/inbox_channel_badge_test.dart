import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:notiq_mobile/features/inbox/inbox_models.dart';
import 'package:notiq_mobile/features/inbox/widgets/channel_badge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('only supported brand channels map to their own local asset', () async {
    expect(channelBadgeAsset(InboxChannel.whatsapp), 'assets/icons/channels/whatsapp.svg');
    expect(channelBadgeAsset(InboxChannel.instagram), 'assets/icons/channels/instagram.svg');
    expect(channelBadgeAsset(InboxChannel.messenger), 'assets/icons/channels/messenger.svg');
    expect(channelBadgeAsset(InboxChannel.website), isNull);
    expect(channelBadgeAsset(-1), isNull);
    for (final channel in [InboxChannel.whatsapp, InboxChannel.instagram, InboxChannel.messenger]) {
      expect(await rootBundle.loadString(channelBadgeAsset(channel)!), contains('<svg'));
    }
  });
}
