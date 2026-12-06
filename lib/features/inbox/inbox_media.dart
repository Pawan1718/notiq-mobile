/// Existing Notiq WhatsApp upload contract. Leave room for multipart overhead
/// below the server's 25 MiB total request limit.
class InboxMediaRules {
  static const mb = 1024 * 1024;
  static const limits = <String, int>{
    'jpg': 5 * mb, 'jpeg': 5 * mb, 'png': 5 * mb,
    'mp4': 16 * mb, 'mp3': 16 * mb, 'ogg': 16 * mb,
    'pdf': 24 * mb, 'docx': 24 * mb,
  };

  static String? validateFile(String name, int bytes) {
    if (name.contains('/') || name.contains('\\') || name.runes.any((c) => c < 32 || c == 127)) {
      return 'Invalid attachment filename.';
    }
    final ext = name.split('.').last.toLowerCase();
    final limit = limits[ext];
    if (!name.contains('.') || limit == null) return 'Unsupported attachment type.';
    if (bytes <= 0) return 'The file is empty.';
    if (bytes > limit) return 'Maximum size for this file is ${limit ~/ mb} MB.';
    return null;
  }

  static String? validateBody(String body, String? mime) {
    if (mime == null) return body.length > 4096 ? 'Maximum 4096 characters.' : null;
    if (mime.startsWith('audio/') && body.trim().isNotEmpty) {
      return 'Audio must be sent without a caption. Send the text separately.';
    }
    return body.length > 1024 ? 'Maximum 1024 characters for a media caption.' : null;
  }

  static Stream<List<int>> checkedStream(Stream<List<int>> source, int expected) async* {
    var received = 0;
    await for (final chunk in source) {
      received += chunk.length;
      if (received > expected) throw const FormatException('File size changed');
      yield chunk;
    }
    if (received != expected) throw const FormatException('Incomplete file');
  }

  static double? uploadFraction(int sent, int total) =>
      total <= 0 ? null : (sent / total).clamp(0.0, 1.0).toDouble();

  static Uri? safeUri(String value) {
    if (value.contains(RegExp(r'\s'))) return null;
    final uri = Uri.tryParse(value);
    if (uri == null || uri.scheme.toLowerCase() != 'https' ||
        uri.host.isEmpty || uri.userInfo.isNotEmpty) {
      return null;
    }
    return uri;
  }
}

class InboxAttachment {
  const InboxAttachment({required this.name, required this.url,
    required this.mime, required this.size});
  final String name, url, mime;
  final int size;

  factory InboxAttachment.fromJson(Object? value) {
    if (value is! Map) throw const FormatException('Invalid attachment');
    final name = value['attachmentName'];
    final url = value['attachmentUrl'];
    final mime = value['attachmentMimeType'];
    final size = value['attachmentSize'];
    if (name is! String || url is! String || mime is! String || size is! num ||
        InboxMediaRules.safeUri(url) == null || mime.trim().isEmpty ||
        InboxMediaRules.validateFile(name, size.toInt()) != null) {
      throw const FormatException('Invalid uploaded attachment');
    }
    return InboxAttachment(name: name, url: url, mime: mime, size: size.toInt());
  }

  Map<String, dynamic> toJson() => {
    'hasAttachment': true, 'attachmentName': name, 'attachmentUrl': url,
    'attachmentMimeType': mime, 'attachmentSize': size,
  };
}
