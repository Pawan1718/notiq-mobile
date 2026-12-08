import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../contacts/contact_repository.dart';
import 'campaign_repository.dart';

/// A single operation per confirmation. Membership endpoints are additive.
Future<void> showCampaignOrganizeSheet(BuildContext context, Set<int> contactIds,
    int unlinkedCount) async {
  if (contactIds.isEmpty) return;
  await showModalBottomSheet<void>(
    context: context, useSafeArea: true, isScrollControlled: true,
    builder: (_) => _OrganizeSheet(ids: Set<int>.unmodifiable(contactIds),
      unlinkedCount: unlinkedCount),
  );
}

enum _Mode { group, newGroup, tag }

class _OrganizeSheet extends ConsumerStatefulWidget {
  const _OrganizeSheet({required this.ids, required this.unlinkedCount});
  final Set<int> ids;
  final int unlinkedCount;

  @override
  ConsumerState<_OrganizeSheet> createState() => _OrganizeSheetState();
}

class _OrganizeSheetState extends ConsumerState<_OrganizeSheet> {
  _Mode mode = _Mode.group;
  int? targetId;
  final name = TextEditingController();
  bool busy = false;
  bool finished = false;
  String? message;
  int? createdGroupId;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  void _invalidate() {
    ref.invalidate(contactGroupsProvider);
    ref.invalidate(contactTagsProvider);
    ref.invalidate(campaignGroupsProvider);
    ref.invalidate(contactListProvider);
    ref.invalidate(filteredContactsProvider);
    for (final id in widget.ids) {
      ref.invalidate(contactDetailProvider(id));
    }
  }

  Future<void> _apply() async {
    if (busy || finished || widget.ids.isEmpty || widget.ids.length > 10000) return;
    if (mode == _Mode.newGroup && createdGroupId == null && name.text.trim().isEmpty) return;
    if (mode != _Mode.newGroup && targetId == null) return;
    setState(() { busy = true; message = null; });
    try {
      final confirmed = await showDialog<bool>(context: context, builder: (ctx) =>
        AlertDialog(
          title: const Text('Confirm organization'),
          content: Text('Add ${widget.ids.length} linked contacts to the selected ${mode == _Mode.tag ? 'tag' : 'group'}? Existing memberships will be preserved.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirm')),
          ],
        ));
      if (confirmed != true || !mounted) return;
      final repo = ref.read(contactRepositoryProvider);
      if (mode == _Mode.newGroup && createdGroupId == null) {
        final data = await repo.createGroup(name.text.trim());
        createdGroupId = number(data['id']);
        if (!mounted) return;
        _invalidate();
      }
      final id = mode == _Mode.newGroup ? createdGroupId! : targetId!;
      final result = await repo.addMembers(group: mode != _Mode.tag,
        targetId: id, contactIds: widget.ids);
      if (!mounted) return;
      _invalidate();
      setState(() {
        finished = true;
        message = '${result.added} added · ${result.skipped} skipped. Skipped contacts may already be members or unavailable.';
      });
    } catch (_) {
      if (mounted) {
        _invalidate();
        setState(() => message = createdGroupId != null
          ? 'Group created. Membership update not confirmed. Retry to add to the same group.'
          : 'Operation not confirmed. Check the current groups or tags before retrying.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lookups = mode == _Mode.newGroup ? null :
      ref.watch(mode == _Mode.group ? contactGroupsProvider : contactTagsProvider);
    return PopScope(
      canPop: !busy,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SafeArea(top: false, child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .7),
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
            Row(children: [
              Expanded(child: Text('Organize', style: theme.textTheme.titleLarge)),
              IconButton(tooltip: 'Close', onPressed: busy ? null : () => Navigator.pop(context),
                icon: const Icon(Icons.close)),
            ]),
            Text('${widget.ids.length} unique linked contacts'),
            if (widget.unlinkedCount > 0)
              Text('${widget.unlinkedCount} unlinked recipients excluded.', style: theme.textTheme.bodySmall),
            if (widget.ids.length > 10000)
              const Text('Select at most 10,000 linked contacts per operation.'),
            const SizedBox(height: 12),
            Wrap(spacing: 8, children: [
              for (final option in _Mode.values)
                ChoiceChip(
                  label: Text(switch (option) {
                    _Mode.group => 'Existing group',
                    _Mode.newGroup => 'New group',
                    _Mode.tag => 'Add tag',
                  }),
                  selected: mode == option,
                  onSelected: busy || finished || createdGroupId != null ? null : (_) =>
                    setState(() { mode = option; targetId = null; message = null; }),
                ),
            ]),
            const SizedBox(height: 12),
            if (mode == _Mode.newGroup)
              TextField(controller: name, enabled: !busy && !finished && createdGroupId == null,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Group name'))
            else
              lookups!.when(
                loading: () => const LinearProgressIndicator(),
                error: (_, __) => TextButton(
                  onPressed: busy ? null : () => ref.invalidate(
                    mode == _Mode.group ? contactGroupsProvider : contactTagsProvider),
                  child: const Text('Retry loading options')),
                data: (items) {
                  final active = items.where((item) => item['isActive'] == true && number(item['id']) > 0).toList();
                  return Column(children: [
                    if (active.isEmpty) const Text('No active options available.'),
                    for (final item in active)
                      ListTile(
                        title: Text('${item['name'] ?? ''}'),
                        trailing: Icon(targetId == number(item['id']) ? Icons.radio_button_checked : Icons.radio_button_unchecked),
                        onTap: busy || finished ? null : () => setState(() => targetId = number(item['id'])),
                      ),
                  ]);
                },
              ),
            if (message != null) Padding(padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(message!)),
            if (busy) const LinearProgressIndicator(),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: busy || widget.ids.length > 10000 ? null : finished
                ? () => Navigator.pop(context)
                : (mode == _Mode.newGroup ? createdGroupId != null || name.text.trim().isNotEmpty
                  : targetId != null && lookups?.asData?.value.any((item) =>
                    item['isActive'] == true && number(item['id']) == targetId) == true)
                    ? _apply : null,
              child: Text(finished ? 'Done' : createdGroupId != null ? 'Retry membership' : 'Apply'),
            ),
          ]),
        )),
      ),
    );
  }
}
