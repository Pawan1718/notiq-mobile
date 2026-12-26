import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/api/api_response.dart';
import 'template_media_sample.dart';

final variablePattern = RegExp(r'\{\{([1-9][0-9]*)\}\}');
({String prefix, String token})? dynamicTemplateUrl(String value) {
  final candidate = value.trim();
  final matches = RegExp(r'\{\{([a-zA-Z0-9_]+)\}\}').allMatches(candidate).toList();
  if (matches.length != 1 || matches.single.end != candidate.length ||
      candidate.contains(RegExp(r'\s'))) return null;
  final prefix = candidate.substring(0, matches.single.start);
  final uri = Uri.tryParse(prefix);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) return null;
  return (prefix:prefix, token:matches.single.group(1)!);
}

bool validDynamicTemplateUrlExample(String url, String example) {
  final dynamicUrl = dynamicTemplateUrl(url);
  final value = example.trim();
  final parsed = Uri.tryParse(value);
  return dynamicUrl != null && parsed != null &&
      parsed.scheme == 'https' && parsed.host.isNotEmpty &&
      parsed.userInfo.isEmpty && value.startsWith(dynamicUrl.prefix) &&
      value.length > dynamicUrl.prefix.length &&
      !value.contains(RegExp(r'[\s{}]'));
}

List<String> templateVariables(String body) => variablePattern.allMatches(body)
    .map((m) => m.group(1)!).toSet().toList()
    ..sort((a,b) => int.parse(a).compareTo(int.parse(b)));

String? templateDraftError(String name, String language, String body,
    Map<String,String> samples, String header, String buttonType,
    List<String> replies, String target, String label,
    {String headerFormat = 'NONE', String? headerHandle, String? urlExample}) {
  if (!RegExp(r'^[a-z0-9_]{1,512}$').hasMatch(name)) return 'Use lowercase letters, digits and underscores in name.';
  if (!RegExp(r'^[a-z]{2,3}(_[A-Z]{2})?$').hasMatch(language)) return 'Invalid language code.';
  if (body.trim().isEmpty || body.length > 1024) return 'Body is required (max 1024 characters).';
  final vars = templateVariables(body);
  final stripped = body.replaceAll(variablePattern, '');
  if (stripped.contains('{{') || stripped.contains('}}')) {
    return 'Use valid positional placeholders such as {{1}}, {{2}}.';
  }
  for (var i=0; i<vars.length; i++) {
    if (vars[i] != (i+1).toString()) return 'Body variables must start at {{1}} and be sequential.';
    if ((samples[vars[i]] ?? '').trim().isEmpty) return 'Provide all variable examples.';
  }
  if (headerFormat == 'TEXT' && (header.trim().isEmpty || header.length > 60 || header.contains('{{')))
    return 'Text header must be 1-60 characters without variables.';
  if (['IMAGE','VIDEO','DOCUMENT'].contains(headerFormat) && (headerHandle?.trim().isEmpty ?? true))
    return 'Upload the required Meta sample media before submitting.';
  if (buttonType == 'QUICK_REPLY' && (replies.isEmpty || replies.length > 3 ||
      replies.any((v) => v.trim().isEmpty || v.length > 25))) return 'Provide 1–3 valid quick replies.';
  if (buttonType == 'URL') {
    final dynamicUrl = dynamicTemplateUrl(target);
    final parsed = Uri.tryParse(dynamicUrl == null ? target : dynamicUrl.prefix);
    if (label.trim().isEmpty || label.length > 25 || parsed == null ||
        parsed.scheme != 'https' || parsed.host.isEmpty ||
        parsed.userInfo.isNotEmpty || target.contains(RegExp(r'\s')) ||
        (target.contains('{{') && dynamicUrl == null) ||
        (dynamicUrl != null && (urlExample == null ||
            !validDynamicTemplateUrlExample(target, urlExample)))) {
      return 'URL button needs HTTPS and, for dynamic URLs, a matching example URL.';
    }
  }
  if (buttonType == 'PHONE_NUMBER' && (label.trim().isEmpty ||
      !RegExp(r'^\+[1-9][0-9]{6,14}$').hasMatch(target))) return 'Provide a valid international phone button.';
  return null;
}

List<Map<String,dynamic>> templateDraftComponents(String body, String header, String footer,
    Map<String,String> samples, String buttonType, List<String> replies,
    String label, String target, {String headerFormat = 'NONE', String? headerHandle, String? urlExample}) {
  final result = <Map<String,dynamic>>[];
  if (headerFormat == 'TEXT') result.add({'type':'HEADER','format':'TEXT','text':header.trim()});
  if (['IMAGE','VIDEO','DOCUMENT'].contains(headerFormat)) result.add({
    'type':'HEADER','format':headerFormat,'headerExampleHandles':[headerHandle!]});
  final vars = templateVariables(body);
  result.add({'type':'BODY','text':body.trim(),
    if (vars.isNotEmpty) 'bodyExampleValues':[vars.map((v)=>samples[v]!.trim()).toList()]});
  if (footer.trim().isNotEmpty) result.add({'type':'FOOTER','text':footer.trim()});
  if (buttonType == 'QUICK_REPLY') {
    result.add({'type':'BUTTONS','buttons':[for (final b in replies) {'type':'QUICK_REPLY','text':b.trim()}]});
  } else if (buttonType != 'NONE') {
    result.add({'type':'BUTTONS','buttons':[{
      'type':buttonType,'text':label.trim(),
      if (buttonType == 'URL') 'url':target.trim(),
      if (buttonType == 'URL' && dynamicTemplateUrl(target) != null) 'urlExample':urlExample!.trim(),
      if (buttonType == 'PHONE_NUMBER') 'phoneNumber':target.trim(),
    }]});
  }
  return result;
}

List<Map<String,dynamic>> parseEditComponents(Object? raw) {
  try {
    final data = raw is String ? jsonDecode(raw) : raw;
    if (data is! List) return const [];
    return data.whereType<Map>().map((m)=>Map<String,dynamic>.from(m)).toList();
  } catch (_) { return const []; }
}

bool canEditOnMobile(Map<String,dynamic> row) {
  if (!['MARKETING','UTILITY'].contains(row['category'])) return false;
  // Existing defaults must not be dropped by a partial mobile edit.
  final defaults = row['personalizationDefaults'];
  if (defaults is Map && defaults.isNotEmpty) return false;
  if (defaults is String && defaults.trim().isNotEmpty && defaults.trim() != '{}') return false;
  final components = parseEditComponents(row['componentsJson']);
  if (components.isEmpty || components.where((c)=>c['type']=='BODY').length != 1) return false;
  for (final c in components) {
    switch (c['type']) {
      case 'BODY':
        if (!c.keys.every((k) => ['type','text','example'].contains(k))) return false;
        if (c.containsKey('example') && (c['example'] is! Map ||
            (c['example'] as Map).keys.any((k)=>k!='body_text'))) return false;
        if (c['example'] is Map) {
          final sampleRows=(c['example'] as Map)['body_text'];
          if (sampleRows is! List || sampleRows.length!=1 || sampleRows.first is! List) return false;
          final expected=templateVariables(c['text']?.toString()??'');
          if ((sampleRows.first as List).length!=expected.length) return false;
        }
        if (c['text'] is! String) return false;
        break;
      case 'HEADER':
        if (!c.keys.every((k)=>['type','format','text'].contains(k))) return false;
        if (c['format']!='TEXT' || c['text'] is! String || (c['text'] as String).contains('{{')) return false;
        break;
      case 'FOOTER':
        if (!c.keys.every((k)=>['type','text'].contains(k))) return false;
        if (c['text'] is! String) return false;
        break;
      case 'BUTTONS':
        if (!c.keys.every((k)=>['type','buttons'].contains(k))) return false;
        final b = c['buttons'];
        if (b is! List || b.isEmpty || b.length>3 || b.any((x)=>x is! Map)) return false;
        final kinds = b.map((x)=>(x as Map)['type']).toList();
        if (!kinds.every((x)=>x=='QUICK_REPLY') &&
           !(b.length==1 && ['URL','PHONE_NUMBER'].contains(kinds.first))) return false;
        if (b.any((x)=>(x as Map).keys.any((k)=>!['type','text','url','phone_number'].contains(k)))) return false;
        if (kinds.first=='URL' && (b.first['url'] is! String ||
            (b.first['url'] as String).contains('{{'))) return false;
        break;
      default: return false;
    }
  }
  return true;
}

class MobileTemplateEditor extends ConsumerStatefulWidget {
  const MobileTemplateEditor({super.key, required this.providerId, this.existing});
  final int providerId;
  final Map<String,dynamic>? existing;
  @override ConsumerState<MobileTemplateEditor> createState()=>_EditorState();
}
class _EditorState extends ConsumerState<MobileTemplateEditor> {
  final name=TextEditingController(), language=TextEditingController(text:'en_US'),
    body=TextEditingController(),header=TextEditingController(),footer=TextEditingController(),
    buttonLabel=TextEditingController(),buttonTarget=TextEditingController(),
    urlExample=TextEditingController();
  final samples=<String,TextEditingController>{};
  final replies=<TextEditingController>[];
  String category='UTILITY', buttonType='NONE', headerFormat='NONE';
  TemplateMediaSample? sampleMedia;
  bool busy=false;
  String? error;
  @override void initState() {
    super.initState();
    final e=widget.existing;
    if(e!=null) {
      name.text=e['name']?.toString()??'';
      language.text=e['language']?.toString()??'en_US';
      category=e['category']=='MARKETING'?'MARKETING':'UTILITY';
      for(final c in parseEditComponents(e['componentsJson'])) {
        switch(c['type']) {
          case 'BODY':
            body.text=c['text']?.toString()??'';
            final ex=c['example'];
            if(ex is Map && ex['body_text'] is List && (ex['body_text'] as List).isNotEmpty) {
              final row=(ex['body_text'] as List).first;
              if(row is List) {
                final keys=templateVariables(body.text);
                for(var i=0;i<row.length&&i<keys.length;i++) {
                  samples[keys[i]]=TextEditingController(text:row[i].toString());
                }
              }
            }
            break;
          case 'HEADER': header.text=c['text']?.toString()??'';
            headerFormat='TEXT';
            break;
          case 'FOOTER': footer.text=c['text']?.toString()??'';
            break;
          case 'BUTTONS':
            final buttons=c['buttons'];
            if(buttons is List && buttons.isNotEmpty) {
              buttonType=(buttons.first as Map)['type']?.toString()??'NONE';
              if(buttonType=='QUICK_REPLY') {
                for(final b in buttons.whereType<Map>()) {
                  replies.add(TextEditingController(text:b['text']?.toString()??''));
                }
              } else {
                final b=buttons.first as Map;
                buttonLabel.text=b['text']?.toString()??'';
                buttonTarget.text=(buttonType=='URL'?b['url']:b['phone_number'])?.toString()??'';
              }
            }
            break;
        }
      }
    }
    body.addListener(() { if (mounted) setState((){}); });
  }
  @override void dispose() {
    for(final c in [name,language,body,header,footer,buttonLabel,buttonTarget,urlExample,
      ...samples.values,...replies]) { c.dispose(); }
    super.dispose();
  }
  Widget field(TextEditingController c,String label,{int lines=1,bool locked=false})=>
    Padding(padding:const EdgeInsets.only(bottom:12),child:TextField(
      controller:c,maxLines:lines,readOnly:locked,onChanged:(_)=>setState((){}),
      decoration:InputDecoration(labelText:label,border:const OutlineInputBorder())));
  Widget select(String label,String value,List<String> options,void Function(String) update)=>
    Padding(padding:const EdgeInsets.only(bottom:12),child:DropdownButtonFormField<String>(
      value:value,decoration:InputDecoration(labelText:label,border:const OutlineInputBorder()),
      items:[for(final o in options) DropdownMenuItem(value:o,child:Text(o))],
      onChanged:busy?null:(v){if(v!=null)setState(()=>update(v));}));
  Future<void> save() async {
    if(busy) return;
    final sampleValues={for(final e in samples.entries)e.key:e.value.text};
    final problem=templateDraftError(name.text.trim(),language.text.trim(),body.text,
      sampleValues,header.text,buttonType,[for(final c in replies)c.text],
      buttonTarget.text,buttonLabel.text,
      headerFormat:headerFormat,headerHandle:sampleMedia?.handle,
      urlExample:urlExample.text);
    if(problem!=null) {setState(()=>error=problem);return;}
    final epoch=ref.read(sessionEpochProvider);
    setState((){busy=true;error=null;});
    final payload=<String,dynamic>{
      'name':name.text.trim(),'language':language.text.trim(),'category':category,
      'components':templateDraftComponents(body.text,header.text,footer.text,sampleValues,
        buttonType,[for(final c in replies)c.text],buttonLabel.text,buttonTarget.text,
        headerFormat:headerFormat,headerHandle:sampleMedia?.handle,
        urlExample:urlExample.text),
      'componentsJson':'[]',
    };
    try {
      final api=ref.read(apiClientProvider);
      final old=widget.existing;
      final response=old==null
        ? await api.post<Map<String,dynamic>>('/api/communication/whatsapp/meta-templates',
            {...payload,'providerSettingId':widget.providerId},
            (v)=>Map<String,dynamic>.from(v as Map))
        : await api.mutate<Map<String,dynamic>>(
            '/api/communication/whatsapp/meta-templates/'+old['id'].toString(),
            'PUT',(v)=>Map<String,dynamic>.from(v as Map),payload:payload);
      if(response.data==null ||
         response.data!['providerSettingId']!=widget.providerId ||
         (old!=null && response.data!['id']!=old['id'])) {
        throw const FormatException('Unexpected provider or template response');
      }
      if(mounted && ref.read(sessionEpochProvider)==epoch) Navigator.pop(context,true);
    } catch(e) {
      if(mounted && ref.read(sessionEpochProvider)==epoch) {
        setState(()=>error=e is ApiFailure?e.message:
          'Could not confirm the submission. Refresh the catalog before retrying.');
      }
    } finally {if(mounted)setState(()=>busy=false);}
  }
  @override Widget build(BuildContext context) {
    final variables=templateVariables(body.text);
    for(final v in variables) {samples.putIfAbsent(v,()=>TextEditingController());}
    final preview=body.text.replaceAllMapped(variablePattern,(m){
      final value=samples[m.group(1)]?.text.trim();
      return value==null||value.isEmpty?m.group(0)!:value;
    });
    return Scaffold(
      appBar:AppBar(title:Text(widget.existing==null?'Create Template':'Edit Template')),
      body:SafeArea(child:ListView(padding:const EdgeInsets.all(16),children:[
        if(error!=null) Padding(padding:const EdgeInsets.only(bottom:12),
          child:Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error))),
        field(name,'Name',locked:widget.existing!=null),
        field(language,'Language (en_US)',locked:widget.existing!=null),
        select('Category',category,const ['UTILITY','MARKETING'],(v)=>category=v),
        select('Header',headerFormat,const ['NONE','TEXT','IMAGE','VIDEO','DOCUMENT'],(v){
          headerFormat=v; sampleMedia=null;
        }),
        if(headerFormat=='TEXT') field(header,'Text header (max 60)'),
        if(['IMAGE','VIDEO','DOCUMENT'].contains(headerFormat)) ...[
          OutlinedButton.icon(
            onPressed:busy?null:() async {
              final epoch=ref.read(sessionEpochProvider);
              final expectedFormat=headerFormat;
              setState(()=>busy=true);
              try {
                final uploaded=await selectAndUploadTemplateSample(
                  ref.read(apiClientProvider),widget.providerId,expectedFormat);
                if(mounted && ref.read(sessionEpochProvider)==epoch &&
                    headerFormat==expectedFormat && uploaded!=null) {
                  setState((){sampleMedia=uploaded;error=null;});
                }
              } catch(e) {
                if(mounted && ref.read(sessionEpochProvider)==epoch) {
                  setState(()=>error=e is ApiFailure?e.message:'Sample upload failed.');
                }
              } finally {if(mounted)setState(()=>busy=false);}
            },icon:const Icon(Icons.upload_file),
            label:Text(sampleMedia==null?'Upload '+headerFormat.toLowerCase()+' sample':'Replace sample')),
          if(sampleMedia!=null) Text('Uploaded: '+sampleMedia!.name),
        ],
        field(body,'Message body',lines:5),
        for(final v in variables) field(samples[v]!,'Example for {{'+v+'}}'),
        field(footer,'Footer (optional)'),
        select('Button',buttonType,const ['NONE','QUICK_REPLY','URL','PHONE_NUMBER'],(v){
          buttonType=v;if(v=='QUICK_REPLY'&&replies.isEmpty)replies.add(TextEditingController());
        }),
        if(buttonType=='QUICK_REPLY') ...[
          for(var i=0;i<replies.length;i++) Row(children:[
            Expanded(child:field(replies[i],'Quick reply '+(i+1).toString())),
            IconButton(icon:const Icon(Icons.delete_outline),onPressed:(){
              setState(()=>replies.removeAt(i).dispose());
            }),
          ]),
          if(replies.length<3) TextButton.icon(onPressed:(){
            setState(()=>replies.add(TextEditingController()));
          },icon:const Icon(Icons.add),label:const Text('Add quick reply')),
        ],
        if(buttonType=='URL'||buttonType=='PHONE_NUMBER') ...[
          field(buttonLabel,'Button label'),
          field(buttonTarget,buttonType=='URL'?'HTTPS URL (optional {{code}} at end)':'International phone number'),
          if(buttonType=='URL' && dynamicTemplateUrl(buttonTarget.text)!=null)
            field(urlExample,'Full sample URL for Meta approval'),
        ],
        const SizedBox(height:12),
        Text('Live preview',style:Theme.of(context).textTheme.titleMedium),
        Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(
          crossAxisAlignment:CrossAxisAlignment.start,children:[
          if(headerFormat=='TEXT' && header.text.isNotEmpty)
            Text(header.text,style:const TextStyle(fontWeight:FontWeight.bold)),
          if(['IMAGE','VIDEO','DOCUMENT'].contains(headerFormat)) ...[
            if(sampleMedia?.previewBytes != null)
              ClipRRect(borderRadius: BorderRadius.circular(8),
                child: Image.memory(sampleMedia!.previewBytes!,
                  height: 150, width: double.infinity, fit: BoxFit.contain)),
            if(sampleMedia?.previewBytes == null)
              Row(children: [
                Icon(headerFormat=='VIDEO'?Icons.video_file_outlined:
                  headerFormat=='DOCUMENT'?Icons.picture_as_pdf_outlined:Icons.image_outlined),
                const SizedBox(width: 8),
                Expanded(child: Text(sampleMedia == null
                  ? headerFormat+' sample required'
                  : sampleMedia!.name+' (sample uploaded)')),
              ]),
          ],
          Text(preview.isEmpty?'Message preview':preview),
          if(footer.text.isNotEmpty)Text(footer.text,style:Theme.of(context).textTheme.bodySmall),
          if(buttonType!='NONE')Text(buttonType=='QUICK_REPLY'
            ?replies.map((r)=>r.text).join(' | '):buttonLabel.text),
          if(buttonType=='URL') Text(dynamicTemplateUrl(buttonTarget.text)!=null &&
            urlExample.text.trim().isNotEmpty ? urlExample.text.trim() : buttonTarget.text),
        ]))),
        const SizedBox(height:12),
        FilledButton(onPressed:busy?null:save,child:Text(busy?'Submitting…':
          widget.existing==null?'Submit to Meta':'Update on Meta')),
        const SizedBox(height:12),
        const Text('Meta approval is required. Unsupported dynamic/Flow structures stay read-only.'),
      ])),
    );
  }
}
