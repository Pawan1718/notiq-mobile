import 'package:flutter_test/flutter_test.dart';
import 'package:notiq_mobile/features/more/mobile_template_editor.dart';
import 'package:notiq_mobile/features/more/template_media_sample.dart';
import 'package:notiq_mobile/features/more/template_management_page.dart';

void main() {
  test('sample upload MIME matches chosen media header format', () {
    expect(templateMediaMime('photo.JPG', 'IMAGE'), 'image/jpeg');
    expect(templateMediaMime('clip.mp4', 'VIDEO'), 'video/mp4');
    expect(templateMediaMime('file.pdf', 'DOCUMENT'), 'application/pdf');
    expect(templateMediaMime('file.exe', 'DOCUMENT'), isNull);
    expect(templateMediaMime('clip.mp4', 'IMAGE'), isNull);
  });
  test('media header requires uploaded handle before submit', () {
    expect(templateDraftError('order_notice', 'en_US', 'Hello', {}, '', 'NONE',
      [], '', '', headerFormat:'IMAGE'), isNotNull);
    expect(templateDraftError('order_notice', 'en_US', 'Hello', {}, '', 'NONE',
      [], '', '', headerFormat:'IMAGE', headerHandle:'handle123'), isNull);
    final components=templateDraftComponents('Hello','','',{},'NONE',[],'','',
      headerFormat:'IMAGE',headerHandle:'handle123');
    expect(components.first['format'],'IMAGE');
    expect(components.first['headerExampleHandles'],['handle123']);
  });
  test('Dynamic HTTPS URL requires example and final placeholder', () {
    expect(dynamicTemplateUrl('https://example.com/order/{{code}}')?.prefix,
        'https://example.com/order/');
    expect(dynamicTemplateUrl('https://example.com/{{code}}/extra'), isNull);
    expect(dynamicTemplateUrl('http://example.com/{{code}}'), isNull);
    expect(validDynamicTemplateUrlExample(
      'https://example.com/order/{{code}}', 'https://example.com/order/abc123'), isTrue);
    expect(validDynamicTemplateUrlExample(
      'https://example.com/order/{{code}}', 'https://attacker.test/order/abc123'), isFalse);
    expect(templateDraftError('order_notice', 'en_US', 'Hello', {}, '',
      'URL', [], 'https://example.com/order/{{code}}', 'View order'), isNotNull);
    expect(templateDraftError('order_notice', 'en_US', 'Hello', {}, '',
      'URL', [], 'https://example.com/order/{{code}}', 'View order',
      urlExample:'https://example.com/order/abc123'), isNull);
    final components = templateDraftComponents('Hello', '', '', {}, 'URL', [],
      'View order', 'https://example.com/order/{{code}}',
      urlExample:'https://example.com/order/abc123');
    final buttons = (components.last['buttons'] as List);
    expect(buttons.single['urlExample'], 'https://example.com/order/abc123');
  });
  test('approval status wording does not invent Meta rejection reason', () {
    expect(metaApprovalGuidance('PENDING'), contains('Meta review'));
    expect(metaApprovalGuidance('REJECTED'), contains('rejected'));
    expect(metaApprovalGuidance('PAUSED'), contains('paused'));
  });
}
