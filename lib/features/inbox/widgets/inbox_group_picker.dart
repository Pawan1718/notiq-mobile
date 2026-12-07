import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../contacts/contact_repository.dart';
import '../../contacts/contacts_page.dart';
import '../inbox_models.dart';
import '../inbox_repository.dart';
import 'conversation_tile.dart';

Future<bool?> showInboxGroupPicker(
  BuildContext context,
  InboxConversation item,
) => showModalBottomSheet<bool>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: FractionallySizedBox(
      heightFactor: .78,
      child: _InboxGroupPicker(item: item),
    ),
  ),
);

class _InboxGroupPicker extends ConsumerStatefulWidget {
  const _InboxGroupPicker({required this.item});
  final InboxConversation item;

  @override
  ConsumerState<_InboxGroupPicker> createState() => _InboxGroupPickerState();
}

class _InboxGroupPickerState extends ConsumerState<_InboxGroupPicker> {
  String search = '';
  String? error;
  int? selected;
  bool saving = false;

  Future<void> add(int groupId) async {
    if (saving) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final item = widget.item;
      final repo = ref.read(contactRepositoryProvider);
      final number = item.phoneNumber.trim().replaceAll(
        RegExp(r'[\s().-]'),
        '',
      );
      final validNumber =
          item.channel == InboxChannel.whatsapp &&
          RegExp(r'^\+?[0-9]{7,15}$').hasMatch(number);
      var contactId = item.contactId;
      if ((contactId ?? 0) <= 0 && validNumber) {
        final digits = number.replaceFirst('+', '');
        final page = await repo.list(search: digits, includeInactive: true);
        final matches = page.items
            .where(
              (contact) =>
                  contact.whatsapp.replaceAll(RegExp(r'[^0-9]'), '') ==
                      digits ||
                  contact.mobile.replaceAll(RegExp(r'[^0-9]'), '') == digits,
            )
            .toList();
        if (page.totalPages > 1 || matches.length > 1) {
          throw StateError('Contact match is ambiguous');
        }
        if (matches.length == 1) contactId = matches.single.id;
      }
      if (!mounted) return;
      if (contactId != null && contactId > 0) {
        await repo.addToGroup(contactId, groupId);
        if (!mounted) return;
        ref.invalidate(contactDetailProvider(contactId));
      } else {
        final saved = await Navigator.of(context).push<bool>(
          MaterialPageRoute(
            builder: (_) => ContactEditorPage(
              initialName: conversationDisplayName(item),
              initialWhatsApp: validNumber ? number : null,
              initialGroupId: groupId,
            ),
          ),
        );
        if (!mounted || saved != true) return;
      }
      ref.invalidate(contactGroupsProvider);
      ref.invalidate(contactListProvider);
      ref.invalidate(filteredContactsProvider);
      ref.invalidate(inboxFilteredProvider);
      Navigator.pop(context, true);
    } catch (_) {
      if (mounted)
        setState(
          () =>
              error = 'Couldn’t add this contact. Check access and try again.',
        );
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final groups = ref.watch(contactGroupsProvider);
    final id = widget.item.contactId;
    final contact = id != null && id > 0
        ? ref.watch(contactDetailProvider(id))
        : null;
    final memberships = contact?.valueOrNull?.groupIds ?? const <int>[];
    return PopScope(
      canPop: !saving,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Add to group',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Search groups',
                ),
                onChanged: (value) =>
                    setState(() => search = value.trim().toLowerCase()),
              ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              Expanded(
                child: groups.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (_, __) => Center(
                    child: TextButton(
                      onPressed: () => ref.invalidate(contactGroupsProvider),
                      child: const Text('Retry groups'),
                    ),
                  ),
                  data: (items) {
                    final matches = items
                        .where(
                          (group) =>
                              (group['name']?.toString().toLowerCase().contains(
                                    search,
                                  ) ??
                                  false) &&
                              (group['id'] is num),
                        )
                        .toList();
                    if (matches.isEmpty)
                      return Center(
                        child: Text(
                          items.isEmpty
                              ? 'No contact groups yet'
                              : 'No matching groups',
                        ),
                      );
                    return ListView.builder(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      itemCount: matches.length,
                      itemBuilder: (_, index) {
                        final group = matches[index];
                        final groupId = (group['id'] as num).toInt();
                        final added = memberships.contains(groupId);
                        return ListTile(
                          leading: const Icon(Icons.group_outlined),
                          title: Text(group['name'].toString()),
                          trailing: added
                              ? const Text('Added')
                              : selected == groupId
                              ? const Icon(Icons.check_circle_outline)
                              : null,
                          selected: selected == groupId,
                          enabled: !added && !saving,
                          onTap: () => setState(() => selected = groupId),
                        );
                      },
                    );
                  },
                ),
              ),
              FilledButton(
                onPressed:
                    saving || selected == null || memberships.contains(selected)
                    ? null
                    : () => add(selected!),
                child: Text(
                  saving
                      ? 'Adding…'
                      : id != null && id > 0
                      ? 'Add'
                      : 'Save contact & add',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
