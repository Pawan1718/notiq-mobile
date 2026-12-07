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
