import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'contact_repository.dart';

class ContactOrganizePage extends ConsumerStatefulWidget {
  const ContactOrganizePage({super.key, required this.type});
  final String type;
  @override
  ConsumerState<ContactOrganizePage> createState() => _ContactOrganizePageState();
}

class _ContactOrganizePageState extends ConsumerState<ContactOrganizePage> {
  bool busy = false;
  bool get isGroup => widget.type == 'groups';
  AutoDisposeFutureProvider<List<Map<String,dynamic>>> get provider => isGroup ? contactGroupsProvider : contactTagsProvider;
  Future<void> edit([Map<String,dynamic>? item]) async {
    if (busy) return;
    final name = TextEditingController(text: item?['name']?.toString() ?? '');
    final description = TextEditingController(text: item?['description']?.toString() ?? '');
    final color = TextEditingController(text: item?['color']?.toString() ?? '#64748b');
    setState(() => busy = true);
    try {
      final accepted = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
        title: Text('${item == null ? 'New' : 'Edit'} ${isGroup ? 'group' : 'tag'}'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Name')),
          if (isGroup) TextField(controller: description, decoration: const InputDecoration(labelText: 'Description'))
          else TextField(controller: color, decoration: const InputDecoration(labelText: 'Color (#RRGGBB)')),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx,false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx,true), child: const Text('Save'))]));
      if (accepted != true || !mounted) return;
      if (name.text.trim().isEmpty || (!isGroup && !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(color.text.trim()))) throw ArgumentError('Enter a valid name and color.');
      final data = <String,dynamic>{'name': name.text.trim(), if (isGroup) 'description': description.text.trim() else 'color': color.text.trim()};
      final repo = ref.read(contactRepositoryProvider);
      if (item == null) { await repo.createLookup(widget.type,data); }
      else { await repo.updateLookup(widget.type,(item['id'] as num).toInt(),data); }
      if (mounted) ref.invalidate(provider);
    } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'))); }
    finally { name.dispose(); description.dispose(); color.dispose(); if (mounted) setState(() => busy = false); }
  }
  Future<void> remove(Map<String,dynamic> item) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final accepted = await showDialog<bool>(context: context,builder: (ctx) => AlertDialog(
        title: Text('Delete ${item['name']}?'),
        content: const Text('This changes the existing contact organization on the server.'),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx,false),child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx,true),child: const Text('Delete'))]));
      if (accepted != true || !mounted) return;
      await ref.read(contactRepositoryProvider).deleteLookup(widget.type,(item['id'] as num).toInt());
      if (mounted) ref.invalidate(provider);
    } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'))); }
    finally { if (mounted) setState(() => busy = false); }
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(isGroup ? 'Contact groups' : 'Contact tags')),
    body: ref.watch(provider).when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_,__) => Center(child: FilledButton(onPressed: () => ref.invalidate(provider),child: const Text('Retry'))),
      data: (values) => ListView(children: [
        for (final item in values) ListTile(
          leading: Icon(isGroup ? Icons.group_outlined : Icons.sell_outlined),
          title: Text('${item['name'] ?? ''}'),
          subtitle: isGroup ? Text('${item['memberCount'] ?? 0} members') : null,
          onTap: busy ? null : () => edit(item),
          trailing: IconButton(tooltip: 'Delete', onPressed: busy ? null : () => remove(item), icon: const Icon(Icons.delete_outline))),
        if (values.isEmpty) const ListTile(title: Text('Nothing created yet')),
      ])),
    floatingActionButton: FloatingActionButton.extended(onPressed: busy ? null : () => edit(),
      icon: const Icon(Icons.add),label: Text(isGroup ? 'New group' : 'New tag')));
}

class ContactImportPage extends ConsumerStatefulWidget {
  const ContactImportPage({super.key});
  @override
  ConsumerState<ContactImportPage> createState() => _ContactImportPageState();
}

class _ContactImportPageState extends ConsumerState<ContactImportPage> {
  final raw = TextEditingController();
  bool busy = false;
  bool sms = false;
  bool whatsApp = false;
  bool optedIn = false;
  bool imported = false;
  final Set<int> groupIds = {};
  Map<String,dynamic>? preview;
  String? error;

  @override
  void dispose() { raw.dispose(); super.dispose(); }

  Map<String,dynamic> get payload => {
    'rawText': raw.text,
    'groupIds': groupIds.toList(),
    'enableSms': sms,
    'enableWhatsApp': whatsApp,
    'consentMode': optedIn ? 'OptIn' : 'Unknown',
  };

  Future<void> chooseFile() async {
    if (busy) return;
    setState(() { busy = true; error = null; });
    try {
      final selection = await FilePicker.platform.pickFiles(type: FileType.custom,
        allowedExtensions: ['csv','txt'], withReadStream: true, withData: false);
      if (!mounted || selection == null || selection.files.isEmpty) return;
      final file = selection.files.single;
      if (file.size > 1024 * 1024 || file.readStream == null) throw FormatException('Maximum 1 MB CSV or TXT file.');
      final bytes = <int>[];
      await for (final chunk in file.readStream!) {
        if (!mounted) return;
        if (bytes.length + chunk.length > 1024 * 1024) throw FormatException('Maximum 1 MB.');
        bytes.addAll(chunk);
      }
      final numbers = parseMobileImportFile(utf8.decode(bytes), file.name);
      if (numbers.length > 10000) throw FormatException('Maximum 10,000 mobile numbers.');
      if (mounted) setState(() { raw.text = numbers.join('\n'); preview = null; imported = false; });
    } catch (e) { if (mounted) setState(() => error = '$e'); }
    finally { if (mounted) setState(() => busy = false); }
  }

  Future<void> run({required bool confirm}) async {
    if (busy || raw.text.trim().isEmpty || (confirm && (preview == null || imported))) return;
    if (raw.text.split(RegExp(r'[\r\n,]+')).where((s) => s.trim().isNotEmpty).length > 10000) { setState(() => error = 'Maximum 10,000 mobile numbers.'); return; }
    setState(() { busy = true; error = null; });
    try {
      final data = await ref.read(contactRepositoryProvider).importContacts(payload, confirm: confirm);
      if (!mounted) return;
      setState(() { preview = data; imported = confirm; });
      if (confirm) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Imported ${data['importedCount'] ?? 0} contacts')));
      }
    } catch (_) {
      if (mounted) setState(() => error = 'Import failed. Check input and retry.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Import contacts')),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      Text('Paste phone numbers', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 8),
      const Text('Enter one phone number per line. Preview before importing.'),
      OutlinedButton.icon(onPressed: busy ? null : chooseFile, icon: const Icon(Icons.upload_file), label: const Text('Import CSV / TXT')),
      const SizedBox(height: 12),
      TextField(controller: raw, minLines: 5, maxLines: 12, enabled: !busy,
        onChanged: (_) => setState(() { preview = null; imported = false; }),
        decoration: const InputDecoration(hintText: '+15551234567')),
      SwitchListTile(title: const Text('SMS consent'),
        subtitle: const Text('Keep off unless consent is verified'),
        value: sms, onChanged: busy ? null : (v) => setState(() { sms = v; preview = null; imported = false; })),
      SwitchListTile(title: const Text('WhatsApp consent'),
        subtitle: const Text('Keep off unless consent is verified'),
        value: whatsApp, onChanged: busy ? null : (v) => setState(() { whatsApp = v; preview = null; imported = false; })),
      SwitchListTile(title: const Text('Confirmed opt-in'), subtitle: const Text('Only select if recipients have explicitly opted in.'), value: optedIn, onChanged: busy ? null : (v) => setState(() { optedIn = v; preview = null; imported = false; })),
      const Text('Add imported contacts to groups'),
      ref.watch(contactGroupsProvider).when(loading: () => const LinearProgressIndicator(), error: (_,__) => TextButton(onPressed: () => ref.invalidate(contactGroupsProvider), child: const Text('Retry groups')), data: (groups) => Wrap(spacing: 8, children: [for (final g in groups) FilterChip(label: Text('${g['name']}'), selected: groupIds.contains((g['id'] as num).toInt()), onSelected: busy ? null : (v) => setState(() { final id = (g['id'] as num).toInt(); if (v) { groupIds.add(id); } else { groupIds.remove(id); } preview = null; imported = false; }))])),
      if (error != null) Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      if (preview != null) Card(child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Import preview', style: Theme.of(context).textTheme.titleMedium),
          Text('Valid: ${preview!['validCount'] ?? 0}'),
          Text('Invalid: ${preview!['invalidCount'] ?? 0}'),
          Text('SMS ready: ${preview!['smsReadyCount'] ?? 0}'),
          Text('WhatsApp ready: ${preview!['whatsAppReadyCount'] ?? 0}'),
          Text('Duplicates: ${preview!['duplicateInPasteCount'] ?? 0}'),
          Text('Already exists: ${preview!['alreadyExistsCount'] ?? 0}'),
          Text('Will import: ${preview!['willImportCount'] ?? 0}'),
          for (final row in (preview!['rows'] as List? ?? []).take(50)) ListTile(dense: true, title: Text('${row['mobileNumber'] ?? row['originalText'] ?? ''}'), subtitle: Text('${row['status'] ?? ''} · ${row['message'] ?? ''}')),
          if ((preview!['rows'] as List? ?? []).length > 50) const Text('Showing first 50 rows.'),
        ]),
      )),
      const SizedBox(height: 12),
      FilledButton.tonal(onPressed: busy ? null : () => run(confirm: false),
        child: Text(busy ? 'Please wait...' : 'Preview import')),
      if (preview != null)
        FilledButton(
          onPressed: busy || imported || (preview!['willImportCount'] as num? ?? 0) <= 0 ? null : () async {
            final accepted = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Confirm import?'),
                content: Text('Import ${preview!['willImportCount']} contacts?'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Cancel')),
                  FilledButton(onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Import')),
                ],
              ),
            );
            if (accepted == true && mounted && preview != null && !imported) await run(confirm: true);
          },
          child: const Text('Confirm import'),
        ),
    ]),
  );
}

List<String> parseMobileImportFile(String content, String filename) {
  final value = content.replaceFirst(RegExp(r'^\uFEFF'), '');
  if (!filename.toLowerCase().endsWith('.csv')) {
    return value.split(RegExp(r'[\r\n,]+')).map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
  }
  final rows = <List<String>>[];
  var row = <String>[];
  var cell = StringBuffer();
  var quoted = false;
  void finishCell() { row.add(cell.toString().trim()); cell = StringBuffer(); }
  void finishRow() { finishCell(); if (row.any((s) => s.isNotEmpty)) rows.add(row); row = <String>[]; }
  for (var i = 0; i < value.length; i++) {
    final c = value[i];
    if (c == '"') {
      if (quoted && i + 1 < value.length && value[i+1] == '"') { cell.write('"'); i++; }
      else { quoted = !quoted; }
    } else if (c == ',' && !quoted) { finishCell(); }
    else if ((c == '\n' || c == '\r') && !quoted) {
      finishRow(); if (c == '\r' && i+1 < value.length && value[i+1] == '\n') i++;
    } else { cell.write(c); }
  }
  if (quoted) throw const FormatException('Invalid CSV: unclosed quoted value.');
  finishRow();
  if (rows.isEmpty) throw const FormatException('File is empty.');
  final headers = rows.first.map((s) => s.toLowerCase().replaceAll(RegExp(r'[\s_-]'), '')).toList();
  final col = headers.indexWhere((s) => ['mobile','mobilenumber','phone','phonenumber','whatsapp','whatsappnumber'].contains(s));
  if (col >= 0) return rows.skip(1).where((r) => r.length > col).map((r) => r[col]).where((s) => s.isNotEmpty).toList();
  if (rows.any((r) => r.length != 1) || !RegExp(r'^[+\d(]').hasMatch(rows.first.first)) {
    throw const FormatException('Use a mobile/phone header or a single column of phone numbers.');
  }
  return rows.map((r) => r.first).where((s) => s.isNotEmpty).toList();
}
