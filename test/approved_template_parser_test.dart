import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:notiq_mobile/features/inbox/approved_template_repository.dart';

void main() {
  final now = DateTime.utc(2026, 12, 26, 12, 0);
  final freshSync = now.subtract(const Duration(hours: 1)).toIso8601String();
  final staleSync = now.subtract(const Duration(hours: 25)).toIso8601String();

  Map<String, dynamic> baseRaw({
    int id = 10,
    String category = 'UTILITY',
    String status = 'APPROVED',
    String? syncedAt,
    required List<Map<String, dynamic>> components,
  }) =>
      {
        'id': id,
        'providerSettingId': 5,
        'name': 'order_update',
        'language': 'en_US',
        'category': category,
        'status': status,
        'isSendCompatible': true,
        'lastSyncedAtUtc': syncedAt ?? freshSync,
        'componentsJson': jsonEncode(components),
      };

  test('parses plain text template', () {
    final t = ApprovedTextTemplate.parse(
      baseRaw(components: [
        {'type': 'BODY', 'text': 'Your order is confirmed.'},
      ]),
      5,
      now: now,
    );
    expect(t, isNotNull);
    expect(t!.isSupportedOnMobile, isTrue);
    expect(t.allPlaceholders, isEmpty);
  });

  test('parses body, header variables, media header, and dynamic URL button', () {
    final t = ApprovedTextTemplate.parse(
      baseRaw(components: [
        {'type': 'HEADER', 'format': 'IMAGE'},
        {'type': 'BODY', 'text': 'Hi {{1}}, your order {{2}} is ready.'},
        {'type': 'FOOTER', 'text': 'Notiq Store'},
        {
          'type': 'BUTTONS',
          'buttons': [
            {'type': 'QUICK_REPLY', 'text': 'Track'},
            {'type': 'URL', 'text': 'View', 'url': 'https://notiq.app/o/{{3}}'},
          ],
        },
      ]),
      5,
      now: now,
    );
    expect(t, isNotNull);
    expect(t!.isSupportedOnMobile, isTrue);
    expect(t.requiresHeaderMedia, isTrue);
    expect(t.headerFormat, 'IMAGE');
    expect(t.allPlaceholders, ['1', '2', '3']);
    expect(
      resolveTemplateText(t.body, {'1': 'Pawan', '2': '#101'}),
      'Hi Pawan, your order #101 is ready.',
    );
  });

  test('marks AUTHENTICATION and FLOW templates unsupported on mobile', () {
    final auth = ApprovedTextTemplate.parse(
      baseRaw(category: 'AUTHENTICATION', components: []),
      5,
      now: now,
    );
    expect(auth, isNotNull);
    expect(auth!.isSupportedOnMobile, isFalse);

    final flow = ApprovedTextTemplate.parse(
      baseRaw(components: [
        {'type': 'BODY', 'text': 'Complete form'},
        {
          'type': 'BUTTONS',
          'buttons': [
            {'type': 'FLOW', 'text': 'Open Flow'},
          ],
        },
      ]),
      5,
      now: now,
    );
    expect(flow, isNotNull);
    expect(flow!.isSupportedOnMobile, isFalse);
  });

  test('rejects stale (>24h) or unapproved templates', () {
    final stale = ApprovedTextTemplate.parse(
      baseRaw(
        syncedAt: staleSync,
        components: [
          {'type': 'BODY', 'text': 'Hello'},
        ],
      ),
      5,
      now: now,
    );
    expect(stale, isNull);

    final pending = ApprovedTextTemplate.parse(
      baseRaw(
        status: 'PENDING',
        components: [
          {'type': 'BODY', 'text': 'Hello'},
        ],
      ),
      5,
      now: now,
    );
    expect(pending, isNull);
  });
}
