import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../auth/auth_controller.dart';
import 'notiq_app_shell.dart';
import '../../features/auth/login_page.dart';
import '../../features/dashboard/dashboard_page.dart';
import '../../features/inbox/inbox_page.dart';
import '../../features/contacts/contacts_page.dart';
import '../../features/campaigns/campaigns_page.dart';
import '../../features/more/more_page.dart';
import '../../features/notifications/notification_page.dart';

final routerProvider = Provider<GoRouter>((ref) {
  ref.watch(sessionEpochProvider);
  final notifier = ValueNotifier<int>(0);
  ref.listen(authProvider, (_, __) => notifier.value++);
  ref.onDispose(notifier.dispose);

  final router = GoRouter(
    initialLocation: '/inbox',
    refreshListenable: notifier,
    redirect: (context, state) {
      final auth = ref.read(authProvider);
      final loggedIn = auth.valueOrNull == true;
      final atLogin = state.matchedLocation == '/login';
      if (auth.isLoading && auth.valueOrNull == null) {
        return atLogin || state.matchedLocation == '/loading' ? null : '/loading';
      }
      if (!loggedIn && !atLogin) return '/login';
      if (loggedIn && (atLogin || state.matchedLocation == '/loading')) {
        return '/inbox';
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/loading',
        builder: (_, __) => const Scaffold(
          body: Center(child: CircularProgressIndicator()),
        ),
      ),
      GoRoute(path: '/login', builder: (_, __) => const LoginPage()),
      GoRoute(path: '/notifications', builder: (_, __) => const NotificationsPage()),
      // Keep the legacy dashboard URL working without a fifth tab.
      GoRoute(path: '/dashboard', redirect: (_, __) => '/more/dashboard'),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            NotiqAppShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(path: '/inbox', builder: (_, __) => const InboxPage()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/campaigns', builder: (_, __) => const CampaignsPage()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/contacts', builder: (_, __) => const ContactsPage()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/more',
              builder: (_, __) => const MorePage(),
              routes: [
                GoRoute(path: 'dashboard', builder: (_, __) => const DashboardPage()),
              ],
            ),
          ]),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
