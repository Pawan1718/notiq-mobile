import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/api/api_response.dart';
import '../../core/auth/auth_controller.dart';

const _url = '/api/communication/whatsapp/meta-templates/library';

class TemplateLibraryResult {
  const TemplateLibraryResult(this.items, this.nextCursor);
  final List<Map<String,dynamic>> items;
  final String? nextCursor;
  static TemplateLibraryResult parse(Object? value) {
    if(value is! Map || value['items'] is! List) {
      throw const FormatException('Invalid Meta library response');
    }
    final entries = <Map<String,dynamic>>[];
    for(final item in value['items'] as List) {
      if(item is! Map || item['id'] is! String || item['name'] is! String ||
          item['buttons'] is! List) {
        throw const FormatException('Unexpected library entry');
      }
      entries.add(Map<String,dynamic>.from(item));
    }
    final cursor = value['nextCursor'];
    if(cursor != null && cursor is! String) {
      throw const FormatException('Invalid library cursor');
    }
    return TemplateLibraryResult(entries, cursor as String?);
  }
}

List<String> libraryButtonValues(Map<String,dynamic> entry, Map<int,String> entered) {
  final buttons = entry['buttons'];
  if(buttons is! List || buttons.length > 10) throw const FormatException('Invalid buttons');
  final values=<String>[];
  for(var i=0;i<buttons.length;i++) {
    final button=buttons[i];
    if(button is! Map) throw const FormatException('Invalid library button');
    final type=button['type'];
    final input=(entered[i]??'').trim();
    if(type=='URL') {
      final uri=Uri.tryParse(input);
      if(uri==null || uri.scheme!='https' || uri.host.isEmpty ||
          input.contains(RegExp(r'[\s{}]')) || input.length>2000) {
        throw const FormatException('A URL button requires a static HTTPS URL.');
      }
      values.add(input);
    } else if(type=='PHONE_NUMBER') {
      if(!RegExp(r'^\+[1-9][0-9]{6,14}$').hasMatch(input)) {
        throw const FormatException('Enter an international phone number.');
      }
      values.add(input);
    } else if(type=='QUICK_REPLY'||type=='OTP') {
      values.add('');
    } else {
      throw const FormatException('This template requires setup in WhatsApp Manager.');
    }
  }
  if(!['UTILITY','AUTHENTICATION'].contains(entry['category'])) {
    throw const FormatException('This Meta library category is not supported for direct import.');
  }
  return values;
}

class MobileMetaTemplateLibrary extends ConsumerStatefulWidget {
  const MobileMetaTemplateLibrary({super.key,required this.providerId,required this.onAdded});
  final int providerId;
  final VoidCallback onAdded;
  @override ConsumerState<MobileMetaTemplateLibrary> createState()=>_LibraryState();
}
class _LibraryState extends ConsumerState<MobileMetaTemplateLibrary> {
  String language='en_US', category='UTILITY', search='';
  final cursors=<String?>[null];
  TemplateLibraryResult? page;
  bool busy=false;
  int _requestVersion=0;
  String? error;
  final values=<String,Map<int,String>>{};
  @override void initState(){super.initState();load();}
  Future<void> load() async {
    final requestId=++_requestVersion;
    final epoch=ref.read(sessionEpochProvider);
    setState((){busy=true;error=null;page=null;});
    try {
      final uri=Uri(path:_url,queryParameters:{
        'providerSettingId':widget.providerId.toString(),'language':language,
        'limit':'20',if(cursors.last!=null)'after':cursors.last!,
      });
      final res=await ref.read(apiClientProvider).get<TemplateLibraryResult>(
        uri.toString(),TemplateLibraryResult.parse);
      if(mounted && _requestVersion==requestId && ref.read(sessionEpochProvider)==epoch) {
        setState(()=>page=res.data??(throw const FormatException('Missing library page')));
      }
    } catch(e) {
      if(mounted && _requestVersion==requestId && ref.read(sessionEpochProvider)==epoch) {
        setState(()=>error=e is ApiFailure?e.message:'Could not load Meta library.');
      }
    } finally {if(mounted && _requestVersion==requestId)setState(()=>busy=false);}
  }
  void reset() {cursors..clear()..add(null);values.clear();load();}
  Future<void> add(Map<String,dynamic> entry) async {
    if(busy || entry['localTemplateId']!=null ||
        !['UTILITY','AUTHENTICATION'].contains(entry['category'])) return;
    late final List<String> buttons;
    try {buttons=libraryButtonValues(entry,values[entry['id']]??{});}
    catch(e){setState(()=>error=e.toString().replaceFirst('FormatException: ',''));return;}
    final yes=await showDialog<bool>(context:context,builder:(dialog)=>AlertDialog(
      title:const Text('Add Meta template?'),
      content:Text('Add '+entry['name'].toString()+' to My Templates? Meta controls approval and availability.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(dialog,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(dialog,true),child:const Text('Add'))]));
    if(yes!=true || !mounted || busy) return;
    final epoch=ref.read(sessionEpochProvider);
    setState((){busy=true;error=null;});
    try {
      final response=await ref.read(apiClientProvider).post<Map<String,dynamic>>(_url,{
        'providerSettingId':widget.providerId,'language':language,
        'entryId':entry['id'],'buttonValues':buttons,
        if(cursors.last!=null)'after':cursors.last,
      },(raw)=>Map<String,dynamic>.from(raw as Map));
      if(response.data==null || (response.data!['metaId'] is! String || (response.data!['metaId'] as String).isEmpty)) {
        throw const FormatException('Meta did not confirm the add');
      }
      if(!mounted || ref.read(sessionEpochProvider)!=epoch)return;
      widget.onAdded();
      // The backend is authoritative for whether a library entry is already present.
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content:Text(response.message.isEmpty?'Added to Meta. Sync My Templates to confirm status.':response.message)));
      cursors..clear()..add(null);
      page=null;
    } catch(e) {
      if(mounted && ref.read(sessionEpochProvider)==epoch) {
        setState(()=>error=e is ApiFailure?e.message:
          'Add was not confirmed. Sync My Templates before trying again.');
      }
    } finally {if(mounted)setState(()=>busy=false);}
    if(mounted && ref.read(sessionEpochProvider)==epoch)load();
  }
  @override Widget build(BuildContext context) {
    final filtered=(page?.items??[]).where((e)=>e['category']==category &&
      (search.trim().isEmpty || [e['name'],e['header'],e['body'],e['topic'],e['useCase']]
      .any((v)=>v.toString().toLowerCase().contains(search.trim().toLowerCase())))).toList();
    return Column(children:[
      Padding(padding:const EdgeInsets.fromLTRB(16,8,16,4),child:Column(children:[
        DropdownButtonFormField<String>(value:language,
          decoration:const InputDecoration(labelText:'Library language'),
          items:[for(final v in ['en_US','en_GB','hi_IN','mr_IN']) DropdownMenuItem(value:v,child:Text(v))],
          onChanged:busy?null:(v){if(v!=null){language=v;reset();}}),
        DropdownButtonFormField<String>(value:category,
          decoration:const InputDecoration(labelText:'Category'),
          items:[for(final v in ['UTILITY','AUTHENTICATION','MARKETING'])DropdownMenuItem(value:v,child:Text(v))],
          onChanged:(v){if(v!=null)setState(()=>category=v);}),
        TextField(decoration:const InputDecoration(labelText:'Search current page',prefixIcon:Icon(Icons.search)),
          onChanged:(v)=>setState(()=>search=v)),
      ])),
      if(error!=null)Padding(padding:const EdgeInsets.all(12),
        child:Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error))),
      if(busy)const LinearProgressIndicator(),
      Expanded(child:filtered.isEmpty
        ? Center(child:Text(busy?'Loading Meta library…':
            page==null?'Unable to show library. Tap Retry.':'No matching library templates on this page.'))
        : ListView.builder(itemCount:filtered.length,itemBuilder:(context,index){
          final entry=filtered[index], id=entry['id'] as String;
          final buttons=entry['buttons'] as List;
          final input=values.putIfAbsent(id,()=>{});
          return Card(margin:const EdgeInsets.symmetric(horizontal:12,vertical:5),child:Padding(
            padding:const EdgeInsets.all(12),child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(entry['name'].toString(),style:Theme.of(context).textTheme.titleMedium),
              Text([entry['category'],entry['topic'],entry['useCase']].where((e)=>e!=null&&e.toString().isNotEmpty).join(' · ')),
              if((entry['header']??'').toString().isNotEmpty)Text(entry['header'].toString()),
              Text((entry['body']??'').toString()),
              for(var i=0;i<buttons.length;i++) if(buttons[i] is Map &&
                  ['URL','PHONE_NUMBER'].contains((buttons[i] as Map)['type']))
                TextFormField(key:ValueKey(id+':'+i.toString()),
                  initialValue:input[i]??'',decoration:InputDecoration(
                    labelText:(buttons[i] as Map)['type']=='URL'?'HTTPS button URL':'Phone number'),
                  onChanged:(v)=>input[i]=v),
              const SizedBox(height:8),
              Align(alignment:Alignment.centerRight,child:FilledButton(
                onPressed:busy || entry['localTemplateId']!=null ||
                  !['UTILITY','AUTHENTICATION'].contains(entry['category'])?null:()=>add(entry),
                child:Text(entry['localTemplateId']!=null?'Already added':'Add to My Templates'))),
            ]))));
        })),
      Padding(padding:const EdgeInsets.all(8),child:Row(children:[
        TextButton(onPressed:busy||cursors.length==1?null:(){
          cursors.removeLast();load();
        },child:const Text('Previous')),
        const Spacer(),
        Text('Page '+cursors.length.toString()),
        const Spacer(),
        TextButton(onPressed:busy||page?.nextCursor==null||
            cursors.contains(page?.nextCursor)?null:(){
          cursors.add(page!.nextCursor);load();
        },child:const Text('Next')),
        IconButton(onPressed:busy?null:load,icon:const Icon(Icons.refresh),tooltip:'Retry'),
      ])),
    ]);
  }
}
