import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'inbox_models.dart';
import 'inbox_repository.dart';
import 'inbox_channel_availability.dart';
import '../../core/auth/auth_controller.dart';
import 'widgets/conversation_tile.dart';
import 'widgets/channel_badge.dart';
import 'widgets/mint_mark.dart';
import 'widgets/inbox_group_picker.dart';
import '../contacts/contact_repository.dart';
import '../../core/realtime/inbox_realtime_service.dart';

enum InboxDetailsSection { all, customer, assignment, mode, status, tags, notes }

/// Conversation collaboration controls backed by existing Notiq API routes.
class InboxDetailsSheet extends ConsumerStatefulWidget {
  const InboxDetailsSheet({
    super.key,
    required this.conversation,
    required this.onUpdated,
    this.section = InboxDetailsSection.all,
    this.fullPage = false,
    this.onOpenMedia,
    this.onOpenTimeline,
  });

  final InboxConversation conversation;
  final ValueChanged<InboxConversation> onUpdated;
  final InboxDetailsSection section;
  final bool fullPage;
  final VoidCallback? onOpenMedia;
  final VoidCallback? onOpenTimeline;

  @override
  ConsumerState<InboxDetailsSheet> createState() => _InboxDetailsSheetState();
}

class _InboxDetailsSheetState extends ConsumerState<InboxDetailsSheet> {
  late InboxConversation conversation;
  bool saving = false;
  late final TextEditingController notes;
  String? notesBaseline;
  bool notesConflict = false;
  String? error;
  String labelSearch = '';
  final labelChanges = <int, bool>{};

  @override
  void initState() {
    super.initState();
    conversation = widget.conversation;
    notesBaseline = conversation.internalNotes;
    notes = TextEditingController(text: notesBaseline ?? '');
  }

  @override
  void dispose() { notes.dispose(); super.dispose(); }

  Future<void> update(Future<InboxConversation> Function() action) async {
    if (saving) return;
    setState(() { saving = true; error = null; });
    try {
      final changed = await action();
      if (!mounted) return;
      setState(() {
        conversation = changed;
        if (notes.text == notesBaseline || changed.internalNotes == notes.text.trim()) {
          notesBaseline = changed.internalNotes;
          notes.text = notesBaseline ?? '';
          notesConflict = false;
        } else if (changed.internalNotes != notesBaseline) {
          notesConflict = true;
        }
      });
      widget.onUpdated(changed);
    } catch (_) {
      if (mounted) setState(() => error = 'Could not update conversation. Check permissions and retry.');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> createTag() async {
    if (saving || !conversation.canTag) return;
    String name = '';
    final selected = await showDialog<String>(context: context, builder: (dialog) =>
      AlertDialog(title: const Text('Create conversation tag'),
        content: TextField(autofocus: true, maxLength: 80, onChanged: (value) => name = value,
          decoration: const InputDecoration(labelText: 'Tag name')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Cancel')),
          FilledButton(onPressed: () { if (name.trim().isNotEmpty) Navigator.pop(dialog, name.trim()); },
            child: const Text('Create')),
        ]));
    if (!mounted || selected == null || saving) return;
    setState(() { saving = true; error = null; });
    try {
      await ref.read(inboxRepositoryProvider).createTag(selected);
      if (mounted) ref.invalidate(inboxTagsProvider);
    } catch (_) {
      if (mounted) setState(() => error = 'Could not create tag. Check permissions and retry.');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> _editSection(InboxDetailsSection section) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => FractionallySizedBox(
        heightFactor: section == InboxDetailsSection.notes ? .82 : .65,
        child: InboxDetailsSheet(
          conversation: conversation,
          section: section,
          onUpdated: (updated) {
            if (!mounted) return;
            setState(() => conversation = updated);
            widget.onUpdated(updated);
          },
        ),
      ),
    );
  }

  Future<void> _copyContactValue(String label, String value) async {
    try {
      await Clipboard.setData(ClipboardData(text: value));
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$label copied')),
      );
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Couldn’t copy. Try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.read(inboxRepositoryProvider);
    final theme = Theme.of(context);
    final all = widget.section == InboxDetailsSection.all && !widget.fullPage;
    final statusLabel = switch (conversation.status) {
      1 => 'Open',
      2 => 'Resolved',
      3 => 'Pending',
      _ => 'Status unavailable',
    };
    final modeLabel = switch (conversation.mode) {
      1 => 'Mint',
      2 => 'You',
      _ => 'Mode unavailable',
    };
    final modeIcon = conversation.mode == 1
        ? const MintMark() : const Icon(Icons.person_outline, size: 16);
    Widget sectionHeading(String title) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Text(title, style: theme.textTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.w700,
      )),
    );
    final showAssignment = conversation.canCollaborate && (all || widget.section == InboxDetailsSection.assignment);
    final showTags = conversation.canTag && (all || widget.section == InboxDetailsSection.tags);
    final showMode = InboxChannel.supported.contains(conversation.channel) && (all || widget.section == InboxDetailsSection.mode);
    final account = ref.watch(accountProfileProvider).valueOrNull;
    final owner = isInboxOwner(account?.role);
    final userId = account?.userId;
    final showNotes = conversation.canUseNotes && (all || widget.section == InboxDetailsSection.notes);
    final showCustomer = widget.fullPage || all || widget.section == InboxDetailsSection.customer;
    final contactId = conversation.contactId;
    final profile = showCustomer && contactId != null && contactId > 0
        ? ref.watch(contactDetailProvider(contactId)) : null;
    ref.listen(inboxRealtimeProvider, (_, next) {
      final event = next.valueOrNull;
      if (event?.conversationId != conversation.id || event?.updatedConversation == null) return;
      final changed = applyInboxConversationUpdate(conversation, event!.updatedConversation!);
      if (changed == null || saving) return;
      setState(() {
        conversation = changed;
        if (notes.text == (notesBaseline ?? '')) {
          notesBaseline = changed.internalNotes;
          notes.text = notesBaseline ?? '';
        } else if (changed.internalNotes != notesBaseline) {
          notesConflict = true;
        }
      });
    });
    final canGroup = widget.fullPage && InboxChannel.supported.contains(conversation.channel);
    final groups = canGroup && profile?.valueOrNull?.groupIds.isNotEmpty == true
        ? ref.watch(contactGroupsProvider) : null;
    final contact = profile?.valueOrNull;
    final phoneNumbers = <String>{};
    final contactFields = [
      (label: 'WhatsApp', value: contact?.whatsapp ?? '', icon: Icons.chat_outlined),
      (label: 'Mobile', value: contact?.mobile ?? '', icon: Icons.phone_outlined),
      (label: 'Contact number', value: conversation.phoneNumber, icon: Icons.phone_outlined),
    ].where((field) {
      final value = field.value.trim();
      if (value.isEmpty) return false;
      final digits = value.replaceAll(RegExp(r'[^0-9]'), '');
      return phoneNumbers.add(digits.isEmpty ? value : digits);
    }).toList();
    Widget sectionCard(List<Widget> children) => Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        child: Column(children: children),
      ),
    );
    final assignees = showAssignment ? ref.watch(inboxAssigneesProvider) : const AsyncData<List<InboxAssignee>>([]);
    final tags = showTags ? ref.watch(inboxTagsProvider) : const AsyncData<List<InboxTag>>([]);
    final body = LayoutBuilder(builder: (context, constraints) {
      final stackControls = constraints.maxWidth < 360 ||
          MediaQuery.textScalerOf(context).scale(14) > 19;
      return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: ListView(
          shrinkWrap: !widget.fullPage,
          children: [
            if (!widget.fullPage) Row(children: [
              Expanded(child: Text(switch (widget.section) {
                InboxDetailsSection.status => 'Change status',
                InboxDetailsSection.mode => 'Who should reply?',
                InboxDetailsSection.assignment => 'Assign conversation',
                InboxDetailsSection.tags => 'Manage labels',
                InboxDetailsSection.notes => 'Internal notes',
                _ => 'Conversation details',
              },
                  style: Theme.of(context).textTheme.titleLarge)),
              IconButton(
                tooltip: 'Close details',
                onPressed: saving ? null : () => Navigator.pop(context),
                icon: const Icon(Icons.close),
              ),
            ]),
            if (error != null) Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(error!, style: TextStyle(
                  color: Theme.of(context).colorScheme.error)),
            ),
            const SizedBox(height: 12),
            if (showCustomer) ...[
              if (widget.fullPage)
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(children: [
                      ChannelAvatar(
                        initials: conversationInitials(conversationDisplayName(conversation)),
                        channel: conversation.channel,
                        size: 72,
                        badgeSize: 24,
                      ),
                      const SizedBox(height: 12),
                      Text(conversationDisplayName(conversation),
                        textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
                      Text(InboxChannel.label(conversation.channel),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant)),
                      const SizedBox(height: 12),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Chip(avatar: const Icon(Icons.circle, size: 8), label: Text(statusLabel)),
                          if (InboxChannel.supported.contains(conversation.channel))
                            Chip(avatar: modeIcon, label: Text(modeLabel)),
                          if (conversation.canCollaborate)
                            Chip(avatar: const Icon(Icons.person_outline, size: 16),
                              label: Text(conversation.assignedUserName?.trim().isNotEmpty == true
                                  ? conversation.assignedUserName! : 'Unassigned')),
                        ],
                      ),
                    ]),
                  ),
                )
              else
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: ChannelAvatar(initials: conversationInitials(conversationDisplayName(conversation)), channel: conversation.channel),
                  title: Text(conversationDisplayName(conversation)),
                  subtitle: Text(InboxChannel.label(conversation.channel)),
                ),
              if (widget.fullPage) sectionHeading('Contact information'),
              sectionCard([
                for (final field in contactFields)
                  ListTile(contentPadding: EdgeInsets.zero,
                    leading: field.label == 'WhatsApp'
                        ? const ChannelBadge(channel: InboxChannel.whatsapp)
                        : Icon(field.icon),
                    title: Text(field.label),
                    subtitle: SelectableText(field.value.trim()),
                    trailing: IconButton(
                      tooltip: 'Copy ${field.label}',
                      icon: const Icon(Icons.copy_outlined),
                      onPressed: () => _copyContactValue(field.label, field.value.trim()),
                    )),
                if (contact != null && contact.email.trim().isNotEmpty)
                  ListTile(contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.email_outlined),
                    title: const Text('Email'),
                    subtitle: SelectableText(contact.email.trim()),
                    trailing: IconButton(
                      tooltip: 'Copy email',
                      icon: const Icon(Icons.copy_outlined),
                      onPressed: () => _copyContactValue('Email', contact.email.trim()),
                    )),
                if (profile?.isLoading == true && contact == null)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: LinearProgressIndicator(),
                  ),
                if (profile?.hasError == true)
                  ListTile(contentPadding: EdgeInsets.zero,
                    title: const Text('Couldn’t load the contact profile'),
                    subtitle: TextButton(
                      onPressed: () => ref.invalidate(contactDetailProvider(contactId!)),
                      child: const Text('Retry profile'),
                    )),
                if (contactFields.isEmpty && (contact?.email.trim().isEmpty ?? true) &&
                    profile?.isLoading != true && profile?.hasError != true)
                  const ListTile(contentPadding: EdgeInsets.zero,
                    title: Text('No contact information available')),
                if (contact != null) ...[
                  ListTile(contentPadding: EdgeInsets.zero,
                    title: const Text('Contact status'),
                    subtitle: Text(contact.active ? 'Active' : 'Inactive')),
                  ExpansionTile(tilePadding: EdgeInsets.zero,
                    leading: const Icon(Icons.verified_user_outlined),
                    title: const Text('Channel consent'),
                    expandedAlignment: AlignmentDirectional.centerStart,
                    children: [Text([
                      'WhatsApp: ${contact.whatsappAllowed ? 'Allowed' : 'Not allowed'}',
                      'SMS: ${contact.smsAllowed ? 'Allowed' : 'Not allowed'}',
                      'Email: ${contact.emailAllowed ? 'Allowed' : 'Not allowed'}',
                    ].join('\n'))]),
                ],
              ]),
              if (widget.onOpenMedia != null || widget.onOpenTimeline != null) ...[
                sectionHeading('Chat activity'),
                sectionCard([
                  if (widget.onOpenMedia != null)
                    ListTile(contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.folder_outlined),
                      title: const Text('Media & documents'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: saving ? null : widget.onOpenMedia),
                  if (widget.onOpenMedia != null && widget.onOpenTimeline != null)
                    const Divider(height: 1),
                  if (widget.onOpenTimeline != null)
                    ListTile(contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.history),
                      title: const Text('Customer journey'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: saving ? null : widget.onOpenTimeline),
                ]),
              ],
              const SizedBox(height: 12),
            ],
            if (widget.fullPage && (canGroup || conversation.canTag || conversation.canUseNotes)) ...[
              sectionHeading('Workspace'),
              sectionCard([
                if (canGroup)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.groups_outlined),
                    title: const Text('Contact groups'),
                    subtitle: Text(
                      profile?.hasError == true || groups?.hasError == true
                          ? 'Couldn’t load groups'
                          : profile?.isLoading == true || groups?.isLoading == true
                              ? 'Loading groups…'
                              : contact == null ? 'Add this contact to a group'
                              : contact.groupIds.isEmpty ? 'No groups assigned'
                              : (groups?.valueOrNull ?? const <Map<String, dynamic>>[])
                                  .where((group) => contact.groupIds.contains(group['id']))
                                  .map((group) => group['name'].toString()).join(', '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: const Icon(Icons.group_add_outlined),
                    onTap: saving ? null : () => showInboxGroupPicker(context, conversation),
                  ),
                if (canGroup && (conversation.canTag || conversation.canUseNotes))
                  const Divider(height: 1),
                if (conversation.canTag)
                  ListTile(contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.sell_outlined),
                    title: const Text('Labels'),
                    subtitle: Text(conversation.tags.isEmpty ? 'No labels assigned'
                      : conversation.tags.map((tag) => tag.name).join(', '),
                      maxLines: 2, overflow: TextOverflow.ellipsis),
                    trailing: const Icon(Icons.edit_outlined),
                    onTap: saving ? null : () => _editSection(InboxDetailsSection.tags)),
                if (conversation.canTag && conversation.canUseNotes) const Divider(height: 1),
                if (conversation.canUseNotes)
                  ListTile(contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.sticky_note_2_outlined),
                    title: const Text('Internal notes'),
                    subtitle: Text(conversation.internalNotes == null ? 'Notes unavailable'
                      : conversation.internalNotes!.trim().isEmpty ? 'No notes yet'
                      : conversation.internalNotes!,
                      maxLines: 3, overflow: TextOverflow.ellipsis),
                    trailing: const Icon(Icons.edit_outlined),
                    onTap: saving ? null : () => _editSection(InboxDetailsSection.notes)),
              ]),
            ],
            if ((all || widget.section == InboxDetailsSection.status) && conversation.canCollaborate) ...[
            Text('Status', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            SegmentedButton<int>(
              direction: stackControls ? Axis.vertical : Axis.horizontal,
              segments: const [
                ButtonSegment(value: 1, label: Text('Open')),
                ButtonSegment(value: 3, label: Text('Pending')),
                ButtonSegment(value: 2, label: Text('Resolved')),
              ],
              emptySelectionAllowed: true,
              selected: {if (const [1, 2, 3].contains(conversation.status)) conversation.status},
              onSelectionChanged: saving ? null : (values) {
                if (values.isEmpty || values.first == conversation.status) return;
                update(() => repo.updateStatus(conversation.id, values.first, channel: conversation.channel));
              },
            ),
            const SizedBox(height: 22),
            ],
            if (showMode) ...[
            if (all) Text('Who should reply?',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            SegmentedButton<int>(
              direction: stackControls ? Axis.vertical : Axis.horizontal,
              segments: [
                ButtonSegment(value: 1, icon: const MintMark(), label: const Text('Mint'), enabled: owner || conversation.mode == 1),
                const ButtonSegment(value: 2, icon: Icon(Icons.person_outline), label: Text('You')),
              ],
              emptySelectionAllowed: true,
              selected: {if (const [1, 2].contains(conversation.mode)) conversation.mode},
              onSelectionChanged: saving ? null : (values) {
                if (values.isEmpty || values.first == conversation.mode || (values.first == 1 && !owner)) return;
                update(() => repo.updateMode(conversation.id, values.first,
                  channel: conversation.channel, current: conversation));
              },
            ),
            if (owner && conversation.channel == InboxChannel.whatsapp)
              const Text('Mint needs WhatsApp AI enabled in your workspace.'),
            const SizedBox(height: 22),
            ],
            if (showAssignment) ...[
            Text('Assigned agent',
                style: Theme.of(context).textTheme.titleMedium),
            assignees.when(
              loading: () => const LinearProgressIndicator(),
              error: (_, __) => TextButton(
                onPressed: () => ref.invalidate(inboxAssigneesProvider),
                child: const Text('Retry loading agents'),
              ),
              data: (items) => DropdownButtonFormField<int>(
                key: ValueKey(conversation.assignedUserId),
                initialValue: conversation.assignedUserId ?? -1,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Assigned to'),
                items: [
                  const DropdownMenuItem(value: -1, child: Text('Unassigned')),
                  if (conversation.assignedUserId != null && !items.any((a) => a.id == conversation.assignedUserId))
                    DropdownMenuItem(value: conversation.assignedUserId, child: Text(conversation.assignedUserName ?? 'Current agent')),
                  ...items.map((agent) => DropdownMenuItem(
                    value: agent.id,
                    child: Text(agent.name, overflow: TextOverflow.ellipsis),
                  )),
                ],
                onChanged: saving ? null : (id) {
                  if (id == null || id == (conversation.assignedUserId ?? -1)) return;
                  update(() => repo.updateAssignment(conversation.id, id == -1 ? null : id, channel: conversation.channel));
                },
              ),
            ),
            const SizedBox(height: 22),
            ],
            if (showAssignment && userId != null && userId > 0 && conversation.assignedUserId != userId)
              OutlinedButton(onPressed: saving ? null : () => update(() => repo.updateAssignment(conversation.id, userId, channel: conversation.channel)), child: const Text('Assign to me')),
            if (showTags) ...[
            Row(children: [Expanded(child: Text('Labels', style: Theme.of(context).textTheme.titleMedium)),
              TextButton.icon(onPressed: saving ? null : createTag, icon: const Icon(Icons.add), label: const Text('New label'))]),
            const SizedBox(height: 8),
            tags.when(
              loading: () => const LinearProgressIndicator(),
              error: (_, __) => TextButton(
                onPressed: () => ref.invalidate(inboxTagsProvider),
                child: const Text('Retry loading labels'),
              ),
              data: (items) {
                final labels = {for (final tag in conversation.tags) tag.id: tag,
                  for (final tag in items) tag.id: tag}.values;
                final matches = labels.where((tag) => tag.name.toLowerCase().contains(labelSearch));
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  TextField(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search), hintText: 'Search labels'),
                    onChanged: (value) => setState(() => labelSearch = value.trim().toLowerCase()),
                  ),
                  const SizedBox(height: 8),
                  if (matches.isEmpty) const Text('No matching labels'),
                  for (final tag in matches)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(tag.name),
                      value: labelChanges[tag.id] ?? conversation.tags.any((item) => item.id == tag.id),
                      onChanged: saving ? null : (selected) => setState(() {
                        if (selected == null) return;
                        if (selected == conversation.tags.any((item) => item.id == tag.id)) {
                          labelChanges.remove(tag.id);
                        } else {
                          labelChanges[tag.id] = selected;
                        }
                      }),
                    ),
                  FilledButton(
                    onPressed: saving || labelChanges.isEmpty ? null : () async {
                      final ids = conversation.tags.map((tag) => tag.id).toSet();
                      for (final change in labelChanges.entries) {
                        if (change.value) { ids.add(change.key); }
                        else { ids.remove(change.key); }
                      }
                      await update(() => repo.updateTags(conversation.id, ids.toList()));
                      if (mounted && error == null) {
                        setState(labelChanges.clear);
                        if (widget.section == InboxDetailsSection.tags) Navigator.pop(context);
                      }
                    },
                    child: const Text('Apply labels'),
                  ),
                ]);
              },
            ),
            ],
            if (showNotes) ...[
              const SizedBox(height: 16),
              Text('Internal notes', style: Theme.of(context).textTheme.titleMedium),
              const Text('Private to your workspace. Never sent to the customer.'),
              if (notesBaseline == null) const Text('Notes unavailable. Reopen conversation from a refreshed inbox before editing.')
              else ...[
                TextField(controller: notes, enabled: !saving && !notesConflict,
                  minLines: 3, maxLines: 7, maxLength: 4000,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(hintText: 'Add internal notes')),
                if (notesConflict)
                  TextButton(onPressed: saving ? null : () => setState(() {
                    notesBaseline = conversation.internalNotes;
                    notes.text = notesBaseline ?? '';
                    notesConflict = false;
                  }), child: const Text('Notes changed remotely. Reload server notes')),
                FilledButton(onPressed: saving || notesConflict || notes.text == notesBaseline ? null : () async {
                  final accepted = await showDialog<bool>(context: context, builder: (dialog) => AlertDialog(
                    title: const Text('Save internal notes?'),
                    content: const Text('This replaces the existing shared note for this conversation.'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Cancel')),
                      FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Save')),
                    ],
                  ));
                  if (mounted && accepted == true && !notesConflict) {
                    await update(() => repo.updateInternalNotes(conversation.id, notes.text.trim()));
                  }
                }, child: const Text('Save notes')),
              ],
            ],
            if (saving) const Padding(
              padding: EdgeInsets.only(top: 16),
              child: LinearProgressIndicator(),
            ),
          ],
        ),
      ),
      );
    });

    if (!widget.fullPage) return body;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Customer details'),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Customer details actions',
            icon: const Icon(Icons.more_vert_rounded),
            offset: const Offset(0, 8),
            enabled: !saving,
            onSelected: (action) {
              switch (action) {
                case 'status': _editSection(InboxDetailsSection.status); break;
                case 'mode': _editSection(InboxDetailsSection.mode); break;
                case 'assignment': _editSection(InboxDetailsSection.assignment); break;
                case 'refresh':
                  if (contactId != null && contactId > 0) {
                    ref.invalidate(contactDetailProvider(contactId));
                  }
                  update(() async {
                    final refreshed = await repo.findConversation(conversation);
                    if (refreshed == null) throw StateError('Conversation unavailable');
                    return refreshed;
                  });
                  break;
              }
            },
            itemBuilder: (_) => [
              if (conversation.canCollaborate)
                _customerMenuItem('status', Icons.check_circle_outline, 'Change status'),
              if (InboxChannel.supported.contains(conversation.channel))
                _customerMenuItem('mode', Icons.person_outline, 'Who should reply?', leading: modeIcon),
              if (conversation.canCollaborate)
                _customerMenuItem('assignment', Icons.person_add_outlined, 'Assign conversation'),
              _customerMenuItem('refresh', Icons.refresh, 'Refresh details'),
            ],
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: body,
        ),
      ),
    );
  }

  PopupMenuItem<String> _customerMenuItem(String value, IconData icon, String label, {Widget? leading}) {
    return PopupMenuItem(
      value: value,
      child: Row(children: [
        leading ?? Icon(icon, size: 20),
        const SizedBox(width: 12),
        Expanded(child: Text(label)),
      ]),
    );
  }
}
