import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/theme/notiq_brand.dart';
import '../../core/widgets/notiq_button.dart';
import '../../core/widgets/notiq_text_field.dart';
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

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _chooseSavedAccount(List<Map<String, dynamic>> accounts) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final account in accounts)
              ListTile(
                title: Text(account['name']?.toString().isNotEmpty == true
                    ? account['name'].toString()
                    : account['email']?.toString() ?? ''),
                subtitle: Text(account['email']?.toString() ?? ''),
                onTap: () {
                  _email.text = account['email']?.toString() ?? '';
                  _password.clear();
                  Navigator.pop(sheetContext);
                },
                trailing: IconButton(
                  tooltip: 'Forget account',
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () async {
                    await ref.read(authProvider.notifier).forgetSavedAccount(
                      account['email']?.toString() ?? '',
                    );
                    if (sheetContext.mounted) Navigator.pop(sheetContext);
                  },
                ),
              ),
          ],
        ),
      ),
    );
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

    final accounts =
        ref.watch(savedAccountsProvider).valueOrNull ?? <Map<String, dynamic>>[];
    final auth = ref.watch(authProvider);
    final theme = Theme.of(context);
    final viewportHeight = MediaQuery.sizeOf(context).height;
    final headingGap = (viewportHeight * 0.15).clamp(64.0, 130.0);
    final compactTheme = theme.copyWith(
      inputDecorationTheme: theme.inputDecorationTheme.copyWith(
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 13,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.symmetric(
              horizontal: 24,
              vertical: 20,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 310),
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(begin: 0, end: 1),
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                builder: (context, progress, child) => Opacity(
                  opacity: progress,
                  child: Transform.translate(
                    offset: Offset(0, (1 - progress) * 8),
                    child: child,
                  ),
                ),
                child: Theme(
                  data: compactTheme,
                  child: Form(
                    key: _form,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Center(child: NotiqBrand(compact: true)),
                        const SizedBox(height: 14),
                        Text(
                          'Login',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.headlineMedium?.copyWith(
                            fontSize: 26,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.7,
                          ),
                        ),
                        const SizedBox(height: 20),
                        SizedBox(
                          height: 18,
                          child: CustomPaint(
                            painter: _SubtleWavePainter(
                              color: theme.colorScheme.primary.withValues(alpha: 0.22),
                            ),
                          ),
                        ),
                        SizedBox(height: headingGap),
                        NotiqTextField(
                          controller: _email,
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          label: 'Email',
                          suffixIcon: accounts.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Saved accounts',
                                  icon: const Icon(
                                    Icons.expand_more_rounded,
                                    size: 20,
                                  ),
                                  onPressed: () => _chooseSavedAccount(accounts),
                                ),
                          validator: (value) => value != null &&
                                  RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                                      .hasMatch(value.trim())
                              ? null
                              : 'Enter a valid email',
                        ),
                        const SizedBox(height: 12),
                        NotiqTextField(
                          controller: _password,
                          label: 'Password',
                          obscureText: _obscure,
                          suffixIcon: IconButton(
                            tooltip: _obscure ? 'Show password' : 'Hide password',
                            onPressed: () =>
                                setState(() => _obscure = !_obscure),
                            icon: Icon(
                              _obscure
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              size: 20,
                            ),
                          ),
                          validator: (value) => (value?.length ?? 0) >= 8
                              ? null
                              : 'Minimum 8 characters',
                        ),
                        if (auth.hasError) ...[
                          const SizedBox(height: 10),
                          Text(
                            'Sign in failed. Check your details or connection.',
                            style: TextStyle(
                              fontSize: 12,
                              color: theme.colorScheme.error,
                            ),
                          ),
                        ],
                        const SizedBox(height: 16),
                        SizedBox(
                          height: 44,
                          child: NotiqButton(
                            label: 'Sign in',
                            loading: auth.isLoading,
                            onPressed: auth.isLoading
                                ? null
                                : () async {
                                    if (!_form.currentState!.validate()) return;
                                    await ref.read(authProvider.notifier).login(
                                          _email.text,
                                          _password.text,
                                        );
                                  },
                          ),
                        ),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: auth.isLoading
                                ? null
                                : () => Navigator.push<void>(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => PasswordRecoveryPage(
                                          initialEmail: _email.text,
                                        ),
                                      ),
                                    ),
                            child: const Text(
                              'Forgot password?',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A restrained, static separator; never distracts from the login fields.
class _SubtleWavePainter extends CustomPainter {
  const _SubtleWavePainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final center = size.height / 2;
    final path = Path()
      ..moveTo(0, center)
      ..cubicTo(
        size.width * 0.25, center - 8,
        size.width * 0.38, center - 8,
        size.width * 0.5, center,
      )
      ..cubicTo(
        size.width * 0.62, center + 8,
        size.width * 0.75, center + 8,
        size.width, center,
      );
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _SubtleWavePainter oldDelegate) =>
      oldDelegate.color != color;
}
