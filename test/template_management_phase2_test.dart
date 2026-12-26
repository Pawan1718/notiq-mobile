import 'package:flutter_test/flutter_test.dart';
import 'package:notiq_mobile/features/more/mobile_template_editor.dart';
import 'package:notiq_mobile/features/more/mobile_meta_template_library.dart';

void main() {
  test('standard body placeholders and sample values', () {
    expect(templateVariables('Hi {{2}} and {{1}}, {{2}}'), ['1', '2']);
    expect(templateDraftError('order_update','en_US','Hi {{1}}',
      {'1':'Alex'},'', 'NONE', [], '', ''), isNull);
    expect(templateDraftError('Order-Update','en_US','Hi',{},'', 'NONE',[], '', ''),isNotNull);
    expect(templateDraftError('order_update','en_US','Hi {{2}}',
      {'2':'Order'},'', 'NONE', [], '', ''),isNotNull);
    expect(templateDraftError('order_update','en_US','Hi {{1}}',
      {},'', 'NONE', [], '', ''),isNotNull);
  });
  test('typed Meta payload preserves body variable samples and safe buttons', () {
    final components=templateDraftComponents('Hi {{1}}','','Regards',
      {'1':'Alex'},'QUICK_REPLY',['Details'], '', '');
    expect(components.first['type'],'BODY');
    expect(components.first['bodyExampleValues'], [['Alex']]);
    expect(components[1]['type'],'FOOTER');
    expect((components[2]['buttons'] as List).single['type'],'QUICK_REPLY');
  });
  test('advanced imported templates remain read-only rather than lossy edits', () {
    final base=<String,dynamic>{'category':'UTILITY',
      'componentsJson':'[{"type":"BODY","text":"Hello"}]'};
    expect(canEditOnMobile(base),isTrue);
    expect(canEditOnMobile({...base,'category':'AUTHENTICATION'}),isFalse);
    expect(canEditOnMobile({...base,'componentsJson':
      '[{"type":"HEADER","format":"IMAGE","example":{"header_handle":["x"]}},{"type":"BODY","text":"Hello"}]'}),isFalse);
    expect(canEditOnMobile({...base,'componentsJson':
      '[{"type":"BODY","text":"Hi {{name}}","example":{"body_text_named_params":[{"param_name":"name","example":"Alex"}]}}]'}),isFalse);
    expect(canEditOnMobile({...base,'componentsJson':
      '[{"type":"BODY","text":"Hello"},{"type":"BUTTONS","buttons":[{"type":"FLOW","text":"Open"}]}]'}),isFalse);
  });
  test('Meta library parser validates page and entry structure', () {
    final result=TemplateLibraryResult.parse({'items':[
      {'id':'1','name':'Reminder','buttons':[]}
    ],'nextCursor':'next'});
    expect(result.items.single['name'],'Reminder');
    expect(result.nextCursor,'next');
    expect(()=>TemplateLibraryResult.parse({'items':[],'nextCursor':5}),throwsFormatException);
    expect(()=>TemplateLibraryResult.parse({'items':[{'name':'Broken'}]}),throwsFormatException);
  });
  test('Library button values are aligned with backend contract', () {
    final entry={'category':'UTILITY','buttons':[
      {'type':'URL','text':'View'}, {'type':'QUICK_REPLY','text':'Reply'}]};
    expect(libraryButtonValues(entry,{0:'https://example.com'}),[
      'https://example.com','']);
    expect(()=>libraryButtonValues(entry,{0:'http://example.com'}),throwsFormatException);
    expect(()=>libraryButtonValues({'category':'MARKETING','buttons':[]},{}),throwsFormatException);
  });
}
