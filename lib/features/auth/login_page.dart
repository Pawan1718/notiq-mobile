import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/theme/notiq_brand.dart';
import '../../core/widgets/notiq_text_field.dart';
import '../../core/widgets/notiq_button.dart';
import 'password_recovery_page.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});
  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;
  bool _prefilled = false;
  bool _showAccounts = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final saved = ref.watch(savedAccountProvider).valueOrNull;
    if (!_prefilled && saved != null) {
      _prefilled = true;
      final email = saved['email']?.toString() ?? '';
      if (_email.text.isEmpty && email.isNotEmpty) {
        _email.text = email;
      }
    }
    final accounts = ref.watch(savedAccountsProvider).valueOrNull ?? <Map<String, dynamic>>[];
    final auth = ref.watch(authProvider);
    final reason = ref.watch(sessionEndReasonProvider);
    final sessionMessage = switch(reason) {
      SessionEndReason.expired => 'Your session expired. Sign in again to continue.',
      SessionEndReason.unauthorized => 'Your session is no longer authorized. Sign in again to continue.',
      SessionEndReason.invalid => 'Your saved session was invalid. Sign in again to continue.',
      _ => null,
    };
    return Scaffold(
        body: SafeArea(
            child: Center(
                child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: 1),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero : const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
          builder: (context, progress, child) => Opacity(
            opacity: progress,
            child: Transform.translate(
              offset: Offset(0, (1 - progress) * 10),
              child: child,
            ),
          ),
          child: Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Center(child: NotiqBrand()),
                const SizedBox(height: 16),
                Text('Welcome back',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 8),
                const Text('Sign in to Notiq',
                    textAlign: TextAlign.center),
                const SizedBox(height: 32),
                if (accounts.isNotEmpty) ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      icon: const Icon(Icons.account_circle_outlined),
                      label: Text(_showAccounts ? 'Hide accounts' : 'Saved accounts'),
                      onPressed: () => setState(() => _showAccounts = !_showAccounts),
                    ),
                  ),
                  AnimatedSize(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero : const Duration(milliseconds: 180),
                    curve: Curves.easeOut,
                    child: _showAccounts ? Column(
                      children: accounts.map((account) {
                        final email = account['email']?.toString() ?? '';
                        return ListTile(
                          dense: true,
                          title: Text(account['name']?.toString() ?? email),
                          subtitle: Text(email),
                          leading: const Icon(Icons.person_outline),
                          onTap: () {
                            _email.text = email;
                            _password.clear();
                            setState(() => _showAccounts = false);
                          },
                          trailing: IconButton(
                            tooltip: 'Forget account',
                            icon: const Icon(Icons.close, size: 20),
                            onPressed: () => ref.read(authProvider.notifier)
                                .forgetSavedAccount(email),
                          ),
                        );
                      }).toList(),
                    ) : const SizedBox.shrink(),
                  ),
                ],
                if (sessionMessage != null && !auth.hasError) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(sessionMessage)),
                NotiqTextField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    label: 'Email',
                    validator: (v) => v != null &&
                            RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                                .hasMatch(v.trim())
                        ? null
                        : 'Enter a valid email'),
                const SizedBox(height: 16),
                NotiqTextField(
                    controller: _password,
                    label: 'Password',
                    obscureText: _obscure,
                    suffixIcon: IconButton(
                            tooltip:
                                _obscure ? 'Show password' : 'Hide password',
                            onPressed: () =>
                                setState(() => _obscure = !_obscure),
                            icon: Icon(_obscure
                                ? Icons.visibility
                                : Icons.visibility_off)),
                    validator: (v) =>
                        (v?.length ?? 0) >= 8 ? null : 'Minimum 8 characters'),
                const SizedBox(height: 20),
                if (auth.hasError)
                  Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                          'Sign in failed. Check your credentials or connection.',
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error))),
                NotiqButton(
                    label: 'Sign in',
                    loading: auth.isLoading,
                    onPressed: auth.isLoading
                        ? null
                        : () async {
                            if (!_form.currentState!.validate()) return;
                            await ref
                                .read(authProvider.notifier)
                                .login(_email.text, _password.text);
                          },
                    ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: auth.isLoading ? null : () =>
                        Navigator.push<void>(context,
                            MaterialPageRoute(builder: (_) =>
                                PasswordRecoveryPage(initialEmail: _email.text))),
                    child: const Text('Forgot password?'),
                  ),
                ),
              ],
            )),
        ),
      ),
    ))));
  }
}
