import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'auth_models.dart';

/// Serialize reads/writes so expiry and an old HTTP response cannot erase a new login.
class SecureSessionStore {
  SecureSessionStore(this._storage);
  final FlutterSecureStorage _storage;
  static const _key = 'notiq.tenant.session.v2';
  static const _refreshKey = 'notiq.tenant.refresh.v1';
  static const _accountKey = 'notiq.saved.account.v1';
  static const _accountsKey = 'notiq.saved.accounts.v1';
  static const _legacyKeys = ['notiq.access_token','notiq.expires_at_utc','notiq.tenant_id'];
  Future<void> _tail = Future.value();
  bool _blocked = false;

  Future<T> _serial<T>(Future<T> Function() fn) {
    final result = _tail.then((_) => fn());
    _tail = result.then<void>((_) {}, onError: (Object e, StackTrace s) {});
    return result;
  }

  Future<void> save({required String token, required DateTime expiresAt,
      required int tenantId, String name = '', String email = '', int? userId, Object? role,
      String? refreshToken}) =>
    _serial(() async {
      final session = LoginSession.fromJson({'accessToken':token,'expiresAtUtc':expiresAt.toUtc().toIso8601String(),
        'tenantId':tenantId,'name':name,'email':email,'userId':userId,'role':role});
      _blocked = true;
      try {
        // Refresh credentials must be written before publishing their access token.
        if (refreshToken != null && refreshToken.isNotEmpty) {
          await _storage.write(key:_refreshKey, value:refreshToken);
        } else {
          await _storage.delete(key:_refreshKey);
        }
        await _storage.write(key:_key,value:jsonEncode(session.toJson()));
      } finally {
        _blocked = false;
      }
      try {
        await _storage.write(key:_accountKey,value:jsonEncode({'email':session.email,'name':session.name,'tenantId':session.tenantId}));
        final accounts = await _readSavedAccounts();
        accounts.removeWhere((item) =>
            item['email']?.toString().toLowerCase() == session.email.toLowerCase());
        accounts.insert(0, {
          'email': session.email,
          'name': session.name,
          'tenantId': session.tenantId,
        });
        await _storage.write(
          key: _accountsKey, value: jsonEncode(accounts.take(10).toList()),
        );
        await _deleteLegacy();
      } catch (_) {
        // Remembered account is optional; do not invalidate a successful login.
      }
    });

  Future<void> _deleteLegacy() async {
    for (final key in _legacyKeys) { await _storage.delete(key:key); }
  }

  Future<LoginSession?> _read() async {
    if (_blocked) return null;
    final raw = await _storage.read(key:_key);
    if (raw == null) return null;
    final data = jsonDecode(raw);
    if (data is! Map<String,dynamic>) throw const FormatException('Invalid session');
    final expires = DateTime.tryParse('${data['expiresAtUtc'] ?? ''}');
    if (expires == null || !expires.isAfter(DateTime.now().toUtc())) {
      return null;
    }
    return LoginSession.fromJson(data);
  }

  Future<LoginSession?> readSession() => _serial(() async {
    // Storage failures are not proof that credentials expired. Callers must
    // distinguish them from an absent/expired or malformed session.
    try {
      return await _read();
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  });

  /// Account identity is separate from authentication credentials.
  Future<Map<String, dynamic>?> readSavedAccount() => _serial(() async {
    try {
      final raw = await _storage.read(key: _accountKey);
      if (raw == null) return null;
      final value = jsonDecode(raw);
      return value is Map<String, dynamic> ? value : null;
    } catch (_) { return null; }
  });

  Future<List<Map<String, dynamic>>> _readSavedAccounts() async {
    final raw = await _storage.read(key: _accountsKey);
    if (raw != null) {
      final value = jsonDecode(raw);
      if (value is List) {
        return value.whereType<Map<String, dynamic>>().toList();
      }
    }
    final legacy = await _storage.read(key: _accountKey);
    if (legacy == null) return [];
    final value = jsonDecode(legacy);
    return value is Map<String, dynamic> ? [value] : [];
  }

  Future<List<Map<String, dynamic>>> readSavedAccounts() => _serial(() async {
    try { return await _readSavedAccounts(); } catch (_) { return []; }
  });

  Future<void> forgetAccount(String email) => _serial(() async {
    final accounts = await _readSavedAccounts();
    accounts.removeWhere((item) =>
        item['email']?.toString().toLowerCase() == email.toLowerCase());
    await _storage.write(key: _accountsKey, value: jsonEncode(accounts));
    final raw = await _storage.read(key: _accountKey);
    if (raw != null) {
      final last = jsonDecode(raw);
      if (last is Map && last['email']?.toString().toLowerCase() == email.toLowerCase()) {
        await _storage.delete(key: _accountKey);
      }
    }
  });

  Future<void> removeSavedAccount() => _serial(() async {
    await _storage.delete(key: _accountKey);
    await _storage.delete(key: _accountsKey);
  });

  Future<String?> readRefreshToken() => _serial(() =>
      _storage.read(key: _refreshKey));

  Future<bool> clearIfRefreshToken(String refreshToken) => _serial(() async {
    final current = await _storage.read(key: _refreshKey);
    if (current == null || current != refreshToken) return false;
    await _clear();
    return true;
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
    } catch (_) { return false; }
  });

  Future<void> _clear() async {
    _blocked = true;
    try {
      await _storage.delete(key:_key);
      await _storage.delete(key:_refreshKey);
      await _deleteLegacy();
    } finally {
      _blocked = false;
    }
  }

  Future<void> clear() => _serial(_clear);
}
