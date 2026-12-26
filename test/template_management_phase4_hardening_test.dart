import 'package:flutter_test/flutter_test.dart';
import 'package:notiq_mobile/features/more/mobile_template_editor.dart';
import 'package:notiq_mobile/features/more/mobile_meta_template_library.dart';
import 'package:notiq_mobile/features/more/template_management_page.dart';

void main() {
  test('malformed template variables fail closed', () {
    expect(templateDraftError('notice','en_US','Hi {{name}}',{},'', 'NONE',[], '', ''),isNotNull);
    expect(templateDraftError('notice','en_US','Hi {{1}', {'1':'Alex'},'', 'NONE',[], '', ''),isNotNull);
    expect(templateDraftError('notice','en_US','Hi {{1}} }}', {'1':'Alex'},'', 'NONE',[], '', ''),isNotNull);
    expect(templateDraftError('notice','en_US','Hi {{1}}', {'1':'Alex'},'', 'NONE',[], '', ''),isNull);
  });

  test('existing customized defaults remain edit-protected', () {
    final base=<String,dynamic>{
      'category':'UTILITY',
      'componentsJson':'[{"type":"BODY","text":"Hello"}]'
    };
    expect(canEditOnMobile(base),isTrue);
    expect(canEditOnMobile({...base,'personalizationDefaults':{'body':{'1':'Alex'}}}),isFalse);
    expect(canEditOnMobile({...base,'personalizationDefaults':'{"custom":1}'}),isFalse);
    expect(canEditOnMobile({...base,'componentsJson':
      '[{"type":"BODY","text":"Hello","example":{"body_text_named_params":[]}}]'}),isFalse);
  });

  test('template editor URL example matches secure target', () {
    expect(validDynamicTemplateUrlExample('https://example.org/order/{{id}}',
      'https://example.org/order/12345'), isTrue);
    expect(validDynamicTemplateUrlExample('https://example.org/order/{{id}}',
      'https://example.org.evil.test/order/12345'), isFalse);
    expect(validDynamicTemplateUrlExample('https://example.org/order/{{id}}',
      'https://example.org/order/{{id}}'), isFalse);
  });

  test('Meta library rejects malformed cursor and unsupported buttons', () {
    expect(() => TemplateLibraryResult.parse({'items':[],'nextCursor':42}),throwsFormatException);
    expect(() => libraryButtonValues({'category':'UTILITY','buttons':[{'type':'FLOW'}]},{}),
      throwsFormatException);
    expect(metaApprovalGuidance('DISABLED'),contains('disabled'));
  });
}
