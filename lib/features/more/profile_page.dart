import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/auth/auth_controller.dart';
import 'change_password_page.dart';

class ProfilePage extends ConsumerWidget {
  const ProfilePage({super.key});
  @override
  Widget build(BuildContext context,WidgetRef ref) => Scaffold(
    appBar:AppBar(title:const Text('My profile')),
    body:ref.watch(accountProfileProvider).when(
      loading:()=>const Center(child:CircularProgressIndicator()),
      error:(_,__)=>Center(child:TextButton(onPressed:()=>ref.invalidate(accountProfileProvider),child:const Text('Retry'))),
      data:(session)=>session==null?const Center(child:Text('Sign in again to load your profile.')):ListView(padding:const EdgeInsets.all(16),children:[
        ListTile(leading:const CircleAvatar(child:Icon(Icons.person_outline)),title:Text(session.name.isEmpty?'Notiq user':session.name),subtitle:Text(session.email)),
        const Divider(),
        ListTile(title:const Text('Name'),subtitle:Text(session.name)),
        ListTile(title:const Text('Email'),subtitle:Text(session.email)),
        if(session.role!=null) ListTile(title:const Text('Role'),subtitle:Text(switch('${session.role}'.toLowerCase()) {'1'||'owner'=>'Owner','2'||'admin'=>'Admin', '3'||'agent'=>'Agent',_=>'${session.role}'})),
        ListTile(title:const Text('Workspace ID'),subtitle:Text('${session.tenantId}')),
        const SizedBox(height:16),
        const Text('Profile details are from your signed-in session.'),
        const Divider(height: 32),
        ListTile(leading: const Icon(Icons.lock_outline), title: const Text('Change password'), trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ChangePasswordPage()))),
        ListTile(leading: const Icon(Icons.logout), title: const Text('Sign out'), onTap: () async {
          final confirmed = await showDialog<bool>(context: context, builder: (dialog) => AlertDialog(
            title: const Text('Sign out?'), actions: [TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Sign out'))]));
          if (context.mounted && confirmed == true) await ref.read(authProvider.notifier).logout();
        }),
      ])));
}
