import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/auth/auth_controller.dart';

class ChangePasswordPage extends ConsumerStatefulWidget {
  const ChangePasswordPage({super.key});
  @override
  ConsumerState<ChangePasswordPage> createState() => _ChangePasswordPageState();
}
class _ChangePasswordPageState extends ConsumerState<ChangePasswordPage> {
  final form = GlobalKey<FormState>();
  final current = TextEditingController(), next = TextEditingController(), confirm = TextEditingController();
  bool busy = false;
  String? error;
  @override
  void dispose() { current.dispose(); next.dispose(); confirm.dispose(); super.dispose(); }
  Future<void> save() async {
    if (busy || form.currentState?.validate() != true) return;
    setState(() { busy = true; error = null; });
    try {
      final r = await ref.read(apiClientProvider).post<bool>('/api/auth/change-password', {
        'currentPassword': current.text, 'newPassword': next.text, 'confirmPassword': confirm.text,
      }, (raw) => raw == true);
      if (r.data != true) throw StateError('Password change unconfirmed');
      if (!mounted) return;
      current.clear(); next.clear(); confirm.clear();
      await ref.read(authProvider.notifier).logout();
    } catch (_) {
      if (mounted) setState(() => error = 'Password change not confirmed. Check your current password and workspace password rules. If the request may have succeeded, sign in again before retrying.');
    } finally { if (mounted) setState(() => busy = false); }
  }
  @override
  Widget build(BuildContext context) => PopScope(canPop: !busy, child: Scaffold(
    appBar: AppBar(title: const Text('Change password')),
    body: SafeArea(child: Form(key: form, child: ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Changing your password signs you out. Sign in again with your new password.'),
      for (final entry in [(current, 'Current password'), (next, 'New password'), (confirm, 'Confirm new password')])
        Padding(padding: const EdgeInsets.only(top: 12), child: TextFormField(controller: entry.$1,
          obscureText: true, enableSuggestions: false, autocorrect: false, enabled: !busy,
          decoration: InputDecoration(labelText: entry.$2),
          validator: (value) {
            if (value == null || value.isEmpty) return 'Required';
            if (entry.$1 == next && value == current.text) return 'Choose a different password';
            if (entry.$1 == confirm && value != next.text) return 'Passwords do not match';
            return null;
          })),
      if (error != null) Padding(padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
      const SizedBox(height: 16),
      FilledButton(onPressed: busy ? null : save, child: Text(busy ? 'Saving…' : 'Change password')),
    ]))),
  ));
}
