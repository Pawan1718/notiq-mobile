/// Campaign-only audience parsing. Does not create or update saved contacts.
class CampaignAudienceImport {
  const CampaignAudienceImport(this.recipients, this.invalid, this.duplicates, this.overflow);
  final List<Map<String, dynamic>> recipients;
  final int invalid;
  final int duplicates;
  final int overflow;
}

List<List<String>> _csvRows(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  var cell = StringBuffer();
  var quoted = false;
  for (var i = 0; i < text.length; i++) {
    final char = text[i];
    if (char == '"') {
      if (quoted && i + 1 < text.length && text[i + 1] == '"') {
        cell.write('"');
        i++;
      } else {
        quoted = !quoted;
      }
    } else if (!quoted && char == ',') {
      row.add(cell.toString().trim());
      cell = StringBuffer();
    } else if (!quoted && (char == '\r' || char == '\n')) {
      if (char == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      row.add(cell.toString().trim());
      if (row.any((value) => value.isNotEmpty)) rows.add(row);
      row = <String>[];
      cell = StringBuffer();
    } else {
      cell.write(char);
    }
  }
  if (quoted) throw const FormatException('CSV contains an unclosed quoted value.');
  row.add(cell.toString().trim());
  if (row.any((value) => value.isNotEmpty)) rows.add(row);
  return rows;
}

String _header(String value) => value.toLowerCase().replaceAll(RegExp(r'[\s_-]'), '');

CampaignAudienceImport parseCampaignAudience(String input, {required bool csv, int channel = 4}) {
  final rows = _csvRows(input.replaceFirst('\uFEFF', ''));
  var addressIndex = csv ? 0 : 1;
  var nameIndex = csv ? 1 : 0;
  if (csv && rows.isNotEmpty) {
    final headers = rows.first.map(_header).toList();
    const addresses = {'whatsapp', 'whatsappnumber', 'phone', 'phonenumber', 'mobile', 'mobilenumber', 'number', 'recipientaddress'};
    const names = {'name', 'fullname', 'contactname', 'recipientname'};
    final address = headers.indexWhere(addresses.contains);
    final name = headers.indexWhere(names.contains);
    if (address >= 0 || name >= 0) {
      if (address < 0) throw const FormatException('CSV must contain a WhatsApp, phone or mobile column.');
      addressIndex = address;
      nameIndex = name;
      rows.removeAt(0);
    }
  }
  final recipients = <Map<String, dynamic>>[];
  final seen = <String>{};
  var invalid = 0;
  var duplicates = 0;
  for (final row in rows.take(10000)) {
    final index = !csv && row.length == 1 ? 0 : addressIndex;
    final raw = index < row.length ? row[index] : '';
    final address = channel == 4 ? raw.replaceAll(RegExp(r'[\s().-]'), '') : raw.trim();
    if (address.isEmpty || (channel == 4 && !RegExp(r'^\+[1-9]\d{7,14}$').hasMatch(address))) {
      invalid++;
      continue;
    }
    if (!seen.add(address.toLowerCase())) {
      duplicates++;
      continue;
    }
    final name = nameIndex >= 0 && nameIndex < row.length && nameIndex != index ? row[nameIndex] : '';
    recipients.add({
      'recipientName': name, 'recipientAddress': address, 'name': name,
      'mobileNumber': channel == 4 ? address : '', 'whatsAppNumber': channel == 4 ? address : '',
      'email': channel == 2 ? address : '', 'tags': '', 'tokens': <String, String>{},
      'isChannelAllowed': true,
    });
  }
  return CampaignAudienceImport(recipients, invalid, duplicates, rows.length > 10000 ? rows.length - 10000 : 0);
}
