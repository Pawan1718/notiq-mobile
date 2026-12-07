import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

final chatSoundsProvider = AsyncNotifierProvider<ChatSoundsPreference, bool>(
  ChatSoundsPreference.new,
);

class ChatSoundsPreference extends AsyncNotifier<bool> {
  static const _key = 'notiq.mobile.chatSounds';
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  @override
  Future<bool> build() async => await _storage.read(key: _key) != 'false';

  Future<void> setEnabled(bool enabled) async {
    await _storage.write(key: _key, value: enabled.toString());
    state = AsyncData(enabled);
  }
}

enum ChatSound { incoming, sent }

Future<void> playChatSound(ChatSound sound) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  try {
    await const MethodChannel('notiq/chat_sounds').invokeMethod<void>(sound.name);
  } on PlatformException {
    // Sound feedback is optional. Keep the chat action successful.
  } on MissingPluginException {
    // The Android sound bridge is unavailable in widget tests.
  }
}
