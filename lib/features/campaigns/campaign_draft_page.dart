import 'dart:convert';
import 'dart:typed_data';
import 'campaign_whatsapp_preview.dart';
import 'campaign_parameter_values.dart';
import 'campaign_attachment_rules.dart';
import '../../core/api/api_config.dart';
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
  // Reuse one key for this campaign attempt so a retry cannot create a duplicate send.
  late final String campaignIdempotencyKey =
      'campaign-${DateTime.now().microsecondsSinceEpoch}';

  Map<String,dynamic> get initial => widget.seed ?? widget.existing?.raw ?? const {};
  bool get isRetarget => widget.id == null && widget.seed?.containsKey('retargetContactIds') == true;
  Set<int> get retargetIds => {
    for (final value in (initial['retargetContactIds'] as List? ?? const []))
      if (number(value) > 0) number(value),
  };

  Future<void> _verifyRetargetAudience() async {
    if (!isRetarget) return;
    final expectedGroup = number(initial['contactGroupId']);
    if (channel != 4 || audience != 3 || optional(group) != expectedGroup ||
        expectedGroup <= 0 || retargetIds.isEmpty) {
      throw StateError('Follow-up audience must match the original selection.');
    }
    await verifyRetargetGroup(ref.read(contactRepositoryProvider), expectedGroup, retargetIds);
  }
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
    if (isRetarget) return;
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
  bool get composerBusy => saving || uploading || readingCsv || preparingMeta || testSending;
  bool get customScheduleOptions => zone.text.trim().isNotEmpty || quietStart.text.trim().isNotEmpty ||
      quietEnd.text.trim().isNotEmpty || lead.text != '5' || !shiftQuiet;
  void resetScheduleOptions() {
    _updateComposer(() {
      zone.clear(); quietStart.clear(); quietEnd.clear(); lead.text = '5'; shiftQuiet = true;
      invalidateSchedule();
    });
  }
  void clearMetaSelection() {
    parameterBindings.clear();
    metaTemplate = null; metaBridge = null; previewImageBytes = null; template.clear();
    useTemplate = false; uploadedAttachment = null;
    _clearAttachmentRetry();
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
  double? attachmentProgress;
  String? attachmentError;
  Uint8List? retryAttachmentBytes;
  String? retryAttachmentName;
  int? retryTemplateId, retrySenderId;
  CampaignAttachmentRules? get mediaRules => requiresHeaderMedia ? CampaignAttachmentRules.forHeader(headerFormat) : null;
  bool get attachmentReady => !requiresHeaderMedia || uploadedAttachment != null;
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
    if (isRetarget && (channel != 4 || audience != 3 || optional(group) != number(initial['contactGroupId']) || retargetIds.isEmpty)) {
      throw StateError('Follow-up audience must match the original selection.');
    }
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
    return {'campaignName': name.text.trim(), 'idempotencyKey': campaignIdempotencyKey, 'channel': channel, 'audienceType': audience,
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
      await _verifyRetargetAudience();
      if (!mounted) return;
      final result = await ref.read(campaignRepositoryProvider).preflight(value);
      if (mounted) _updateComposer(() { checked = result; checkedSignature = jsonEncode(value); });
    } catch (e) { if (mounted) _updateComposer(() => error = '$e'); }
    finally { if (mounted) _updateComposer(() => saving = false); }
  }

  String _audienceName() {
    if (isRetarget) return '${retargetIds.length} selected contacts';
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
    if (isRetarget && !launch) {
      _updateComposer(() => error = 'Follow-up drafts are unavailable because the selected audience snapshot cannot be persisted. Send or schedule from this screen.');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    _updateComposer(() { saving = true; error = null; });
    try {
      final value = request();
      final signature = jsonEncode(value);
      final repo = ref.read(campaignRepositoryProvider);
      await _verifyRetargetAudience();
      if (!mounted) return;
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
        await _verifyRetargetAudience();
        if (!mounted) return;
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
        await _verifyRetargetAudience();
        if (!mounted) return;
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
