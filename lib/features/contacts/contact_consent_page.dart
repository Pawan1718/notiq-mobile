import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'contact_repository.dart';

final consentPageProvider = FutureProvider.autoDispose.family<Map<String,dynamic>, ({int page,String search,int? channel,bool? allowed})>((ref,f) =>
  ref.watch(contactRepositoryProvider).consents(page:f.page,search:f.search,channel:f.channel,allowed:f.allowed));

class ContactConsentPage extends ConsumerStatefulWidget {
  const ContactConsentPage({super.key});
  @override
  ConsumerState<ContactConsentPage> createState() => _ContactConsentPageState();
}
class _ContactConsentPageState extends ConsumerState<ContactConsentPage> {
  int page = 1;
  String search = '';
  int? channel;
  bool? allowed;
  bool busy = false;
  final selected = <int>{};
  ({int page,String search,int? channel,bool? allowed}) get filters => (page:page,search:search,channel:channel,allowed:allowed);
  void reset() { page = 1; selected.clear(); }
  String channelLabel(Object? c) => switch ('$c'.toLowerCase()) {'1' || 'inapp' => 'In-app','2' || 'email' => 'Email','3' || 'sms' => 'SMS','4' || 'whatsapp' => 'WhatsApp',_ => '$c'};
  Future<void> change(bool value, [Map<String,dynamic>? item]) async {
    if (busy || (item == null && selected.isEmpty)) return;
    final ids = selected.toList();
    final reason = TextEditingController();
    bool verified = false;
    setState(() => busy = true);
    try {
      final ok = await showDialog<bool>(context:context,builder:(ctx) => StatefulBuilder(builder:(ctx,update) => AlertDialog(
        title: Text(value ? 'Allow communication?' : 'Opt out?'),
        content: Column(mainAxisSize: MainAxisSize.min,children:[
          Text(item == null ? '${ids.length} selected records' : '${item['recipientAddress']}'),
          TextField(controller:reason,decoration:const InputDecoration(labelText:'Reason')),
          if(value) CheckboxListTile(value:verified,onChanged:(v)=>update(()=>verified=v==true),title:const Text('Verified recipient opt-in')),
        ]),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),
          FilledButton(onPressed:value && !verified ? null : ()=>Navigator.pop(ctx,true),child:const Text('Confirm'))])));
      if(ok!=true || !mounted)return;
      final repo=ref.read(contactRepositoryProvider);
      if(item==null) { await repo.bulkConsent(ids,value,reason.text.trim()); }
      else { await repo.updateConsent({'recipientName':item['recipientName'],'recipientAddress':item['recipientAddress'],'channel':item['channel'],'isAllowed':value,'reason':reason.text.trim()}); }
      if(mounted){setState(()=>selected.clear());ref.invalidate(consentPageProvider(filters));}
    } catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('$e')));}
    finally{reason.dispose();if(mounted)setState(()=>busy=false);}
  }
  @override
  Widget build(BuildContext context) {
    final result=ref.watch(consentPageProvider(filters));
    return Scaffold(appBar:AppBar(title:const Text('Consent management')),body:Column(children:[
      Padding(padding:const EdgeInsets.all(12),child:TextField(enabled:!busy,textInputAction:TextInputAction.search,decoration:const InputDecoration(labelText:'Search consent records'),onSubmitted:(v)=>setState((){search=v.trim();reset();}))),
      Wrap(spacing:12,children:[
        DropdownButton<int>(value:channel??0,items:const [DropdownMenuItem(value:0,child:Text('All channels')),DropdownMenuItem(value:1,child:Text('In-app')),DropdownMenuItem(value:2,child:Text('Email')),DropdownMenuItem(value:3,child:Text('SMS')),DropdownMenuItem(value:4,child:Text('WhatsApp'))],onChanged:busy?null:(v)=>setState((){channel=v==0?null:v;reset();})),
        DropdownButton<int>(value:allowed==null?0:allowed!?1:2,items:const [DropdownMenuItem(value:0,child:Text('All statuses')),DropdownMenuItem(value:1,child:Text('Allowed')),DropdownMenuItem(value:2,child:Text('Opted out'))],onChanged:busy?null:(v)=>setState((){allowed=v==0?null:v==1;reset();})),
      ]),
      if(selected.isNotEmpty) Wrap(spacing:8,children:[Text('${selected.length} selected'),TextButton(onPressed:busy?null:()=>change(true),child:const Text('Allow')),TextButton(onPressed:busy?null:()=>change(false),child:const Text('Opt out'))]),
      Expanded(child:result.when(loading:()=>const Center(child:CircularProgressIndicator()),error:(_,__)=>Center(child:TextButton(onPressed:()=>ref.invalidate(consentPageProvider(filters)),child:const Text('Retry'))),data:(data){
        final rows=(data['items'] as List? ?? []).map((v)=>Map<String,dynamic>.from(v as Map)).toList();
        final total=(data['totalPages'] as num?)?.toInt()??1;
        return ListView(children:[
          for(final row in rows) ListTile(leading:Checkbox(value:selected.contains((row['id'] as num).toInt()),onChanged:busy?null:(v)=>setState((){final id=(row['id'] as num).toInt();if(v==true){selected.add(id);}else{selected.remove(id);}})),
            title:Text('${row['recipientName']??''}'),subtitle:Text('${row['recipientAddress']} · ${channelLabel(row['channel'])} · ${row['isAllowed']==true?'Allowed':'Opted out'}'),
            trailing:TextButton(onPressed:busy?null:()=>change(row['isAllowed']!=true,row),child:Text(row['isAllowed']==true?'Opt out':'Allow'))),
          if(rows.isEmpty)const ListTile(title:Text('No consent records')),
          Row(mainAxisAlignment:MainAxisAlignment.center,children:[IconButton(onPressed:busy||page<=1?null:()=>setState((){page--;selected.clear();}),icon:const Icon(Icons.chevron_left)),Text('Page $page / ${total<1?1:total}'),IconButton(onPressed:busy||page>=total?null:()=>setState((){page++;selected.clear();}),icon:const Icon(Icons.chevron_right))]),
        ]);
      })),
    ]));
  }
}
