import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../inbox/inbox_models.dart';
import '../inbox/inbox_repository.dart';

class QuickRepliesPage extends ConsumerStatefulWidget {
  const QuickRepliesPage({super.key});
  @override
  ConsumerState<QuickRepliesPage> createState() => _QuickRepliesPageState();
}

class _QuickRepliesPageState extends ConsumerState<QuickRepliesPage> {
  bool saving = false;

  Future<void> edit([InboxQuickReply? item]) async {
    if (saving) return;
    String title = item?.title ?? '', shortcut = item?.shortcut ?? '', body = item?.body ?? '';
    final form = GlobalKey<FormState>();
    final input = await showDialog<({String title, String shortcut, String body})>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(item == null ? 'New quick reply' : 'Edit quick reply'),
        content: SingleChildScrollView(child: Form(key: form, child: Column(
          mainAxisSize: MainAxisSize.min, children: [
            TextFormField(initialValue: title, maxLength: 100,
              decoration: const InputDecoration(labelText: 'Title'),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Required' : null,
              onChanged: (v) => title = v),
            TextFormField(initialValue: shortcut, maxLength: 49,
              decoration: const InputDecoration(labelText: 'Shortcut (e.g. /thanks)'),
              validator: (v) => (v ?? '').trim().replaceFirst(RegExp(r'^/+'), '').isEmpty ? 'Required' : null,
              onChanged: (v) => shortcut = v),
            TextFormField(initialValue: body, minLines: 3, maxLines: 6, maxLength: 4096,
              decoration: const InputDecoration(labelText: 'Message'),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Required' : null,
              onChanged: (v) => body = v),
          ],
        ))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Cancel')),
          FilledButton(onPressed: () {
            if (form.currentState?.validate() == true) {
              Navigator.pop(dialog, (title: title, shortcut: shortcut, body: body));
            }
          }, child: const Text('Save')),
        ],
      ),
    );
    if (!mounted || input == null || saving) return;
    setState(() => saving = true);
    try {
      await ref.read(inboxRepositoryProvider).saveQuickReply(id: item?.id, title: input.title,
        shortcut: input.shortcut, body: input.body);
      if (mounted) ref.invalidate(inboxQuickRepliesProvider);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Save not confirmed. Refresh and check before retrying.')));
      if (mounted) ref.invalidate(inboxQuickRepliesProvider);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final replies = ref.watch(inboxQuickRepliesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Quick Replies'), actions: [
        IconButton(tooltip: 'Refresh', onPressed: saving ? null : () => ref.invalidate(inboxQuickRepliesProvider),
          icon: const Icon(Icons.refresh)),
      ]),
      floatingActionButton: FloatingActionButton.small(onPressed: saving ? null : () => edit(),
        tooltip: 'New quick reply', child: const Icon(Icons.add)),
      body: Column(children: [
        if (saving) const LinearProgressIndicator(),
        Expanded(child: replies.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, __) => Center(child: TextButton(onPressed: () => ref.invalidate(inboxQuickRepliesProvider),
            child: const Text('Retry quick replies'))),
          data: (items) => items.isEmpty ? const Center(child: Text('No quick replies yet')) :
            ListView.separated(padding: const EdgeInsets.fromLTRB(12, 8, 12, 80),
              itemCount: items.length, separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final item = items[index];
                return ListTile(title: Text(item.title),
                  subtitle: Text([item.shortcut, item.body].where((v) => v.isNotEmpty).join('\n'),
                    maxLines: 3, overflow: TextOverflow.ellipsis),
                  trailing: IconButton(tooltip: 'Edit quick reply', onPressed: saving ? null : () => edit(item),
                    icon: const Icon(Icons.edit_outlined)));
              }),
        )),
      ]),
    );
  }
}
