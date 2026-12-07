/// Media header formats supported by the current Notiq campaign uploader.
class CampaignAttachmentRules {
  const CampaignAttachmentRules(this.format, this.extensions, this.maxMb);
  final String format;
  final List<String> extensions;
  final int maxMb;
  int get maxBytes => maxMb * 1024 * 1024;

  static CampaignAttachmentRules? forHeader(String format) => switch (format.toUpperCase()) {
    'IMAGE' => const CampaignAttachmentRules('IMAGE', ['jpg','jpeg','png'], 5),
    'VIDEO' => const CampaignAttachmentRules('VIDEO', ['mp4'], 16),
    'DOCUMENT' => const CampaignAttachmentRules('DOCUMENT', ['pdf','docx'], 24),
    _ => null,
  };

  static String extension(String name) => name.contains('.') ? name.split('.').last.toLowerCase() : '';
  static String mimeFor(String name) => switch (extension(name)) {
    'jpg' || 'jpeg' => 'image/jpeg',
    'png' => 'image/png',
    'mp4' => 'video/mp4',
    'pdf' => 'application/pdf',
    'docx' => 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    _ => '',
  };

  void validateFile(String name, int size) {
    if (!extensions.contains(extension(name))) {
      throw FormatException('Choose a compatible file: ' + extensions.join(', ') + '.');
    }
    if (size <= 0 || size > maxBytes) {
      throw FormatException('File must be between 1 byte and $maxMb MB.');
    }
  }

  void validateUpload(Map<String,dynamic> result, String name, int size, Uri base) {
    final returnedName = (result['attachmentName'] ?? '').toString().trim();
    final mime = (result['attachmentMimeType'] ?? '').toString().trim().toLowerCase();
    final returnedSize = int.tryParse((result['attachmentSize'] ?? '').toString());
    final url = (result['attachmentUrl'] ?? '').toString().trim();
    if (returnedName.isEmpty || !extensions.contains(extension(returnedName)) ||
        mime != mimeFor(name) || mime != mimeFor(returnedName) ||
        returnedSize != size || url.isEmpty) {
      throw const FormatException('Upload response does not match the selected media.');
    }
    final uri = base.resolve(url);
    if (!['http','https'].contains(uri.scheme) || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
      throw const FormatException('Invalid attachment URL returned by the server.');
    }
  }
}
