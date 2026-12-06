import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../inbox_models.dart';

/// Maps only verified inbox channels. Unknown channels never impersonate a brand.
String? channelBadgeAsset(int channel) => switch (channel) {
  InboxChannel.whatsapp => 'assets/icons/channels/whatsapp.svg',
  InboxChannel.instagram => 'assets/icons/channels/instagram.svg',
  InboxChannel.messenger => 'assets/icons/channels/messenger.svg',
  _ => null,
};

class ChannelBadge extends StatelessWidget {
  const ChannelBadge({super.key, required this.channel, this.size = 20});
  final int channel;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    final asset = channelBadgeAsset(channel);
    final background = dark
        ? colors.surfaceContainerHighest
        : asset != null ? Colors.white : colors.surface;
    final borderWidth = dark ? 1.25 : 2.0;
    final inset = borderWidth + 1;
    final fallback = Icon(channel == InboxChannel.website ? Icons.language : Icons.chat_outlined,
      color: dark ? colors.onSurface : colors.primary, size: size - 2 * inset);
    return Semantics(
      label: InboxChannel.label(channel),
      image: true,
      child: ExcludeSemantics(child: Container(
        width: size, height: size,
        decoration: BoxDecoration(
          color: background,
          shape: BoxShape.circle,
          border: Border.all(
            color: dark ? colors.onSurface.withValues(alpha: .65) : colors.surface,
            width: borderWidth,
          ),
        ),
        padding: const EdgeInsets.all(1),
        child: asset == null ? fallback : SvgPicture.asset(asset,
          fit: BoxFit.contain,
          excludeFromSemantics: true,
          placeholderBuilder: (_) => fallback),
      )),
    );
  }
}

/// Shared contact avatar, with a channel-specific mark at bottom right.
class ChannelAvatar extends StatelessWidget {
  const ChannelAvatar({super.key, required this.initials, required this.channel,
    this.size = 48, this.badgeSize = 20});
  final String initials;
  final int channel;
  final double size, badgeSize;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox.square(dimension: size, child: Stack(
      fit: StackFit.expand,
      children: [
        CircleAvatar(backgroundColor: colors.primaryContainer,
          child: Padding(padding: EdgeInsets.all(size * .15),
            child: FittedBox(fit: BoxFit.scaleDown, child: Text(initials,
              style: TextStyle(color: colors.onPrimaryContainer,
                fontWeight: FontWeight.w600, fontSize: size * .34)))),
        ),
        Positioned(right: 0, bottom: 0,
          child: ChannelBadge(channel: channel, size: badgeSize)),
      ],
    ));
  }
}
