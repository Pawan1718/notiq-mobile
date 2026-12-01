import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'auth_models.dart';

/// Serialize reads/writes so expiry and an old HTTP response cannot erase a new login.
class SecureSessionStore {
  SecureSessionStore(this._storage);
  final FlutterSecureStorage _storage;
  static const _key = 'notiq.tenant.session.v2';
  static const _legacyKeys = ['notiq.access_token','notiq.expires_at_utc','notiq.tenant_id'];
  Future<void> _tail = Future.value();
  bool _blocked = false;

  Future<T> _serial<T>(Future<T> Function() fn) {
    final result = _tail.then((_) => fn());
    _tail = result.then<void>((_) {}, onError: (Object e, StackTrace s) {});
    return result;
  }

  Future<void> save({required String token, required DateTime expiresAt,
      required int tenantId, String name = '', String email = '', int? userId, Object? role}) =>
    _serial(() async {
      final session = LoginSession.fromJson({'accessToken':token,'expiresAtUtc':expiresAt.toUtc().toIso8601String(),
        'tenantId':tenantId,'name':name,'email':email,'userId':userId,'role':role});
      _blocked = true;
      await _deleteLegacy();
      await _storage.write(key:_key,value:jsonEncode(session.toJson()));
      _blocked = false;
    });

  Future<void> _deleteLegacy() async {
    for (final key in _legacyKeys) { await _storage.delete(key:key); }
  }

  Future<LoginSession?> _read({bool allowExpired = false}) async {
    if (_blocked) return null;
    final raw = await _storage.read(key:_key);
    if (raw == null) return null;
    final data = jsonDecode(raw);
    if (data is! Map<String,dynamic>) throw const FormatException('Invalid session');
    final expires = DateTime.tryParse('${data['expiresAtUtc'] ?? ''}');
    if (allowExpired && expires != null && !expires.isAfter(DateTime.now().toUtc())) {
      return null;
    }
    return LoginSession.fromJson(data);
  }

  Future<LoginSession?> readSession() => _serial(() async {
    try { return await _read(); } catch (_) { return null; }
  });

  Future<String?> readValidToken() async => (await readSession())?.accessToken;

  Future<bool> clearIfToken(String token) => _serial(() async {
    if (_blocked) return false;
    try {
      final raw = await _storage.read(key:_key);
      if (raw == null) return false;
      final data = jsonDecode(raw);
      if (data is! Map || data['accessToken'] != token) return false;
      await _clear();
      return true;
    } catch (_) { _blocked = true; return true; }
  });

  Future<void> _clear() async {
    _blocked = true;
    await _storage.delete(key:_key);
    await _deleteLegacy();
  }

  Future<void> clear() => _serial(_clear);
}
