import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/api/api_config.dart';
import 'core/auth/auth_controller.dart';
import 'core/router/app_router.dart';
import 'core/theme/notiq_theme.dart';
import 'features/more/preferences_help_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  ApiConfig.validate();
  runApp(const ProviderScope(child: NotiqApp()));
}

class NotiqApp extends ConsumerStatefulWidget {
  const NotiqApp({super.key});
  @override
  ConsumerState<NotiqApp> createState() => _NotiqAppState();
}
class _NotiqAppState extends ConsumerState<NotiqApp> with WidgetsBindingObserver {
  @override
  void initState() { super.initState(); WidgetsBinding.instance.addObserver(this); }
  @override
  void dispose() { WidgetsBinding.instance.removeObserver(this); super.dispose(); }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) ref.read(authProvider.notifier).checkSession();
  }
  @override
  Widget build(BuildContext context) => MaterialApp.router(
        key: ValueKey(ref.watch(sessionEpochProvider)),
        title: 'Notiq',
        debugShowCheckedModeBanner: false,
        theme: NotiqTheme.light(),
        darkTheme: NotiqTheme.darkTheme(),
        themeMode: ref.watch(appThemeModeProvider).valueOrNull ?? ThemeMode.system,
        routerConfig: ref.watch(routerProvider),
      );
}
