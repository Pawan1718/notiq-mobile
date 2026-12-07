import 'dart:convert';

/// Existing bulk recipient token contract; no changes to saved contacts or templates.
final _namedVariable = RegExp(r'\{\{\s*([A-Za-z][A-Za-z0-9_.-]{0,99})\s*\}\}');

Set<String> campaignNamedVariables(String text) =>
    _namedVariable.allMatches(text).map((match) => match.group(1)!).toSet();

class CampaignParameterValue {
  const CampaignParameterValue({required this.source, required this.fallback});
  final String source;
  final String fallback;

  static const sources = <String, String>{
    'name': 'Contact name',
    'firstName': 'First name',
    'mobileNumber': 'Mobile number',
    'whatsAppNumber': 'WhatsApp number',
    'email': 'Email',
    'static': 'Custom value',
  };

  String resolve(Map<String, dynamic> recipient) {
    String read(String key) => (recipient[key] ?? '').toString().trim();
    final name = read('name');
    final value = switch (source) {
      'name' => name,
      'firstName' => name.isEmpty ? '' : name.split(RegExp(r'\s+')).first,
      'mobileNumber' => read('mobileNumber'),
      'whatsAppNumber' => read('whatsAppNumber'),
      'email' => read('email'),
      _ => '',
    };
    return value.isEmpty ? fallback.trim() : value;
  }
}

/// Only approved named parameters can be overridden, only for explicit recipients.
Map<String, String> campaignParameterTokens(
    Map<String, dynamic> recipient, Map<String, CampaignParameterValue> bindings,
    Set<String> allowed) {
  final existing = recipient['tokens'];
  final result = <String, String>{
    if (existing is Map)
      for (final entry in existing.entries) entry.key.toString(): entry.value.toString(),
  };
  for (final entry in bindings.entries) {
    if (!allowed.contains(entry.key)) continue;
    final value = entry.value.resolve(recipient);
    if (value.isEmpty) continue;
    // Use the same limits as the existing recipient token API.
    if (value.length > 10000) throw const FormatException('Parameter value is too long.');
    result[entry.key] = value;
  }
  if (result.length > 100) throw const FormatException('Too many personalization fields.');
  return result;
}


/// Match provider button position to the semantic URL binding used by Notiq.
/// Do not invent parameters for fixed buttons or unbound Meta placeholders.
Map<int, String> campaignDynamicUrlBindings(Map<String, dynamic>? template) {
  List<Map<String, dynamic>> buttons(Object? raw) {
    try {
      final decoded = raw is String ? jsonDecode(raw) : raw;
      if (decoded is! List) return [];
      for (final component in decoded.whereType<Map>()) {
        if (component['type'].toString().toUpperCase() != 'BUTTONS') continue;
        final items = component['buttons'];
        if (items is List) {
          // Preserve original indexes, even if a component is malformed.
          return items.map((item) => item is Map
            ? Map<String, dynamic>.from(item) : <String, dynamic>{}).toList();
        }
      }
    } catch (_) { /* Invalid metadata is not editable. */ }
    return [];
  }

  final remote = buttons(template?['componentsJson']);
  final semantic = buttons(template?['notiqComponentsJson']);
  final result = <int, String>{};
  final placeholder = RegExp(r'\{\{\s*[A-Za-z0-9_.-]+\s*\}\}$');
  final named = RegExp(r'\{\{\s*([A-Za-z][A-Za-z0-9_.-]{0,99})\s*\}\}$');
  for (var i = 0; i < remote.length && i < semantic.length; i++) {
    final provider = remote[i], local = semantic[i];
    if (provider['type'].toString().toUpperCase() != 'URL' ||
        local['type'].toString().toUpperCase() != 'URL' ||
        provider['text'] != local['text']) continue;
    final original = (provider['url'] ?? '').toString().trim();
    final bound = (local['url'] ?? '').toString().trim();
    final providerMatch = placeholder.firstMatch(original);
    final localMatch = named.firstMatch(bound);
    if (providerMatch == null || localMatch == null) continue;
    final prefix = original.substring(0, providerMatch.start);
    if (prefix != bound.substring(0, localMatch.start) ||
        prefix.contains('{') || prefix.contains('}')) continue;
    final uri = Uri.tryParse(prefix);
    if (uri == null || !['https', 'http'].contains(uri.scheme) ||
        uri.host.isEmpty || uri.userInfo.isNotEmpty) continue;
    result[i] = localMatch.group(1)!;
  }
  return result;
}
