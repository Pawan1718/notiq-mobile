import 'dart:convert';
import 'dart:typed_data';
import 'campaign_whatsapp_preview.dart';
import 'campaign_parameter_values.dart';
import 'campaign_action_template_editor.dart';
import '../../core/theme/notiq_theme.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'campaign_repository.dart';
import 'campaign_audience_import.dart';
import '../contacts/contact_repository.dart';

class CampaignDraftPage extends ConsumerStatefulWidget {
  const CampaignDraftPage({super.key, this.id, this.existing, this.seed});
  final int? id;
  final CampaignDetail? existing;
  final Map<String,dynamic>? seed;
  @override
  ConsumerState<CampaignDraftPage> createState() => _CampaignDraftPageState();
}

class _CampaignDraftPageState extends ConsumerState<CampaignDraftPage> {
  Map<String,dynamic> get initial => widget.seed ?? widget.existing?.raw ?? const {};
  late final name = TextEditingController(
    text: initial['campaignName']?.toString() ?? widget.existing?.name ??
        'Campaign - ${DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now())}',
  );
  late final subject = TextEditingController(
      text: initial['subject']?.toString() ?? '');
  late final body = TextEditingController(
      text: initial['body']?.toString() ?? '');
  late final group = TextEditingController(
      text: initial['contactGroupId']?.toString() ?? '');
  late final provider = TextEditingController();
  late final template = TextEditingController(
      text: initial['templateId']?.toString() ?? '');
  final manual = TextEditingController();
  String csvText = '', csvName = '';
  bool readingCsv = false, reviewAudience = false;
  bool importedConsentConfirmed = false;
  int audiencePage = 1;
  CampaignAudienceImport? get importedAudience {
    if (audience != 1 && audience != 4) return null;
    try { return parseCampaignAudience(audience == 4 ? csvText : manual.text, csv: audience == 4, channel: channel); }
    on FormatException { return null; }
  }
  void changeAudience(int value) => _updateComposer(() {
    if (audience != value) parameterBindings.clear();
    audience = value; reviewAudience = false; audiencePage = 1; importedConsentConfirmed = false;
    checked = null; checkedSignature = null; error = null;
  });
  Future<void> chooseAudienceCsv() async {
    if (saving || uploading || readingCsv) return;
    _updateComposer(() { readingCsv = true; error = null; });
    try {
      final picked = await FilePicker.platform.pickFiles(type: FileType.custom,
        allowedExtensions: ['csv'], withReadStream: true, withData: false);
      if (!mounted || picked == null || picked.files.isEmpty) return;
      final file = picked.files.single;
      _updateComposer(() { csvText = ''; csvName = ''; importedConsentConfirmed = false; checked = null; checkedSignature = null; });
      if (file.size > 1024 * 1024 || file.readStream == null) {
        throw const FormatException('Choose a CSV file up to 1 MB.');
      }
      final bytes = <int>[];
      await for (final chunk in file.readStream!) {
        bytes.addAll(chunk);
        if (bytes.length > 1024 * 1024) throw const FormatException('CSV exceeds 1 MB.');
      }
      final text = utf8.decode(bytes);
      final parsed = parseCampaignAudience(text, csv: true, channel: channel);
      if (!mounted) return;
      _updateComposer(() { csvText = text; csvName = file.name; reviewAudience = false; });
      if (parsed.overflow > 0) _updateComposer(() => error = 'CSV exceeds 10,000 rows. Split the file before sending.');
    } catch (e) {
      if (mounted) _updateComposer(() { csvText = ''; csvName = ''; error = '$e'; checked = null; checkedSignature = null; });
    } finally { if (mounted) _updateComposer(() => readingCsv = false); }
  }
  final zone = TextEditingController(text: '');
  final quietStart = TextEditingController(), quietEnd = TextEditingController(), lead = TextEditingController(text: '5');
  bool shiftQuiet = true;
  Map<String,dynamic>? checked, scheduleResult;
  String? checkedSignature, scheduleSignature;
  bool useTemplate = false;
  bool preparingMeta = false;
  Map<String,dynamic>? metaTemplate, metaBridge;
  final parameterBindings = <String, CampaignParameterValue>{};
  List<Map<String,dynamic>>? actionDraft;
  Map<String,dynamic>? actionVersion;
  bool actionSubmitting = false;
  bool get canEditParameters => approvedOnly && (audience == 1 || audience == 4);
  Set<String> get bodyParameters => campaignNamedVariables('${metaBridge?['body'] ?? ''}');
  Set<String> get allowedParameters => {...bodyParameters, ...campaignDynamicUrlBindings(metaTemplate).values};
  Map<String, String> get parameterPreview {
    if (!canEditParameters || parameterBindings.isEmpty) return const {};
    final recipient = importedAudience?.recipients.firstOrNull;
    if (recipient == null) return const {};
    return campaignParameterTokens(recipient, parameterBindings, allowedParameters);
  }
  Uint8List? previewImageBytes;
  bool get approvedOnly => channel == 4 && widget.id == null;
  String get headerFormat => '${metaBridge?['headerFormat'] ?? ''}'.toUpperCase();
  bool get requiresHeaderMedia => metaBridge?['requiresHeaderMedia'] == true;
  final testNumber = TextEditingController();
  bool testSending = false;
  String? testFeedback;
  bool get composerBusy => saving || uploading || readingCsv || preparingMeta || testSending || actionSubmitting;
  bool get customScheduleOptions => zone.text.trim().isNotEmpty || quietStart.text.trim().isNotEmpty ||
      quietEnd.text.trim().isNotEmpty || lead.text != '5' || !shiftQuiet;
  void resetScheduleOptions() {
    _updateComposer(() {
      zone.clear(); quietStart.clear(); quietEnd.clear(); lead.text = '5'; shiftQuiet = true;
      invalidateSchedule();
    });
  }
  void clearMetaSelection() {
    actionDraft = null; actionVersion = null;
    parameterBindings.clear();
    metaTemplate = null; metaBridge = null; previewImageBytes = null; template.clear();
    useTemplate = false; uploadedAttachment = null;
    checked = null; checkedSignature = null;
  }
  // New WhatsApp campaigns use the configured default sender, not a UI choice.
  Map<String,dynamic>? get automaticSender {
    final source = ref.read(campaignProvidersProvider);
    if (source.isLoading || source.hasError) return null;
    final options = (source.valueOrNull ?? []).where((entry) =>
        number(entry['id']) > 0 && isCloudSender(entry)).toList();
    final original = optional(provider);
    if (original != null && !isNewCampaign) {
      return options.where((entry) => number(entry['id']) == original).firstOrNull;
    }
    final defaults = options.where((entry) => entry['isDefaultSender'] == true).toList();
    if (defaults.length == 1) return defaults.single;
    if (defaults.isEmpty && options.length == 1) return options.single;
    return null;
  }
  int? get effectiveSenderId => approvedOnly
      ? (automaticSender == null ? null : number(automaticSender!['id']))
      : optional(provider);
  bool get currentMetaSelection => metaTemplate != null && metaBridge != null &&
      effectiveSenderId != null && number(metaTemplate!['providerSettingId']) == effectiveSenderId;

  bool isCloudSender(Map<String,dynamic> entry) =>
    campaignChannelNumber(entry['channel']) == 4 &&
    ['4','whatsappcloud'].contains('${entry['providerType']}'.toLowerCase()) &&
    entry['isEnabled'] == true && entry['isConfigured'] == true;
  String metaBlocker(Map<String,dynamic> item) {
    if ('${item['status']}'.toUpperCase() != 'APPROVED') return 'Not approved';
    if ('${item['category']}'.toUpperCase() == 'AUTHENTICATION') return 'Authentication templates are not for campaigns';
    if (item['isSendCompatible'] != true) return '${item['sendCompatibilityMessage'] ?? 'Template requires setup'}';
    final synced = DateTime.tryParse('${item['lastSyncedAtUtc']}');
    if (synced == null || DateTime.now().toUtc().difference(synced.toUtc()) > const Duration(hours: 24)) return 'Sync template in Notiq Web';
    return '';
  }
  bool uploading = false;
  Map<String, dynamic>? uploadedAttachment;
  int channel = 4;
  int audience = 3;
  bool saving = false;
  bool get isNewCampaign => widget.id == null && widget.seed == null && widget.existing == null;
  DateTime? scheduledAt;
  bool scheduleChanged = false;
  bool get preservedSchedule => widget.id != null && !scheduleChanged &&
      initial['scheduledAtUtc'] != null && scheduledAt != null;
  String get effectiveZone => zone.text.trim().isNotEmpty
      ? zone.text.trim() : (ref.read(campaignTimeZoneProvider).valueOrNull ?? '');
  void invalidateSchedule() {
    scheduleChanged = true;
    scheduleResult = null; scheduleSignature = null;
    checked = null; checkedSignature = null; error = null;
  }
  String? get scheduleValidation {
    if (scheduledAt == null || preservedSchedule) return null;
    if (effectiveZone.isEmpty) return 'Choose a time zone or retry tenant settings.';
    final minutes = int.tryParse(lead.text);
    if (minutes == null || minutes < 0 || minutes > 1440) return 'Minimum lead must be 0–1440 minutes.';
    final start = quietStart.text.trim(), end = quietEnd.text.trim();
    final clock = RegExp(r'^(?:[01][0-9]|2[0-3]):[0-5][0-9]$');
    if (start.isEmpty != end.isEmpty || (start.isNotEmpty && (!clock.hasMatch(start) || !clock.hasMatch(end)))) {
      return 'Enter both quiet-hours times as HH:mm, or leave both blank.';
    }
    if (start.isNotEmpty && start == end) return 'Quiet-hours start and end must differ.';
    return null;
  }
  String? error;
  @override
  void initState() {
    super.initState();
    useTemplate = template.text.trim().isNotEmpty;
    body.addListener(_refreshComposer);
    subject.addListener(_refreshComposer);
    if (initial.isNotEmpty) {
      if (initial['hasAttachment'] == true) {
        uploadedAttachment = {for (final key in ['attachmentName','attachmentUrl','attachmentMimeType','attachmentSize']) key: initial[key]};
      }
      channel = campaignChannelNumber(initial['channel']);
      audience = campaignAudienceNumber(initial['audienceType']);
      scheduledAt = DateTime.tryParse(initial['scheduledAtUtc']?.toString() ?? '')?.toLocal();
      provider.text = initial['providerSettingId']?.toString() ?? '';
      if (widget.seed != null) {
        manual.text = (initial['recipients'] as List? ?? []).map((v) { final m = objectMap(v); final address = '${m['recipientAddress'] ?? ''}'; final n = '${m['recipientName'] ?? ''}'; return n.isEmpty ? address : '$n,$address'; }).join('\n');
        final advanced = initial['advancedSchedule'];
        if (advanced is Map) {
          scheduledAt = DateTime.tryParse('${advanced['localScheduledAt'] ?? ''}');
          zone.text = '${advanced['timeZoneId'] ?? ''}'; quietStart.text = '${advanced['quietHoursStartLocal'] ?? ''}'; quietEnd.text = '${advanced['quietHoursEndLocal'] ?? ''}'; lead.text = '${advanced['minimumLeadMinutes'] ?? 5}'; shiftQuiet = advanced['shiftOutOfQuietHours'] != false;
        } else { scheduledAt = null; }
      }
      if (![1,2,3].contains(audience)) audience = 3;
      if (![2,3,4].contains(channel)) channel = 4;
    }
  }

  void _refreshComposer() {
    if (mounted) _updateComposer(() {});
  }

  @override
  void dispose() {
    body.removeListener(_refreshComposer);
    subject.removeListener(_refreshComposer);
    name.dispose();
    subject.dispose();
    body.dispose();
    group.dispose();
    provider.dispose();
    template.dispose(); manual.dispose(); zone.dispose(); quietStart.dispose(); quietEnd.dispose(); lead.dispose();
    testNumber.dispose();
    _sheetRevision.dispose();
    super.dispose();
  }

  int? optional(TextEditingController v) => int.tryParse(v.text.trim());
  Map<String,dynamic>? get advanced => scheduledAt == null || preservedSchedule ? null : {
    'localScheduledAt': DateFormat("yyyy-MM-dd'T'HH:mm").format(scheduledAt!),
    'timeZoneId': effectiveZone, 'quietHoursStartLocal': quietStart.text.trim().isEmpty ? null : quietStart.text.trim(),
    'quietHoursEndLocal': quietEnd.text.trim().isEmpty ? null : quietEnd.text.trim(),
    'shiftOutOfQuietHours': shiftQuiet, 'minimumLeadMinutes': int.tryParse(lead.text),
  };

  Map<String,dynamic> request() {
    if (actionDraft != null) throw StateError('Submit button changes and wait for approval before sending or saving this campaign.');
    if (initial['whatsAppFlowId'] != null && number(initial['whatsAppFlowId']) > 0) {
      throw StateError('Use Notiq Web to preserve the existing direct Flow configuration.');
    }
    if (approvedOnly && initial['whatsAppCommerce'] != null) {
      throw StateError('Use Notiq Web to preserve the existing commerce configuration.');
    }
    final selected = approvedOnly ? metaBridge : useTemplate ? ref.read(campaignTemplatesProvider).valueOrNull?.where((t) => number(t['id']) == optional(template)).firstOrNull : null;
    if (approvedOnly) {
      if (effectiveSenderId == null || !(ref.read(campaignProvidersProvider).valueOrNull ?? []).any((entry) => number(entry['id']) == effectiveSenderId && isCloudSender(entry))) throw StateError('Configure an active default WhatsApp sender in Settings.');
      if (metaTemplate == null || metaBridge == null || optional(template) == null || number(metaTemplate!['providerSettingId']) != effectiveSenderId || metaBlocker(metaTemplate!).isNotEmpty) throw StateError('Choose an approved WhatsApp template for this sender.');
      if (preparingMeta || uploading) throw StateError('Wait for template preparation or media upload.');
      if (requiresHeaderMedia && uploadedAttachment == null) throw StateError('Upload the required template header media.');
    } else if (useTemplate && selected == null) { throw StateError('Choose an available template.'); }
    final effectiveAttachment = approvedOnly ? uploadedAttachment : selected ?? uploadedAttachment;
    if (initial.isNotEmpty && ![2,3,4].contains(campaignChannelNumber(initial['channel']))) throw StateError('Unsupported existing campaign channel. Use Web to edit.');
    if (name.text.trim().isEmpty || (audience == 3 && optional(group) == null)) throw StateError('Complete campaign name and audience.');
    if (audience == 3 && !(ref.read(campaignGroupsProvider).valueOrNull ?? []).any(
      (item) => number(item['id']) == optional(group) && item['isActive'] != false)) {
      throw StateError('Choose an available contact group.');
    }
    if (readingCsv) throw StateError('Wait for CSV import to finish.');
    if (widget.id != null && ![2,3].contains(audience)) throw StateError('Use Web to change an existing draft to imported or manual recipients.');
    if (widget.id != null && ![2,3].contains(campaignAudienceNumber(initial['audienceType']))) throw StateError('This existing draft has recipients that must be preserved in the Web editor.');
    if (widget.seed != null && campaignAudienceNumber(initial['audienceType']) == 4) throw StateError('Imported CSV campaign must be duplicated in the Web editor.');
    final parsed = audience == 1 || audience == 4
        ? parseCampaignAudience(audience == 4 ? csvText : manual.text, csv: audience == 4, channel: channel)
        : null;
    if (parsed != null && (parsed.overflow > 0 || parsed.recipients.isEmpty)) {
      throw StateError('Enter 1–10,000 valid recipients. WhatsApp numbers must include +country code.');
    }
    if (channel == 4 && parsed != null && !importedConsentConfirmed) {
      throw StateError('Confirm that imported WhatsApp recipients have opted in.');
    }
    final recipients = parsed?.recipients ?? <Map<String,dynamic>>[];
    if (canEditParameters && parameterBindings.isNotEmpty) {
      for (final recipient in recipients) {
        recipient['tokens'] = campaignParameterTokens(recipient, parameterBindings, allowedParameters);
      }
    }
    if (scheduleValidation != null) throw StateError(scheduleValidation!);
    return {'campaignName': name.text.trim(), 'channel': channel, 'audienceType': audience,
      'providerSettingId': effectiveSenderId, 'contactGroupId': audience == 3 ? optional(group) : null,
      'templateId': approvedOnly || useTemplate ? optional(template) : null,
      'subject': approvedOnly ? '' : selected?['subject'] ?? subject.text.trim(), 'body': selected?['body'] ?? body.text.trim(),
      'recipients': recipients, 'hasAttachment': approvedOnly ? uploadedAttachment != null : selected != null ? selected['hasAttachment'] == true : uploadedAttachment != null,
      for (final key in ['attachmentName','attachmentUrl','attachmentMimeType','attachmentSize']) key: effectiveAttachment?[key] ?? (key == 'attachmentSize' ? null : ''),
      'whatsAppCommerce': approvedOnly ? null : initial['whatsAppCommerce'], 'previewOnly': false,
      'scheduledAt': preservedSchedule ? initial['scheduledAtUtc'] : null, 'advancedSchedule': advanced};
  }
  Future<Map<String,dynamic>> draftPayload(Map<String,dynamic> value) async {
    final payload = Map<String,dynamic>.from(value);
    final schedule = payload.remove('advancedSchedule');
    payload.remove('previewOnly');
    final originalSchedule = payload.remove('scheduledAt');
    payload['scheduledAtUtc'] = schedule == null ? originalSchedule :
      (await ref.read(campaignRepositoryProvider).schedulePreview(objectMap(schedule)))['resolvedScheduledAtUtc'];
    if (schedule != null && payload['scheduledAtUtc'] == null) throw StateError('Schedule not confirmed');
    return payload;
  }

  Future<void> sendTestMessage() async {
    if (composerBusy || !approvedOnly) return;
    if (actionDraft != null) { _updateComposer(() => testFeedback = 'Button changes require approval before testing.'); return; }
    final senderAtStart = effectiveSenderId;
    final destination = testNumber.text.trim().replaceAll(RegExp(r'[\s().-]'), '');
    if (!RegExp(r'^\+[1-9]\d{7,14}$').hasMatch(destination)) {
      _updateComposer(() => testFeedback = 'Enter a valid WhatsApp number with country code.');
      return;
    }
    if (effectiveSenderId == null || !(ref.read(campaignProvidersProvider).valueOrNull ?? []).any(
        (entry) => number(entry['id']) == effectiveSenderId && isCloudSender(entry)) ||
        metaTemplate == null || metaBridge == null || optional(template) == null ||
        number(metaTemplate!['providerSettingId']) != effectiveSenderId || metaBlocker(metaTemplate!).isNotEmpty) {
      _updateComposer(() => testFeedback = 'Choose an approved template and its configured WhatsApp sender.');
      return;
    }
    if (requiresHeaderMedia && uploadedAttachment == null) {
      _updateComposer(() => testFeedback = 'Upload the required header media first.');
      return;
    }
    _updateComposer(() { testSending = true; testFeedback = null; });
    try {
      final accepted = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('Send one test message?'),
        content: Text('Send the selected template to $destination now. This may incur messaging charges. The campaign audience will not receive this test.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Send test')),
        ],
      ));
      if (accepted != true || !mounted) return;
      if (effectiveSenderId != senderAtStart || !currentMetaSelection || metaBlocker(metaTemplate!).isNotEmpty) {
        throw StateError('WhatsApp sender or template changed. Select a template again.');
      }
      final result = await ref.read(campaignRepositoryProvider).queueTestMessage({
        'channel': 4, 'providerSettingId': effectiveSenderId, 'templateId': optional(template),
        'recipientName': 'Campaign test', 'recipientAddress': destination,
        'subject': '', 'body': metaBridge!['body'] ?? '',
        'hasAttachment': uploadedAttachment != null,
        for (final key in ['attachmentName','attachmentUrl','attachmentMimeType','attachmentSize'])
          key: uploadedAttachment?[key] ?? (key == 'attachmentSize' ? null : ''),
        'entityName': null, 'entityId': null, 'scheduledAtUtc': null,
        'whatsAppFlowId': null, 'whatsAppFlowCta': 'Open', 'whatsAppFlowAction': 'navigate',
        'whatsAppFlowScreen': '', 'whatsAppCommerce': null,
        'tokens': canEditParameters ? campaignParameterTokens({'name': 'Campaign test', 'mobileNumber': destination, 'whatsAppNumber': destination}, parameterBindings, allowedParameters) : <String,String>{},
      });
      if (mounted) _updateComposer(() => testFeedback = 'Test queued for $destination. Log #${result['id'] ?? '—'}. Delivery is not yet confirmed.');
    } catch (e) {
      if (mounted) _updateComposer(() => testFeedback = 'Test could not be confirmed: $e. Check message logs before retrying.');
    } finally {
      if (mounted) _updateComposer(() => testSending = false);
    }
  }


  Future<void> previewSchedule() async {
    if (composerBusy || advanced == null) return;
    if (scheduleValidation != null) { _updateComposer(() => error = scheduleValidation); return; }
    final value = advanced!;
    _updateComposer(() { saving = true; error = null; scheduleResult = null; });
    try {
      final result = await ref.read(campaignRepositoryProvider).schedulePreview(value);
      if (mounted) _updateComposer(() { scheduleResult = result; scheduleSignature = jsonEncode(value); });
    } catch (e) { if (mounted) _updateComposer(() => error = '$e'); }
    finally { if (mounted) _updateComposer(() => saving = false); }
  }

  Future<void> preflight() async {
    if (composerBusy) return;
    _updateComposer(() { saving = true; error = null; checked = null; checkedSignature = null; });
    try {
      final value = request();
      final result = await ref.read(campaignRepositoryProvider).preflight(value);
      if (mounted) _updateComposer(() { checked = result; checkedSignature = jsonEncode(value); });
    } catch (e) { if (mounted) _updateComposer(() => error = '$e'); }
    finally { if (mounted) _updateComposer(() => saving = false); }
  }

  String _audienceName() {
    if (audience == 2) return 'All contacts';
    if (audience == 1) return 'Pasted numbers';
    if (audience == 4) return csvName;
    return '${ref.read(campaignGroupsProvider).valueOrNull?.where((g) => number(g['id']) == optional(group)).firstOrNull?['name'] ?? 'Contact group'}';
  }

  String _effectiveSendLabel(Map<String,dynamic> readiness) {
    if (scheduledAt == null) return 'Send now';
    final utc = DateTime.tryParse('${readiness['scheduledAtUtc'] ?? ''}')?.toUtc();
    if (utc == null) return 'Schedule not confirmed';
    return '${DateFormat('dd MMM yyyy, HH:mm').format(utc)} UTC';
  }

  Future<void> save({bool launch = false}) async {
    if (composerBusy) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _updateComposer(() { saving = true; error = null; });
    try {
      final value = request();
      final signature = jsonEncode(value);
      final repo = ref.read(campaignRepositoryProvider);
      if (launch) {
        _updateComposer(() { checked = null; checkedSignature = null; });
        final readiness = await repo.preflight(value);
        if (!mounted) return;
        _updateComposer(() { checked = readiness; checkedSignature = signature; });
        if (readiness['readyToSend'] != true) {
          final blockers = (readiness['blockers'] as List? ?? []).map((v) => '$v').join('\n');
          _updateComposer(() => error = blockers.isEmpty ? 'Campaign is not ready to send.' : blockers);
          return;
        }
        if (scheduledAt != null && DateTime.tryParse('${readiness['scheduledAtUtc'] ?? ''}') == null) {
          throw StateError('Server did not confirm the scheduled time.');
        }
        final accepted = await showDialog<bool>(context: context, barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            title: Text(scheduledAt == null ? 'Send campaign?' : 'Schedule campaign?'),
            content: SingleChildScrollView(child: Column(
              mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(name.text.trim(), style: Theme.of(ctx).textTheme.titleMedium),
                const SizedBox(height: 12),
                _summaryRow('Audience', _audienceName()),
                _summaryRow('Template', '${metaTemplate?['name'] ?? (useTemplate ? 'Saved template' : 'Custom message')}'),
                _summaryRow('Delivery', _effectiveSendLabel(readiness)),
                if (scheduledAt != null && !preservedSchedule)
                  _summaryRow('Requested', '${DateFormat('dd MMM yyyy, HH:mm').format(scheduledAt!)} ($effectiveZone)'),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: _reviewMetric('Eligible', readiness['readyRecipients'], Theme.of(ctx).colorScheme.primaryContainer, Theme.of(ctx).colorScheme.onPrimaryContainer)),
                  const SizedBox(width: 8),
                  Expanded(child: _reviewMetric('Excluded', readiness['blockedRecipients'], Theme.of(ctx).colorScheme.surfaceContainerHighest, Theme.of(ctx).colorScheme.onSurface)),
                ]),
                const SizedBox(height: 10),
                Text('Only eligible recipients will be queued.', style: Theme.of(ctx).textTheme.bodySmall),
              ])),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx,false), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(ctx,true),
                child: Text(scheduledAt == null ? 'Confirm send' : 'Confirm schedule'))]));
        if (accepted != true || !mounted) return;
        if (jsonEncode(request()) != signature) throw StateError('Campaign changed. Review and confirm again.');
        final latest = await repo.preflight(value);
        if (!mounted) return;
        _updateComposer(() { checked = latest; checkedSignature = signature; });
        if (latest['readyToSend'] != true ||
            latest['totalRecipients'] != readiness['totalRecipients'] ||
            latest['readyRecipients'] != readiness['readyRecipients'] ||
            latest['blockedRecipients'] != readiness['blockedRecipients'] ||
            (scheduledAt != null && latest['scheduledAtUtc'] != readiness['scheduledAtUtc']) ||
            latest['recipientPreviewTruncated'] != readiness['recipientPreviewTruncated'] ||
            jsonEncode(latest['recipientPreview']) != jsonEncode(readiness['recipientPreview'])) {
          throw StateError('Campaign readiness changed. Review and confirm again.');
        }
      }
      if (launch && widget.id == null) {
        await repo.launch(value);
      } else {
        final payload = await draftPayload(value);
        if (!mounted) return;
        await repo.saveDraft(payload, id: widget.id);
        if (launch && widget.id != null && mounted) await repo.action(widget.id!, 'draft/publish');
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) _updateComposer(() { error = '$e'; });
    } finally { if (mounted) _updateComposer(() => saving = false); }
  }

  Future<void> chooseSchedule() async {
    if (composerBusy) return;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final first = today.subtract(const Duration(days: 1));
    final last = today.add(const Duration(days: 366));
    final candidate = scheduledAt ?? now;
    final date = await showDatePicker(
      context: context,
      initialDate: candidate.isBefore(first) || candidate.isAfter(last) ? today : candidate,
      firstDate: first,
      lastDate: last,
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: scheduledAt == null ? TimeOfDay.now() : TimeOfDay.fromDateTime(scheduledAt!),
    );
    if (time == null || !mounted) return;
    // Wall-clock components belong to the chosen tenant zone, not the device zone.
    final selected = DateTime.utc(date.year, date.month, date.day, time.hour, time.minute);
    _updateComposer(() { scheduledAt = selected; invalidateSchedule(); });
  }

  Widget lookupField({
    required String label,
    required TextEditingController controller,
    required AsyncValue<List<Map<String, dynamic>>> source,
    bool requiredValue = false,
  }) {
    return source.when(
      loading: () => const LinearProgressIndicator(),
      error: (_, __) => Row(children: [
        Expanded(child: Text('Unable to load $label.')),
        TextButton(onPressed: composerBusy ? null : () {
          if (label == 'Provider') { ref.invalidate(campaignProvidersProvider); }
          else if (label == 'Template') { ref.invalidate(campaignTemplatesProvider); }
          else { ref.invalidate(campaignGroupsProvider); }
        }, child: const Text('Retry')),
      ]),
      data: (items) {
        final options = items.where((entry) =>
          label == 'Provider'
            ? (approvedOnly ? isCloudSender(entry) : campaignChannelNumber(entry['channel']) == channel && entry['isEnabled'] == true)
            : label == 'Template'
              ? (campaignChannelNumber(entry['channel']) == channel && entry['isActive'] == true)
              : entry['isActive'] != false
        ).toList();
        final selected = int.tryParse(controller.text);
        final chosen = options.any((entry) => number(entry['id']) == selected)
            ? selected : null;
        if (options.isEmpty && requiredValue) {
          return Text(label == 'Provider' ? 'No configured WhatsApp sender found.' : 'No active contact groups found.',
            style: Theme.of(context).textTheme.bodySmall);
        }
        return DropdownButtonFormField<int>(
          key: ValueKey('$label-$channel-$chosen'),
          initialValue: chosen,
          isExpanded: true,
          decoration: InputDecoration(labelText: approvedOnly && label == 'Provider' ? 'WhatsApp sender' : label, isDense: true),
          items: [
            if (!requiredValue && !(approvedOnly && label == 'Provider')) DropdownMenuItem<int>(
              value: null, child: Text('Default / none'),
            ),
            ...options.map((entry) => DropdownMenuItem<int>(
              value: number(entry['id']),
              child: Text((entry['displayName'] ?? entry['name'] ?? 'Item').toString(),
                overflow: TextOverflow.ellipsis),
            )),
          ],
          onChanged: composerBusy ? null : (value) =>
              _updateComposer(() { if (label == 'Provider' && approvedOnly && effectiveSenderId != value) clearMetaSelection(); controller.text = value?.toString() ?? ''; error = null; if (label == 'Contact group') { audiencePage = 1; checked = null; checkedSignature = null; } }),
        );
      },
    );
  }

  void _insert(String value) {
    final selection = body.selection;
    final position = selection.isValid ? selection.start : body.text.length;
    final end = selection.isValid ? selection.end : position;
    body.value = TextEditingValue(
      text: body.text.replaceRange(position, end, value),
      selection: TextSelection.collapsed(offset: position + value.length),
    );
  }

  Future<void> _chooseAttachment() async {
    if (channel == 3 || composerBusy) return;
    final targetChannel = channel;
    var targetTemplate = optional(template);
    final targetSender = effectiveSenderId;
    final extensions = approvedOnly ? const ['jpg','jpeg','png','mp4','pdf','docx'] : targetChannel == 4 ? const ['jpg','jpeg','png','pdf','mp4','mp3','ogg','docx'] : const ['jpg','jpeg','png','webp','pdf','mp4','mp3','ogg','doc','docx'];
    if (extensions.isEmpty) return;
    _updateComposer(() { uploading = true; error = null; });
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        withData: false, withReadStream: true,
        allowedExtensions: extensions,
      );
      if (!mounted || picked == null || picked.files.isEmpty) return;
      final file = picked.files.single;
      final size = file.size;
      final ext = file.name.split('.').last.toLowerCase();
      if (!extensions.contains(ext)) throw const FormatException('File type does not match the template header.');
      final limit = targetChannel == 4 && ['jpg','jpeg','png'].contains(ext) ? 5 : targetChannel == 4 && ['mp4','mp3','ogg'].contains(ext) ? 16 : 24;
      if (size == 0 || size > limit * 1024 * 1024) {
        _updateComposer(() => error = 'File must be between 1 byte and $limit MB.');
        return;
      }
      _updateComposer(() { uploading = true; error = null; });
      final stream = file.readStream;
      if (stream == null) throw const FormatException('Cannot read selected file.');
      final buffer = BytesBuilder(copy: false);
      await for (final chunk in stream) {
        if (!mounted) return;
        if (buffer.length + chunk.length > limit * 1024 * 1024) {
          throw const FormatException('Media exceeds the permitted size.');
        }
        buffer.add(chunk);
      }
      final bytes = buffer.takeBytes();
      if (!mounted || bytes.isEmpty) return;
      if (approvedOnly) {
        final format = ['jpg','jpeg','png'].contains(ext) ? 'IMAGE' : ext == 'mp4' ? 'VIDEO' : 'DOCUMENT';
        if (effectiveSenderId != targetSender || channel != targetChannel) return;
        if (!requiresHeaderMedia || headerFormat != format) {
          _updateComposer(() => uploading = false);
          final accepted = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
            title: const Text('Choose compatible template'),
            content: Text('The selected file requires an approved ${format.toLowerCase()} header template. Your file will be kept while you choose.'),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Choose template'))]));
          if (!mounted || accepted != true || composerBusy || effectiveSenderId != targetSender) return;
          final chosen = await _chooseApprovedTemplate(requiredMediaFormat: format);
          if (!mounted || !chosen || !requiresHeaderMedia || headerFormat != format || effectiveSenderId != targetSender || channel != targetChannel) return;
          targetTemplate = optional(template);
          _updateComposer(() => uploading = true);
        }
      }
      final uploaded = await ref.read(campaignRepositoryProvider).uploadAttachment(
        channel: targetChannel, name: file.name, bytes: bytes,
      );
      if (mounted && channel == targetChannel && (!approvedOnly || optional(template) == targetTemplate)) _updateComposer(() { uploadedAttachment = uploaded; previewImageBytes = approvedOnly && headerFormat == 'IMAGE' ? bytes : null; checked = null; checkedSignature = null; });
    } catch (e) {
      if (mounted) _updateComposer(() => error = e is FormatException ? e.message : 'Upload failed. Please retry.');
    } finally {
      if (mounted) _updateComposer(() => uploading = false);
    }
  }

  Future<void> _editActionDraft() async {
    if (composerBusy || !currentMetaSelection || actionVersion != null) return;
    final sender = effectiveSenderId!;
    final original = metaTemplate!;
    try {
      final source = CampaignActionTemplateSource.fromTemplate(original);
      final result = await showModalBottomSheet<List<Map<String,dynamic>>>(
        context: context, useSafeArea: true, isScrollControlled: true, showDragHandle: true,
        builder: (_) => CampaignActionTemplateEditor(source: source,
          initialButtons: actionDraft ?? source.buttons,
          loadFlows: () => ref.read(campaignRepositoryProvider).publishedActionFlows(sender)));
      if (!mounted || result == null || !currentMetaSelection ||
          effectiveSenderId != sender || metaTemplate != original) return;
      _updateComposer(() {
        actionDraft = jsonEncode(result) == jsonEncode(source.buttons) ? null : result;
        checked = null; checkedSignature = null; error = null;
      });
    } catch (e) {
      if (mounted) _updateComposer(() => error = '$e');
    }
  }

  Future<void> _reviewActionDraft() async {
    if (composerBusy || actionDraft == null || !currentMetaSelection) return;
    final sender = effectiveSenderId!;
    final original = metaTemplate!;
    final repo = ref.read(campaignRepositoryProvider);
    try {
      if (actionVersion == null) {
        final source = CampaignActionTemplateSource.fromTemplate(original);
        final accepted = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
          title: const Text('Submit button changes?'),
          content: const Text('A new WhatsApp template will be created for Meta approval. Your original template will stay unchanged. This campaign cannot send until approval.'),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Submit'))]));
        if (!mounted || accepted != true || composerBusy || effectiveSenderId != sender || metaTemplate != original || actionDraft == null) return;
        _updateComposer(() { actionSubmitting = true; error = null; });
        final base = (original['name'] ?? 'campaign').toString().toLowerCase().replaceAll(RegExp('[^a-z0-9_]'), '_');
        final versionName = (base.length > 80 ? base.substring(0,80) : base) + '_buttons_' + DateTime.now().millisecondsSinceEpoch.toString();
        final created = await repo.createActionTemplateVersion({
          'providerSettingId': sender, 'name': versionName,
          'language': original['language'], 'category': original['category'],
          'components': source.withButtons(actionDraft!),
        });
        if (!mounted || effectiveSenderId != sender || metaTemplate != original) return;
        if (number(created['id']) <= 0 || number(created['providerSettingId']) != sender) throw StateError('Invalid template creation response. Check templates before retrying.');
        _updateComposer(() => actionVersion = created);
      } else {
        _updateComposer(() { actionSubmitting = true; error = null; });
        final id = number(actionVersion!['id']);
        final refreshed = await repo.refreshActionTemplateVersion(id);
        if (!mounted || effectiveSenderId != sender || metaTemplate != original) return;
        if (number(refreshed['id']) != id || number(refreshed['providerSettingId']) != sender) throw StateError('Invalid template refresh response.');
        _updateComposer(() => actionVersion = refreshed);
      }
      final version = actionVersion!;
      if (version['status'].toString().toUpperCase() != 'APPROVED') return;
      final blocker = metaBlocker(version);
      if (blocker.isNotEmpty) throw StateError(blocker);
      final id = number(version['id']);
      final bridge = await repo.prepareMetaTemplate(id);
      if (!mounted || effectiveSenderId != sender || metaTemplate != original) return;
      if (number(bridge['communicationTemplateId']) <= 0 || number(bridge['metaTemplateId']) != id ||
          bridge['body'] != metaBridge?['body'] ||
          bridge['headerFormat'] != metaBridge?['headerFormat']) {
        throw StateError('Approved template differs from the source message. Review in Notiq Web.');
      }
      _updateComposer(() {
        metaTemplate = version; metaBridge = bridge; template.text = bridge['communicationTemplateId'].toString();
        actionDraft = null; actionVersion = null;
        parameterBindings.removeWhere((key, _) => !allowedParameters.contains(key));
        checked = null; checkedSignature = null; useTemplate = true;
      });
    } catch (e) {
      if (mounted) _updateComposer(() => error = '$e');
    } finally {
      if (mounted) _updateComposer(() => actionSubmitting = false);
    }
  }

  String _mediaTemplateBlocker(Map<String,dynamic> item, String? format) {
    final reason = metaBlocker(item);
    if (reason.isNotEmpty || format == null) return reason;
    try {
      final raw = item['componentsJson'];
      final components = raw is String ? jsonDecode(raw) : raw;
      if (components is List && components.whereType<Map>().any((component) =>
        component['type'].toString().toUpperCase() == 'HEADER' &&
        component['format'].toString().toUpperCase() == format)) return '';
    } catch (_) {}
    return 'Requires a ${format.toLowerCase()} header';
  }

  String _actionTemplateBlocker(Map<String,dynamic> item, String? type) {
    if (type == null) return '';
    try {
      final raw = item['componentsJson'];
      final components = raw is String ? jsonDecode(raw) : raw;
      if (components is List) {
        for (final component in components.whereType<Map>()) {
          if (component['type'].toString().toUpperCase() != 'BUTTONS') continue;
          final buttons = component['buttons'];
          if (buttons is List && buttons.whereType<Map>().any((button) {
            final actual = button['type'].toString().toUpperCase();
            return actual == type || (type == 'PHONE_NUMBER' && actual == 'PHONE');
          })) return '';
        }
      }
    } catch (_) {}
    return 'Does not contain the selected button type';
  }

  Future<bool> _chooseApprovedTemplate({String? requiredMediaFormat, String? requiredActionType}) async {
    final sender = effectiveSenderId;
    if (sender == null || composerBusy) return false;
    FocusManager.instance.primaryFocus?.unfocus();
    final chosen = await showModalBottomSheet<Map<String,dynamic>>(
      context: context, isScrollControlled: true, showDragHandle: true, useSafeArea: true,
      builder: (_) => _ApprovedTemplatePicker(repository: ref.read(campaignRepositoryProvider), providerId: sender,
        blocker: (item) {
          final reason = _mediaTemplateBlocker(item, requiredMediaFormat);
          return reason.isNotEmpty ? reason : _actionTemplateBlocker(item, requiredActionType);
        }),
    );
    if (!mounted || chosen == null || effectiveSenderId != sender || composerBusy) return false;
    if (_actionTemplateBlocker(chosen, requiredActionType).isNotEmpty) return false;
    _updateComposer(() { preparingMeta = true; error = null; });
    try {
      final bridge = await ref.read(campaignRepositoryProvider).prepareMetaTemplate(number(chosen['id']));
      if (!mounted || effectiveSenderId != sender) return false;
      if (number(bridge['communicationTemplateId']) <= 0 || number(bridge['metaTemplateId']) != number(chosen['id'])) throw StateError('Template preparation did not return a valid mapping.');
      if (requiredMediaFormat != null && (bridge['requiresHeaderMedia'] != true ||
          bridge['headerFormat'].toString().toUpperCase() != requiredMediaFormat)) throw StateError('The selected template does not support this file.');
      _updateComposer(() { clearMetaSelection(); metaTemplate = chosen; metaBridge = bridge; template.text = '${bridge['communicationTemplateId']}'; useTemplate = true; });
      return true;
    } catch (e) {
      if (mounted) _updateComposer(() => error = '$e');
      return false;
    } finally { if (mounted) _updateComposer(() => preparingMeta = false); }
  }

  Widget _approvedMessage(ThemeData theme) {
    final selected = currentMetaSelection ? metaTemplate : null;
    final text = '${metaBridge?['body'] ?? ''}';
    final variables = RegExp(r'\{\{\s*([^{}]+?)\s*\}\}').allMatches(text).map((m) => m.group(1)!).toSet();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ListTile(contentPadding: EdgeInsets.zero, dense: true,
        leading: const Icon(Icons.article_outlined, size: 21),
        title: const Text('Template'),
        subtitle: Text(selected == null ? 'Choose template' : '${selected['name']} · ${selected['language']}',
          maxLines: 2, overflow: TextOverflow.ellipsis),
        trailing: const Icon(Icons.chevron_right, size: 20),
        onTap: composerBusy || effectiveSenderId == null ? null : _chooseApprovedTemplate),
      if (effectiveSenderId == null && !ref.watch(campaignProvidersProvider).isLoading)
        Text('Configure a default WhatsApp sender in Settings.', style: theme.textTheme.bodySmall),
      if (metaTemplate != null && !currentMetaSelection)
        Text('Sender changed. Choose a template again.', style: theme.textTheme.bodySmall),
      if (preparingMeta) const LinearProgressIndicator(),
      if (selected != null && variables.isNotEmpty)
        Padding(padding: const EdgeInsets.only(left: 40, bottom: 4),
          child: Text('${variables.length} personalization variable(s) · Managed by template',
            style: theme.textTheme.bodySmall)),
      if (selected != null && requiresHeaderMedia) ...[
        ListTile(contentPadding: const EdgeInsets.only(left: 40), dense: true,
          title: Text(uploadedAttachment == null ? 'Add required $headerFormat header' : '${uploadedAttachment!['attachmentName']}',
            maxLines: 2, overflow: TextOverflow.ellipsis),
          leading: const Icon(Icons.attach_file, size: 18),
          onTap: composerBusy ? null : _chooseAttachment,
          trailing: uploadedAttachment == null ? const Icon(Icons.add, size: 20) :
            IconButton(tooltip: 'Remove header', onPressed: composerBusy ? null : () => _updateComposer(() {
              uploadedAttachment = null; previewImageBytes = null; checked = null; checkedSignature = null;
            }), icon: const Icon(Icons.close, size: 18))),
        if (uploading) const LinearProgressIndicator(),
      ],
    ]);
  }


  String get _compactAudienceLabel {
    if (audience == 2) return 'All contacts';
    if (audience == 1 || audience == 4) {
      final count = importedAudience?.recipients.length ?? 0;
      return count == 0 ? 'Import audience' : '$count imported contacts';
    }
    return _audienceName() == 'Contact group' ? 'Choose audience' : _audienceName();
  }

  void _chooseTemplate() {
    final templates = ref.read(campaignTemplatesProvider);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Choose template',
              style: Theme.of(sheetContext).textTheme.titleMedium),
            const SizedBox(height: 12),
            Flexible(child: templates.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, __) => const Padding(
                padding: EdgeInsets.all(20),
                child: Text('Could not load templates. Please retry.')),
              data: (items) {
                final available = items.where((item) =>
                    campaignChannelNumber(item['channel']) == channel &&
                    item['isActive'] == true).toList();
                if (available.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.all(20),
                    child: Text('No active templates for this channel.'));
                }
                return ListView.builder(
                  shrinkWrap: true,
                  itemCount: available.length,
                  itemBuilder: (_, index) {
                    final item = available[index];
                    return ListTile(
                      leading: const Icon(Icons.article_outlined),
                      title: Text((item['name'] ?? 'Template').toString(),
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text((item['body'] ?? '').toString(),
                        maxLines: 2, overflow: TextOverflow.ellipsis),
                      trailing: number(item['id']) == optional(template)
                          ? const Icon(Icons.check_circle_outline) : null,
                      onTap: () {
                        _updateComposer(() {
                          template.text = number(item['id']).toString();
                          useTemplate = true;
                          error = null;
                        });
                        Navigator.pop(sheetContext);
                      },
                    );
                  },
                );
              },
            )),
          ]),
        ),
      ),
    );
  }

  void _removeTemplate() {
    _updateComposer(() {
      template.clear();
      useTemplate = false;
      error = null;
    });
  }

  void _showTools() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Message tools', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            ListTile(
              leading: const Icon(Icons.article_outlined),
              title: const Text('Use template'),
              subtitle: const Text('Choose a saved message'),
              onTap: () {
                Navigator.pop(sheetContext);
                _chooseTemplate();
              },
            ),
            ListTile(
              leading: const Icon(Icons.attach_file_rounded),
              title: const Text('Attach file'),
              subtitle: Text(channel == 3
                  ? 'Not supported for SMS' : 'Images, video, audio and documents (max 25 MB)'),
              enabled: channel != 3 && !uploading,
              onTap: () { Navigator.pop(sheetContext); _chooseAttachment(); },
            ),
            ListTile(
              leading: const Icon(Icons.emoji_emotions_outlined),
              title: const Text('Emojis'),
              onTap: () {
                Navigator.pop(sheetContext);
                _showInsertOptions(['😀','😊','❤️','🎉','👍','🙏','🔥','✅','✨','👋']);
              },
            ),
            ListTile(
              leading: const Icon(Icons.data_object_rounded),
              title: const Text('Placeholders'),
              subtitle: const Text('Personalize for each recipient'),
              onTap: () {
                Navigator.pop(sheetContext);
                _showInsertOptions([
                  '{{Name}}','{{RecipientName}}','{{MobileNumber}}',
                  '{{WhatsAppNumber}}','{{Email}}','{{Tags}}','{{Date}}',
                ]);
              },
            ),
          ]),
        ),
      ),
    );
  }

  void _showInsertOptions(List<String> values) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            for (final value in values)
              ActionChip(
                label: Text(value),
                onPressed: () {
                  Navigator.pop(sheetContext);
                  _insert(value);
                },
              ),
          ]),
        ),
      ),
    );
  }

  Widget _messageSection(ThemeData theme) {
    if (approvedOnly) return _approvedMessage(theme);
    final colors = theme.colorScheme;
    final templates = ref.watch(campaignTemplatesProvider);
    final selectedId = optional(template);
    final selectedTemplate = templates.valueOrNull
        ?.where((item) => number(item['id']) == selectedId)
        .firstOrNull;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        const Icon(Icons.article_outlined, size: 18),
        const SizedBox(width: 8),
        Expanded(child: Text(
          useTemplate ? (selectedTemplate?['name'] ?? 'Selected template').toString() : 'Custom message',
          maxLines: 1, overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelLarge)),
        TextButton(onPressed: saving || uploading ? null : _chooseTemplate,
          child: Text(useTemplate ? 'Change' : 'Use template')),
        if (useTemplate)
          IconButton(tooltip: 'Remove template', onPressed: saving || uploading ? null : _removeTemplate,
            icon: const Icon(Icons.close_rounded, size: 20)),
      ]),
      if (useTemplate) ...[
        if (selectedTemplate != null)
          Container(
            decoration: BoxDecoration(color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(12)),
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (channel == 2 && (selectedTemplate['subject'] ?? '').toString().isNotEmpty)
                Text(selectedTemplate['subject'].toString(), style: theme.textTheme.titleSmall),
              SelectableText((selectedTemplate['body'] ?? '').toString()),
            ]),
          )
        else Text('Template unavailable. Choose another template.', style: theme.textTheme.bodySmall),
        const SizedBox(height: 6),
        Text('Template content is managed on Notiq Web.', style: theme.textTheme.bodySmall),
      ] else ...[
        if (channel == 2) ...[
          TextField(controller: subject, enabled: !saving, decoration: const InputDecoration(labelText: 'Email subject')),
          const SizedBox(height: 10),
        ],
        TextField(controller: body, enabled: !saving, minLines: 3, maxLines: 6,
          keyboardType: TextInputType.multiline, textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'Type a message…')),
        Row(children: [
          IconButton(tooltip: 'Message tools', onPressed: saving || uploading ? null : _showTools,
            icon: const Icon(Icons.add_circle_outline_rounded)),
          const Spacer(),
          Text('${body.text.characters.length} characters', style: theme.textTheme.bodySmall),
        ]),
        if (uploadedAttachment != null)
          Align(alignment: Alignment.centerLeft, child: InputChip(
            label: Text(uploadedAttachment!['attachmentName'].toString(), overflow: TextOverflow.ellipsis),
            onDeleted: saving || uploading ? null : () => _updateComposer(() => uploadedAttachment = null))),
        if (uploading) const LinearProgressIndicator(),
      ],
    ]);
  }

  Widget _section(String title, List<Widget> children) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        ...children,
      ]),
    );
  }

  Widget _reviewMetric(String label, Object? count, Color background, Color foreground) =>
    Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(
      color: background, borderRadius: BorderRadius.circular(10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${count ?? '—'}', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 20, color: foreground)),
        Text(label, style: TextStyle(fontSize: 12, color: foreground)),
      ]));

  List<Widget> _audienceSection(bool busy, {WidgetRef? sheetRef}) {
    final theme = Theme.of(context);
    final groups = (sheetRef ?? ref).watch(campaignGroupsProvider);
    final selectedGroup = groups.valueOrNull?.where((g) => number(g['id']) == optional(group)).firstOrNull;
    final imported = importedAudience;
    final savedAudience = audience == 2 || (audience == 3 && selectedGroup != null);
    return [
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final item in [(3, 'Saved audience', Icons.group_outlined), (2, 'All contacts', Icons.people_outline), if (widget.id == null) (1, 'Import audience', Icons.upload_file_outlined)])
          ChoiceChip(avatar: Icon(item.$3, size: 17), label: Text(item.$2),
            showCheckmark: false, selected: audience == item.$1 || (item.$1 == 1 && audience == 4),
            onSelected: busy ? null : (selected) { if (selected) changeAudience(item.$1); }),
      ]),
      if (audience == 3) ...[
        const SizedBox(height: 10),
        lookupField(label: 'Contact group', controller: group, source: groups, requiredValue: true),
        if (selectedGroup != null) Padding(padding: const EdgeInsets.only(top: 6),
          child: Text('${selectedGroup['memberCount'] ?? '—'} group members · eligibility checked before sending', style: theme.textTheme.bodySmall)),
      ],
      if (audience == 1 || audience == 4) ...[
        const SizedBox(height: 10),
        Wrap(spacing: 8, children: [
          ChoiceChip(label: const Text('Paste numbers'), selected: audience == 1,
            onSelected: busy ? null : (selected) { if (selected) changeAudience(1); }),
          ChoiceChip(label: const Text('Upload CSV'), selected: audience == 4,
            onSelected: busy ? null : (selected) { if (selected) changeAudience(4); }),
        ]),
        const SizedBox(height: 8),
        if (audience == 1)
          TextField(controller: manual, onChanged: (_) => _updateComposer(() {
            importedConsentConfirmed = false;
            checked = null; checkedSignature = null; error = null;
          }), minLines: 3, maxLines: 6, decoration: const InputDecoration(
            labelText: 'Recipients', helperMaxLines: 2, helperText: 'One number or name,number per line'))
        else ...[
          OutlinedButton.icon(onPressed: busy ? null : chooseAudienceCsv,
            icon: const Icon(Icons.upload_file_outlined),
            label: Text(csvName.isEmpty ? 'Choose CSV' : csvName, maxLines: 1, overflow: TextOverflow.ellipsis)),
          Text('CSV: phone or WhatsApp column, optional name. Max 1 MB / 10,000 rows.', style: theme.textTheme.bodySmall),
        ],
        const SizedBox(height: 6),
        if (channel == 4) Text('Use international numbers, e.g. +919876543210.', style: theme.textTheme.bodySmall),
        if (imported == null) Text('Invalid recipient format.', style: TextStyle(color: theme.colorScheme.error))
        else ...[
          const SizedBox(height: 8),
          Text('${imported.recipients.length} valid · ${imported.invalid} invalid · ${imported.duplicates} duplicates', style: theme.textTheme.bodySmall),
          if (imported.overflow > 0) Text('More than 10,000 rows. Split the audience before sending.', style: TextStyle(color: theme.colorScheme.error)),
          if (imported.recipients.isNotEmpty)
            ExpansionTile(tilePadding: EdgeInsets.zero, title: const Text('Review imported contacts'),
              children: [
                for (final recipient in imported.recipients.take(20))
                  ListTile(dense: true, contentPadding: EdgeInsets.zero,
                    title: Text('${recipient['recipientName'] ?? ''}'.isEmpty ? '${recipient['recipientAddress']}' : '${recipient['recipientName']}'),
                    subtitle: Text('${recipient['recipientAddress']}')),
                if (imported.recipients.length > 20) const Text('Showing first 20 valid recipients.'),
              ]),
        ],
      ],
      if (savedAudience) ...[
        const SizedBox(height: 6),
        TextButton.icon(onPressed: busy ? null : () => _updateComposer(() { reviewAudience = !reviewAudience; audiencePage = 1; }),
          icon: Icon(reviewAudience ? Icons.expand_less : Icons.expand_more),
          label: Text(reviewAudience ? 'Hide contacts' : 'Review contacts')),
        if (reviewAudience)
          _savedAudiencePreview(audience == 3 ? optional(group) : null, busy, sheetRef: sheetRef),
      ],
      const SizedBox(height: 8),
      if (channel == 4 && (audience == 1 || audience == 4))
        CheckboxListTile(contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading,
          title: const Text('I confirm these recipients have opted in to WhatsApp messages.'),
          value: importedConsentConfirmed, onChanged: busy ? null : (value) => _updateComposer(() {
            importedConsentConfirmed = value == true; checked = null; checkedSignature = null;
          })),
      Text('Only message contacts who have opted in. Final eligibility is checked by the server.', style: theme.textTheme.bodySmall),
    ];
  }

  Widget _savedAudiencePreview(int? groupId, bool busy, {WidgetRef? sheetRef}) {
    final filters = (page: audiencePage, search: '', groupId: groupId, tagId: null as int?, includeInactive: false);
    return (sheetRef ?? ref).watch(filteredContactsProvider(filters)).when(
      loading: () => const LinearProgressIndicator(),
      error: (_, __) => TextButton(onPressed: busy ? null : () => ref.invalidate(filteredContactsProvider(filters)), child: const Text('Retry contacts')),
      data: (page) => Column(children: [
        if (page.items.isEmpty) const Text('No active contacts found.'),
        for (final contact in page.items)
          ListTile(dense: true, contentPadding: EdgeInsets.zero,
            title: Text(contact.name.isEmpty ? 'Unnamed contact' : contact.name),
            subtitle: Text(contact.whatsapp.isNotEmpty ? contact.whatsapp : contact.mobile),
            trailing: channel == 4 ? Icon(contact.whatsappAvailable && contact.whatsappAllowed ? Icons.check_circle_outline : Icons.info_outline, size: 18) : null),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          IconButton(tooltip: 'Previous contacts', onPressed: busy || audiencePage <= 1 ? null : () => _updateComposer(() => audiencePage--), icon: const Icon(Icons.chevron_left)),
          Text('Page $audiencePage / ${page.totalPages < 1 ? 1 : page.totalPages}'),
          IconButton(tooltip: 'Next contacts', onPressed: busy || audiencePage >= page.totalPages ? null : () => _updateComposer(() => audiencePage++), icon: const Icon(Icons.chevron_right)),
        ]),
      ]),
    );
  }

  Widget _summaryRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 80,
          child: Text(label, style: Theme.of(context).textTheme.bodySmall),
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(value,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w500,
          ),
        )),
      ]),
    );
  }

  final _sheetRevision = ValueNotifier<int>(0);
  void _updateComposer(VoidCallback change) {
    if (!mounted) return;
    setState(change);
    _sheetRevision.value++;
  }

  List<Widget> _scheduleControls(bool busy, AsyncValue<String> tenantZone) {
    final theme = Theme.of(context);
    return [
              Wrap(spacing: 8, runSpacing: 8, children: [
                ChoiceChip(label: const Text('Send now'), selected: scheduledAt == null,
                   onSelected: busy ? null : (selected) { if (selected) _updateComposer(() { scheduledAt = null; invalidateSchedule(); }); }),
                ChoiceChip(label: const Text('Schedule'), selected: scheduledAt != null,
                  onSelected: busy ? null : (selected) { if (selected) chooseSchedule(); }),
              ]),
              if (scheduledAt != null) ...[
                ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.event_outlined),
                  title: Text(DateFormat('dd MMM yyyy, hh:mm a').format(scheduledAt!)),
                  trailing: const Icon(Icons.edit_calendar_outlined), onTap: busy ? null : chooseSchedule),
                if (preservedSchedule)
                  Text('Existing schedule preserved (device local time). Choose a new date to reschedule.', style: theme.textTheme.bodySmall)
                else ...[
                  Text('Time zone: ${effectiveZone.isEmpty ? 'Not configured' : effectiveZone}', style: theme.textTheme.bodySmall),
                  if (tenantZone.isLoading && zone.text.isEmpty) const LinearProgressIndicator(),
                  if (tenantZone.hasError && zone.text.isEmpty) TextButton(
                    onPressed: busy ? null : () => ref.invalidate(campaignTimeZoneProvider),
                    child: const Text('Retry time zone settings')),
                ],
                const SizedBox(height: 8),
                if (!preservedSchedule) OutlinedButton(onPressed: busy ? null : previewSchedule, child: const Text('Check schedule')),
                if (scheduleResult != null && scheduleSignature == jsonEncode(advanced))
                  Text('Effective schedule: ${scheduleResult!['resolvedLocalAt']} · ${scheduleResult!['timeZoneId']}\nUTC: ${scheduleResult!['resolvedScheduledAtUtc']}${scheduleResult!['adjustedForQuietHours'] == true ? '\nAdjusted for quiet hours' : ''}'),
              ],
    ];
  }

  Future<void> _openComposerSheet(String title, List<Widget> Function(WidgetRef) content) async {
    if (composerBusy) return;
    FocusManager.instance.primaryFocus?.unfocus();
    await showModalBottomSheet<void>(
      context: context, isScrollControlled: true, useSafeArea: true,
      enableDrag: false, isDismissible: false, showDragHandle: false,
      builder: (ctx) => Consumer(builder: (ctx, sheetRef, _) =>
        ValueListenableBuilder<int>(valueListenable: _sheetRevision, builder: (ctx, _, __) {
          final busy = composerBusy;
          final colors = Theme.of(ctx).colorScheme;
          return PopScope(canPop: !busy, child: AnimatedPadding(
            duration: const Duration(milliseconds: 120),
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
            child: SafeArea(top: false, child: LayoutBuilder(builder: (ctx, constraints) =>
              ConstrainedBox(constraints: BoxConstraints(maxHeight: constraints.maxHeight * .94),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Padding(padding: const EdgeInsets.fromLTRB(16, 8, 8, 2), child: Row(children: [
                    Expanded(child: Text(title, style: Theme.of(ctx).textTheme.titleMedium)),
                    TextButton(onPressed: busy ? null : () => Navigator.pop(ctx), child: const Text('Done')),
                  ])),
                  if (busy) const LinearProgressIndicator(),
                  Flexible(child: SingleChildScrollView(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      AbsorbPointer(absorbing: busy, child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch, children: content(sheetRef))),
                      if (error != null) Padding(padding: const EdgeInsets.only(top: 8),
                        child: Text(error!, style: TextStyle(color: colors.error))),
                    ]),
                  )),
                ]),
              ),
            )),
          ));
        })),
    );
  }

  Future<void> _openAudience() => _openComposerSheet('Audience',
    (sheetRef) => _audienceSection(composerBusy, sheetRef: sheetRef));

  Future<void> _openSchedule() => _openComposerSheet('Schedule',
    (sheetRef) => _scheduleControls(composerBusy, sheetRef.watch(campaignTimeZoneProvider)));

  Future<void> _openTest() => _openComposerSheet('Send test message', (_) {
    final theme = Theme.of(context);
    final busy = composerBusy;
    return [
                    Align(alignment: Alignment.centerLeft, child: Text('Send test message', style: theme.textTheme.titleSmall)),
                    const SizedBox(height: 6),
                    Text('Send only to a number you control or have permission to message.', style: theme.textTheme.bodySmall),
                    const SizedBox(height: 8),
                    TextField(controller: testNumber, keyboardType: TextInputType.phone,
                      enabled: !busy, onChanged: (_) => _updateComposer(() => testFeedback = null),
                      decoration: const InputDecoration(labelText: 'Test WhatsApp number', hintText: '+919876543210')),
                    const SizedBox(height: 8),
                    SizedBox(width: double.infinity, child: OutlinedButton.icon(
                      onPressed: busy ? null : sendTestMessage,
                      icon: testSending ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send_outlined, size: 18),
                      label: Text(testSending ? 'Sending test…' : 'Send test'))),
                    if (testFeedback != null) Align(alignment: Alignment.centerLeft,
                      child: Text(testFeedback!, style: theme.textTheme.bodySmall)),
    ];
  });

  Future<void> _openAdvanced() => _openComposerSheet('Advanced options', (sheetRef) {
    sheetRef.watch(campaignTimeZoneProvider);
    final theme = Theme.of(context);
    final busy = composerBusy;
    return [
                  Row(children: [
                    Expanded(child: Text('Advanced scheduling', style: theme.textTheme.titleSmall)),
                    if (scheduledAt != null && !preservedSchedule && customScheduleOptions)
                      TextButton(onPressed: busy ? null : resetScheduleOptions, child: const Text('Reset defaults')),
                  ]),
                  if (scheduledAt == null)
                    Text('Available when Schedule is selected. These settings do not affect Send Now.', style: theme.textTheme.bodySmall)
                  else if (preservedSchedule)
                    Text('Existing schedule is preserved. Choose a new date to change scheduling options.', style: theme.textTheme.bodySmall)
                  else ...[
                    const SizedBox(height: 8),
                    TextField(controller: zone, onChanged: (_) => _updateComposer(invalidateSchedule),
                      decoration: const InputDecoration(labelText: 'Time zone override (optional)', hintText: 'Asia/Kolkata')),
                    const SizedBox(height: 8),
                    Text('Quiet hours use $effectiveZone. Leave both fields blank to disable quiet hours.', style: theme.textTheme.bodySmall),
                    const SizedBox(height: 8),
                    TextField(controller: quietStart, onChanged: (_) => _updateComposer(invalidateSchedule),
                      decoration: const InputDecoration(labelText: 'Quiet hours start (HH:mm)')),
                    const SizedBox(height: 8),
                    TextField(controller: quietEnd, onChanged: (_) => _updateComposer(invalidateSchedule),
                      decoration: const InputDecoration(labelText: 'Quiet hours end (HH:mm)')),
                    SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Shift outside quiet hours'),
                      value: shiftQuiet, onChanged: busy || quietStart.text.trim().isEmpty || quietEnd.text.trim().isEmpty
                        ? null : (v) => _updateComposer(() { shiftQuiet = v; invalidateSchedule(); })),
                    TextField(controller: lead, onChanged: (_) => _updateComposer(invalidateSchedule),
                      keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Minimum lead minutes')),
                    const SizedBox(height: 8),
                    if (scheduleValidation != null) Text(scheduleValidation!, style: TextStyle(color: theme.colorScheme.error, fontSize: 12)),
                    Text('Open Schedule to check the effective send time.', style: theme.textTheme.bodySmall),
                  ],
      if (scheduledAt != null && !preservedSchedule)
        OutlinedButton(onPressed: busy ? null : previewSchedule, child: const Text('Check schedule')),
    ];
  });

  void _composerMenu(String action) {
    if (composerBusy) return;
    switch (action) {
      case 'draft': save(); break;
      case 'test': _openTest(); break;
      case 'advanced': _openAdvanced(); break;
      case 'eligibility': preflight(); break;
    }
  }

  Widget _chatComposer(ThemeData theme, AsyncValue<List<Map<String,dynamic>>> senders, bool currentPreflight) {
    final chatTheme = NotiqTheme.conversation(theme);
    final colors = chatTheme.colorScheme;
    final busy = composerBusy;
    final canChoose = !busy && effectiveSenderId != null;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final selectedGroup = ref.watch(campaignGroupsProvider).valueOrNull?.where(
      (entry) => number(entry['id']) == optional(group) && entry['isActive'] != false).firstOrNull;
    final imported = importedAudience;
    final audienceReady = audience == 2 || (audience == 3 && selectedGroup != null) ||
        ((audience == 1 || audience == 4) && imported != null &&
          imported.recipients.isNotEmpty && imported.overflow == 0 && importedConsentConfirmed);
    final canSend = actionDraft == null && canChoose && currentMetaSelection && audienceReady &&
        name.text.trim().isNotEmpty && (!requiresHeaderMedia || uploadedAttachment != null) &&
        scheduleValidation == null && metaBlocker(metaTemplate!).isEmpty;
    final empty = !currentMetaSelection && !senders.isLoading && !senders.hasError &&
        effectiveSenderId != null && !preparingMeta && error == null;
    return Theme(data: chatTheme, child: Scaffold(
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        toolbarHeight: 70,
        titleSpacing: 0,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text('New campaign', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          SizedBox(height: 32, child: TextField(controller: name, enabled: !busy,
            style: theme.textTheme.bodySmall,
            onChanged: (_) => _updateComposer(() { checked = null; checkedSignature = null; }),
            decoration: const InputDecoration(isDense: true, hintText: 'Campaign name',
              suffixIcon: Icon(Icons.edit_outlined, size: 14),
              suffixIconConstraints: BoxConstraints(minWidth: 26, minHeight: 26),
              filled: false, border: InputBorder.none, enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none, contentPadding: EdgeInsets.symmetric(vertical: 6)))),
        ]),
        actions: [
          PopupMenuButton<String>(enabled: !busy, tooltip: 'Campaign options',
            onSelected: _composerMenu, itemBuilder: (_) => const [
              PopupMenuItem(value: 'draft', child: Text('Save draft')),
              PopupMenuItem(value: 'test', child: Text('Send test message')),
              PopupMenuItem(value: 'advanced', child: Text('Advanced options')),
              PopupMenuItem(value: 'eligibility', child: Text('Check eligibility')),
            ]),
        ],
      ),
      body: SafeArea(top: false, bottom: false, child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Material(color: colors.surface, child: InkWell(onTap: busy ? null : _openAudience,
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(children: [
                Text('To:', style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
                const SizedBox(width: 10),
                Flexible(child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(color: colors.surfaceContainerHighest, borderRadius: BorderRadius.circular(20)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(audienceReady ? Icons.people_outline : Icons.add, size: 16, color: colors.onSurfaceVariant),
                    const SizedBox(width: 5),
                    Flexible(child: Text(audienceReady ? _compactAudienceLabel : 'Select audience',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelMedium)),
                  ]))),
                const Spacer(),
                Icon(Icons.chevron_right, size: 18, color: colors.onSurfaceVariant),
              ])))),
          Divider(height: 1, color: colors.outlineVariant),
          Expanded(child: Material(color: chatTheme.scaffoldBackgroundColor, child: AbsorbPointer(
            absorbing: busy,
            child: LayoutBuilder(builder: (ctx, constraints) => ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
              children: [
                if (senders.isLoading || preparingMeta || uploading) const LinearProgressIndicator(),
                if (senders.hasError) Row(children: [
                  Expanded(child: Text('Could not load WhatsApp configuration.', style: theme.textTheme.bodySmall)),
                  TextButton(onPressed: () => ref.invalidate(campaignProvidersProvider), child: const Text('Retry')),
                ]) else if (!senders.isLoading && effectiveSenderId == null)
                  Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(
                    'Configure an active default WhatsApp sender in Settings.', style: theme.textTheme.bodySmall)),
                if (metaTemplate != null && !currentMetaSelection)
                  const Text('Sender changed. Choose a template again.'),
                if (empty)
                  SizedBox(height: (constraints.maxHeight - 32).clamp(120.0, double.infinity).toDouble(),
                    child: Center(child: TextButton(onPressed: canChoose ? _chooseApprovedTemplate : null,
                      style: TextButton.styleFrom(foregroundColor: colors.onSurfaceVariant,
                        padding: const EdgeInsets.all(20)),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.article_outlined, size: 30),
                        const SizedBox(height: 10),
                        Text('Select a template', style: theme.textTheme.titleSmall?.copyWith(color: colors.onSurface)),
                        const SizedBox(height: 4),
                        Text('Preview your message', style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
                      ]))))
                else if (currentMetaSelection)
                  CampaignWhatsAppPreview(
                    key: ValueKey(metaTemplate?['id']),
                    template: metaTemplate, bridge: metaBridge,
                    attachment: uploadedAttachment, imageBytes: previewImageBytes,
                    senderName: '${automaticSender?['senderName'] ?? ''}', embedded: true,
                    loadAttributes: () => ref.read(campaignRepositoryProvider).personalizationCatalog(),
                    editableParameters: canEditParameters ? bodyParameters : const <String>{},
                    editableActionParameters: canEditParameters ? campaignDynamicUrlBindings(metaTemplate).values.toSet() : const <String>{},
                    sampleRecipient: importedAudience?.recipients.firstOrNull,
                    parameterBindings: Map.of(parameterBindings), parameterPreview: parameterPreview,
                    onParametersChanged: canEditParameters && !busy ? (values) => _updateComposer(() {
                      parameterBindings..clear()..addAll(values);
                      checked = null; checkedSignature = null;
                    }) : null,
                    onChooseTemplate: canChoose ? _chooseApprovedTemplate : null,
                    actionDraft: actionDraft,
                    actionApprovalStatus: actionVersion == null ? null : 'Template: '+(actionVersion!['status'] ?? 'PENDING').toString(),
                    onEditActionTemplate: canChoose && actionVersion == null ? _editActionDraft : null,
                    onReviewActionTemplate: canChoose ? _reviewActionDraft : null,
                    onChooseMedia: canChoose ? _chooseAttachment : null,
                    onRemoveMedia: canChoose && requiresHeaderMedia ? () => _updateComposer(() {
                      uploadedAttachment = null; previewImageBytes = null; checked = null; checkedSignature = null;
                    }) : null,
                  ),
                if (currentPreflight) ...[
                  const SizedBox(height: 12),
                  Text('${checked!['readyRecipients']} eligible · ${checked!['blockedRecipients']} excluded',
                    style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
                  for (final blocker in (checked!['blockers'] as List? ?? []))
                    Text('$blocker', style: TextStyle(color: colors.error)),
                ],
                if (error != null) Padding(padding: const EdgeInsets.only(top: 8),
                  child: Text(error!, style: TextStyle(color: colors.error))),
              ],
            )),
          ))),
        ],
      )),
      bottomNavigationBar: keyboardOpen ? null : Material(color: colors.surface,
        child: SafeArea(top: false, child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (busy) const LinearProgressIndicator(),
            Row(children: [
              Expanded(child: TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: colors.onSurfaceVariant),
                onPressed: canChoose ? _chooseApprovedTemplate : null,
                icon: const Icon(Icons.article_outlined, size: 18),
                label: const Text('Template'))),
              Expanded(child: TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: colors.onSurfaceVariant),
                onPressed: busy ? null : _openSchedule,
                icon: const Icon(Icons.schedule_outlined, size: 18),
                label: Text(scheduledAt == null ? 'Send now' : DateFormat('dd MMM, HH:mm').format(scheduledAt!),
                  maxLines: 1, overflow: TextOverflow.ellipsis))),
            ]),
            FilledButton.icon(onPressed: canSend ? () => save(launch: true) : null,
              style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
              icon: const Icon(Icons.send_rounded, size: 18),
              label: Text(scheduledAt == null ? 'Send campaign' : 'Schedule campaign')),
          ]),
        )),
      ),
    ));
  }


  @override
  Widget build(BuildContext context) {
    ref.watch(campaignTemplatesProvider);
    final tenantZone = ref.watch(campaignTimeZoneProvider);
    final senders = ref.watch(campaignProvidersProvider);
    final theme = Theme.of(context);
    final busy = composerBusy;
    bool currentPreflight = false;
    if (checked != null) {
      try { currentPreflight = checkedSignature == jsonEncode(request()); } catch (_) {}
    }
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final colors = theme.colorScheme;
    if (approvedOnly) {
      ref.watch(campaignGroupsProvider);
      return _chatComposer(theme, senders, currentPreflight);
    }
    return Scaffold(
      resizeToAvoidBottomInset: true,
      appBar: AppBar(title: Text(widget.id == null ? 'Create campaign' : 'Edit campaign draft')),
      body: SafeArea(top: false, bottom: false, child: AbsorbPointer(
        absorbing: busy,
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
          children: [
            _section('Campaign details', [
              TextField(controller: name, onChanged: (_) => _updateComposer(() {}),
                decoration: const InputDecoration(labelText: 'Campaign name')),
              const SizedBox(height: 8),
              if (!isNewCampaign) ...[
                DropdownButtonFormField<int>(
                  initialValue: channel,
                  decoration: const InputDecoration(labelText: 'Channel'),
                  items: const [
                    DropdownMenuItem(value: 2, child: Text('Email')),
                    DropdownMenuItem(value: 3, child: Text('SMS')),
                    DropdownMenuItem(value: 4, child: Text('WhatsApp')),
                  ],
                  onChanged: widget.id != null || busy ? null : (value) => _updateComposer(() {
                    channel = value ?? 4; importedConsentConfirmed = false; provider.clear(); clearMetaSelection();
                    useTemplate = false; uploadedAttachment = null; error = null;
                  }),
                ),
                const SizedBox(height: 12),
              ],
              lookupField(label: 'Provider', controller: provider, source: senders),
            ]),
            _section('Audience', _audienceSection(busy)),
            _section('Message', [_messageSection(theme)]),
            _section('Schedule', _scheduleControls(busy, tenantZone)),
            const Divider(height: 1),
            Theme(
              data: theme.copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                shape: const Border(),
                collapsedShape: const Border(),
                leading: const Icon(Icons.tune_rounded, size: 21),
                title: const Text('More options'),
                subtitle: scheduledAt != null && !preservedSchedule && customScheduleOptions
                    ? Text('Custom scheduling settings', style: theme.textTheme.bodySmall) : null,
                initiallyExpanded: false,
                childrenPadding: const EdgeInsets.fromLTRB(0, 4, 0, 10),
                children: [
                  if (approvedOnly) ...[
                    Align(alignment: Alignment.centerLeft, child: Text('Send test message', style: theme.textTheme.titleSmall)),
                    const SizedBox(height: 6),
                    Text('Send only to a number you control or have permission to message.', style: theme.textTheme.bodySmall),
                    const SizedBox(height: 8),
                    TextField(controller: testNumber, keyboardType: TextInputType.phone,
                      enabled: !busy, onChanged: (_) => _updateComposer(() => testFeedback = null),
                      decoration: const InputDecoration(labelText: 'Test WhatsApp number', hintText: '+919876543210')),
                    const SizedBox(height: 8),
                    SizedBox(width: double.infinity, child: OutlinedButton.icon(
                      onPressed: busy ? null : sendTestMessage,
                      icon: testSending ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send_outlined, size: 18),
                      label: Text(testSending ? 'Sending test…' : 'Send test'))),
                    if (testFeedback != null) Align(alignment: Alignment.centerLeft,
                      child: Text(testFeedback!, style: theme.textTheme.bodySmall)),
                    const Divider(height: 24),
                  ],
                  if (approvedOnly) ...[
                    SizedBox(width: double.infinity, child: OutlinedButton(onPressed: busy ? null : preflight, child: const Text('Check recipient eligibility'))),
                    const SizedBox(height: 8),
                  ],
                  Row(children: [
                    Expanded(child: Text('Advanced scheduling', style: theme.textTheme.titleSmall)),
                    if (scheduledAt != null && !preservedSchedule && customScheduleOptions)
                      TextButton(onPressed: busy ? null : resetScheduleOptions, child: const Text('Reset defaults')),
                  ]),
                  if (scheduledAt == null)
                    Text('Available when Schedule is selected. These settings do not affect Send Now.', style: theme.textTheme.bodySmall)
                  else if (preservedSchedule)
                    Text('Existing schedule is preserved. Choose a new date to change scheduling options.', style: theme.textTheme.bodySmall)
                  else ...[
                    const SizedBox(height: 8),
                    TextField(controller: zone, onChanged: (_) => _updateComposer(invalidateSchedule),
                      decoration: const InputDecoration(labelText: 'Time zone override (optional)', hintText: 'Asia/Kolkata')),
                    const SizedBox(height: 8),
                    Text('Quiet hours use $effectiveZone. Leave both fields blank to disable quiet hours.', style: theme.textTheme.bodySmall),
                    const SizedBox(height: 8),
                    TextField(controller: quietStart, onChanged: (_) => _updateComposer(invalidateSchedule),
                      decoration: const InputDecoration(labelText: 'Quiet hours start (HH:mm)')),
                    const SizedBox(height: 8),
                    TextField(controller: quietEnd, onChanged: (_) => _updateComposer(invalidateSchedule),
                      decoration: const InputDecoration(labelText: 'Quiet hours end (HH:mm)')),
                    SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Shift outside quiet hours'),
                      value: shiftQuiet, onChanged: busy || quietStart.text.trim().isEmpty || quietEnd.text.trim().isEmpty
                        ? null : (v) => _updateComposer(() { shiftQuiet = v; invalidateSchedule(); })),
                    TextField(controller: lead, onChanged: (_) => _updateComposer(invalidateSchedule),
                      keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Minimum lead minutes')),
                    const SizedBox(height: 8),
                    if (scheduleValidation != null) Text(scheduleValidation!, style: TextStyle(color: theme.colorScheme.error, fontSize: 12)),
                    Text('Use Check schedule above to verify the effective send time.', style: theme.textTheme.bodySmall),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (checked != null || !approvedOnly) _section('Eligibility', [
              OutlinedButton(onPressed: busy ? null : preflight, child: const Text('Check recipient eligibility')),
               if (currentPreflight) ...[
                 const SizedBox(height: 8),
                 Row(children: [
                   Expanded(child: _reviewMetric('Eligible', checked!['readyRecipients'], colors.primaryContainer, colors.onPrimaryContainer)),
                   const SizedBox(width: 8),
                   Expanded(child: _reviewMetric('Excluded', checked!['blockedRecipients'], colors.surfaceContainerHighest, colors.onSurface)),
                 ]),
                 const SizedBox(height: 6),
                 Text('Selected: ${checked!['totalRecipients']}', style: theme.textTheme.bodySmall),
                for (final blocker in (checked!['blockers'] as List? ?? [])) Text('$blocker', style: TextStyle(color: theme.colorScheme.error)),
                Text('Provider: ${checked!['providerMessage'] ?? ''}', style: theme.textTheme.bodySmall),
                Text('Plan: ${checked!['planLimitMessage'] ?? ''}', style: theme.textTheme.bodySmall),
              ] else if (checked != null)
                Text('Campaign changed. Check eligibility again.', style: theme.textTheme.bodySmall),
              const SizedBox(height: 8),
              Text('Eligibility is rechecked before sending.', style: theme.textTheme.bodySmall),
            ]),
            if (error != null) ...[
              const SizedBox(height: 12),
              Text(error!, style: TextStyle(color: theme.colorScheme.error)),
            ],
          ],
        ),
      )),
      bottomNavigationBar: keyboardOpen ? null : Material(
        color: colors.surface,
        child: SafeArea(top: false, child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (busy) const LinearProgressIndicator(),
            if (error != null) Padding(padding: const EdgeInsets.only(bottom: 6),
              child: Text(error!, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: colors.error, fontSize: 12))),
            LayoutBuilder(builder: (context, constraints) {
              final draft = OutlinedButton(onPressed: busy ? null : () => save(),
                child: const Text('Save draft', textAlign: TextAlign.center));
              final send = FilledButton(onPressed: busy ? null : () => save(launch: true),
                child: Text(scheduledAt == null ? 'Send campaign' : 'Schedule', textAlign: TextAlign.center));
              if (constraints.maxWidth < 300 || MediaQuery.textScalerOf(context).scale(14) > 20) {
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [draft, const SizedBox(height: 6), send]);
              }
              return Row(children: [Expanded(child: draft), const SizedBox(width: 8), Expanded(child: send)]);
            }),
          ]),
        )),
      ),
    );
  }
}

class _ApprovedTemplatePicker extends StatefulWidget {
  const _ApprovedTemplatePicker({required this.repository, required this.providerId, required this.blocker});
  final CampaignRepository repository;
  final int providerId;
  final String Function(Map<String,dynamic>) blocker;
  @override
  State<_ApprovedTemplatePicker> createState() => _ApprovedTemplatePickerState();
}

class _ApprovedTemplatePickerState extends State<_ApprovedTemplatePicker> {
  final search = TextEditingController();
  int page = 1, generation = 0, totalPages = 1;
  bool loading = true;
  String? error;
  List<Map<String,dynamic>> items = [];
  @override
  void initState() { super.initState(); load(); }
  @override
  void dispose() { search.dispose(); super.dispose(); }
  Future<void> load() async {
    final version = ++generation;
    setState(() { loading = true; error = null; items = []; });
    try {
      final result = await widget.repository.approvedMetaTemplates(widget.providerId, page: page, search: search.text);
      if (!mounted || version != generation) return;
      setState(() {
        items = (result['items'] as List? ?? []).map(objectMap).where((item) =>
          number(item['providerSettingId']) == widget.providerId &&
          '${item['status']}'.toUpperCase() == 'APPROVED' &&
          '${item['category']}'.toUpperCase() != 'AUTHENTICATION').toList();
        totalPages = number(result['totalPages']);
      });
    } catch (_) { if (mounted && version == generation) setState(() => error = 'Unable to load templates.'); }
    finally { if (mounted && version == generation) setState(() => loading = false); }
  }
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnimatedPadding(
      duration: const Duration(milliseconds: 160),
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(top: false, child: LayoutBuilder(builder: (context, constraints) {
        final available = constraints.maxHeight;
        return SizedBox(height: available * .92, child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text('Choose template', style: theme.textTheme.titleMedium)),
              IconButton(tooltip: 'Close', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
            ]),
            TextField(controller: search, textInputAction: TextInputAction.search,
              onSubmitted: (_) { FocusScope.of(context).unfocus(); page = 1; load(); },
              decoration: InputDecoration(isDense: true, hintText: 'Search approved templates',
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: IconButton(tooltip: 'Search', icon: const Icon(Icons.arrow_forward),
                  onPressed: () { FocusScope.of(context).unfocus(); page = 1; load(); }))),
            const SizedBox(height: 6),
            Expanded(child: loading ? const Center(child: CircularProgressIndicator()) :
              error != null ? Center(child: TextButton(onPressed: load, child: Text('$error Retry'))) :
              items.isEmpty ? const Center(child: Text('No matching approved campaign templates.', textAlign: TextAlign.center)) :
              ListView.separated(keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                itemCount: items.length, separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, index) {
                  final item = items[index];
                  final reason = widget.blocker(item);
                  return ListTile(contentPadding: EdgeInsets.zero, dense: true,
                    leading: const Icon(Icons.article_outlined, size: 20),
                    title: Text('${item['name']}', maxLines: 2, overflow: TextOverflow.ellipsis),
                    subtitle: Text('${item['language']} · ${item['category']}${reason.isEmpty ? '' : '\n$reason'}'),
                    trailing: reason.isEmpty ? const Icon(Icons.chevron_right, size: 18) : null,
                    enabled: reason.isEmpty,
                    onTap: reason.isEmpty ? () => Navigator.pop(context, item) : null);
                })),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              IconButton(tooltip: 'Previous page', onPressed: loading || page <= 1 ? null : () { page--; load(); }, icon: const Icon(Icons.chevron_left)),
              Text('Page $page / ${totalPages < 1 ? 1 : totalPages}', style: theme.textTheme.bodySmall),
              IconButton(tooltip: 'Next page', onPressed: loading || page >= totalPages ? null : () { page++; load(); }, icon: const Icon(Icons.chevron_right)),
            ]),
          ]),
        ));
      })),
    );
  }
}
