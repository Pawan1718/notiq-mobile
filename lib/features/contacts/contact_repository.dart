import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/api/api_client.dart';
import 'contact_models.dart';

const contactsPath = '/api/communication/contacts';

final contactRepositoryProvider = Provider<ContactRepository>(
  (ref) => ContactRepository(ref.watch(apiClientProvider)),
);

class ContactRepository {
  const ContactRepository(this.api);
  final ApiClient api;
  Future<List<Map<String,dynamic>>> lookup(String type) async {
    final response = await api.get<List<Map<String,dynamic>>>(
      '$contactsPath/$type',
      (data) => (data as List<dynamic>).map((v) => Map<String,dynamic>.from(v as Map)).toList(),
    );
    return response.data ?? [];
  }

  Future<void> createLookup(String type, Map<String,dynamic> payload) async {
    await api.mutate<Object?>('$contactsPath/$type', 'POST', (v) => v, payload: payload);
  }

  Future<void> updateLookup(String type, int id, Map<String,dynamic> payload) async {
    await api.mutate<Object?>('$contactsPath/$type/$id', 'PUT', (v) => v, payload: payload);
  }
  Future<void> deleteLookup(String type, int id) async {
    final result = await api.mutate<bool>('$contactsPath/$type/$id', 'DELETE', (v) => v == true);
    if (result.data != true) throw StateError('Deletion not confirmed');
  }

  Future<Map<String,dynamic>> importContacts(Map<String,dynamic> payload,
      {required bool confirm}) async {
    final result = await api.mutate<Map<String,dynamic>>(
      '$contactsPath/import/mobile-${confirm ? 'confirm' : 'preview'}',
      'POST', (v) => Map<String,dynamic>.from(v as Map), payload: payload,
    );
    if (result.data == null) throw const FormatException('Import response missing');
    return result.data!;
  }

  Future<ContactPage> list({int page = 1, String search = '', int? groupId, int? tagId, bool includeInactive = false}) async {
    final query = Uri(queryParameters: {
      'pageNumber': '$page',
      'pageSize': '20', 'includeInactive': '$includeInactive', 'sortDescending': 'false',
      if (groupId != null) 'groupId': '$groupId',
      if (tagId != null) 'tagId': '$tagId',
      if (search.trim().isNotEmpty) 'search': search.trim(),
    }).query;
    final result = await api.get<ContactPage>(
        '$contactsPath?$query', ContactPage.fromJson);
    if (result.data == null) {
      throw const FormatException('Contact list missing');
    }
    return result.data!;
  }

  Future<ContactDetail> detail(int id) async {
    final result = await api.get<ContactDetail>(
        '$contactsPath/$id', ContactDetail.fromJson);
    if (result.data == null) throw const FormatException('Contact missing');
    return result.data!;
  }

  Future<void> setActive(int id, bool value) async {
    final result = await api.mutate<ContactItem>('$contactsPath/$id/active?isActive=$value','PATCH',ContactItem.fromJson);
    if (result.data == null) throw StateError('Contact status not confirmed');
  }
  Future<void> deleteContact(int id) async {
    final result = await api.mutate<bool>('$contactsPath/$id','DELETE',(v) => v == true);
    if (result.data != true) throw StateError('Deletion not confirmed');
  }
  Future<Map<String,dynamic>> consents({int page = 1, String search = '', int? channel, bool? allowed}) async {
    final query = Uri(queryParameters: {'pageNumber':'$page','pageSize':'20',if(search.trim().isNotEmpty)'search':search.trim(),if(channel!=null)'channel':'$channel',if(allowed!=null)'isAllowed':'$allowed'}).query;
    final result = await api.get<Map<String,dynamic>>('/api/communication/consents?$query',(v) => Map<String,dynamic>.from(v as Map));
    if (result.data == null) throw StateError('Consent list missing');
    return result.data!;
  }
  Future<void> updateConsent(Map<String,dynamic> payload) async {
    final result = await api.mutate<Object?>('/api/communication/consents','POST',(v) => v,payload:payload);
    if (result.data == null) throw StateError('Consent update not confirmed');
  }
  Future<void> bulkConsent(List<int> ids, bool allowed, String reason) async {
    final result = await api.mutate<int>('/api/communication/consents/bulk-update','POST',(v) => (v as num).toInt(),payload:{'consentIds':ids,'isAllowed':allowed,'reason':reason});
    if (result.data == null) throw StateError('Bulk consent not confirmed');
  }
  Future<void> addToGroup(int contactId, int groupId) async {
    final contact = await detail(contactId);
    if (contact.groupIds.contains(groupId)) return;
    await save({
      'name': contact.name,
      'firstName': contact.firstName,
      'middleName': contact.middleName,
      'lastName': contact.lastName,
      'suffix': contact.suffix,
      'notes': contact.notes,
      'tags': contact.tags,
      'mobileNumber': contact.mobile,
      'whatsAppNumber': contact.whatsapp,
      'email': contact.email,
      'isSmsAllowed': contact.smsAllowed,
      'isWhatsAppAllowed': contact.whatsappAllowed,
      'isEmailAllowed': contact.emailAllowed,
      'isActive': contact.active,
      'tagIds': contact.tagIds,
      'groupIds': [...contact.groupIds, groupId],
    }, id: contactId);
  }

  Future<void> save(Map<String, dynamic> payload, {int? id}) async {
    final result = await api.mutate<ContactItem>(
        id == null ? contactsPath : '$contactsPath/$id',
        id == null ? 'POST' : 'PUT',
        ContactItem.fromJson,
        payload: payload);
    if (result.data == null) throw StateError('Contact save not confirmed');
  }
}

final contactListProvider =
    FutureProvider.autoDispose.family<ContactPage, ({int page, String search})>(
  (ref, filter) => ref
      .watch(contactRepositoryProvider)
      .list(page: filter.page, search: filter.search),
);
final contactDetailProvider =
    FutureProvider.autoDispose.family<ContactDetail, int>(
  (ref, id) => ref.watch(contactRepositoryProvider).detail(id),
);

final contactGroupsProvider = FutureProvider.autoDispose<List<Map<String,dynamic>>>(
 (ref) => ref.watch(contactRepositoryProvider).lookup('groups'));
final contactTagsProvider = FutureProvider.autoDispose<List<Map<String,dynamic>>>(
 (ref) => ref.watch(contactRepositoryProvider).lookup('tags'));

typedef ContactFilters = ({int page, String search, int? groupId, int? tagId, bool includeInactive});
final filteredContactsProvider = FutureProvider.autoDispose.family<ContactPage, ContactFilters>(
  (ref, f) => ref.watch(contactRepositoryProvider).list(page: f.page, search: f.search,
    groupId: f.groupId, tagId: f.tagId, includeInactive: f.includeInactive),
);
