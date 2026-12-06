import 'package:flutter_test/flutter_test.dart';
import 'package:notiq_mobile/features/inbox/inbox_media.dart';
import 'package:notiq_mobile/features/inbox/inbox_inline_player.dart';
import 'package:notiq_mobile/features/inbox/inbox_media_view.dart';
import 'package:notiq_mobile/features/inbox/inbox_models.dart';
import 'package:notiq_mobile/features/inbox/widgets/inbox_media_gallery.dart';

void main() {
  test('stream verifies length without assembling full file', () async {
    final source = Stream<List<int>>.fromIterable([[1,2], [3]]);
    expect(await InboxMediaRules.checkedStream(source, 3).toList(), [[1,2],[3]]);
    await expectLater(InboxMediaRules.checkedStream(Stream.value([1,2]), 1).toList(),
      throwsFormatException);
    await expectLater(InboxMediaRules.checkedStream(Stream.value([1]), 2).toList(),
      throwsFormatException);
  });
  test('progress clamps and filename validation rejects paths', () {
    expect(InboxMediaRules.uploadFraction(1, 2), .5);
    expect(InboxMediaRules.uploadFraction(3, 2), 1);
    expect(InboxMediaRules.uploadFraction(0, 0), isNull);
    expect(InboxMediaRules.validateFile('../test.pdf', 5), isNotNull);
    expect(InboxMediaRules.validateFile('test.pdf', 5), isNull);
  });
  test('single playback ownership and release', () {
    final a = Object(), b = Object();
    var releases = 0;
    InboxPlaybackCoordinator.claim(a, () => releases++);
    InboxPlaybackCoordinator.claim(b, () => releases++);
    expect(releases, 1);
    expect(InboxPlaybackCoordinator.owns(a), isFalse);
    expect(InboxPlaybackCoordinator.owns(b), isTrue);
    InboxPlaybackCoordinator.stop();
    expect(releases, 2);
    expect(InboxPlaybackCoordinator.owns(b), isFalse);
  });
  test('gallery filters loaded media by MIME and retains unavailable entries', () {
    final image = InboxMessage.fromJson({'id':1, 'hasAttachment':true, 'attachmentMimeType':'image/jpeg'});
    final audio = InboxMessage.fromJson({'id':2, 'hasAttachment':true, 'attachmentMimeType':'audio/ogg'});
    final text = InboxMessage.fromJson({'id':3});
    expect(filterGallery([image,audio,text], null).length, 2);
    expect(filterGallery([image,audio,text], InboxMediaKind.audio).single.id, 2);
  });
}
