import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/auth/auth_controller.dart';
import 'readonly_catalog_pages.dart';
import 'workspace_read_pages.dart';
import 'preferences_help_page.dart';
import 'profile_page.dart';
import 'quick_replies_page.dart';
import '../notifications/notification_page.dart';

/// Business tools directory; only implemented destinations are shown.
class MorePage extends ConsumerWidget {
  const MorePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final profile = ref.watch(accountProfileProvider).valueOrNull;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: const Text('Tools'),
        actions: const [NotificationBell()],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: theme.dividerColor),
              ),
              child: Row(children: [
                CircleAvatar(
                  backgroundColor: colors.primaryContainer,
                  child: Icon(Icons.business_outlined, color: colors.onPrimaryContainer),
                ),
                const SizedBox(width: 12),
                Expanded(child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(profile?.name.isNotEmpty == true ? profile!.name : 'Notiq user', style: theme.textTheme.titleMedium),
                    Text(profile?.email ?? '',
                      style: theme.textTheme.bodySmall),
                  ],
                )),
              ]),
            ),
            const SizedBox(height: 24),
            _MenuSection(
              title: 'Messaging tools',
              items: const [
                _MenuItem('Templates', Icons.article_outlined,
                  'Message templates', page: TemplateCatalogPage()),
                _MenuItem('Quick Replies', Icons.flash_on_outlined,
                  'Saved replies', page: QuickRepliesPage()),
              ],
            ),
            const SizedBox(height: 22),
            _MenuSection(
              title: 'Business management',
              items: [
                _MenuItem('Dashboard', Icons.dashboard_outlined,
                  'Workspace overview', route: '/more/dashboard'),
                _MenuItem('Team members', Icons.group_outlined,
                  'Workspace access', page: TeamReadPage()),
                _MenuItem('Connected Channels', Icons.settings_input_component_outlined,
                  'Provider status · manage on web', page: ProviderCatalogPage()),
                _MenuItem('My profile', Icons.person_outline_rounded,
                  'Personal information', page: const ProfilePage()),
                _MenuItem('Settings', Icons.tune_rounded,
                  'Appearance & notifications', page: PreferencesPage()),
                const _MenuItem('Notifications', Icons.notifications_outlined,
                  'Workspace alerts', route: '/notifications'),
              ],
            ),
            const SizedBox(height: 22),
            _MenuSection(
              title: 'Workspace information',
              items: [
                _MenuItem('Roles & permissions', Icons.admin_panel_settings_outlined,
                  'Access control', page: RolesReadPage()),
                _MenuItem('Plan & billing', Icons.credit_card_outlined,
                  'Subscription details', page: SubscriptionReadPage()),
                _MenuItem('Usage & costs', Icons.bar_chart_outlined,
                  'Communication usage', page: UsageReadPage()),
              ],
            ),
            const SizedBox(height: 22),
            _MenuSection(
              title: 'Support',
              items: [
                _MenuItem('Help & support', Icons.help_outline_rounded,
                  'Support resources', page: HelpSupportPage()),
              ],
            ),
            const SizedBox(height: 20),
            TextButton.icon(
              onPressed: () => ref.read(authProvider.notifier).logout(),
              icon: const Icon(Icons.switch_account_outlined),
              label: const Text('Switch account'),
            ),
            OutlinedButton.icon(
              onPressed: () => ref.read(authProvider.notifier).logout(),
              icon: Icon(Icons.logout_rounded, color: colors.error),
              label: Text('Sign out', style: TextStyle(color: colors.error)),
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuItem {
  const _MenuItem(this.title, this.icon, this.subtitle, {this.page, this.route})
      : assert((page == null) != (route == null));
  final String title;
  final IconData icon;
  final String subtitle;
  final Widget? page;
  final String? route;
}

class _MenuSection extends StatelessWidget {
  const _MenuSection({required this.title, required this.items});
  final String title;
  final List<_MenuItem> items;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 10),
          child: Text(title, style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          )),
        ),
        Material(
          color: colors.surface,
          shape: RoundedRectangleBorder(
            side: BorderSide(color: theme.dividerColor),
            borderRadius: BorderRadius.circular(16),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            for (var index = 0; index < items.length; index++) ...[
              if (index > 0) const Divider(height: 1, indent: 54),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                dense: true,
                leading: Icon(items[index].icon, color: colors.primary, size: 21),
                title: Text(items[index].title,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w500,
                  )),
                subtitle: Text(items[index].subtitle,
                  style: theme.textTheme.bodySmall),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () {
                  final item = items[index];
                  if (item.route != null) {
                    if (item.route == '/notifications') { context.push(item.route!); }
                    else { context.go(item.route!); }
                  } else {
                    Navigator.of(context, rootNavigator: true).push<void>(
                      MaterialPageRoute(builder: (_) => item.page!),
                    );
                  }
                },
              ),
            ],
          ]),
        ),
      ],
    );
  }
}
