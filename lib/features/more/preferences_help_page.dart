import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../notifications/notification_repository.dart';
import '../notifications/chat_sounds.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/auth/biometric_lock.dart';
import 'profile_page.dart';

const _storage = FlutterSecureStorage(
  aOptions: AndroidOptions(encryptedSharedPreferences: true),
);
const _themeKey = 'notiq.mobile.appearance';

final appThemeModeProvider =
    AsyncNotifierProvider<AppThemeModeController, ThemeMode>(
  AppThemeModeController.new,
);

class AppThemeModeController extends AsyncNotifier<ThemeMode> {
  @override
  Future<ThemeMode> build() async {
    final value = await _storage.read(key: _themeKey);
    return switch (value) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  Future<void> setMode(ThemeMode mode) async {
    await _storage.write(key: _themeKey, value: mode.name);
    state = AsyncData(mode);
  }
}

final foregroundAlertsProvider = AsyncNotifierProvider<ForegroundAlertsController, bool>(ForegroundAlertsController.new);
class ForegroundAlertsController extends AsyncNotifier<bool> {
  static const key = 'notiq.mobile.foregroundAlerts';
  @override
  Future<bool> build() async => await _storage.read(key: key) != 'false';
  Future<void> setEnabled(bool enabled) async {
    await _storage.write(key: key, value: enabled.toString());
    state = AsyncData(enabled);
  }
}

/// Device-only preference. Background FCM notifications are rendered by
/// Android using backend payload and require Android lock-screen settings.
final hideForegroundPreviewsProvider =
    AsyncNotifierProvider<HideForegroundPreviewsController, bool>(
  HideForegroundPreviewsController.new,
);
class HideForegroundPreviewsController extends AsyncNotifier<bool> {
  static const key = 'notiq.mobile.hideForegroundPreviews';
  @override
  Future<bool> build() async => await _storage.read(key: key) == 'true';
  Future<void> setEnabled(bool enabled) async {
    await _storage.write(key: key, value: enabled.toString());
    state = AsyncData(enabled);
  }
}

class WorkspaceAlertPreferences extends ConsumerStatefulWidget {
  const WorkspaceAlertPreferences({super.key});
  @override
  ConsumerState<WorkspaceAlertPreferences> createState() => _WorkspaceAlertPreferencesState();
}

class _WorkspaceAlertPreferencesState extends ConsumerState<WorkspaceAlertPreferences> {
  bool saving = false;
  Future<void> save(WorkspaceAlertSettings shown, int field, bool enabled) async {
    if (saving || !canEditWorkspaceAlerts(ref.read(accountProfileProvider).valueOrNull?.role)) return;
    setState(() => saving = true);
    try {
      final repo = ref.read(notificationRepositoryProvider);
      final fresh = await repo.settings();
      if (!mounted) return;
      if (fresh.failed != shown.failed || fresh.campaign != shown.campaign || fresh.webhook != shown.webhook) {
        ref.invalidate(workspaceAlertsProvider);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Settings changed. Review and try again.')));
        return;
      }
      await repo.saveSettings(WorkspaceAlertSettings(field == 0 ? enabled : fresh.failed,
        field == 1 ? enabled : fresh.campaign, field == 2 ? enabled : fresh.webhook));
      if (mounted) ref.invalidate(workspaceAlertsProvider);
    } catch (_) {
      if (mounted) {
        ref.invalidate(workspaceAlertsProvider);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Save not confirmed. Check settings before retrying.')));
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }
  @override
  Widget build(BuildContext context) {
    final canEdit = canEditWorkspaceAlerts(ref.watch(accountProfileProvider).valueOrNull?.role);
    final settings = ref.watch(workspaceAlertsProvider);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Workspace notifications', style: Theme.of(context).textTheme.titleMedium),
      Text(canEdit ? 'Changes apply to everyone in this workspace.' : 'Only workspace Owners and Admins can edit these settings.'),
      if (saving) const LinearProgressIndicator(),
      settings.when(loading: () => const LinearProgressIndicator(),
        error: (_, __) => TextButton(onPressed: () => ref.invalidate(workspaceAlertsProvider), child: const Text('Retry workspace settings')),
        data: (value) => Column(children: [
          for (final option in [(0, 'Failed messages', value.failed), (1, 'Completed campaigns', value.campaign), (2, 'Provider webhook issues', value.webhook)])
            SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(option.$2), value: option.$3,
              onChanged: canEdit && !saving ? (enabled) => save(value, option.$1, enabled) : null),
        ])),
    ]);
  }
}

class PreferencesPage extends ConsumerWidget {
  const PreferencesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(appThemeModeProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Preferences')),
      body: current.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => Center(child: TextButton(
          onPressed: () => ref.invalidate(appThemeModeProvider),
          child: const Text('Unable to load preferences. Retry'),
        )),
        data: (mode) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('Appearance', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            for (final option in ThemeMode.values)
              ListTile(
                leading: Icon(option == mode
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked),
                title: Text(switch (option) {
                  ThemeMode.system => 'Use device setting',
                  ThemeMode.light => 'Light',
                  ThemeMode.dark => 'Dark',
                }),
                onTap: () async {
                  try {
                    await ref.read(appThemeModeProvider.notifier).setMode(option);
                  } catch (_) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Could not save preference')),
                      );
                    }
                  }
                },
              ),
            const SizedBox(height: 16),
            const Text('Appearance is saved on this device.'),
            const Divider(height: 32),
            Text('Device alerts', style: Theme.of(context).textTheme.titleMedium),
            ref.watch(foregroundAlertsProvider).when(
              loading: () => const LinearProgressIndicator(),
              error: (_, __) => TextButton(onPressed: () => ref.invalidate(foregroundAlertsProvider), child: const Text('Retry alert preference')),
              data: (enabled) => SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Foreground alerts'),
                subtitle: const Text('Show chat and workspace alerts while the app is open.'),
                value: enabled, onChanged: (value) async {
                  try { await ref.read(foregroundAlertsProvider.notifier).setEnabled(value); }
                  catch (_) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not save preference'))); }
                }),
            ),
            ref.watch(hideForegroundPreviewsProvider).when(
              loading: () => const LinearProgressIndicator(),
              error: (_, __) => TextButton(
                onPressed: () => ref.invalidate(hideForegroundPreviewsProvider),
                child: const Text('Retry preview privacy preference'),
              ),
              data: (hidden) => SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Hide foreground message previews'),
                subtitle: const Text('Show a generic alert instead of customer names and messages while Notiq is open. For background or lock-screen previews, use Android notification privacy settings.'),
                value: hidden,
                onChanged: (value) async {
                  try {
                    await ref.read(hideForegroundPreviewsProvider.notifier).setEnabled(value);
                  } catch (_) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Could not save preview preference')),
                      );
                    }
                  }
                },
              ),
            ),
            const Divider(height: 32),
            ref.watch(chatSoundsProvider).when(
              loading: () => const LinearProgressIndicator(),
              error: (_, __) => TextButton(
                onPressed: () => ref.invalidate(chatSoundsProvider),
                child: const Text('Retry chat sound preference'),
              ),
              data: (enabled) => SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('In-app chat sounds'),
                subtitle: const Text('Play a soft sound for incoming messages and confirmed replies in an open chat.'),
                value: enabled,
                onChanged: (value) async {
                  try {
                    await ref.read(chatSoundsProvider.notifier).setEnabled(value);
                  } catch (_) {
                    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Could not save chat sound preference')),
                    );
                  }
                },
              ),
            ),
            const Divider(height: 32),
            const _BiometricLockSetting(),
            const WorkspaceAlertPreferences(),
            const Divider(height: 32),
            ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.person_outline),
              title: const Text('Account settings'), trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ProfilePage()))),
          ],
        ),
      ),
    );
  }
}

class HelpSupportPage extends StatelessWidget {
  const HelpSupportPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Help & support')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Need help?', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 12),
        const ListTile(
          leading: Icon(Icons.sync_problem_outlined),
          title: Text('Connection problem'),
          subtitle: Text('Check your network and retry the screen.'),
        ),
        const Divider(height: 1),
        const ListTile(
          leading: Icon(Icons.shield_outlined),
          title: Text('Access denied'),
          subtitle: Text('Some workspace data requires Owner or Admin access.'),
        ),
        const Divider(height: 1),
        const ListTile(
          leading: Icon(Icons.help_outline),
          title: Text('Advanced settings'),
          subtitle: Text('Use Notiq Web for configuration and administration.'),
        ),
        const SizedBox(height: 16),
        const SelectableText(
          'Project documentation: https://github.com/Pawan1718/Notiq',
        ),
      ],
    ),
  );
}

class _BiometricLockSetting extends StatefulWidget {
  const _BiometricLockSetting();

  @override
  State<_BiometricLockSetting> createState() => _BiometricLockSettingState();
}

class _BiometricLockSettingState extends State<_BiometricLockSetting> {
  final BiometricLock _lock = BiometricLock();
  bool? _enabled;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final enabled = await _lock.isEnabled();
      if (mounted) setState(() => _enabled = enabled);
    } catch (_) {
      if (mounted) setState(() => _enabled = false);
    }
  }

  Future<void> _setEnabled(bool enabled) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      if (enabled) {
        if (!await _lock.enable()) return;
      } else {
        await _lock.disable();
      }
      if (mounted) setState(() => _enabled = enabled);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Biometric lock could not be updated.')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => _enabled == null
      ? const SizedBox.shrink()
      : SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Biometric app lock'),
          subtitle: const Text('Require fingerprint or face authentication to unlock Notiq.'),
          value: _enabled!,
          onChanged: _saving ? null : _setEnabled,
        );
}
