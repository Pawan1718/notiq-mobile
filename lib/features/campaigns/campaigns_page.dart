import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/widgets/notiq_page_state.dart';
import '../../core/widgets/notiq_status_chip.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/widgets/notiq_pagination.dart';
import 'campaign_repository.dart';
import 'campaign_draft_page.dart';
import 'campaign_saved_preview.dart';
import 'campaign_audience_selection.dart';
import 'campaign_organize_sheet.dart';
import 'campaign_assign_sheet.dart';
import 'campaign_retarget_sheet.dart';
import 'campaign_more_sheet.dart';
import '../inbox/widgets/channel_badge.dart';
import '../../core/theme/notiq_theme.dart';
import '../inbox/widgets/inbox_skeleton.dart';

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

class _CampaignDetailPageState extends ConsumerState<CampaignDetailPage> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  CampaignInsightFilter _audienceFilter = CampaignInsightFilter.all;
  int _audienceReset = 0;
  int _refreshVersion = 0;

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _openAudience(CampaignInsightFilter filter) {
    setState(() {
      _audienceFilter = filter;
      _audienceReset++;
    });
    _tabs.animateTo(1);
  }

  void _invalidateInsights() {
    setState(() => _refreshVersion++);
    ref.invalidate(campaignAudienceCountsProvider(widget.id));
    ref.invalidate(campaignFunnelProvider(widget.id));
    ref.invalidate(campaignCostsProvider(widget.id));
    ref.invalidate(campaignInsightRecipientsProvider);
    ref.invalidate(campaignLinkedConversationsProvider);
  }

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
        _invalidateInsights();
        ref.invalidate(filteredCampaignsProvider);
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _retryAllFailed() async {
    if (busy) return;
    final accepted = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Retry all eligible failed recipients?'),
      content: const Text('This applies to the entire campaign, not only selected recipients. The server checks retry eligibility and consent.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirm retry')),
      ],
    ));
    if (accepted != true || !mounted || busy) return;
    setState(() { busy = true; error = null; });
    try {
      final repository = ref.read(campaignRepositoryProvider);
      final latest = await repository.detail(widget.id);
      if (!mounted) return;
      if (!latest.canRetry) throw StateError('Campaign is no longer eligible for retry.');
      final result = await repository.retryAllFailed(widget.id);
      if (!mounted) return;
      if (number(result['campaignId']) != widget.id) throw StateError('Retry result not confirmed.');
      ref.invalidate(campaignDetailProvider(widget.id));
      ref.invalidate(filteredRecipientsProvider);
      _invalidateInsights();
      ref.invalidate(filteredCampaignsProvider);
      await showDialog<void>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('Retry result'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final entry in const [
            ('Failed recipients found', 'failedRecipientsFound'),
            ('Queued for retry', 'queuedForRetry'),
            ('Automatic retry pending', 'automaticRetryPending'),
            ('Consent blocked', 'consentBlocked'),
            ('Contact blocked', 'contactBlocked'),
            ('Skipped', 'skipped'),
          ])
            Padding(padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text('${entry.$1}: ${result[entry.$2] ?? '—'}')),
          const SizedBox(height: 8),
          const Text('Queued does not mean delivered.'),
        ])),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done'))],
      ));
    } catch (_) {
      if (mounted) {
        _invalidateInsights();
        ref.invalidate(campaignDetailProvider(widget.id));
        ref.invalidate(filteredCampaignsProvider);
        setState(() => error = 'Retry not confirmed. Refresh the campaign before trying again.');
      }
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
    setState(() => _refreshVersion++);
    ref.invalidate(campaignAudienceCountsProvider(widget.id));
    ref.invalidate(filteredRecipientsProvider);
    ref.invalidate(campaignInsightRecipientsProvider);
    ref.invalidate(campaignLinkedConversationsProvider);
    ref.invalidate(campaignCostsProvider(widget.id));
    try {
      await Future.wait<Object?>([
        ref.refresh(campaignDetailProvider(widget.id).future),
        ref.refresh(campaignFunnelProvider(widget.id).future),
      ]);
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
        await _retryAllFailed();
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
    final funnel = item == null ? null : ref.watch(campaignFunnelProvider(widget.id));
    final counts = item == null ? null : ref.watch(campaignAudienceCountsProvider(widget.id));
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final compactHeight = MediaQuery.sizeOf(context).height < 420;
    return Scaffold(
        appBar: AppBar(
          title: const Text('Campaign details', maxLines: 1, overflow: TextOverflow.ellipsis),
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
                    _menuItem(_CampaignDetailAction.retry, Icons.refresh, 'Retry all failed'),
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
            loading: () => const _CampaignDetailsSkeleton(),
            error: (e, _) => Center(
              child: TextButton(
                onPressed: _refresh,
                child: const Text('Could not load campaign. Retry'),
              ),
            ),
            data: (item) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!keyboardOpen && !compactHeight)
                  _CampaignDetailHeader(item: item, failedCount: counts?.asData?.value['failed']),
                TabBar(controller: _tabs, tabs: const [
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
                Expanded(child: TabBarView(controller: _tabs, children: [
                  _CampaignOverview(item: item, funnel: funnel, counts: counts, onRefresh: _refresh,
                    onOpenAudience: _openAudience),
                  _CampaignRecipientsBody(id: widget.id, initialFilter: _audienceFilter,
                    resetVersion: _audienceReset, refreshVersion: _refreshVersion, actionsEnabled: !busy && !result.isLoading,
                    onRetryAll: item.canRetry ? _retryAllFailed : null),
                ])),
              ],
            ),
          ),
        ),
    );
  }
}

enum _CampaignDetailAction {
  refresh, edit, publish, delete, duplicate, retry, reschedule, cancel,
}

String formatCampaignDetailStatusLabel(String rawStatus, {int failedCount = 0}) {
  final status = rawStatus.trim();
  final normalized = status.toLowerCase();
  return switch (normalized) {
    'completedwithfailures' => failedCount > 0 ? 'Completed with failures' : 'Completed',
    'partiallycancelled' || 'partiallycanceled' => 'Partially cancelled',
    'processing' || 'running' => 'Running',
    'completed' => 'Completed',
    'cancelled' || 'canceled' => 'Cancelled',
    'draft' => 'Draft',
    'queued' => 'Queued',
    'scheduled' => 'Scheduled',
    '' => 'Unknown',
    _ => status,
  };
}

class _CampaignDetailHeader extends StatelessWidget {
  const _CampaignDetailHeader({required this.item, this.failedCount});
  final CampaignDetail item;
  final Object? failedCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final channel = campaignChannelNumber(item.raw['channel']);
    final channelLabel = _campaignChannels[channel] ?? 'Unknown channel';
    final created = DateTime.tryParse('${item.raw['createdAt'] ?? item.raw['createdAtUtc']}')?.toLocal();
    final dateLabel = created == null ? null :
        '${MaterialLocalizations.of(context).formatShortDate(created)} · ${TimeOfDay.fromDateTime(created).format(context)}';
    final failed = number(failedCount ?? item.raw['failedCount']);
    final label = formatCampaignDetailStatusLabel(item.status, failedCount: failed);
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

/// The funnel is the same reconciled source used by Web Insights.
class _CampaignOverview extends ConsumerWidget {
  const _CampaignOverview({required this.item, required this.funnel, required this.counts,
    required this.onRefresh, required this.onOpenAudience});
  final CampaignDetail item;
  final AsyncValue<Map<String, dynamic>>? funnel, counts;
  final Future<void> Function() onRefresh;
  final ValueChanged<CampaignInsightFilter> onOpenAudience;

  Map<String, dynamic>? get live => funnel?.asData?.value;
  Object? _count(String key, [String? fallback]) {
    if (key == 'verifiedReplies' || key == 'notConfirmed') {
      return live?[key];
    }
    return counts?.asData?.value[key];
  }

  Widget _metric(BuildContext context, String label, Object? value,
      CampaignInsightFilter filter, IconData icon, {bool failure = false}) {
    final theme = Theme.of(context);
    final enabled = value != null;
    final color = failure && number(value) > 0
        ? theme.colorScheme.error : theme.colorScheme.onSurface;
    return Expanded(child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: enabled ? () => onOpenAudience(filter) : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 17, color: failure && number(value) > 0
                ? theme.colorScheme.error : theme.colorScheme.primary),
            const SizedBox(height: 4),
            Text(value == null ? '—' : '${number(value)}',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700, color: color)),
            const SizedBox(height: 3),
            Text(label, style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant)),
          ]),
        ),
      ),
    ));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final total = _count('targeted', 'totalRecipients');
    final pending = _count('notConfirmed');
    final refreshed = DateTime.tryParse('${live?['refreshedAtUtc']}')?.toLocal();
    final small = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        key: const PageStorageKey('campaign-overview'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          Text('Performance', style: theme.textTheme.titleMedium),
          if (funnel?.isLoading == true || counts?.isLoading == true) ...[
            const SizedBox(height: 8),
            const LinearProgressIndicator(minHeight: 2),
            Text('Syncing insights…', style: small),
          ],
          if (funnel?.hasError == true || counts?.hasError == true)
            Row(children: [
              Expanded(child: Text('Some counts are unavailable. Refresh to retry.', style: small)),
              TextButton(onPressed: onRefresh, child: const Text('Retry')),
            ]),
          const SizedBox(height: 10),
          Material(type: MaterialType.transparency, child: InkWell(
            onTap: () => onOpenAudience(CampaignInsightFilter.all),
            child: Padding(padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(children: [
                Icon(Icons.people_outline, color: theme.colorScheme.primary),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(total == null ? '—' : '${number(total)}',
                    style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                  Text('Total recipients', style: small),
                ])),
                const Icon(Icons.chevron_right),
              ]),
            ),
          )),
          const SizedBox(height: 8),
          Row(children: [
            _metric(context, 'Sent', _count('sent', 'sentCount'), CampaignInsightFilter.sent, Icons.send_outlined),
            _metric(context, 'Delivered', _count('delivered', 'deliveredCount'), CampaignInsightFilter.delivered, Icons.done_all),
            _metric(context, 'Failed', _count('failed', 'failedCount'), CampaignInsightFilter.failed, Icons.error_outline, failure: true),
          ]),
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 8),
            child: Text(pending == null ? 'Delivery confirmation: —' :
              '${number(pending)} without delivery confirmation after the recovery window', style: small),
          ),
          if (number(item.raw['queuedCount']) > 0)
            Text('${number(item.raw['queuedCount'])} queued', style: small),
          const Divider(),
          const SizedBox(height: 8),
          Text('Engagement', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Row(children: [
            _metric(context, 'Read', _count('read', 'readCount'), CampaignInsightFilter.read, Icons.visibility_outlined),
            _metric(context, 'Not read', _count('notRead'), CampaignInsightFilter.unread, Icons.visibility_off_outlined),
            _metric(context, 'Verified replies', _count('verifiedReplies'), CampaignInsightFilter.replies, Icons.reply_outlined),
          ]),
          Text('Not read means delivered without a recorded read receipt.', style: small),
          if (refreshed != null) ...[
            const SizedBox(height: 12),
            Text('Last synced ${MaterialLocalizations.of(context).formatShortDate(refreshed)} · ${TimeOfDay.fromDateTime(refreshed).format(context)}', style: small),
          ],
          const Divider(height: 28),
          CampaignSavedPreview(item: item),
          const Divider(height: 28),
          _CampaignEstimatedCost(id: item.id),
          const Divider(height: 24),
          CampaignSavedInformation(item: item),
        ],
      ),
    );
  }
}

class _CampaignEstimatedCost extends ConsumerWidget {
  const _CampaignEstimatedCost({required this.id});
  final int id;

  String _amount(Object? value) {
    final amount = value is num ? value : num.tryParse('$value');
    if (amount == null || !amount.isFinite) return '—';
    return amount.toStringAsFixed(4).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final costs = ref.watch(campaignCostsProvider(id));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Estimated cost', style: theme.textTheme.titleMedium),
      const SizedBox(height: 8),
      costs.when(
        loading: () => const LinearProgressIndicator(minHeight: 2),
        error: (_, __) => Row(children: [
          const Expanded(child: Text('Cost data unavailable')),
          TextButton(onPressed: () => ref.invalidate(campaignCostsProvider(id)),
            child: const Text('Retry')),
        ]),
        data: (data) {
          final currencies = (data['currencies'] as List? ?? const []).map(objectMap).toList();
          if (currencies.isEmpty) {
            return const Text('No positive estimated costs recorded.');
          }
          return Column(children: [
            for (final entry in currencies)
              Padding(padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Expanded(child: Text('${number(entry['billableLogCount'])} cost-recorded logs',
                    style: theme.textTheme.bodySmall)),
                  const SizedBox(width: 8),
                  Flexible(child: Text('${entry['currency'] ?? ''} ${_amount(entry['estimatedCost'])}'.trim(),
                    textAlign: TextAlign.end, style: theme.textTheme.titleMedium)),
                ]),
              ),
          ]);
        },
      ),
      const SizedBox(height: 6),
      Text('Estimated Notiq log cost. Not Meta billed amount.', style: theme.textTheme.bodySmall),
    ]);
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
  const _CampaignRecipientsBody({required this.id,
    this.initialFilter = CampaignInsightFilter.all, this.resetVersion = 0, this.refreshVersion = 0, this.actionsEnabled = true, this.onRetryAll});
  final VoidCallback? onRetryAll;
  final int refreshVersion;
  final bool actionsEnabled;
  final int id;
  final CampaignInsightFilter initialFilter;
  final int resetVersion;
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
  late CampaignInsightFilter filter = widget.initialFilter;
  final _search = TextEditingController();
  Timer? _debounce;
  final _selection = CampaignAudienceSelection();

  @override
  void didUpdateWidget(covariant _CampaignRecipientsBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshVersion != widget.refreshVersion || !widget.actionsEnabled) {
      _selection.clear();
    }
    if (oldWidget.resetVersion != widget.resetVersion || oldWidget.id != widget.id) {
      _debounce?.cancel();
      _selection.clear();
      filter = widget.initialFilter;
      page = 1;
      query = '';
      status = null;
      _search.clear();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _select(CampaignInsightFilter next) {
    if (filter == next && status == null) return;
    _debounce?.cancel();
    setState(() {
      _selection.clear();
      filter = next;
      page = 1;
      status = null;
      query = '';
      _search.clear();
    });
  }

  void _applySearch(String value) {
    _debounce?.cancel();
    if (!mounted || filter == CampaignInsightFilter.replies) return;
    final next = value.trim();
    if (next == query) return;
    setState(() { _selection.clear(); query = next; page = 1; });
  }

  void _onSearch(String value) {
    _debounce?.cancel();
    setState(() { _selection.clear(); });
    _debounce = Timer(const Duration(milliseconds: 350), () => _applySearch(value));
  }

  static const _statuses = <int, String>{
    1: 'Draft', 2: 'Queued', 3: 'Scheduled', 4: 'Sent',
    5: 'Delivered', 6: 'Failed', 7: 'Cancelled', 8: 'Read', 9: 'Processing',
  };

  Future<void> _advancedFilters() async {
    final selected = await showModalBottomSheet<int>(
      context: context, useSafeArea: true, showDragHandle: true,
      builder: (ctx) => SafeArea(top: false, child: ListView(
        shrinkWrap: true,
        children: [
          const Padding(padding: EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Text('Exact delivery status')),
          ListTile(title: const Text('All statuses'),
            trailing: status == null ? const Icon(Icons.check) : null,
            onTap: () => Navigator.pop(ctx, 0)),
          for (final entry in _statuses.entries)
            ListTile(title: Text(entry.value),
              trailing: status == entry.key ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(ctx, entry.key)),
        ],
      )),
    );
    if (!mounted || selected == null) return;
    _debounce?.cancel();
    setState(() {
      _selection.clear();
      if (filter == CampaignInsightFilter.replies) _search.clear();
      filter = CampaignInsightFilter.all;
      status = selected == 0 ? null : selected;
      query = _search.text.trim();
      page = 1;
    });
  }

  String _chipLabel(CampaignInsightFilter option) => switch (option) {
    CampaignInsightFilter.all => 'All',
    CampaignInsightFilter.replies => 'Replied',
    _ => option.label,
  };

  Object? _chipCount(Map<String, dynamic>? funnel, CampaignInsightFilter option) =>
      funnel?[switch (option) {
        CampaignInsightFilter.all => 'targeted',
        CampaignInsightFilter.sent => 'sent',
        CampaignInsightFilter.delivered => 'delivered',
        CampaignInsightFilter.read => 'read',
        CampaignInsightFilter.unread => 'notRead',
        CampaignInsightFilter.failed => 'failed',
        CampaignInsightFilter.replies => 'verifiedReplies',
      }];

  Widget _list({
    required List<Map<String, dynamic>> items,
    required int? total,
    required int totalPages,
    required bool replies,
    required Future<void> Function() refresh,
  }) {
    final theme = Theme.of(context);
    final label = replies ? 'linked customers' : 'recipients';
    return RefreshIndicator(
      onRefresh: () async {
        setState(_selection.clear);
        await refresh();
      },
      child: ListView.separated(
        key: ValueKey((filter, status, query, page)),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        itemCount: items.length + 2,
        separatorBuilder: (_, index) => index > 0 && index < items.length
            ? const Divider(height: 1) : const SizedBox.shrink(),
        itemBuilder: (context, index) {
          if (index == 0) {
            return Padding(padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(total == null ? '${items.length} $label on this page' : '$total $label',
                  style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                if (!_selection.isEmpty)
                  Row(children: [
                    IconButton(tooltip: 'Clear selection', icon: const Icon(Icons.close),
                      onPressed: () => setState(_selection.clear)),
                    Expanded(child: Text('${_selection.count} selected',
                      style: theme.textTheme.titleSmall)),
                    TextButton(
                      onPressed: widget.actionsEnabled && items.any((item) => CampaignAudienceSelection.keyOf(item, replied: replies) != null)
                          ? () => setState(() => _selection.togglePage(items, replied: replies)) : null,
                      child: Text(_selection.allOnPage(items, replied: replies)
                          ? 'Deselect page' : 'Select all on page'),
                    ),
                  ]),
                if (items.isEmpty)
                  Padding(padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Text(replies ? 'No verified replies yet' : 'No matching recipients')),
              ]),
            );
          }
          if (index == items.length + 1) {
            return NotiqPagination(page: page, totalPages: totalPages,
              onPageChanged: (value) => setState(() => page = value));
          }
          final item = items[index - 1];
          final valid = CampaignAudienceSelection.keyOf(item, replied: replies) != null;
          return _AudienceRecipientRow(
            item: item, replied: replies,
            selecting: !_selection.isEmpty,
            selected: _selection.contains(item, replied: replies),
            onToggle: widget.actionsEnabled && valid && _search.text.trim() == query
                ? () => setState(() => _selection.toggle(item, replied: replies)) : null,
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);
    final replies = filter == CampaignInsightFilter.replies;
    final campaign = ref.watch(campaignDetailProvider(widget.id)).asData?.value;
    final filters = (id: widget.id, page: page, search: query, filter: filter, status: status);
    final linked = (id: widget.id, page: page);
    final insights = ref.watch(campaignFunnelProvider(widget.id)).asData?.value;
    final counts = ref.watch(campaignAudienceCountsProvider(widget.id)).asData?.value;
    final funnel = <String, dynamic>{...?counts, 'verifiedReplies': insights?['verifiedReplies']};
    final report = replies ? null : ref.watch(campaignInsightRecipientsProvider(filters));
    final conversations = replies ? ref.watch(campaignLinkedConversationsProvider(linked)) : null;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final chipHeight = 48.0 + (MediaQuery.textScalerOf(context).scale(14) - 14).clamp(0.0, 32.0).toDouble();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 12, 4),
        child: Row(children: [
          Expanded(child: replies
            ? Text('Verified replies', style: theme.textTheme.titleSmall)
            : TextField(
                controller: _search,
                textInputAction: TextInputAction.search,
                onChanged: _onSearch,
                onSubmitted: _applySearch,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Search customers',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  suffixIcon: _search.text.isEmpty ? null : IconButton(
                    tooltip: 'Clear search',
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () { _search.clear(); _applySearch(''); setState(() {}); },
                  ),
                ),
              )),
          IconButton(
            tooltip: 'Exact status filters',
            icon: Icon(Icons.filter_alt_outlined,
              color: status != null ? theme.colorScheme.primary : null),
            onPressed: _advancedFilters,
          ),
        ]),
      ),
      if (!keyboardOpen) SizedBox(height: chipHeight, child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        scrollDirection: Axis.horizontal,
        itemCount: CampaignInsightFilter.values.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (context, index) {
          final option = CampaignInsightFilter.values[index];
          final count = _chipCount(funnel, option);
          return Center(child: ChoiceChip(
            label: Text('${_chipLabel(option)}${count == null ? '' : ' ${number(count)}'}'),
            selected: filter == option && status == null,
            showCheckmark: false,
            onSelected: (_) => _select(option),
          ));
        },
      )),
      if (status != null && !keyboardOpen)
        Padding(padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text('Exact status: ${_statuses[status]}', style: theme.textTheme.bodySmall)),
      if (replies)
        Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Text('Only campaign-linked replies. Search is not supported for this list.',
            style: theme.textTheme.bodySmall)),
      if (filter == CampaignInsightFilter.unread && !keyboardOpen)
        Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Text('Delivered without a read receipt.', style: theme.textTheme.bodySmall)),
      Expanded(child: replies
        ? conversations!.when(
            loading: () => const InboxListSkeleton(),
            error: (_, __) => NotiqPageState.error(
              title: 'Could not load replies',
              onRetry: () => ref.invalidate(campaignLinkedConversationsProvider(linked))),
            data: (data) => _list(
              items: (data['items'] as List? ?? const []).map(objectMap).toList(),
              total: data['totalCount'] == null ? null : number(data['totalCount']),
              totalPages: number(data['totalPages']), replies: true,
              refresh: () async {
                ref.invalidate(campaignAudienceCountsProvider(widget.id));
                ref.invalidate(campaignFunnelProvider(widget.id));
                try { await ref.refresh(campaignLinkedConversationsProvider(linked).future); }
                catch (_) {}
              },
            ),
          )
        : report!.when(
            loading: () => const InboxListSkeleton(),
            error: (_, __) => NotiqPageState.error(
              title: 'Could not load recipients',
              onRetry: () => ref.invalidate(campaignInsightRecipientsProvider(filters))),
            data: (data) => _list(
              items: data.recipients, total: data.totalCount,
              totalPages: data.totalPages, replies: false,
              refresh: () async {
                ref.invalidate(campaignAudienceCountsProvider(widget.id));
                ref.invalidate(campaignFunnelProvider(widget.id));
                try { await ref.refresh(campaignInsightRecipientsProvider(filters).future); }
                catch (_) {}
              },
            ),
          ),
      ),
      if (widget.actionsEnabled && !keyboardOpen && !_selection.isEmpty && (replies ? conversations?.asData != null : report?.asData != null))
        _AudienceActionBar(
          onMore: campaign == null ? null : () async {
            await showCampaignMoreSheet(context, campaign: campaign,
              selection: _selection.items, replies: replies, onRetryAll: widget.onRetryAll);
            if (mounted) setState(_selection.clear);
          },
          onRetarget: campaign == null || campaign.isDraft ||
              campaignChannelNumber(campaign.raw['channel']) != 4 ||
              _selection.totalTargetCount == 0 || _selection.totalTargetCount > 10000
              ? null : () async {
            var ids = _selection.contactIds;
            final unlinkedIds = _selection.unlinkedRecipientIds;
            if (unlinkedIds.isNotEmpty) {
              try {
                ids = await ref.read(campaignRepositoryProvider).resolveRecipientContacts(
                  widget.id,
                  recipientIds: unlinkedIds,
                  contactIds: ids,
                  excludeOptedOut: true,
                );
                if (mounted) ref.invalidate(campaignInsightRecipientsProvider);
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Could not link recipients: $e')),
                  );
                }
                return;
              }
            }
            if (!mounted || ids.isEmpty) return;
            await showCampaignRetargetSheet(context, campaignId: widget.id,
              contactIds: ids,
              unlinkedCount: 0);
            if (mounted) ref.invalidate(filteredCampaignsProvider);
          },
          onOrganize: _selection.totalTargetCount == 0 ? null : () async {
            var ids = _selection.contactIds;
            final unlinkedIds = _selection.unlinkedRecipientIds;
            if (unlinkedIds.isNotEmpty) {
              try {
                ids = await ref.read(campaignRepositoryProvider).resolveRecipientContacts(
                  widget.id,
                  recipientIds: unlinkedIds,
                  contactIds: ids,
                );
                if (mounted) ref.invalidate(campaignInsightRecipientsProvider);
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Could not link recipients: $e')),
                  );
                }
                return;
              }
            }
            if (!mounted || ids.isEmpty) return;
            await showCampaignOrganizeSheet(context, ids, 0);
          },
          onAssign: !replies || _selection.conversationIds.isEmpty ? null : () async {
            final selected = <int, int>{
              for (final item in _selection.items)
                if (number(item['conversationId']) > 0 && number(item['contactId']) > 0)
                  number(item['conversationId']): number(item['contactId']),
            };
            if (selected.isEmpty) return;
            final completed = await showCampaignAssignSheet(context, selected, widget.id);
            if (!mounted || completed == null) return;
            setState(() => _selection.removeConversations(completed));
          },
        ),
    ]);
  }
}

class _AudienceActionBar extends StatelessWidget {
  const _AudienceActionBar({this.onRetarget, this.onOrganize, this.onAssign, this.onMore});
  final VoidCallback? onRetarget, onOrganize, onAssign, onMore;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(children: [
            for (final action in [
              (Icons.campaign_outlined, 'Retarget', onRetarget),
              (Icons.folder_outlined, 'Organize', onOrganize),
              (Icons.person_add_alt_1_outlined, 'Assign', onAssign),
              (Icons.more_horiz, 'More', onMore),
            ])
              Expanded(child: Tooltip(
                message: action.$3 != null ? action.$2 : switch (action.$2) {
                  'Retarget' => 'Select 1–10,000 linked WhatsApp campaign contacts',
                  'Organize' => 'Select a linked contact',
                  'Assign' => 'Select a verified replying conversation',
                  _ => '${action.$2} is not available yet',
                },
                child: InkWell(
                  onTap: action.$3,
                  child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 48), child: Padding(padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(action.$1, color: action.$3 == null ? theme.disabledColor : theme.colorScheme.primary, size: 22),
                      const SizedBox(height: 4),
                      Text(action.$2, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: theme.textTheme.labelSmall?.copyWith(
                        color: action.$3 == null ? theme.disabledColor : theme.colorScheme.primary)),
                    ]))),
                ),
              )),
          ]),
        ),
      ]),
    );
  }
}

class _AudienceRecipientRow extends StatelessWidget {
  const _AudienceRecipientRow({required this.item, required this.replied,
    required this.selecting, required this.selected, required this.onToggle});
  final Map<String, dynamic> item;
  final bool replied, selecting, selected;
  final VoidCallback? onToggle;

  String _clean(Object? value) => value?.toString().trim() ?? '';

  void _showDetails(BuildContext context, String title, String label, String address, String failure, String? time) {
    showModalBottomSheet<void>(context: context, useSafeArea: true, isScrollControlled: true,
      builder: (ctx) => SafeArea(top: false, child: SingleChildScrollView(
        padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(title, style: Theme.of(ctx).textTheme.titleLarge),
          if (address.isNotEmpty) SelectableText(address),
          const SizedBox(height: 12), Text(label),
          if (time != null) Text(time),
          if (failure.isNotEmpty) ...[const SizedBox(height: 8), SelectableText(failure)],
          if (replied) const Text('Verified campaign-linked conversation'),
          const SizedBox(height: 12),
          Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done'))),
        ]),
      )));
  }

  int get _status => switch (_clean(item['status']).toLowerCase()) {
    'draft' => 1, 'queued' => 2, 'scheduled' => 3, 'sent' => 4,
    'delivered' => 5, 'failed' => 6, 'cancelled' || 'canceled' => 7,
    'read' => 8, 'processing' => 9, _ => number(item['status']),
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final address = _clean(item['recipientAddress']);
    final name = _clean(item[replied ? 'contactName' : 'recipientName']);
    final title = name.isNotEmpty ? name : address.isNotEmpty ? address : 'Unnamed recipient';
    final parts = title.split(RegExp(r'\s+')).where((part) => part.isNotEmpty).take(2);
    final initials = parts.map((part) => String.fromCharCode(part.runes.first)).join().toUpperCase();
    final code = _status;
    final (label, icon) = replied ? ('Replied', Icons.reply_outlined) : switch (code) {
      1 => ('Draft', Icons.edit_outlined),
      2 => ('Queued', Icons.schedule),
      3 => ('Scheduled', Icons.schedule),
      4 => ('Sent', Icons.check),
      5 => ('Delivered', Icons.done_all),
      6 => ('Failed', Icons.error_outline),
      7 => ('Cancelled', Icons.cancel_outlined),
      8 => ('Read', Icons.done_all),
      9 => ('Processing', Icons.sync),
      _ => ('Unknown', Icons.help_outline),
    };
    final statusColor = !replied && code == 6 ? colors.error
        : code == 8 ? NotiqTheme.readReceipt(colors) : replied ? colors.primary : colors.onSurfaceVariant;
    final providerError = _clean(item['providerErrorMessage']);
    final localError = _clean(item['errorMessage']);
    final failure = providerError.isNotEmpty ? providerError : localError;
    final subtitle = replied ? 'Campaign-linked conversation' : address;
    final rawTime = switch (code) {
      8 => item['readAtUtc'],
      5 => item['deliveredAtUtc'],
      4 => item['sentAtUtc'],
      3 => item['scheduledAtUtc'],
      6 || 7 => item['updatedAt'],
      _ => null,
    };
    final date = replied ? null : DateTime.tryParse(_clean(rawTime))?.toLocal();
    final time = date == null ? null :
      '${MaterialLocalizations.of(context).formatShortDate(date)} · ${TimeOfDay.fromDateTime(date).format(context)}';
    return Material(
      color: selected ? colors.primaryContainer.withValues(alpha: .35) : Colors.transparent,
      child: InkWell(
        onLongPress: onToggle,
        onTap: selecting ? onToggle : () => _showDetails(context, title, label, address, failure, time),
        child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        if (selecting)
          Checkbox(value: selected, onChanged: onToggle == null ? null : (_) => onToggle!())
        else
        CircleAvatar(radius: 19, backgroundColor: colors.primaryContainer,
          child: Text(initials, style: TextStyle(color: colors.onPrimaryContainer, fontSize: 12))),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall),
          if (subtitle.isNotEmpty)
            Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant)),
          if (!replied && code == 6 && failure.isNotEmpty)
            Text(failure, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(color: colors.error)),
          if (time != null)
            Text(time, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelSmall),
        ])),
        const SizedBox(width: 8),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Icon(icon, size: 19, color: statusColor),
          const SizedBox(height: 2),
          Text(label, style: theme.textTheme.labelSmall?.copyWith(color: statusColor)),
        ]),
      ]),
        ),
      ),
    );
  }
}

class _CampaignDetailsSkeleton extends StatelessWidget {
  const _CampaignDetailsSkeleton();

  Widget _bone(BuildContext context, double width, double height) => Container(
    width: width, height: height,
    decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(6)),
  );

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading campaign details', liveRegion: true,
    child: ExcludeSemantics(child: ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        Row(children: [
          _bone(context, 36, 36),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _bone(context, double.infinity, 16),
            const SizedBox(height: 8), _bone(context, 100, 12),
          ])),
        ]),
        const SizedBox(height: 20), _bone(context, double.infinity, 40),
        const SizedBox(height: 20),
        for (var i = 0; i < 2; i++) ...[
          _bone(context, 110, 16),
          const SizedBox(height: 12),
          Row(children: [
            for (var j = 0; j < 3; j++)
              Expanded(child: Padding(padding: const EdgeInsets.only(right: 10),
                child: _bone(context, double.infinity, 52))),
          ]),
          const SizedBox(height: 20),
        ],
        _bone(context, double.infinity, 140),
      ],
    )),
  );
}
