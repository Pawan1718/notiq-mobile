import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../auth/auth_controller.dart';
import 'notiq_app_shell.dart';
import '../../features/auth/login_page.dart';
import '../../features/dashboard/dashboard_page.dart';
import '../../features/inbox/inbox_page.dart';
import '../../features/inbox/inbox_repository.dart';
import '../../features/inbox/inbox_models.dart';
import '../../features/inbox/conversation_page.dart';
import '../../features/inbox/widgets/conversation_tile.dart';
import '../../features/contacts/contacts_page.dart';
import '../../features/campaigns/campaigns_page.dart';
import '../../features/more/more_page.dart';
import '../../features/notifications/notification_page.dart';

final _conversationRouteProvider =
    FutureProvider.autoDispose.family<InboxConversation?, int>(
  (ref, id) => ref.watch(inboxRepositoryProvider).findConversationById(id),
);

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
            GoRoute(
              path: '/inbox',
              builder: (_, __) => const InboxPage(),
              routes: [
                GoRoute(
                  path: 'conversation/:id',
                  builder: (context, state) {
                    final id = int.tryParse(state.pathParameters['id'] ?? '');
                    if (id == null) return const InboxPage();
                    // A push tap has only an ID. Resolve the authorized Inbox
                    // record before constructing a reply-capable conversation.
                    return Consumer(builder: (context, ref, _) {
                      final resolved = ref.watch(_conversationRouteProvider(id));
                      return resolved.when(
                        loading: () => const Scaffold(
                          body: Center(child: CircularProgressIndicator()),
                        ),
                        error: (_, __) => Scaffold(
                          appBar: AppBar(title: const Text('Conversation')),
                          body: Center(child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text('Could not load this conversation.'),
                              TextButton(
                                onPressed: () => ref.invalidate(_conversationRouteProvider(id)),
                                child: const Text('Retry'),
                              ),
                            ],
                          )),
                        ),
                        data: (conversation) {
                          if (conversation == null) {
                            return Scaffold(
                              appBar: AppBar(title: const Text('Conversation')),
                              body: const Center(
                                child: Text('This conversation is no longer available.'),
                              ),
                            );
                          }
                          return ConversationPage(
                            conversationId: conversation.id,
                            title: conversationDisplayName(conversation),
                            initialConversation: conversation,
                          );
                        },
                      );
                    });
                  },
                ),
              ],
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/campaigns',
              builder: (_, __) => const CampaignsPage(),
              routes: [
                GoRoute(
                  path: ':id',
                  builder: (context, state) {
                    final id = int.tryParse(state.pathParameters['id'] ?? '');
                    if (id == null) return const CampaignsPage();
                    return CampaignDetailPage(id: id);
                  },
                ),
              ],
            ),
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
