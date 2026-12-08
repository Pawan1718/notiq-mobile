import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/api/api_config.dart';
import 'campaign_repository.dart';

String _text(Object? value) => value is String ? value : '';

/// Only use the saved campaign attachment; never fetch a template example.
Uri? _attachmentUri(Object? value) {
  try {
    final raw = _text(value).trim();
    if (raw.isEmpty) return null;
    final base = Uri.parse(ApiConfig.baseUrl);
    final uri = base.resolve(raw);
    if (uri.origin != base.origin || uri.userInfo.isNotEmpty ||
        !['https', 'http'].contains(uri.scheme)) return null;
    return uri;
  } catch (_) {
    return null;
  }
}

class CampaignSavedPreview extends StatelessWidget {
  const CampaignSavedPreview({super.key, required this.item});
  final CampaignDetail item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final raw = item.raw;
    final whatsapp = campaignChannelNumber(raw['channel']) == 4;
    final body = _text(raw['body']);
    final subject = _text(raw['subject']);
    final template = _text(raw['templateName']).trim();
    final name = _text(raw['attachmentName']).trim();
    final mime = _text(raw['attachmentMimeType']).toLowerCase();
    final uri = _attachmentUri(raw['attachmentUrl']);
    final hasAttachment = raw['hasAttachment'] == true ||
        name.isNotEmpty || _text(raw['attachmentUrl']).trim().isNotEmpty;
    final image = mime.startsWith('image/') ||
        RegExp(r'\.(jpg|jpeg|png|webp)$', caseSensitive: false).hasMatch(name);
    final video = mime.startsWith('video/') || name.toLowerCase().endsWith('.mp4');
    final bubble = whatsapp ? (dark ? const Color(0xff202c33) : Colors.white)
        : theme.colorScheme.surface;
    final foreground = whatsapp ? (dark ? const Color(0xffe9edef) : const Color(0xff111b21))
        : theme.colorScheme.onSurface;
    final muted = whatsapp ? (dark ? const Color(0xffaebac1) : const Color(0xff667781))
        : theme.colorScheme.onSurfaceVariant;
    final background = whatsapp ? (dark ? const Color(0xff0b141a) : const Color(0xffece5dd))
        : theme.colorScheme.surfaceContainerHighest;
    final attachmentLabel = name.isEmpty ? 'Saved attachment' : name;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Message preview', style: theme.textTheme.titleMedium),
      if (template.isNotEmpty) ...[
        const SizedBox(height: 4),
        Text(template, style: theme.textTheme.bodySmall),
      ],
      const SizedBox(height: 10),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(12)),
        child: Align(alignment: Alignment.centerLeft, child: FractionallySizedBox(
          widthFactor: .96,
          child: Material(
            color: bubble,
            borderRadius: BorderRadius.circular(10),
            clipBehavior: Clip.antiAlias,
            child: Padding(padding: const EdgeInsets.all(10), child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (hasAttachment) ...[
                  if (image && uri != null)
                    ClipRRect(borderRadius: BorderRadius.circular(6), child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 220),
                      child: Image.network(uri.toString(), fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => Text('Image preview unavailable', style: TextStyle(color: muted))),
                    )),
                  if (!image || uri == null)
                    Row(children: [
                      Icon(video ? Icons.play_circle_outline : image ? Icons.image_outlined : Icons.description_outlined,
                        color: muted),
                      const SizedBox(width: 8),
                      Expanded(child: Text(attachmentLabel, style: TextStyle(color: foreground))),
                    ]),
                  if (uri != null && !image)
                    TextButton.icon(
                      icon: Icon(video ? Icons.play_arrow : Icons.open_in_new, size: 18),
                      label: Text(video ? 'Open video' : 'Open attachment'),
                      onPressed: () async {
                        try {
                          if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
                        } catch (_) {}
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Unable to open attachment.')));
                        }
                      },
                    ),
                  if (uri == null)
                    Text('Attachment preview unavailable', style: TextStyle(color: muted, fontSize: 12)),
                  const SizedBox(height: 10),
                ],
                if (subject.trim().isNotEmpty) ...[
                  Text(subject, style: TextStyle(color: foreground, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                ],
                SelectableText(body.trim().isEmpty ? 'No message body recorded.' : body,
                  style: TextStyle(color: foreground, fontSize: 14)),
                const SizedBox(height: 8),
                Text('Saved campaign content', textAlign: TextAlign.end,
                  style: TextStyle(color: muted, fontSize: 11)),
              ],
            )),
          ),
        )),
      ),
      const SizedBox(height: 6),
      Text('Personalized values may differ by recipient.', style: theme.textTheme.bodySmall),
      if (whatsapp && number(raw['templateId']) > 0)
        Text('Original template header, footer and buttons are not included in the campaign report.',
          style: theme.textTheme.bodySmall),
    ]);
  }
}

class CampaignSavedInformation extends StatelessWidget {
  const CampaignSavedInformation({super.key, required this.item});
  final CampaignDetail item;

  String _date(BuildContext context, Object? value, {String empty = '—'}) {
    final date = DateTime.tryParse(_text(value))?.toLocal();
    if (date == null) return empty;
    return '${MaterialLocalizations.of(context).formatShortDate(date)} · ${TimeOfDay.fromDateTime(date).format(context)}';
  }

  @override
  Widget build(BuildContext context) {
    final raw = item.raw;
    final theme = Theme.of(context);
    final group = _text(raw['contactGroupName']).trim();
    final audience = switch (campaignAudienceNumber(raw['audienceType'])) {
      1 => 'Selected recipients',
      2 => 'All contacts',
      3 => group.isEmpty ? 'Contact group' : group,
      4 => 'Imported CSV',
      _ => 'Unknown',
    };
    final template = _text(raw['templateName']).trim();
    final channel = switch (campaignChannelNumber(raw['channel'])) {
      4 => 'WhatsApp', 3 => 'SMS', 2 => 'Email', _ => 'Unknown',
    };
    final rows = <(String, String)>[
      ('Type', item.isDraft ? 'Draft campaign' : 'Bulk campaign'),
      ('Channel', channel),
      ('Template', template.isEmpty ? (number(raw['templateId']) > 0 ? 'Unavailable' : 'Custom content') : template),
      ('Audience', audience),
      ('Created', _date(context, raw['createdAt'])),
      ('Scheduled', _date(context, raw['scheduledAtUtc'], empty: 'Not scheduled')),
      ('Started', _date(context, raw['startedAtUtc'])),
      ('Completed', _date(context, raw['completedAtUtc'])),
    ];
    return ExpansionTile(
      key: const PageStorageKey('campaign-information'),
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 8),
      title: Text('Campaign information', style: theme.textTheme.titleMedium),
      children: [
        for (final row in rows)
          Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 2, child: Text(row.$1, style: theme.textTheme.bodySmall)),
              const SizedBox(width: 12),
              Expanded(flex: 3, child: Text(row.$2, style: theme.textTheme.bodyMedium)),
            ],
          )),
      ],
    );
  }
}
