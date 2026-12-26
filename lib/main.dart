import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/api/api_config.dart';
import 'core/auth/auth_controller.dart';
import 'core/auth/biometric_lock.dart';
import 'core/router/app_router.dart';
import 'core/notifications/push_service.dart';
import 'core/theme/notiq_theme.dart';
import 'features/more/preferences_help_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  ApiConfig.validate();
  await Firebase.initializeApp();
  runApp(const ProviderScope(child: NotiqApp()));
}

class NotiqApp extends ConsumerStatefulWidget {
  const NotiqApp({super.key});
  @override
  ConsumerState<NotiqApp> createState() => _NotiqAppState();
}

class _NotiqAppState extends ConsumerState<NotiqApp>
    with WidgetsBindingObserver {
  final BiometricLock _biometrics = BiometricLock();
  bool _locked = true;
  bool _checkingLock = true;
  bool _authenticating = false;
  bool _backgrounded = false;
  bool _biometricEnabled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initializeLock();
      unawaited(ref.read(pushServiceProvider).start());
    });
  }

  Future<void> _initializeLock() async {
    try {
      final enabled = await _biometrics.isEnabled();
      if (!mounted) return;
      _biometricEnabled = enabled;
      if (!enabled) {
        setState(() { _locked = false; _checkingLock = false; });
        return;
      }
      // A biometric check never substitutes an authenticated API session.
      final authenticated = await ref.read(authProvider.future);
      if (!mounted) return;
      if (!authenticated) {
        setState(() { _locked = false; _checkingLock = false; });
        return;
      }
      setState(() { _locked = true; _checkingLock = false; });
      await _unlock();
    } catch (_) {
      if (mounted) {
        setState(() { _locked = false; _checkingLock = false; });
      }
    }
  }

  Future<void> _unlock() async {
    if (_authenticating) return;
    _authenticating = true;
    try {
      final allowed = await _biometrics.unlock();
      if (mounted && allowed) setState(() => _locked = false);
    } finally {
      _authenticating = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      if (!_authenticating) _backgrounded = true;
      return;
    }
    if (state != AppLifecycleState.resumed) return;
    unawaited(ref.read(authProvider.notifier).recoverSession());
    if (!_backgrounded || _authenticating) return;
    _backgrounded = false;
    unawaited(_checkForegroundLock());
  }

  Future<void> _checkForegroundLock() async {
    try {
      // Re-read the preference: it can change while the app is running.
      final enabled = await _biometrics.isEnabled();
      if (!mounted) return;
      _biometricEnabled = enabled;
      if (!enabled) {
        if (_locked) setState(() => _locked = false);
        return;
      }
      if (ref.read(authProvider).valueOrNull != true) return;
      setState(() { _locked = true; _checkingLock = false; });
      await _unlock();
    } catch (_) {
      // Keep an already enabled lock closed if preference storage is unavailable.
      if (mounted && _biometricEnabled && ref.read(authProvider).valueOrNull == true) {
        setState(() => _locked = true);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(authProvider, (previous, next) {
      if (next.valueOrNull == true && previous?.valueOrNull != true) {
        unawaited(ref.read(pushServiceProvider).register());
      }
    });
    final authenticated = ref.watch(authProvider).valueOrNull == true;
    return MaterialApp.router(
      key: ValueKey(ref.watch(sessionEpochProvider)),
      title: 'Notiq',
      debugShowCheckedModeBanner: false,
      theme: NotiqTheme.light(),
      darkTheme: NotiqTheme.darkTheme(),
      themeMode: ref.watch(appThemeModeProvider).valueOrNull ?? ThemeMode.system,
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) => Stack(children: [
        if (child != null) child,
        if (_checkingLock || (_locked && authenticated))
          Positioned.fill(
            child: Material(
              color: Theme.of(context).colorScheme.surface,
              child: SafeArea(
                child: Center(
                  child: _checkingLock
                      ? const CircularProgressIndicator()
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.fingerprint, size: 56),
                            const SizedBox(height: 18),
                            Text('Notiq is locked',
                                style: Theme.of(context).textTheme.titleLarge),
                            const SizedBox(height: 20),
                            FilledButton(
                              onPressed: _authenticating ? null : _unlock,
                              child: const Text('Unlock'),
                            ),
                            TextButton(
                              onPressed: () => ref.read(authProvider.notifier).logout(),
                              child: const Text('Sign out'),
                            ),
                          ],
                        ),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}
