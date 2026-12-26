import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../auth/auth_controller.dart';
import '../router/app_router.dart';

final pushServiceProvider = Provider<PushService>((ref) {
  final service = PushService(ref);
  ref.onDispose(service.dispose);
  return service;
});

/// Firebase tokens are scoped to the authenticated installation, never to a
/// supplied tenant/user ID. Only the backend determines ownership.
class PushService {
  PushService(this.ref);
  final Ref ref;
  final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );
  static const _deviceKey = 'notiq.fcm.installation.v1';
  StreamSubscription<String>? _tokenSubscription;
  StreamSubscription<RemoteMessage>? _tapSubscription;
  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  String? _registeredToken;
  bool _started = false;

  Future<String> _installationId() async {
    final existing = await _storage.read(key: _deviceKey);
    if (existing != null && existing.isNotEmpty) return existing;
    final random = Random.secure();
    final id = base64UrlEncode(List<int>.generate(24, (_) => random.nextInt(256)))
        .replaceAll('=', '');
    await _storage.write(key: _deviceKey, value: id);
    return id;
  }

  Future<void> start() async {
    if (_started) return;
    _started = true;
    _tokenSubscription = _messaging.onTokenRefresh.listen((_) {
      unawaited(register());
    });
    _tapSubscription = FirebaseMessaging.onMessageOpenedApp.listen(_open);
    // Foreground notifications are handled in-app. Android system tray
    // display in foreground needs a local-notification presenter (later phase).
    _foregroundSubscription = FirebaseMessaging.onMessage.listen((_) {});
    final initial = await _messaging.getInitialMessage();
    if (initial != null) _open(initial);
    if (ref.read(authProvider).valueOrNull == true) {
      await register();
    }
  }

  Future<void> register() async {
    if (ref.read(authProvider).valueOrNull != true) return;
    final permission = await _messaging.requestPermission();
    if (permission.authorizationStatus != AuthorizationStatus.authorized &&
        permission.authorizationStatus != AuthorizationStatus.provisional) return;
    final token = await _messaging.getToken();
    if (token == null || token.isEmpty) return;
    final deviceId = await _installationId();
    // Use the authenticated HTTP client. Device token endpoints return a
    // minimal {success:true} rather than the normal ApiResponse<T> wrapper.
    final result = await ref.read(apiClientProvider).dio.post<Object?>(
      '/api/mobile/device-tokens/register',
      data: {'deviceId': deviceId, 'fcmToken': token, 'platform': 'android'},
    );
    if (result.statusCode != 200 ||
        result.data is! Map ||
        (result.data as Map)['success'] != true) {
      throw StateError('Device push registration rejected.');
    }
    _registeredToken = token;
  }

  Future<void> unregister() async {
    // Must run BEFORE clearing or revoking the authenticated session.
    final id = await _storage.read(key: _deviceKey);
    if (id == null) return;
    try {
      await ref.read(apiClientProvider).dio.post<Object?>(
        '/api/mobile/device-tokens/unregister',
        data: {'deviceId': id},
      ).timeout(const Duration(seconds: 3));
    } catch (_) {
      // Sign-out must never be blocked by a notification endpoint.
    }
    _registeredToken = null;
  }

  void _open(RemoteMessage message) {
    final entity = message.data['entityName']?.toString().toLowerCase();
    if (entity == 'conversation') {
      ref.read(routerProvider).go('/inbox');
    } else if (entity == 'communicationcampaign') {
      ref.read(routerProvider).go('/campaigns');
    }
  }

  void dispose() {
    unawaited(_tokenSubscription?.cancel());
    unawaited(_tapSubscription?.cancel());
    unawaited(_foregroundSubscription?.cancel());
  }
}
