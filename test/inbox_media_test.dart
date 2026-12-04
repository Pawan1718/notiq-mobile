import 'package:flutter_test/flutter_test.dart';
import 'package:notiq_mobile/features/inbox/inbox_media.dart';
import 'package:notiq_mobile/features/inbox/inbox_models.dart';

void main() {
  test('upload restrictions reflect WhatsApp and multipart limits', () {
    expect(InboxMediaRules.validateFile('photo.JPG', 5 * InboxMediaRules.mb), isNull);
    expect(InboxMediaRules.validateFile('photo.jpg', 5 * InboxMediaRules.mb + 1), isNotNull);
    expect(InboxMediaRules.validateFile('video.mp4', 16 * InboxMediaRules.mb), isNull);
    expect(InboxMediaRules.validateFile('voice.ogg', 0), isNotNull);
    expect(InboxMediaRules.validateFile('file.pdf', 25 * InboxMediaRules.mb), isNotNull);
    expect(InboxMediaRules.validateFile('file.exe', 10), isNotNull);
    expect(InboxMediaRules.validateBody('caption', 'audio/ogg'), isNotNull);
    expect(InboxMediaRules.validateBody('', 'audio/ogg'), isNull);
  });
  test('attachment URLs reject unsafe schemes and userinfo', () {
    expect(InboxMediaRules.safeUri('https://example.com/file.png'), isNotNull);
    for (final url in ['http://example.com/a', 'file:///tmp/a', 'javascript:alert(1)', 'https://user@example.com/a']) {
      expect(InboxMediaRules.safeUri(url), isNull);
    }
  });
  test('message model retains attachment metadata', () {
    final message = InboxMessage.fromJson({'id': 1, 'hasAttachment': true,
      'attachmentName': 'voice.ogg', 'attachmentUrl': 'https://example.com/voice.ogg',
      'attachmentMimeType': 'audio/ogg'});
    expect(message.hasAttachment, isTrue);
    expect(message.attachmentMimeType, 'audio/ogg');
  });
}
