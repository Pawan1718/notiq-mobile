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
      if (mounted) {
        ref.invalidate(campaignDetailProvider(widget.id));
        ref.invalidate(filteredRecipientsProvider);
        ref.invalidate(filteredCampaignsProvider);
      }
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

  Future<void> _refresh() async {
    if (busy) return;
    ref.invalidate(filteredRecipientsProvider);
    try {
      await ref.refresh(campaignDetailProvider(widget.id).future);
    } catch (_) {
      // The detail provider renders its own error and retry state.
    }
  }

  Future<void> _deleteDraft() async {
    if (busy || !await confirm('Delete draft') || !mounted || busy) return;
    setState(() { busy = true; error = null; });
    try {
      await ref.read(campaignRepositoryProvider)
          .action(widget.id, 'draft', method: 'DELETE');
      if (mounted) {
        ref.invalidate(filteredCampaignsProvider);
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _handleMenu(_CampaignDetailAction action, CampaignDetail item) async {
    if (busy) return;
    switch (action) {
      case _CampaignDetailAction.refresh:
        await _refresh();
        return;
      case _CampaignDetailAction.edit:
        await Navigator.of(context, rootNavigator: true).push<void>(
          MaterialPageRoute(builder: (_) => CampaignDraftPage(id: item.id, existing: item)),
        );
        if (mounted) await _refresh();
        return;
      case _CampaignDetailAction.publish:
        await runAction('Publish draft', 'draft/publish');
        return;
      case _CampaignDetailAction.delete:
        await _deleteDraft();
        return;
      case _CampaignDetailAction.duplicate:
        await duplicate();
        return;
      case _CampaignDetailAction.retry:
        await runAction('Retry failed recipients', 'retry-failed');
        return;
      case _CampaignDetailAction.reschedule:
        await reschedule();
        return;
      case _CampaignDetailAction.cancel:
        await runAction('Cancel campaign', 'cancel',
            body: {'reason': 'Cancelled from Notiq mobile'});
        return;
    }
  }

  PopupMenuItem<_CampaignDetailAction> _menuItem(
      _CampaignDetailAction action, IconData icon, String label) =>
      PopupMenuItem(
        value: action,
        child: Row(children: [
          Icon(icon, size: 20),
          const SizedBox(width: 12),
          Expanded(child: Text(label)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final result = ref.watch(campaignDetailProvider(widget.id));
    final item = result.asData?.value;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Campaign details'),
          actions: [
            if (item != null)
              PopupMenuButton<_CampaignDetailAction>(
                enabled: !busy,
                tooltip: 'Campaign actions',
                icon: const Icon(Icons.more_vert),
                onSelected: (action) => _handleMenu(action, item),
                itemBuilder: (_) => [
                  _menuItem(_CampaignDetailAction.refresh, Icons.refresh, 'Refresh'),
                  if (item.canEditDraft)
                    _menuItem(_CampaignDetailAction.edit, Icons.edit_outlined, 'Edit draft'),
                  if (item.canPublish)
                    _menuItem(_CampaignDetailAction.publish, Icons.send_outlined, 'Publish draft'),
                  if (item.canDuplicate)
                    _menuItem(_CampaignDetailAction.duplicate, Icons.copy_outlined, 'Duplicate'),
                  if (item.canRetry)
                    _menuItem(_CampaignDetailAction.retry, Icons.refresh, 'Retry failed'),
                  if (item.canReschedule)
                    _menuItem(_CampaignDetailAction.reschedule, Icons.schedule, 'Reschedule'),
                  if (item.canCancel)
                    _menuItem(_CampaignDetailAction.cancel, Icons.cancel_outlined, 'Cancel campaign'),
                  if (item.canDeleteDraft)
                    _menuItem(_CampaignDetailAction.delete, Icons.delete_outline, 'Delete draft'),
                ],
              ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: result.when(
            loading: () => const NotiqPageState.loading(),
            error: (e, _) => Center(
              child: TextButton(
                onPressed: _refresh,
                child: const Text('Could not load campaign. Retry'),
              ),
            ),
            data: (item) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _CampaignDetailHeader(item: item),
                const TabBar(tabs: [
                  Tab(text: 'Overview'),
                  Tab(text: 'Audience'),
                ]),
                if (busy || result.isRefreshing)
                  const LinearProgressIndicator(minHeight: 2),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
                    child: Row(children: [
                      Expanded(child: Text(error!,
                        style: TextStyle(color: Theme.of(context).colorScheme.error))),
                      IconButton(
                        tooltip: 'Dismiss error',
                        onPressed: () => setState(() => error = null),
                        icon: const Icon(Icons.close),
                      ),
                    ]),
                  ),
                Expanded(child: TabBarView(children: [
                  _CampaignOverview(item: item, onRefresh: _refresh),
                  _CampaignRecipientsBody(id: widget.id),
                ])),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum _CampaignDetailAction {
  refresh, edit, publish, delete, duplicate, retry, reschedule, cancel,
}

class _CampaignDetailHeader extends StatelessWidget {
  const _CampaignDetailHeader({required this.item});
  final CampaignDetail item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final channel = campaignChannelNumber(item.raw['channel']);
    final channelLabel = _campaignChannels[channel] ?? 'Unknown channel';
    final created = DateTime.tryParse('${item.raw['createdAt'] ?? item.raw['createdAtUtc']}')?.toLocal();
    final dateLabel = created == null ? null :
        '${MaterialLocalizations.of(context).formatShortDate(created)} · ${TimeOfDay.fromDateTime(created).format(context)}';
    final status = item.status.trim();
    final normalized = status.toLowerCase();
    final failed = number(item.raw['failedCount']);
    final label = switch (normalized) {
      'completedwithfailures' => failed > 0 ? 'Completed' : 'Completed with failures',
      'processing' || 'running' => 'Running',
      'completed' => 'Completed',
      'cancelled' || 'canceled' => 'Cancelled',
      'draft' => 'Draft',
      'queued' => 'Queued',
      'scheduled' => 'Scheduled',
      '' => 'Unknown',
      _ => status,
    };
    final secondary = theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (channel == 4)
          const ChannelBadge(channel: 4, size: 32)
        else
          SizedBox.square(
            dimension: 32,
            child: Icon(
              switch (channel) {
                2 => Icons.email_outlined,
                3 => Icons.sms_outlined,
                _ => Icons.campaign_outlined,
              },
              color: colors.onSurfaceVariant,
              semanticLabel: channelLabel,
            ),
          ),
        const SizedBox(width: 10),
        Expanded(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(item.name.trim().isEmpty ? 'Campaign' : item.name,
              maxLines: 2, overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 3),
            Text([channelLabel, if (dateLabel != null) dateLabel].join(' · '),
              style: secondary),
            const SizedBox(height: 5),
            Wrap(spacing: 8, runSpacing: 3, crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                NotiqStatusChip(label: label),
                if (failed > 0)
                  Text('$failed failed',
                    style: secondary?.copyWith(color: colors.error, fontWeight: FontWeight.w600)),
              ],
            ),
          ],
        )),
      ]),
    );
  }
}

/// Phase 1 uses the original detail counters. Reconciled funnel metrics and
/// metric-to-audience navigation are introduced together in phase 2.
class _CampaignOverview extends StatelessWidget {
  const _CampaignOverview({required this.item, required this.onRefresh});
  final CampaignDetail item;
  final Future<void> Function() onRefresh;

  Widget _metric(BuildContext context, String label, String key, {bool failure = false}) {
    final theme = Theme.of(context);
    final value = item.raw[key];
    return Expanded(child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value == null ? '—' : '${number(value)}',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: failure && number(value) > 0 ? theme.colorScheme.error : null,
            )),
          const SizedBox(height: 3),
          Text(label, style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant)),
        ],
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = item.raw['totalRecipients'];
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        key: const PageStorageKey('campaign-overview'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          Text('Performance', style: theme.textTheme.titleMedium),
          const SizedBox(height: 10),
          Row(children: [
            Icon(Icons.people_outline, color: theme.colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(total == null ? '—' : '${number(total)}',
                  style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                Text('Total recipients', style: theme.textTheme.bodySmall),
              ],
            )),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            _metric(context, 'Sent', 'sentCount'),
            _metric(context, 'Delivered', 'deliveredCount'),
            _metric(context, 'Failed', 'failedCount', failure: true),
          ]),
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 12),
            child: Text(item.raw['queuedCount'] == null ? 'Queued: —' :
              '${number(item.raw['queuedCount'])} queued',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ),
          const Divider(),
          const SizedBox(height: 8),
          Text('Engagement', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Row(children: [
            _metric(context, 'Read', 'readCount'),
          ]),
        ],
      ),
    );
  }
}

class CampaignRecipientsPage extends ConsumerStatefulWidget {
  const CampaignRecipientsPage({super.key, required this.id});
  final int id;
  @override
  ConsumerState<CampaignRecipientsPage> createState() =>
      _CampaignRecipientsPageState();
}

class _CampaignRecipientsPageState extends ConsumerState<CampaignRecipientsPage> {
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Recipient report')),
    body: _CampaignRecipientsBody(id: widget.id),
  );
}

class _CampaignRecipientsBody extends ConsumerStatefulWidget {
  const _CampaignRecipientsBody({required this.id});
  final int id;
  @override
  ConsumerState<_CampaignRecipientsBody> createState() => _CampaignRecipientsBodyState();
}

class _CampaignRecipientsBodyState extends ConsumerState<_CampaignRecipientsBody>
    with AutomaticKeepAliveClientMixin<_CampaignRecipientsBody> {
  @override
  bool get wantKeepAlive => true;
  int page = 1;
  String query = '';
  int? status;
  ({int id, int page, String search, int? status}) get filters => (id: widget.id, page: page, search: query, status: status);
  @override
  Widget build(BuildContext context) {
    super.build(context);
    final report = ref.watch(filteredRecipientsProvider(filters));
    return Column(children: [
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
        )),]);
  }
}
