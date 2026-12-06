import 'package:flutter/material.dart';

/// Static, theme-aware loading placeholders. No animation ticker or dependency.
class _Bone extends StatelessWidget {
  const _Bone({required this.width, required this.height, this.radius = 6});
  final double width, height, radius;

  @override
  Widget build(BuildContext context) => Container(
    width: width, height: height,
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(radius),
    ),
  );
}

/// Matches the real conversation tile: avatar, corner badge, two lines,
/// timestamp, and optional unread count. No fake names or unread values.
class InboxRowSkeleton extends StatelessWidget {
  const InboxRowSkeleton({super.key, this.index = 0});
  final int index;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final compact = MediaQuery.sizeOf(context).width < 340 || scale > 1.35;
    final avatar = compact ? 40.0 : 48.0;
    final badge = compact ? 18.0 : 20.0;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      child: Row(children: [
        SizedBox.square(dimension: avatar, child: Stack(children: [
          _Bone(width: avatar, height: avatar, radius: avatar / 2),
          Positioned(right: 0, bottom: 0, child: Container(
            width: badge, height: badge,
            decoration: BoxDecoration(color: colors.surfaceContainerHighest,
              shape: BoxShape.circle, border: Border.all(color: colors.surface, width: 2)),
          )),
        ])),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          FractionallySizedBox(widthFactor: index.isEven ? .65 : .48,
            child: _Bone(width: double.infinity, height: 15 * scale)),
          const SizedBox(height: 5),
          FractionallySizedBox(widthFactor: index % 3 == 0 ? .88 : .72,
            child: _Bone(width: double.infinity, height: 12 * scale)),
        ])),
        const SizedBox(width: 8),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          _Bone(width: compact ? 34 : 44, height: 11 * scale),
          if (index % 3 == 0) ...[
            const SizedBox(height: 4),
            const _Bone(width: 18, height: 18, radius: 9),
          ],
        ]),
      ]),
    );
  }
}

class InboxListSkeleton extends StatelessWidget {
  const InboxListSkeleton({super.key});
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading conversations', liveRegion: true,
    child: ExcludeSemantics(child: IgnorePointer(child: ListView.builder(
      physics: const NeverScrollableScrollPhysics(),
      itemCount: 14,
      itemBuilder: (_, index) => InboxRowSkeleton(index: index),
    ))),
  );
}

class MessageBubbleSkeleton extends StatelessWidget {
  const MessageBubbleSkeleton({super.key, this.outbound = false, this.long = false});
  final bool outbound, long;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    return Align(
      alignment: outbound ? Alignment.centerRight : Alignment.centerLeft,
      child: FractionallySizedBox(widthFactor: long ? .73 : .49,
        child: Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: colors.surface,
            border: Border.all(color: colors.outlineVariant),
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(13), topRight: const Radius.circular(13),
              bottomLeft: Radius.circular(outbound ? 13 : 3),
              bottomRight: Radius.circular(outbound ? 3 : 13),
            ),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _Bone(width: double.infinity, height: 14 * scale),
            if (long) ...[
              const SizedBox(height: 5),
              FractionallySizedBox(widthFactor: .66, child: _Bone(width: double.infinity, height: 14 * scale)),
            ],
            const SizedBox(height: 5),
            Align(alignment: Alignment.centerRight, child: _Bone(width: 36, height: 9 * scale)),
          ]),
        ),
      ),
    );
  }
}

class ConversationSkeleton extends StatelessWidget {
  const ConversationSkeleton({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading messages', liveRegion: true,
    child: ExcludeSemantics(child: IgnorePointer(child: ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: ListView.builder(
        reverse: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
        itemCount: 12,
        itemBuilder: (_, index) => MessageBubbleSkeleton(
          outbound: index % 3 != 1, long: index.isEven),
      ),
    ))),
  );
}
