import 'package:flutter/material.dart';
import '../inbox_models.dart';

enum InboxConversationFilter { all, unread, mine, resolved }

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
