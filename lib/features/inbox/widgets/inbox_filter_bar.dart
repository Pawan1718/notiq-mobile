import 'package:flutter/material.dart';
import '../inbox_models.dart';

enum InboxConversationFilter { all, unread, mine, resolved }

/// Keep the same horizontal chip footprint until connection discovery resolves.
/// Decorative, non-interactive, and does not imply any channel is connected.
class InboxChannelFilterSkeleton extends StatelessWidget {
  const InboxChannelFilterSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scale = (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1.0, 2.0).toDouble();
    return Semantics(
      label: 'Loading connected channels',
      liveRegion: true,
      child: ExcludeSemantics(child: IgnorePointer(child: _FilterRow(children: [
        for (final width in [96.0, 86.0, 102.0, 92.0])
          SizedBox(height: 48 + (scale - 1) * 18,
            child: Center(child: Container(
              width: width * scale,
              height: 32 + (scale - 1) * 18,
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: theme.colorScheme.outlineVariant),
              ),
            )),
          ),
      ]))),
    );
  }
}

class InboxChannelFilterBar extends StatelessWidget {
  const InboxChannelFilterBar({super.key, required this.channels,
    required this.counts, required this.selected, required this.onSelected});
  final List<int> channels;
  final Map<int, int>? counts;
  final int? selected;
  final ValueChanged<int?> onSelected;

  @override
  Widget build(BuildContext context) {
    if (channels.length <= 1) return const SizedBox.shrink();
    return _FilterRow(children: [
      for (final channel in <int?>[null, ...channels])
        Builder(builder: (context) {
          final count = channel == null
              ? counts?.values.fold<int>(0, (sum, value) => sum + value)
              : counts?[channel];
          final label = channel == null ? 'All Channels' :
              channel == InboxChannel.website ? 'Website Chat' : InboxChannel.label(channel);
          return ChoiceChip(
            label: Text(count != null && count > 0 ? '$label · ${count > 99 ? '99+' : count}' : label),
            selected: selected == channel,
            onSelected: (_) => onSelected(channel),
            showCheckmark: false,
            visualDensity: VisualDensity.standard,
            materialTapTargetSize: MaterialTapTargetSize.padded,
          );
        }),
    ]);
  }
}

class InboxConversationFilterBar extends StatelessWidget {
  const InboxConversationFilterBar({super.key, required this.selected,
    required this.onSelected, this.extra});
  final InboxConversationFilter selected;
  final ValueChanged<InboxConversationFilter> onSelected;
  final Widget? extra;

  @override
  Widget build(BuildContext context) => _FilterRow(children: [
    for (final filter in InboxConversationFilter.values)
      ChoiceChip(
        label: Text(switch (filter) {
          InboxConversationFilter.all => 'All',
          InboxConversationFilter.unread => 'Unread',
          InboxConversationFilter.mine => 'Assigned to Me',
          InboxConversationFilter.resolved => 'Resolved',
        }),
        selected: selected == filter,
        onSelected: (_) => onSelected(filter),
        visualDensity: VisualDensity.standard,
        materialTapTargetSize: MaterialTapTargetSize.padded,
        showCheckmark: false,
      ),
    if (extra != null) extra!,
  ]);
}

class _FilterRow extends StatelessWidget {
  const _FilterRow({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
    child: Row(children: [
      for (final child in children)
        Padding(padding: const EdgeInsets.only(right: 6), child: child),
    ]),
  );
}
