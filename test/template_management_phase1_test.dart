import 'package:flutter_test/flutter_test.dart';
import 'package:notiq_mobile/features/more/template_management_page.dart';

void main() {
  test('general templates filter by channel, status, and text', () {
    final rows = <Map<String, dynamic>>[
      {'name': 'Welcome', 'channel': 4, 'isActive': true},
      {'name': 'Welcome email', 'channel': 'Email', 'isActive': false},
      {'name': 'Invoice', 'channel': '3', 'isActive': true},
    ];
    expect(templateChannel('WhatsApp'), 'WhatsApp');
    expect(templateChannel(1), 'In-app');
    expect(filterGeneralTemplates(rows, query: 'WELCOME', channel: 'WhatsApp', status: 'Active'), [rows.first]);
    expect(filterGeneralTemplates(rows, query: '', channel: 'All', status: 'Inactive'), [rows[1]]);
    expect(filterGeneralTemplates(rows, query: 'absent', channel: 'All', status: 'All'), isEmpty);
  });

  test('Meta management includes Cloud providers but excludes other channels', () {
    expect(isMetaCatalogProvider({'id': 2, 'channel': 4, 'providerType': 'WhatsAppCloud'}), isTrue);
    expect(isMetaCatalogProvider({'id': 2, 'channel': 2, 'providerType': 4}), isFalse);
    expect(isMetaCatalogProvider({'id': 0, 'channel': 4, 'providerType': 4}), isFalse);
  });

  test('Meta page preserves pending and rejected templates and enforces provider', () {
    final rows = [
      {'id': 1, 'providerSettingId': 8, 'status': 'PENDING'},
      {'id': 2, 'providerSettingId': 8, 'status': 'REJECTED'},
    ];
    final page = MetaCatalogPage.parse({'items': rows, 'totalPages': 2}, 8);
    expect(page.items, rows);
    expect(page.totalPages, 2);
    expect(() => MetaCatalogPage.parse({'items': rows, 'totalPages': 2}, 9), throwsFormatException);
    expect(() => MetaCatalogPage.parse({'items': []}, 8), throwsFormatException);
  });

  test('Malformed Meta components are tolerated for preview', () {
    expect(readMetaComponents('invalid'), isEmpty);
    expect(readMetaComponents('{}'), isEmpty);
    expect(readMetaComponents('[{"type":"BODY","text":"Hello"}]').single['text'], 'Hello');
  });
  test('Meta mutation response requires matching provider and template id', () {
    final row = {'id': 7, 'providerSettingId': 8};
    expect(parseMetaMutationResult(row, 8, templateId: 7), row);
    expect(() => parseMetaMutationResult(row, 9, templateId: 7), throwsFormatException);
    expect(() => parseMetaMutationResult(row, 8, templateId: 6), throwsFormatException);
    expect(() => parseMetaMutationResult(null, 8), throwsFormatException);
  });

  test('Meta sync summary requires scoped, non-negative integer counts', () {
    final result = {
      'providerSettingId': 8,
      'createdCount': 2,
      'updatedCount': 1,
      'removedCount': 0,
    };
    expect(metaSyncSummary(result, 8),
        'Meta sync complete: 2 created, 1 updated, 0 removed.');
    expect(() => metaSyncSummary(result, 9), throwsFormatException);
    expect(() => metaSyncSummary({...result, 'createdCount': -1}, 8), throwsFormatException);
    expect(() => metaSyncSummary({...result, 'removedCount': '0'}, 8), throwsFormatException);
  });

  test('native deletion excludes authentication, Flow and missing components', () {
    final standard = {
      'category': 'UTILITY',
      'componentsJson': '[{"type":"BODY","text":"Hello"}]',
    };
    expect(isStandardMetaTemplate(standard), isTrue);
    expect(isStandardMetaTemplate({...standard, 'category': 'AUTHENTICATION'}), isFalse);
    expect(isStandardMetaTemplate({'category': 'UTILITY'}), isFalse);
    expect(isStandardMetaTemplate({
      ...standard,
      'componentsJson': '[{"type":"BUTTONS","buttons":[{"type":"FLOW"}]}]',
    }), isFalse);
  });

}
