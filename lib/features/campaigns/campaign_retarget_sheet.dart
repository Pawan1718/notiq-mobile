import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../contacts/contact_repository.dart';
import 'campaign_repository.dart';
import 'campaign_draft_page.dart';

/// Selected-recipient retargeting uses a dedicated saved audience so the
/// server resolves consent, contact addresses and personalization itself.
Map<String, dynamic> buildRetargetSeedPayload({
  required int campaignId,
  required String campaignName,
  required int contactGroupId,
  required Iterable<int> retargetContactIds,
}) =>
    <String, dynamic>{
      'campaignName': campaignName,
      'channel': 4,
      'audienceType': 3,
      'contactGroupId': contactGroupId,
      'parentCampaignId': campaignId,
      'triggerEvent': 'ManualRetarget',
      'retargetContactIds': retargetContactIds.toList()..sort(),
    };

Future<void> showCampaignRetargetSheet(BuildContext context, {
  required int campaignId, required Set<int> contactIds, required int unlinkedCount,
}) async {
  if (contactIds.isEmpty || contactIds.length > 10000) return;
  final seed = await showModalBottomSheet<Map<String, dynamic>>(
    context: context, isScrollControlled: true, useSafeArea: true,
    isDismissible: false, enableDrag: false,
    builder: (_) => _RetargetSheet(campaignId: campaignId,
      ids: Set<int>.unmodifiable(contactIds), unlinkedCount: unlinkedCount),
  );
  if (!context.mounted || seed == null) return;
  await Navigator.of(context, rootNavigator: true).push<void>(
    MaterialPageRoute(builder: (_) => CampaignDraftPage(seed: seed)),
  );
}

class _RetargetSheet extends ConsumerStatefulWidget {
  const _RetargetSheet({required this.campaignId, required this.ids,
    required this.unlinkedCount});
  final int campaignId;
  final Set<int> ids;
  final int unlinkedCount;

  @override
  ConsumerState<_RetargetSheet> createState() => _RetargetSheetState();
}

class _RetargetSheetState extends ConsumerState<_RetargetSheet> {
  late final name = TextEditingController(
    text: 'Follow-up ${widget.campaignId} - ${DateTime.now().millisecondsSinceEpoch}');
  bool busy = false;
  int? groupId;
  String? error;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> _prepare() async {
    final label = name.text.trim();
    if (busy || label.isEmpty || label.length > 150) return;
    setState(() { busy = true; error = null; });
    try {
      final contacts = ref.read(contactRepositoryProvider);
      if (groupId == null) {
        final created = await contacts.createGroup(label);
        groupId = number(created['id']);
        if (!mounted) return;
      }
      final id = groupId!;
      await contacts.addMembers(group: true, targetId: id, contactIds: widget.ids);
      if (!mounted) return;
      // Verify actual active membership, including skipped/already-present IDs.
      await verifyRetargetGroup(contacts, id, widget.ids);
      if (!mounted) return;
      ref.invalidate(contactGroupsProvider);
      ref.invalidate(campaignGroupsProvider);
      ref.invalidate(filteredContactsProvider);
      ref.invalidate(contactListProvider);
      for (final contactId in widget.ids) {
        ref.invalidate(contactDetailProvider(contactId));
      }
      setState(() => busy = false);
      Navigator.pop(
        context,
        buildRetargetSeedPayload(
          campaignId: widget.campaignId,
          campaignName: label,
          contactGroupId: id,
          retargetContactIds: widget.ids,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ref.invalidate(contactGroupsProvider);
      ref.invalidate(campaignGroupsProvider);
      setState(() {
        busy = false;
        error = groupId != null
          ? 'Group created, but exact membership could not be confirmed. Retry or review the group in Contacts. No campaign was sent.'
          : 'Group creation not confirmed. Check Contacts before retrying. No campaign was sent.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(top: false, child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text('Retarget audience', style: Theme.of(context).textTheme.titleLarge)),
            IconButton(tooltip: 'Close', onPressed: busy ? null : () => Navigator.pop(context),
              icon: const Icon(Icons.close)),
          ]),
          Text('${widget.ids.length} unique linked contacts'),
          if (widget.unlinkedCount > 0)
            Text('${widget.unlinkedCount} unlinked recipients excluded.'),
          const SizedBox(height: 12),
          const Text('Create a dedicated contact group for this follow-up. The group remains in Contacts even if you cancel the campaign.'),
          const SizedBox(height: 12),
          TextField(controller: name, enabled: !busy && groupId == null,
            maxLength: 150, onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Follow-up group name')),
          if (error != null) Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          if (busy) const LinearProgressIndicator(),
          const SizedBox(height: 12),
          FilledButton(onPressed: busy || name.text.trim().isEmpty ? null : _prepare,
            child: Text(groupId == null ? 'Create group & continue' : 'Retry membership')),
        ]),
      )),
    ),
  );
}
