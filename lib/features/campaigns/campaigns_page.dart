import 'package:flutter/material.dart';
import '../../core/widgets/notiq_page_state.dart';
import '../../core/widgets/notiq_status_chip.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/widgets/notiq_pagination.dart';
import 'campaign_repository.dart';
import 'campaign_draft_page.dart';
import '../inbox/widgets/channel_badge.dart';

const _campaignChannels = {4: 'WhatsApp', 3: 'SMS', 2: 'Email'};

class CampaignsPage extends ConsumerStatefulWidget {
  const CampaignsPage({super.key});

  @override
  ConsumerState<CampaignsPage> createState() => _CampaignsPageState();
}

class _CampaignsPageState extends ConsumerState<CampaignsPage> {
  final search = TextEditingController();
  String query = '';
  bool searchOpen = false;
  bool _openingCampaign = false;
  String statusView = 'All';
  ({int page, String search, int? status, int? channel}) get filters => (page: page, search: query, status: campaignStatusFilters[statusView], channel: null);
  int page = 1;

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void refresh() =>
      ref.invalidate(filteredCampaignsProvider(filters));

  Future<void> createDraft() async {
    await Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(builder: (_) => const CampaignDraftPage()),
    );
    if (mounted) refresh();
  }

  void _closeSearch() => setState(() {
    search.clear();
    query = '';
    page = 1;
    searchOpen = false;
  });

  Future<void> openCampaign(CampaignItem item) async {
    if (_openingCampaign) return;
    _openingCampaign = true;
    try {
      Widget destination = CampaignDetailPage(id: item.id);
      if (item.isDraft && _campaignChannels.containsKey(item.channel)) {
        try {
          final detail = await ref.read(campaignRepositoryProvider).detail(item.id);
          if (detail.canEditDraft) {
            destination = CampaignDraftPage(id: item.id, existing: detail);
          }
        } catch (_) {
          // Details can show its normal load and retry state.
        }
      }
      if (!mounted) return;
      await Navigator.of(context, rootNavigator: destination is CampaignDraftPage).push<void>(
        MaterialPageRoute(builder: (_) => destination));
      if (mounted) refresh();
    } finally {
      _openingCampaign = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = ref.watch(filteredCampaignsProvider(filters));
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: const Text('Campaigns'),
        actions: [
          IconButton(
            tooltip: searchOpen ? 'Close search' : 'Search campaigns',
            icon: Icon(searchOpen ? Icons.close_rounded : Icons.search_rounded),
            onPressed: searchOpen ? _closeSearch : () => setState(() => searchOpen = true),
          ),
          IconButton(
            tooltip: 'Create campaign',
            icon: const Icon(Icons.add_rounded),
            onPressed: createDraft,
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (searchOpen)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: TextField(
                  controller: search,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (value) => setState(() {
                    query = value.trim();
                    page = 1;
                  }),
                  decoration: InputDecoration(
                    hintText: 'Search campaigns',
                    prefixIcon: const Icon(Icons.search_rounded),
                  ),
                ),
              ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Row(children: [
                for (final status in campaignStatusFilters.keys)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ChoiceChip(
                      label: Text(status),
                      selected: statusView == status,
                      showCheckmark: false,
                      onSelected: (selected) {
                        if (!selected) return;
                        setState(() {
                          statusView = status;
                          page = 1;
                        });
                      },
                    ),
                  ),
              ]),
            ),
            Expanded(
              child: result.when(
                loading: () => const NotiqPageState.loading(),
                error: (_, __) => NotiqPageState.error(title: 'Campaigns could not be loaded', onRetry: refresh),
                data: (data) {
                  final shown = data.items;
                  return RefreshIndicator(
                  onRefresh: () async {
                    refresh();
                    await ref.read(filteredCampaignsProvider(filters).future);
                  },
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 20),
                    children: [
                      if (shown.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 72),
                          child: Column(children: [
                            Icon(Icons.campaign_outlined, size: 48,
                                color: theme.colorScheme.onSurfaceVariant),
                            const SizedBox(height: 12),
                            Text(query.isEmpty && statusView == 'All' ? 'No campaigns yet' : 'No matching campaigns',
                                style: theme.textTheme.titleMedium),
                            const SizedBox(height: 6),
                            Text(query.isEmpty && statusView == 'All'
                                ? 'Create a draft to get started.'
                                : 'Try another filter or search.',
                                style: theme.textTheme.bodySmall),
                          ]),
                        ),
                      for (var index = 0; index < shown.length; index++) ...[
                        if (index > 0) const Divider(height: 1, indent: 46),
                        _CampaignRow(item: shown[index], onTap: () => openCampaign(shown[index])),
                      ],
                      if (data.totalPages > 1)
                        NotiqPagination(
                          page: page,
                          totalPages: data.totalPages,
                          onPageChanged: (next) => setState(() => page = next),
                        ),
                    ],
                  ),
                );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CampaignRow extends StatelessWidget {
  const _CampaignRow({required this.item, required this.onTap});
  final CampaignItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final localizations = MaterialLocalizations.of(context);
    final rawStatus = item.status.trim().toLowerCase();
    final showStatus = switch (rawStatus) {
      'draft' || 'queued' || 'scheduled' || 'processing' || 'running' ||
      'cancelled' || 'canceled' => true,
      _ => false,
    };
    final running = rawStatus == 'processing' || rawStatus == 'running';
    final scheduled = rawStatus == 'scheduled' ? item.scheduledAt?.toLocal() : null;
    final created = item.createdAt?.toLocal();
    final channel = _campaignChannels[item.channel] ?? 'Unknown channel';
    final metadata = [
      '${item.total} ${item.total == 1 ? 'recipient' : 'recipients'}',
      if (scheduled != null)
        'Scheduled ${localizations.formatShortMonthDay(scheduled)}, ${TimeOfDay.fromDateTime(scheduled).format(context)}'
      else if (created != null)
        'Created ${localizations.formatShortMonthDay(created)}',
    ].join(' · ');
    final secondaryStyle = theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant);

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox.square(
              dimension: 34,
              child: Center(
                child: item.channel == 4
                    ? Stack(children: [
                        const Align(
                          alignment: AlignmentDirectional.topStart,
                          child: ChannelBadge(channel: 4, size: 26),
                        ),
                        PositionedDirectional(
                          end: 0,
                          bottom: 0,
                          child: Container(
                            width: 16,
                            height: 16,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: colors.primaryContainer,
                              border: Border.all(color: theme.scaffoldBackgroundColor),
                            ),
                            child: Icon(
                              Icons.campaign_rounded,
                              size: 13,
                              color: colors.onPrimaryContainer,
                            ),
                          ),
                        ),
                      ])
                    : Icon(
                        switch (item.channel) {
                          2 => Icons.email_outlined,
                          3 => Icons.sms_outlined,
                          _ => Icons.campaign_outlined,
                        },
                        semanticLabel: channel,
                        color: colors.onSurfaceVariant,
                        size: 21,
                      ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (showStatus)
                  LayoutBuilder(builder: (context, constraints) => Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: Text(item.name,
                        maxLines: 2, overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall)),
                      const SizedBox(width: 8),
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: constraints.maxWidth * .42),
                        child: _CampaignStatusLabel(status: rawStatus),
                      ),
                    ],
                  ))
                else
                  Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall),
                const SizedBox(height: 3),
                Wrap(spacing: 8, runSpacing: 3, children: [
                  Text(metadata, style: secondaryStyle),
                  if (item.failed > 0)
                    Text('${item.failed} failed', style: secondaryStyle?.copyWith(color: colors.error)),
                ]),
                if (running && item.total > 0) ...[
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: (item.sent / item.total).clamp(0.0, 1.0),
                    semanticsLabel: 'Messages sent',
                    semanticsValue: '${item.sent} of ${item.total}',
                    minHeight: 3,
                    borderRadius: BorderRadius.circular(8),
                  ),
                ],
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _CampaignStatusLabel extends StatelessWidget {
  const _CampaignStatusLabel({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final blue = dark ? const Color(0xFF93C5FD) : const Color(0xFF1D4ED8);
    final (label, description, color) = switch (status) {
      'draft' => ('Draft', 'Draft', colors.onSurfaceVariant),
      'queued' => ('Queued', 'Queued', blue),
      'scheduled' => ('Scheduled', 'Scheduled', blue),
      'processing' || 'running' => ('Running', 'Running', colors.primary),
      'cancelled' || 'canceled' => ('Cancelled', 'Cancelled', colors.onSurfaceVariant),
      _ => ('Unknown', 'Unknown status', colors.onSurfaceVariant),
    };

    return Semantics(
      label: description,
      excludeSemantics: true,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 5,
          height: 5,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Flexible(
          child: Text(label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            )),
        ),
      ]),
    );
  }
}

class CampaignDetailPage extends ConsumerStatefulWidget {
  const CampaignDetailPage({super.key, required this.id});
  final int id;
  @override
  ConsumerState<CampaignDetailPage> createState() => _CampaignDetailPageState();
}

class _CampaignDetailPageState extends ConsumerState<CampaignDetailPage> {
  bool busy = false;
  String? error;
  Future<bool> confirm(String title) async =>
      await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
                  title: Text(title),
                  content: const Text(
                      'This action changes the campaign on the server.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('Back')),
                    FilledButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('Confirm')),
                  ])) ??
      false;
  Future<void> runAction(String title, String suffix,
      {Map<String, dynamic>? body}) async {
    if (busy || !await confirm(title) || !mounted || busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref
          .read(campaignRepositoryProvider)
          .action(widget.id, suffix, body: body);
      ref.invalidate(campaignDetailProvider(widget.id));
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> duplicate() async {
    if (busy) return;
    setState(() { busy = true; error = null; });
    try {
      final seed = await ref.read(campaignRepositoryProvider).duplicate(widget.id);
      if (!mounted) return;
      if (campaignAudienceNumber(seed['audienceType']) == 4) throw StateError('Use Web to duplicate imported CSV campaigns.');
      await Navigator.of(context, rootNavigator: true).push<void>(MaterialPageRoute(builder: (_) => CampaignDraftPage(seed: seed)));
      if (mounted) ref.invalidate(filteredCampaignsProvider);
    } catch (e) { if (mounted) setState(() => error = '$e'); }
    finally { if (mounted) setState(() => busy = false); }
  }

  Future<void> reschedule() async {
    final selected = await showDatePicker(
        context: context,
        firstDate: DateTime.now(),
        lastDate: DateTime.now().add(const Duration(days: 730)));
    if (selected == null || !mounted) return;
    final time =
        await showTimePicker(context: context, initialTime: TimeOfDay.now());
    if (time == null || !mounted) return;
    final local = DateTime(
        selected.year, selected.month, selected.day, time.hour, time.minute);
    if (!local.isAfter(DateTime.now())) {
      setState(() => error = 'Choose a future date and time');
      return;
    }
    await runAction('Reschedule campaign', 'reschedule',
        body: {'scheduledAtUtc': local.toUtc().toIso8601String()});
  }

  @override
  Widget build(BuildContext context) {
    final result = ref.watch(campaignDetailProvider(widget.id));
    return Scaffold(
        appBar: AppBar(title: const Text('Campaign details')),
        body: result.when(
          loading: () => const NotiqPageState.loading(),
          error: (e, _) => Center(
              child: TextButton(
                  onPressed: () =>
                      ref.invalidate(campaignDetailProvider(widget.id)),
                  child: Text('Retry: $e'))),
          data: (item) =>
              ListView(padding: const EdgeInsets.all(16), children: [
            Text(item.name, style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: NotiqStatusChip(
                label: item.status.toLowerCase() == 'completedwithfailures'
                    ? 'Completed with failures' : item.status,
              ),
            ),
            const SizedBox(height: 20),
            Text('Delivery overview',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final metric in [
                  ('Recipients', 'totalRecipients'),
                  ('Queued', 'queuedCount'),
                  ('Sent', 'sentCount'),
                  ('Delivered', 'deliveredCount'),
                  ('Read', 'readCount'),
                  ('Failed', 'failedCount'),
                ])
                  SizedBox(
                    width: (MediaQuery.sizeOf(context).width - 42) / 2,
                    child: Card(
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${number(item.raw[metric.$2])}',
                                style: Theme.of(context).textTheme.headlineSmall),
                            const SizedBox(height: 5),
                            Text(metric.$1,
                                style: Theme.of(context).textTheme.bodySmall),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 22),
            Text('Manage campaign',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            if (error != null)
              Text(error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            FilledButton.tonal(
                onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                        builder: (_) => CampaignRecipientsPage(id: widget.id))),
                child: const Text('Recipient report')),
            if (item.canEditDraft)
              FilledButton.tonal(
                  onPressed: () async {
                    await Navigator.of(context, rootNavigator: true).push<void>(
                        MaterialPageRoute<void>(
                            builder: (_) => CampaignDraftPage(
                                id: item.id, existing: item)));
                    ref.invalidate(campaignDetailProvider(widget.id));
                  },
                  child: const Text('Edit draft')),
            if (item.canPublish)
              FilledButton(
                  onPressed: busy
                      ? null
                      : () => runAction('Publish draft', 'draft/publish'),
                  child: const Text('Publish draft')),
            if (item.canDeleteDraft)
              OutlinedButton(
                  onPressed: busy
                      ? null
                      : () async {
                          if (!await confirm('Delete draft') || !mounted || busy) return;
                          setState(() => busy = true);
                          try {
                            await ref
                                .read(campaignRepositoryProvider)
                                .action(widget.id, 'draft', method: 'DELETE');
                            if (context.mounted) Navigator.pop(context);
                          } catch (e) {
                            if (mounted) setState(() => error = '$e');
                          } finally {
                            if (mounted) setState(() => busy = false);
                          }
                        },
                  child: const Text('Delete draft')),
            if (item.canDuplicate)
              OutlinedButton(
                  onPressed: busy
                      ? null
                      : duplicate,
                  child: const Text('Duplicate')),
            if (item.canRetry)
              OutlinedButton(
                  onPressed: busy
                      ? null
                      : () =>
                          runAction('Retry failed recipients', 'retry-failed'),
                  child: const Text('Retry failed')),
            if (item.canReschedule)
              OutlinedButton(
                  onPressed: busy ? null : reschedule,
                  child: const Text('Reschedule')),
            if (item.canCancel)
              OutlinedButton(
                  onPressed: busy
                      ? null
                      : () => runAction('Cancel campaign', 'cancel',
                          body: {'reason': 'Cancelled from Notiq mobile'}),
                  child: const Text('Cancel campaign')),
          ]),
        ));
  }
}

class CampaignRecipientsPage extends ConsumerStatefulWidget {
  const CampaignRecipientsPage({super.key, required this.id});
  final int id;
  @override
  ConsumerState<CampaignRecipientsPage> createState() =>
      _CampaignRecipientsPageState();
}

class _CampaignRecipientsPageState
    extends ConsumerState<CampaignRecipientsPage> {
  int page = 1;
  String query = '';
  int? status;
  ({int id, int page, String search, int? status}) get filters => (id: widget.id, page: page, search: query, status: status);
  @override
  Widget build(BuildContext context) {
    final report =
        ref.watch(filteredRecipientsProvider(filters));
    return Scaffold(
        appBar: AppBar(title: const Text('Recipient report')),
        body: Column(children: [
          Padding(padding: const EdgeInsets.all(12), child: TextField(textInputAction: TextInputAction.search,
            decoration: const InputDecoration(labelText: 'Search recipients', prefixIcon: Icon(Icons.search)),
            onSubmitted: (v) => setState(() { query = v.trim(); page = 1; }))),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: DropdownButton<int>(isExpanded: true, value: status ?? 0,
            items: const [DropdownMenuItem(value: 0, child: Text('All statuses')), DropdownMenuItem(value: 1, child: Text('Draft')), DropdownMenuItem(value: 2, child: Text('Queued')), DropdownMenuItem(value: 3, child: Text('Scheduled')), DropdownMenuItem(value: 4, child: Text('Sent')), DropdownMenuItem(value: 5, child: Text('Delivered')), DropdownMenuItem(value: 6, child: Text('Failed')), DropdownMenuItem(value: 7, child: Text('Cancelled')), DropdownMenuItem(value: 8, child: Text('Read')), DropdownMenuItem(value: 9, child: Text('Processing'))],
            onChanged: (v) => setState(() { status = v == 0 ? null : v; page = 1; }))),
          Expanded(child: report.when(
          loading: () => const NotiqPageState.loading(),
          error: (e, _) => Center(
              child: TextButton(
                  onPressed: () => ref.invalidate(
                      filteredRecipientsProvider(filters)),
                  child: Text('Retry: $e'))),
          data: (data) => ListView(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
              child: Text('Recipient delivery',
                  style: Theme.of(context).textTheme.titleLarge),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  Chip(label: Text('Total ${number(data.summary['total'])}')),
                  Chip(label: Text('Delivered ${number(data.summary['delivered'])}')),
                  Chip(label: Text('Read ${number(data.summary['read'])}')),
                  Chip(label: Text('Failed ${number(data.summary['failed'])}')),
                ],
              ),
            ),
            const Divider(height: 24),
            for (final recipient in data.recipients)
              ListTile(
                  title: Text((recipient['recipientName'] ??
                          recipient['recipientAddress'] ??
                          '')
                      .toString()),
                  subtitle:
                      Text((recipient['recipientAddress'] ?? '').toString()),
                  trailing: Text('${recipient['status'] ?? '-'}')),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              IconButton(
                  onPressed: page > 1 ? () => setState(() => page--) : null,
                  icon: const Icon(Icons.chevron_left)),
              Text('Page $page of ${data.totalPages < 1 ? 1 : data.totalPages}'),
              IconButton(
                  onPressed: page < data.totalPages
                      ? () => setState(() => page++)
                      : null,
                  icon: const Icon(Icons.chevron_right)),
            ]),
          ]),
        )),]));
  }
}
