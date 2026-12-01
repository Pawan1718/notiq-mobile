import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'contact_repository.dart';

class ContactOrganizePage extends ConsumerWidget {
  const ContactOrganizePage({super.key, required this.type});
  final String type;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isGroup = type == 'groups';
    final provider = isGroup ? contactGroupsProvider : contactTagsProvider;
    final items = ref.watch(provider);
    return Scaffold(
      appBar: AppBar(title: Text(isGroup ? 'Contact groups' : 'Contact tags')),
      body: items.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => Center(child: FilledButton(
          onPressed: () => ref.invalidate(provider), child: const Text('Retry'))),
        data: (values) => ListView(children: [
          for (final item in values)
            ListTile(
              leading: Icon(isGroup ? Icons.group_outlined : Icons.sell_outlined),
              title: Text((item['name'] ?? '').toString()),
              subtitle: isGroup ? Text('${item['memberCount'] ?? 0} members') : null,
            ),
          if (values.isEmpty) const ListTile(title: Text('Nothing created yet')),
        ]),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final name = TextEditingController();
          final description = TextEditingController();
          try {
            final accepted = await showDialog<bool>(
              context: context,
              builder: (dialogContext) => AlertDialog(
                title: Text(isGroup ? 'New group' : 'New tag'),
                content: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(controller: name, decoration: const InputDecoration(labelText: 'Name')),
                  if (isGroup) TextField(controller: description,
                    decoration: const InputDecoration(labelText: 'Description')),
                ]),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(dialogContext, false),
                    child: const Text('Cancel')),
                  FilledButton(onPressed: () => Navigator.pop(dialogContext, true),
                    child: const Text('Create')),
                ],
              ),
            );
            if (accepted != true || name.text.trim().isEmpty) return;
            await ref.read(contactRepositoryProvider).createLookup(type, {
              'name': name.text.trim(),
              if (isGroup) 'description': description.text.trim(),
            });
            ref.invalidate(provider);
          } catch (_) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Unable to create. Please retry.')));
            }
          } finally {
            name.dispose();
            description.dispose();
          }
        },
        icon: const Icon(Icons.add),
        label: Text(isGroup ? 'New group' : 'New tag'),
      ),
    );
  }
}

class ContactImportPage extends ConsumerStatefulWidget {
  const ContactImportPage({super.key});
  @override
  ConsumerState<ContactImportPage> createState() => _ContactImportPageState();
}

class _ContactImportPageState extends ConsumerState<ContactImportPage> {
  final raw = TextEditingController();
  bool busy = false;
  bool sms = false;
  bool whatsApp = false;
  bool optedIn = false;
  bool imported = false;
  final Set<int> groupIds = {};
  Map<String,dynamic>? preview;
  String? error;

  @override
  void dispose() { raw.dispose(); super.dispose(); }

  Map<String,dynamic> get payload => {
    'rawText': raw.text,
    'groupIds': groupIds.toList(),
    'enableSms': sms,
    'enableWhatsApp': whatsApp,
    'consentMode': optedIn ? 'OptIn' : 'Unknown',
  };

  Future<void> run({required bool confirm}) async {
    if (busy || raw.text.trim().isEmpty || (confirm && (preview == null || imported))) return;
    setState(() { busy = true; error = null; });
    try {
      final data = await ref.read(contactRepositoryProvider).importContacts(payload, confirm: confirm);
      if (!mounted) return;
      setState(() { preview = data; imported = confirm; });
      if (confirm) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Imported ${data['importedCount'] ?? 0} contacts')));
      }
    } catch (_) {
      if (mounted) setState(() => error = 'Import failed. Check input and retry.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Import contacts')),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      Text('Paste phone numbers', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 8),
      const Text('Enter one phone number per line. Preview before importing.'),
      const SizedBox(height: 12),
      TextField(controller: raw, minLines: 5, maxLines: 12, enabled: !busy,
        onChanged: (_) => setState(() { preview = null; imported = false; }),
        decoration: const InputDecoration(hintText: '+15551234567')),
      SwitchListTile(title: const Text('SMS consent'),
        subtitle: const Text('Keep off unless consent is verified'),
        value: sms, onChanged: busy ? null : (v) => setState(() { sms = v; preview = null; imported = false; })),
      SwitchListTile(title: const Text('WhatsApp consent'),
        subtitle: const Text('Keep off unless consent is verified'),
        value: whatsApp, onChanged: busy ? null : (v) => setState(() { whatsApp = v; preview = null; imported = false; })),
      SwitchListTile(title: const Text('Confirmed opt-in'), subtitle: const Text('Only select if recipients have explicitly opted in.'), value: optedIn, onChanged: busy ? null : (v) => setState(() { optedIn = v; preview = null; imported = false; })),
      const Text('Add imported contacts to groups'),
      ref.watch(contactGroupsProvider).when(loading: () => const LinearProgressIndicator(), error: (_,__) => TextButton(onPressed: () => ref.invalidate(contactGroupsProvider), child: const Text('Retry groups')), data: (groups) => Wrap(spacing: 8, children: [for (final g in groups) FilterChip(label: Text('${g['name']}'), selected: groupIds.contains((g['id'] as num).toInt()), onSelected: busy ? null : (v) => setState(() { final id = (g['id'] as num).toInt(); if (v) { groupIds.add(id); } else { groupIds.remove(id); } preview = null; imported = false; }))])),
      if (error != null) Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      if (preview != null) Card(child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Import preview', style: Theme.of(context).textTheme.titleMedium),
          Text('Valid: ${preview!['validCount'] ?? 0}'),
          Text('Invalid: ${preview!['invalidCount'] ?? 0}'),
          Text('SMS ready: ${preview!['smsReadyCount'] ?? 0}'),
          Text('WhatsApp ready: ${preview!['whatsAppReadyCount'] ?? 0}'),
          Text('Duplicates: ${preview!['duplicateInPasteCount'] ?? 0}'),
          Text('Already exists: ${preview!['alreadyExistsCount'] ?? 0}'),
          Text('Will import: ${preview!['willImportCount'] ?? 0}'),
        ]),
      )),
      const SizedBox(height: 12),
      FilledButton.tonal(onPressed: busy ? null : () => run(confirm: false),
        child: Text(busy ? 'Please wait...' : 'Preview import')),
      if (preview != null)
        FilledButton(
          onPressed: busy || imported || (preview!['willImportCount'] as num? ?? 0) <= 0 ? null : () async {
            final accepted = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Confirm import?'),
                content: Text('Import ${preview!['willImportCount']} contacts?'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Cancel')),
                  FilledButton(onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Import')),
                ],
              ),
            );
            if (accepted == true && mounted && preview != null && !imported) await run(confirm: true);
          },
          child: const Text('Confirm import'),
        ),
    ]),
  );
}
