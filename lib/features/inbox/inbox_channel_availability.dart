import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/api/api_client.dart';
import '../../core/auth/auth_controller.dart';
import 'inbox_models.dart';

class InboxChannelAvailability {
  const InboxChannelAvailability(this.channels, {this.incomplete = false});
  final List<int> channels;
  final bool incomplete;
}

bool isInboxOwner(Object? role) =>
    const ['1', 'owner'].contains(role.toString().toLowerCase());
bool canInspectWebsiteWidgets(Object? role) =>
    isInboxOwner(role) || const ['2', 'admin'].contains(role.toString().toLowerCase());

bool hasConnectedWhatsApp(List<Map<String, dynamic>> providers) =>
    providers.any((p) => InboxChannel.parse(p['channel']) == InboxChannel.whatsapp &&
        p['isEnabled'] == true && p['isConfigured'] == true);

/// Session-scoped; independent of realtime unread refresh. Explicit refresh
/// rechecks connections. Never infer a connection from old messages or counts.
final inboxChannelAvailabilityProvider =
    FutureProvider.autoDispose<InboxChannelAvailability>((ref) async {
  final api = ref.watch(apiClientProvider);
  final account = await ref.watch(accountProfileProvider.future);
  if (account == null) return const InboxChannelAvailability([]);
  return InboxChannelDiscovery(api).load(account.role);
});

class InboxChannelDiscovery {
  InboxChannelDiscovery(this.api);
  final ApiClient api;

  Future<List<Map<String, dynamic>>> _list(String path) async {
    final response = await api.get<List<Map<String, dynamic>>>(path, (raw) {
      if (raw is! List) throw const FormatException('Invalid list');
      return raw.map((item) => Map<String, dynamic>.from(item as Map)).toList();
    });
    return response.data ?? (throw const FormatException('Missing list'));
  }

  Future<List<Map<String, dynamic>>> _pages(String path, int size) async {
    final items = <Map<String, dynamic>>[];
    for (var page = 1; page <= 1000; page++) {
      final response = await api.get<Map<String, dynamic>>(
        '$path?pageNumber=$page&pageSize=$size',
        (raw) => Map<String, dynamic>.from(raw as Map),
      );
      final data = response.data;
      if (data == null || data['items'] is! List || data['totalCount'] is! num) {
        throw const FormatException('Invalid connection page');
      }
      final rows = (data['items'] as List).map((item) =>
          Map<String, dynamic>.from(item as Map)).toList();
      items.addAll(rows);
      if (items.length >= (data['totalCount'] as num)) return items;
      if (rows.isEmpty) throw const FormatException('Incomplete connection page');
    }
    throw const FormatException('Connection pagination limit');
  }

  Future<bool> _subscribed(List<Map<String, dynamic>> accounts,
      String Function(int) subscriptionPath) async {
    var incomplete = false;
    for (final item in accounts) {
      if (item['status']?.toString().toLowerCase() != 'active') continue;
      final id = int.tryParse('${item['connectionId']}');
      if (id == null || id <= 0) { incomplete = true; continue; }
      try {
        final result = await api.get<bool>(subscriptionPath(id), (raw) => raw == true);
        if (result.data == true) return true;
      } catch (_) { incomplete = true; }
    }
    if (incomplete) throw const FormatException('Subscription not verified');
    return false;
  }

  Future<InboxChannelAvailability> load(Object? role) async {
    final connected = <int>{};
    var incomplete = false;
    Future<void> check(int channel, Future<bool> Function() action) async {
      try {
        if (await action()) connected.add(channel);
      } catch (_) { incomplete = true; }
    }
    Future<bool> instagram(String path) async =>
        _subscribed(await _pages(path, 10),
          (id) => '/api/integrations/instagram/dm/accounts/$id/subscription');

    await Future.wait([
      check(InboxChannel.whatsapp, () async => hasConnectedWhatsApp(
        await _list('/api/communication/provider-settings'))),
      if (canInspectWebsiteWidgets(role))
        check(InboxChannel.website, () async =>
          (await _pages('/api/communication/website-chat/widgets', 20))
              .any((widget) => widget['isEnabled'] == true)),
      if (isInboxOwner(role)) ...[
        check(InboxChannel.instagram, () => instagram('/api/integrations/instagram/oauth/accounts')),
        check(InboxChannel.instagram, () => instagram('/api/integrations/instagram/unified/accounts')),
        check(InboxChannel.messenger, () async => _subscribed(
          await _pages('/api/integrations/facebook/oauth/pages', 10),
          (id) => '/api/integrations/facebook/oauth/pages/$id/subscriptions/messenger')),
      ],
    ]);
    return InboxChannelAvailability([
      for (final channel in [InboxChannel.whatsapp, InboxChannel.instagram,
        InboxChannel.messenger, InboxChannel.website])
        if (connected.contains(channel)) channel,
    ], incomplete: incomplete);
  }
}
