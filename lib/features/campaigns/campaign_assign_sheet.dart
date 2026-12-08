import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../inbox/inbox_models.dart';
import '../inbox/inbox_repository.dart';
import 'campaign_repository.dart';

Future<Set<int>?> showCampaignAssignSheet(BuildContext context,
    Map<int, int> conversations, int campaignId) {
  return showModalBottomSheet<Set<int>>(
    context: context, useSafeArea: true, isScrollControlled: true,
    isDismissible: false, enableDrag: false,
    builder: (_) => _AssignSheet(
      conversations: Map<int, int>.unmodifiable(conversations),
      campaignId: campaignId),
  );
}

class _AssignSheet extends ConsumerStatefulWidget {
  const _AssignSheet({required this.conversations, required this.campaignId});
  final Map<int, int> conversations;
  final int campaignId;

  @override
  ConsumerState<_AssignSheet> createState() => _AssignSheetState();
}

class _AssignSheetState extends ConsumerState<_AssignSheet> {
  int? agentId;
  bool unassign = false;
  bool busy = false;
  bool attempted = false;
  int processed = 0;
  final succeeded = <int>{};
  final failures = <int>{};

  void _refreshInbox() {
    ref.invalidate(inboxFilteredProvider);
    ref.invalidate(inboxPageProvider);
    ref.invalidate(inboxUnreadCountsProvider);
    ref.invalidate(campaignLinkedConversationsProvider);
  }

  Future<void> _apply() async {
    if (busy || (!unassign && agentId == null)) return;
    final pending = widget.conversations.entries
        .where((entry) => !succeeded.contains(entry.key)).toList();
    if (pending.isEmpty) return;
    setState(() => busy = true);
    try {
      final accepted = await showDialog<bool>(context: context, builder: (ctx) =>
        AlertDialog(
          title: Text(unassign ? 'Unassign conversations?' : 'Assign or change agent?'),
          content: Text('Update ${pending.length} selected campaign-linked conversations. Existing assignments may be replaced. AI handling mode will not be changed.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirm')),
          ],
        ));
      if (accepted != true || !mounted) return;
      final repo = ref.read(inboxRepositoryProvider);
      final campaignRepo = ref.read(campaignRepositoryProvider);
      final target = unassign ? null : agentId;
      setState(() { attempted = true; processed = 0; failures.clear(); });
      // Revalidate selected IDs against the campaign-linked API before writing.
      final verified = <int, int>{};
      for (var page = 1; mounted && page <= 100; page++) {
        final data = await campaignRepo.linkedConversations(widget.campaignId, page: page, size: 100);
        if (!mounted) return;
        for (final raw in (data['items'] as List? ?? const [])) {
          final row = objectMap(raw);
          final id = number(row['conversationId']);
          final contact = number(row['contactId']);
          if (widget.conversations[id] == contact && contact > 0) verified[id] = contact;
        }
        if (pending.every((entry) => verified.containsKey(entry.key)) ||
            page >= number(data['totalPages'])) break;
      }
      for (final entry in pending) {
        if (!mounted) return;
        try {
          if (verified[entry.key] != entry.value) throw StateError('Conversation no longer linked');
          final updated = await repo.updateAssignment(entry.key, target,
            channel: InboxChannel.whatsapp);
          if (updated.id != entry.key || updated.contactId != entry.value ||
              updated.assignedUserId != target) {
            throw StateError('Assignment not confirmed');
          }
          succeeded.add(entry.key);
        } catch (_) {
          failures.add(entry.key);
        }
        if (!mounted) return;
        setState(() => processed++);
      }
    } catch (_) {
      if (mounted) setState(() {
        attempted = true;
        failures.addAll(pending.where((e) => !succeeded.contains(e.key)).map((e) => e.key));
      });
    } finally {
      if (mounted) {
        _refreshInbox();
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final agents = ref.watch(inboxAssigneesProvider);
    final theme = Theme.of(context);
    final complete = succeeded.length == widget.conversations.length;
    return PopScope(
      canPop: !busy,
      child: SafeArea(top: false, child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .75),
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
          Row(children: [
            Expanded(child: Text('Assign agent', style: theme.textTheme.titleLarge)),
            IconButton(tooltip: 'Close', onPressed: busy ? null :
              () => Navigator.pop(context, succeeded), icon: const Icon(Icons.close)),
          ]),
          Text('${widget.conversations.length} linked WhatsApp conversations'),
          const SizedBox(height: 8),
          const Text('Choose an agent to assign or replace the current assignment.'),
          ListTile(
            leading: const Icon(Icons.person_remove_outlined),
            title: const Text('Unassign'),
            trailing: Icon(unassign ? Icons.radio_button_checked : Icons.radio_button_unchecked),
            onTap: busy || attempted ? null : () => setState(() { unassign = true; agentId = null; }),
          ),
          agents.when(
            loading: () => const LinearProgressIndicator(),
            error: (_, __) => TextButton(onPressed: busy ? null :
              () => ref.invalidate(inboxAssigneesProvider), child: const Text('Retry agents')),
            data: (items) => Column(children: [
              if (items.isEmpty) const Text('No available agents'),
              for (final agent in items.where((a) => a.id > 0))
                ListTile(
                  leading: const Icon(Icons.person_outline),
                  title: Text(agent.name),
                  trailing: Icon(!unassign && agentId == agent.id
                    ? Icons.radio_button_checked : Icons.radio_button_unchecked),
                  onTap: busy || attempted ? null : () => setState(() {
                    agentId = agent.id; unassign = false;
                  }),
                ),
            ]),
          ),
          if (busy) ...[
            const LinearProgressIndicator(),
            Text('$processed processed'),
          ],
          if (attempted)
            Text('${succeeded.length} confirmed · ${failures.length} not confirmed'),
          if (failures.isNotEmpty)
            const Text('Retry only the unconfirmed conversations.'),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: busy ? null : complete
              ? () => Navigator.pop(context, succeeded)
              : unassign || (agentId != null && agents.asData?.value.any((a) => a.id == agentId) == true)
                ? _apply : null,
            child: Text(complete ? 'Done' : attempted ? 'Retry unconfirmed' :
              unassign ? 'Unassign' : 'Assign / Change agent'),
          ),
        ]),
      )),
    );
  }
}
