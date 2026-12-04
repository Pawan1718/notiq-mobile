import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/auth/auth_controller.dart';

class PasswordRecoveryPage extends ConsumerStatefulWidget {
  const PasswordRecoveryPage({super.key,this.initialEmail = ''});
  final String initialEmail;
  @override
  ConsumerState<PasswordRecoveryPage> createState() => _PasswordRecoveryPageState();
}
class _PasswordRecoveryPageState extends ConsumerState<PasswordRecoveryPage> {
  late final email = TextEditingController(text:widget.initialEmail);
  bool busy = false;
  String? message, error;
  @override
  void dispose() { email.dispose(); super.dispose(); }
  Future<void> submit() async {
    if (busy) return;
    final value = email.text.trim();
    if (value.length > 250 || !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value)) {
      setState(() => error = 'Enter a valid email.'); return;
    }
    setState(() { busy = true; message = null; error = null; });
    try {
      await ref.read(apiClientProvider).post<bool>('/api/auth/forgot-password',{'email':value},(v) => v == true,anonymous:true);
      if (mounted) setState(() => message = 'If this verified account exists, a password reset link will be emailed. Open that secure link to set your password.');
    } catch (_) {
      if (mounted) setState(() => error = 'Password reset request failed. Please retry later.');
    } finally { if (mounted) setState(() => busy = false); }
  }
  @override
  Widget build(BuildContext context) => Scaffold(appBar:AppBar(title:const Text('Set or reset your password')),
    body:SafeArea(child:ListView(padding:const EdgeInsets.all(24),children:[
      const Text('After verifying your email, request a secure link to create your own password.'),
      const SizedBox(height:16),
      TextField(controller:email,enabled:!busy,keyboardType:TextInputType.emailAddress,autofillHints:const [AutofillHints.email],decoration:const InputDecoration(labelText:'Email address')),
      const SizedBox(height:16),
      if (message != null) Text(message!),
      if (error != null) Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      FilledButton(onPressed:busy?null:submit,child:Text(busy?'Sending…':'Email password setup link')),
      TextButton(onPressed:busy?null:()=>Navigator.pop(context),child:const Text('Back to sign in')),
    ])));
}
