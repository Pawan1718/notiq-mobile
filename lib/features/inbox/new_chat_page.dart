import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/api/api_config.dart';
import '../contacts/contact_models.dart';
import '../contacts/contact_repository.dart';
import '../more/readonly_catalog_repository.dart';
import 'approved_template_repository.dart';
import 'inbox_models.dart';
import 'inbox_repository.dart';
import 'inbox_sync_state.dart';

class NewChatPage extends ConsumerStatefulWidget {
  const NewChatPage({super.key, this.conversation});
  final InboxConversation? conversation;
  @override
  ConsumerState<NewChatPage> createState() => _NewChatPageState();
}

class _NewChatPageState extends ConsumerState<NewChatPage> {
  final searchController = TextEditingController();
  late final InboxSessionCache cache;
  int? senderId, contactId, templateId, logId;
  int page = 1;
  String search = '';
  String? error;
  bool busy = false, consent = false;
  bool get locked => widget.conversation != null;
  bool get blocked => cache.templateAttempt != null || cache.templateRequestInFlight;
  bool get editable => !busy && !blocked && logId == null;

  @override
  void initState() {
    super.initState();
    cache = ref.read(inboxSessionCacheProvider);
    senderId = widget.conversation?.providerSettingId;
    contactId = widget.conversation?.contactId;
  }

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  bool eligible(ContactDetail contact) => contact.active && contact.whatsappAllowed &&
      validWhatsAppAddress(contact.whatsapp) &&
      (!locked || normalizedWhatsAppAddress(contact.whatsapp) ==
          normalizedWhatsAppAddress(widget.conversation!.phoneNumber));

  void resetConsent() { consent = false; error = null; }

  Future<void> send(ApprovedTextTemplate template, int sender, ContactDetail shown) async {
    if (!editable || !consent) return;
    setState(() { busy = true; error = null; });
    var started = false, confirmed = false;
    try {
      final repo = ref.read(approvedTemplateRepositoryProvider);
      final contacts = ref.read(contactRepositoryProvider);
      final providers = await ref.refresh(providerCatalogProvider.future);
      if (!mounted) return;
      if (!providers.any((p) => readyCloudProvider(p) && positiveId(p['id']) == sender)) {
        throw StateError('Sender not available');
      }
      final contact = await contacts.detail(shown.id);
      if (!mounted) return;
      if (!eligible(contact) || normalizedWhatsAppAddress(contact.whatsapp) !=
          normalizedWhatsAppAddress(shown.whatsapp)) throw StateError('Contact changed');
      final fresh = await repo.templates(sender);
      if (!mounted) return;
      final selected = fresh.where((t) => t.id == template.id && t.name == template.name &&
          t.body == template.body && t.header == template.header && t.footer == template.footer &&
          t.language == template.language && t.category == template.category).firstOrNull;
      if (selected == null) throw StateError('Template changed');
      final accepted = await showDialog<bool>(context: context, builder: (dialog) => AlertDialog(
        title: const Text('Queue approved template?'),
        content: SingleChildScrollView(child: Text('${selected.name} · ${selected.language}\nTo: ${contact.name} · ${contact.whatsapp}\n\n${selected.header}\n${selected.body}\n${selected.footer}')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Queue message')),
        ],
      ));
      if (!mounted || accepted != true) return;
      final bridge = await repo.prepare(selected);
      if (!mounted) return;
      final checked = await contacts.detail(contact.id);
      if (!mounted) return;
      if (!eligible(checked) || normalizedWhatsAppAddress(checked.whatsapp) !=
          normalizedWhatsAppAddress(contact.whatsapp)) throw StateError('Consent or recipient changed');
      if (!cache.beginTemplateAttempt(contact.id)) throw StateError('Previous request unconfirmed');
      started = true;
      final id = await repo.queue(providerId: sender, templateId: bridge, template: selected, contact: checked);
      confirmed = true;
      if (!mounted) return;
      setState(() => logId = id);
      ref.invalidate(inboxFilteredProvider);
      ref.invalidate(inboxUnreadCountsProvider);
    } catch (_) {
      if (mounted) setState(() => error = started
          ? 'Queue result unconfirmed. Review recent logs before another send.'
          : 'Unable to prepare message. Check sender, recipient consent and template approval.');
    } finally {
      if (started) cache.finishTemplateAttempt(confirmed: confirmed);
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> review() async {
    final attempt = cache.templateAttempt;
    if (attempt == null || busy || cache.templateRequestInFlight) return;
    setState(() { busy = true; error = null; });
    try {
      final logs = await ref.read(approvedTemplateRepositoryProvider).recentLogs(attempt.contactId, attempt.startedAt);
      if (!mounted) return;
      final checked = await showDialog<bool>(context: context, builder: (dialog) => AlertDialog(
        title: const Text('Review previous request'),
        content: SizedBox(width: 320, child: SingleChildScrollView(child: Column(
          mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Check the logs for your previous message. No matching log does not prove the message failed. Unlock only after checking.'),
            if (logs.isEmpty) const Text('No recent logs returned.'),
            for (final log in logs) ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('Log #${log['id']} · ${inboxDeliveryLabel(log['status']) ?? 'Unknown'}'),
              subtitle: Text('${log['createdAt'] ?? ''}\n${log['body'] ?? ''}', maxLines: 3, overflow: TextOverflow.ellipsis),
            ),
          ],
        ))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Keep locked')),
          FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('I checked')),
        ],
      ));
      if (mounted && checked == true && cache.templateAttempt == attempt) {
        setState(() { cache.acknowledgeTemplateAttempt(); consent = false; });
      }
    } catch (_) {
      if (mounted) setState(() => error = 'Could not load logs. Sending remains locked.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> openWeb() async {
    try {
      if (await launchUrl(Uri.parse(ApiConfig.baseUrl).resolve('/send'), mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    if (mounted) setState(() => error = 'Could not open Notiq Web.');
  }

  @override
  Widget build(BuildContext context) {
    final providers = ref.watch(providerCatalogProvider);
    final ready = (providers.valueOrNull ?? const <Map<String, dynamic>>[]).where(readyCloudProvider).toList();
    final sender = senderId;
    final recipient = contactId;
    final senderReady = sender != null && ready.any((p) => positiveId(p['id']) == sender);
    final templates = sender != null && senderReady
        ? ref.watch(approvedTextTemplatesProvider(sender)) : const AsyncData<List<ApprovedTextTemplate>>([]);
    final selected = templates.asData?.value.where((t) => t.id == templateId).firstOrNull;
    final contact = recipient == null ? null : ref.watch(contactDetailProvider(recipient));
    final detail = contact?.asData?.value;
    final contactReady = detail != null && eligible(detail);
    final contacts = locked ? null : ref.watch(contactListProvider((page: page, search: search)));
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(title: Text(locked ? 'Approved template' : 'New WhatsApp chat')),
        body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: [
          const Text('Send an approved text template to an existing opted-in WhatsApp contact.'),
          if (busy) const LinearProgressIndicator(),
          if (error != null) Padding(padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
          if (blocked) ...[
            const Text('Previous template request needs verification.'),
            OutlinedButton(onPressed: busy || cache.templateRequestInFlight ? null : review,
              child: const Text('Review recent logs')),
          ],
          if (logId != null) ...[
            Text('Message queued · Log #$logId'),
            const Text('Delivery is not confirmed yet. Check Chats and logs for updates.'),
            FilledButton(onPressed: busy ? null : () => Navigator.pop(context, true), child: const Text('Done')),
          ] else ...[
            const SizedBox(height: 16),
            providers.when(
              loading: () => const LinearProgressIndicator(),
              error: (_, __) => TextButton(onPressed: () => ref.invalidate(providerCatalogProvider), child: const Text('Retry senders')),
              data: (_) => DropdownButtonFormField<int>(
                key: ValueKey('sender-$sender'),
                initialValue: senderReady ? sender : null, isExpanded: true,
                decoration: const InputDecoration(labelText: 'WhatsApp sender'),
                items: [for (final p in ready) DropdownMenuItem<int>(
                  value: positiveId(p['id']),
                  child: Text(p['displayName']?.toString() ?? 'Sender #${p['id']}', overflow: TextOverflow.ellipsis))],
                onChanged: editable && !locked ? (id) => setState(() {
                  senderId = id; templateId = null; resetConsent();
                }) : null,
              ),
            ),
            if (locked && !senderReady) const Text('Conversation sender is unavailable.'),
            const SizedBox(height: 16),
            if (contact != null) contact.when(
              loading: () => const LinearProgressIndicator(),
              error: (_, __) => TextButton(onPressed: () => ref.invalidate(contactDetailProvider(recipient!)), child: const Text('Retry contact')),
              data: (item) => ListTile(title: Text(item.name), subtitle: Text(item.whatsapp),
                trailing: Icon(contactReady ? Icons.check_circle_outline : Icons.warning_amber)),
            ),
            if (!locked) ...[
              TextField(controller: searchController, enabled: editable, textInputAction: TextInputAction.search,
                decoration: InputDecoration(labelText: 'Search saved contacts',
                  suffixIcon: IconButton(icon: const Icon(Icons.search), onPressed: editable ? () => setState(() {
                    search = searchController.text.trim(); page = 1;
                  }) : null)),
                onSubmitted: (value) { if (editable) setState(() { search = value.trim(); page = 1; }); }),
              contacts!.when(
                loading: () => const LinearProgressIndicator(),
                error: (_, __) => TextButton(onPressed: () => ref.invalidate(contactListProvider((page: page, search: search))),
                  child: const Text('Retry contacts')),
                data: (result) {
                  final eligibleRows = result.items.where((c) => c.active && c.whatsappAvailable && c.whatsappAllowed && validWhatsAppAddress(c.whatsapp));
                  return Column(children: [
                    if (eligibleRows.isEmpty) const Text('No eligible contacts on this page.'),
                    for (final item in eligibleRows) ListTile(
                      selected: item.id == recipient, title: Text(item.name), subtitle: Text(item.whatsapp),
                      onTap: editable ? () => setState(() { contactId = item.id; resetConsent(); }) : null),
                    Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      TextButton(onPressed: editable && page > 1 ? () => setState(() => page--) : null, child: const Text('Previous')),
                      Text('Page $page'),
                      TextButton(onPressed: editable && page < result.totalPages ? () => setState(() => page++) : null, child: const Text('Next')),
                    ]),
                  ]);
                },
              ),
            ],
            if (detail != null && !contactReady) const Text('Recipient is not eligible for WhatsApp messaging.'),
            const SizedBox(height: 16),
            if (sender == null || !senderReady) const Text('Choose an available sender first.')
            else templates.when(
              loading: () => const LinearProgressIndicator(),
              error: (_, __) => TextButton(onPressed: () => ref.invalidate(approvedTextTemplatesProvider(sender)),
                child: const Text('Retry approved templates')),
              data: (items) => items.isEmpty ? const Text('No compatible recently synced text templates.')
                : DropdownButtonFormField<int>(
                  key: ValueKey('template-$sender-$templateId'), initialValue: selected?.id, isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Approved template'),
                  items: [for (final item in items) DropdownMenuItem(value: item.id,
                    child: Text('${item.name} · ${item.language}', overflow: TextOverflow.ellipsis))],
                  onChanged: editable ? (id) => setState(() { templateId = id; resetConsent(); }) : null,
                ),
            ),
            if (selected != null) ...[
              const SizedBox(height: 12),
              if (selected.header.isNotEmpty) Text(selected.header, style: const TextStyle(fontWeight: FontWeight.bold)),
              Text(selected.body),
              if (selected.footer.isNotEmpty) Text(selected.footer),
            ],
            CheckboxListTile(value: consent, contentPadding: EdgeInsets.zero,
              onChanged: editable && contactReady ? (value) => setState(() => consent = value == true) : null,
              title: const Text('I confirm this recipient opted in to receive this message.')),
            FilledButton.icon(
              onPressed: editable && senderReady && sender != null && detail != null && contactReady && selected != null && consent
                  ? () => send(selected, sender, detail) : null,
              icon: const Icon(Icons.send_outlined), label: const Text('Review and queue')),
            TextButton(onPressed: editable ? openWeb : null, child: const Text('Advanced templates in Notiq Web')),
          ],
        ])),
      ),
    );
  }
}
