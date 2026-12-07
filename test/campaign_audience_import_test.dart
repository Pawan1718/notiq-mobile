import 'package:flutter_test/flutter_test.dart';
import 'package:notiq_mobile/features/campaigns/campaign_audience_import.dart';

void main() {
  test('CSV header mapping, duplicate and invalid numbers', () {
    final result = parseCampaignAudience(
      'name,whatsapp\nAlice,+919876543210\nBob,+91 9876543210\nInvalid,123',
      csv: true,
    );
    expect(result.recipients.length, 1);
    expect(result.recipients.first['recipientName'], 'Alice');
    expect(result.duplicates, 1);
    expect(result.invalid, 1);
  });
  test('manual input preserves recipient name', () {
    final result = parseCampaignAudience('Alice,+919876543210', csv: false);
    expect(result.recipients.single['recipientAddress'], '+919876543210');
    expect(result.recipients.single['recipientName'], 'Alice');
  });
  test('overflow is explicit', () {
    final result = parseCampaignAudience(List.filled(10001, '+919876543210').join('\n'), csv: false);
    expect(result.overflow, 1);
  });
  test('malformed quoted CSV is rejected', () {
    expect(() => parseCampaignAudience('"unclosed', csv: true), throwsFormatException);
  });
}
