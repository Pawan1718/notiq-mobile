import 'package:flutter/material.dart';

/// Presentation only; counts are supplied by the existing unified inbox API.
class NotiqBottomNavigation extends StatelessWidget {
  const NotiqBottomNavigation({
    super.key,
    required this.selectedIndex,
    required this.unreadCount,
    required this.onSelected,
  });

  final int selectedIndex;
  final int? unreadCount;
  final ValueChanged<int> onSelected;

  Widget _chatIcon(IconData icon) {
    final count = unreadCount;
    if (count == null || count <= 0) return Icon(icon);
    return Badge(
      label: Text(count > 99 ? '99+' : '$count',
        semanticsLabel: '$count unread messages'),
      child: Icon(icon),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
    return NavigationBar(
      height: (64 + (scale - 1).clamp(0.0, 1.0) * 18).toDouble(),
      labelBehavior: scale > 1.5 ? NavigationDestinationLabelBehavior.onlyShowSelected : NavigationDestinationLabelBehavior.alwaysShow,
      elevation: 0,
      selectedIndex: selectedIndex,
      onDestinationSelected: onSelected,
      destinations: [
        NavigationDestination(
          icon: _chatIcon(Icons.chat_bubble_outline),
          selectedIcon: _chatIcon(Icons.chat_bubble),
          label: 'Chats',
        ),
        const NavigationDestination(
          icon: Icon(Icons.campaign_outlined),
          selectedIcon: Icon(Icons.campaign),
          label: 'Campaigns',
        ),
        const NavigationDestination(
          icon: Icon(Icons.people_outline),
          selectedIcon: Icon(Icons.people),
          label: 'Audience',
        ),
        const NavigationDestination(
          icon: Icon(Icons.grid_view_outlined),
          selectedIcon: Icon(Icons.grid_view_rounded),
          label: 'Tools',
        ),
      ],
    );
  }
}
