import 'campaign_repository.dart';

/// Selection is scoped to one campaign and one active audience filter.
class CampaignAudienceSelection {
  final _items = <String, Map<String, dynamic>>{};

  static String? keyOf(Map<String, dynamic> item, {required bool replied}) {
    final id = number(item[replied ? 'conversationId' : 'campaignRecipientId']);
    if (id <= 0) return null;
    return replied ? 'conversation:$id' : 'recipient:$id';
  }

  int get count => _items.length;
  bool get isEmpty => _items.isEmpty;

  List<Map<String, dynamic>> get items => List.unmodifiable(_items.values);

  Set<int> get contactIds => {
    for (final item in _items.values)
      if (number(item['contactId']) > 0) number(item['contactId']),
  };

  Set<int> get unlinkedRecipientIds => {
    for (final item in _items.values)
      if (number(item['contactId']) <= 0 && number(item['campaignRecipientId']) > 0)
        number(item['campaignRecipientId']),
  };

  int get totalTargetCount => contactIds.length + unlinkedRecipientIds.length;

  Set<int> get conversationIds => {
    for (final entry in _items.entries)
      if (entry.key.startsWith('conversation:') &&
          number(entry.value['conversationId']) > 0)
        number(entry.value['conversationId']),
  };

  bool contains(Map<String, dynamic> item, {required bool replied}) =>
      _items.containsKey(keyOf(item, replied: replied));

  bool allOnPage(List<Map<String, dynamic>> page, {required bool replied}) {
    final keys = page.map((item) => keyOf(item, replied: replied))
        .whereType<String>().toSet();
    return keys.isNotEmpty && keys.every(_items.containsKey);
  }

  void toggle(Map<String, dynamic> item, {required bool replied}) {
    final key = keyOf(item, replied: replied);
    if (key == null) return;
    if (_items.containsKey(key)) {
      _items.remove(key);
    } else {
      _items[key] = Map<String, dynamic>.unmodifiable(item);
    }
  }

  void togglePage(List<Map<String, dynamic>> page, {required bool replied}) {
    final remove = allOnPage(page, replied: replied);
    for (final item in page) {
      final key = keyOf(item, replied: replied);
      if (key == null) continue;
      if (remove) {
        _items.remove(key);
      } else {
        _items[key] = Map<String, dynamic>.unmodifiable(item);
      }
    }
  }

  void removeConversations(Set<int> ids) {
    for (final id in ids) {
      _items.remove('conversation:$id');
    }
  }

  void clear() => _items.clear();
}
