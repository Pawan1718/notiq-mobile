import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../inbox_models.dart';
import '../inbox_repository.dart';

class InboxContactTimeline extends ConsumerStatefulWidget {
  const InboxContactTimeline({super.key, required this.conversationId});
  final int conversationId;
  @override
  ConsumerState<InboxContactTimeline> createState() => _InboxContactTimelineState();
}

class _InboxContactTimelineState extends ConsumerState<InboxContactTimeline> {
  final items = <int, InboxMessage>{};
  int? cursor;
  bool loading = false, more = true;
  String? error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) load(); });
  }

  Future<void> load() async {
    if (loading || !more) return;
    setState(() { loading = true; error = null; });
    try {
      final page = await ref.read(inboxRepositoryProvider).contactTimeline(widget.conversationId, beforeMessageId: cursor);
      if (!mounted) return;
      if (page.hasMore && (page.nextBeforeMessageId == null ||
          (cursor != null && page.nextBeforeMessageId! >= cursor!))) {
        throw const FormatException('Invalid timeline cursor');
      }
      setState(() {
        for (final item in page.items) { items[item.id] = item; }
        cursor = page.nextBeforeMessageId;
        more = page.hasMore;
      });
    } catch (_) {
      if (mounted) setState(() => error = 'Could not load customer timeline.');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = items.values.toList()..sort((a,b) => b.id.compareTo(a.id));
    return Scaffold(
      appBar: AppBar(title: const Text('Customer timeline')),
      body: SafeArea(child: ListView.builder(
        itemCount: rows.length + 1,
        itemBuilder: (context, index) {
          if (index == rows.length) return Column(children: [
            if (loading) const Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()),
            if (error != null) Text(error!),
            if (!loading && more) TextButton(onPressed: load, child: Text(error == null ? 'Load older activity' : 'Retry')),
            if (!more && rows.isEmpty) const Text('No customer activity found'),
          ]);
          final m = rows[index];
          return ListTile(
            leading: Icon(m.outbound ? Icons.call_made : Icons.call_received),
            title: Text(m.senderLabel ?? (m.outbound ? 'Outgoing' : 'Incoming')),
            subtitle: Text([if (m.createdAt != null) m.createdAt!.toLocal().toString(), if (m.content.isNotEmpty) m.content,
              if (m.hasAttachment) m.attachmentName].join('\n')),
          );
        },
      )),
    );
  }
}
