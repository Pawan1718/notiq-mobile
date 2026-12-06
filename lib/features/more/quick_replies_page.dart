import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../inbox/inbox_repository.dart';

/// Read-only view of existing WhatsApp quick replies; no new mutations.
class QuickRepliesPage extends ConsumerWidget {
  const QuickRepliesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final replies = ref.watch(inboxQuickRepliesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Quick Replies'), actions: [
        IconButton(
          tooltip: 'Refresh quick replies',
          onPressed: () => ref.invalidate(inboxQuickRepliesProvider),
          icon: const Icon(Icons.refresh),
        ),
      ]),
      body: replies.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => Center(child: TextButton(
          onPressed: () => ref.invalidate(inboxQuickRepliesProvider),
          child: const Text('Unable to load quick replies. Retry'),
        )),
        data: (items) => ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: items.length + 1,
          separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (context, index) {
            if (index == 0) {
              return ListTile(
                title: Text(items.isEmpty ? 'No quick replies yet' : 'Saved replies'),
                subtitle: const Text('Use replies in Chats. Manage them in Notiq Web.'),
              );
            }
            final reply = items[index - 1];
            return ListTile(
              title: Text(reply.title),
              subtitle: SelectableText(reply.body),
            );
          },
        ),
      ),
    );
  }
}
