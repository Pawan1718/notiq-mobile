import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../contacts/contact_repository.dart';
import '../contacts/contact_consent_page.dart';
import 'campaign_repository.dart';

Future<void> showCampaignMoreSheet(BuildContext context, {
  required CampaignDetail campaign,
  required List<Map<String, dynamic>> selection,
  required bool replies,
  required VoidCallback? onRetryAll,
}) async {
  final channel = campaignChannelNumber(campaign.raw['channel']);
  final targets = <String, String>{};
  if (!replies && [2, 3, 4].contains(channel)) {
    for (final row in selection) {
      if (number(row['contactId']) <= 0) continue;
      final raw = (row['recipientAddress'] ?? '').toString().trim();
      final address = channel == 2 ? raw.toLowerCase() : raw.replaceAll(' ', '');
      if (address.isNotEmpty) targets[address] = (row['recipientName'] ?? '').toString();
    }
  }
  final action = await showModalBottomSheet<String>(
    context: context, useSafeArea: true, isScrollControlled: true,
    builder: (ctx) => SafeArea(top: false, child: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(title: Text('More actions', style: Theme.of(ctx).textTheme.titleLarge),
          subtitle: Text('${selection.length} selected')),
        ListTile(leading: const Icon(Icons.block),
          title: const Text('Opt out selected addresses'),
          subtitle: Text(targets.isEmpty ? 'Requires linked recipient addresses' :
            '${targets.length} unique addresses · campaign channel only'),
          enabled: targets.isNotEmpty,
          onTap: targets.isEmpty ? null : () => Navigator.pop(ctx, 'optout')),
        ListTile(leading: const Icon(Icons.verified_user_outlined),
          title: const Text('Consent management'),
          subtitle: const Text('Review consent records; opt-in requires verified consent'),
          onTap: () => Navigator.pop(ctx, 'consent')),
        ListTile(leading: const Icon(Icons.refresh),
          title: const Text('Retry all eligible failed'),
          subtitle: const Text('Entire campaign, not just selected recipients'),
          enabled: onRetryAll != null,
          onTap: onRetryAll == null ? null : () => Navigator.pop(ctx, 'retry')),
        const ListTile(leading: Icon(Icons.refresh), enabled: false,
          title: Text('Retry selected failed'),
          subtitle: Text('Selected-only retry is not supported by the server')),
      ]),
    )),
  );
  if (!context.mounted) return;
  if (action == 'retry') {
    onRetryAll?.call();
  } else if (action == 'consent') {
    await Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(builder: (_) => const ContactConsentPage()));
  } else if (action == 'optout') {
    await showModalBottomSheet<void>(
      context: context, useSafeArea: true, isScrollControlled: true,
      isDismissible: false, enableDrag: false,
      builder: (_) => _OptOutSheet(channel: channel, targets: targets),
    );
  }
}

class _OptOutSheet extends ConsumerStatefulWidget {
  const _OptOutSheet({required this.channel, required this.targets});
  final int channel;
  final Map<String, String> targets;
  @override
  ConsumerState<_OptOutSheet> createState() => _OptOutSheetState();
}
class _OptOutSheetState extends ConsumerState<_OptOutSheet> {
  final reason = TextEditingController();
  final confirmed = <String>{};
  final failed = <String>{};
  bool busy = false;
  bool attempted = false;

  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  Future<void> apply() async {
    if (busy || reason.text.trim().isEmpty || reason.text.trim().length > 500) return;
    final pending = widget.targets.keys.where((key) => !confirmed.contains(key)).toList();
    if (pending.isEmpty) return;
    setState(() => busy = true);
    try {
      final accepted = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('Confirm opt-out'),
        content: Text('Block future communication on this channel for ${pending.length} addresses? This affects other campaigns on the same channel too.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirm opt-out')),
        ],
      ));
      if (accepted != true || !mounted) return;
      final repository = ref.read(contactRepositoryProvider);
      setState(() { attempted = true; failed.clear(); });
      for (final address in pending) {
        if (!mounted) return;
        try {
          await repository.updateConsent({
            'recipientName': widget.targets[address],
            'recipientAddress': address,
            'channel': widget.channel,
            'isAllowed': false,
            'reason': reason.text.trim(),
          });
          confirmed.add(address);
        } catch (_) {
          failed.add(address);
        }
        if (mounted) setState(() {});
      }
    } finally {
      if (mounted) {
        ref.invalidate(consentPageProvider);
        ref.invalidate(contactDetailProvider);
        ref.invalidate(contactListProvider);
        ref.invalidate(filteredContactsProvider);
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final done = confirmed.length == widget.targets.length;
    final channel = switch (widget.channel) {2 => 'Email', 3 => 'SMS', 4 => 'WhatsApp', _ => 'Unknown'};
    return PopScope(canPop: !busy, child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(top: false, child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .72),
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
          Row(children: [
            Expanded(child: Text('Opt out · $channel', style: Theme.of(context).textTheme.titleLarge)),
            IconButton(onPressed: busy ? null : () => Navigator.pop(context), icon: const Icon(Icons.close), tooltip: 'Close'),
          ]),
          Text('${widget.targets.length} unique linked recipient addresses'),
          const SizedBox(height: 8),
          for (final address in widget.targets.keys.take(10)) Text(address),
          if (widget.targets.length > 10) Text('And ${widget.targets.length - 10} more'),
          const SizedBox(height: 12),
          TextField(controller: reason, maxLength: 500, enabled: !busy && !attempted,
            onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Opt-out reason (required)')),
          if (busy) const LinearProgressIndicator(),
          if (attempted) Text('${confirmed.length} confirmed · ${failed.length} unconfirmed'),
          if (failed.isNotEmpty) const Text('Check the consent records before retrying unconfirmed addresses.'),
          FilledButton(onPressed: busy ? null : done ? () => Navigator.pop(context) :
            reason.text.trim().isEmpty ? null : apply,
            child: Text(done ? 'Done' : attempted ? 'Retry unconfirmed' : 'Opt out')),
        ]),
      )),
    ));
  }
}
