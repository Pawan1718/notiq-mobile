import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/theme/notiq_brand.dart';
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
    final headingGap = (viewportHeight * 0.085).clamp(36.0, 72.0);
    final outline = theme.colorScheme.outlineVariant;
    final compactTheme = theme.copyWith(
      inputDecorationTheme: theme.inputDecorationTheme.copyWith(
        filled: false,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        border: UnderlineInputBorder(
          borderSide: BorderSide(color: outline),
        ),
        enabledBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: outline),
        ),
        focusedBorder: UnderlineInputBorder(
          borderSide: BorderSide(
            color: theme.colorScheme.primary,
            width: 1.5,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: theme.colorScheme.primary,
          foregroundColor: theme.colorScheme.onPrimary,
          minimumSize: const Size.fromHeight(48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(9),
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
                        Text(
                          'Email',
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        TextFormField(
                          controller: _email,
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.email],
                          decoration: InputDecoration(
                            hintText: 'Enter your email',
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
                          ),
                          validator: (value) => value != null &&
                                  RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                                      .hasMatch(value.trim())
                              ? null
                              : 'Enter a valid email',
                        ),
                        const SizedBox(height: 18),
                        Text(
                          'Password',
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        TextFormField(
                          controller: _password,
                          obscureText: _obscure,
                          autofillHints: const [AutofillHints.password],
                          textInputAction: TextInputAction.done,
                          onFieldSubmitted: (_) async {
                            if (auth.isLoading || !_form.currentState!.validate()) return;
                            await ref.read(authProvider.notifier).login(
                                  _email.text, _password.text);
                          },
                          decoration: InputDecoration(
                            hintText: 'Enter your password',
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
                          ),
                          validator: (value) => (value?.length ?? 0) >= 8
                              ? null
                              : 'Minimum 8 characters',
                        ),
                        const SizedBox(height: 6),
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
                        const SizedBox(height: 14),
                        SizedBox(
                          height: 48,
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
