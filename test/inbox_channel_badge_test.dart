import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:notiq_mobile/core/theme/notiq_theme.dart';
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

  testWidgets('channel badges fit the avatar in both themes at supported sizes',
      (tester) async {
    for (final theme in [NotiqTheme.light(), NotiqTheme.darkTheme()]) {
      for (final (avatarSize, badgeSize) in [
        (32.0, 16.0), (38.0, 18.0), (40.0, 18.0), (48.0, 20.0),
      ]) {
        await tester.pumpWidget(MaterialApp(
          theme: theme,
          home: Scaffold(
            body: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final channel in InboxChannel.supported)
                    ChannelAvatar(
                      initials: 'NV',
                      channel: channel,
                      size: avatarSize,
                      badgeSize: badgeSize,
                    ),
                ],
              ),
            ),
          ),
        ));
        await tester.pumpAndSettle();
        final badges = find.byType(ChannelBadge);
        expect(badges, findsNWidgets(InboxChannel.supported.length));
        expect(find.byType(SvgPicture), findsNWidgets(3));
        expect(find.byIcon(Icons.language), findsOneWidget);
        for (var i = 0; i < InboxChannel.supported.length; i++) {
          final avatar = tester.getRect(find.byType(ChannelAvatar).at(i));
          final badge = tester.getRect(badges.at(i));
          expect(badge.size, Size.square(badgeSize));
          expect(badge.bottomRight, avatar.bottomRight);
        }
        expect(tester.takeException(), isNull);
      }
    }
  });
}
