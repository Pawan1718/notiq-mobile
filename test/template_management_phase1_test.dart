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
}
