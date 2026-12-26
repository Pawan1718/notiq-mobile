import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../api/api_client.dart';
import '../api/api_response.dart';
import 'auth_models.dart';
import 'secure_session_store.dart';
import '../notifications/push_service.dart';

enum SessionEndReason { expired, unauthorized, invalid, signedOut }
final sessionEndReasonProvider = StateProvider<SessionEndReason?>((ref) => null);
final sessionEpochProvider = StateProvider<int>((ref) => 0);
final savedAccountsRevisionProvider = StateProvider<int>((ref) => 0);
final sessionStoreProvider = Provider<SecureSessionStore>(
  (ref) => SecureSessionStore(const FlutterSecureStorage(
      aOptions: AndroidOptions(encryptedSharedPreferences: true))),
);
final apiClientProvider = Provider<ApiClient>((ref) {
  final epoch = ref.watch(sessionEpochProvider);
  final client = ApiClient(ref.read(sessionStoreProvider));
  var active = true;
  client.onRefresh = () => ref.read(authProvider.notifier).refreshSession();
  client.onUnauthorized = () {
    if (active && ref.read(sessionEpochProvider) == epoch) {
      unawaited(ref.read(authProvider.notifier).sessionExpired(SessionEndReason.unauthorized));
    }
  };
  ref.onDispose(() { active = false; client.close(); });
  return client;
});
final authProvider = AsyncNotifierProvider<AuthController,bool>(AuthController.new);
final savedAccountsProvider = FutureProvider<List<Map<String, dynamic>>>((ref) {
  ref.watch(savedAccountsRevisionProvider);
  ref.watch(sessionEpochProvider);
  return ref.read(sessionStoreProvider).readSavedAccounts();
});
final savedAccountProvider = FutureProvider<Map<String, dynamic>?>((ref) {
  ref.watch(sessionEpochProvider);
  return ref.read(sessionStoreProvider).readSavedAccount();
});
final accountProfileProvider = FutureProvider.autoDispose<LoginSession?>((ref) {
  ref.watch(sessionEpochProvider);
  return ref.read(sessionStoreProvider).readSession();
});

class AuthController extends AsyncNotifier<bool> {
  Timer? _expiry;
  bool _busy = false;
  int _generation = 0;
  Future<bool>? _refreshing;
  bool _refreshDenied = false;

  @override
  Future<bool> build() async {
    ref.onDispose(() { _expiry?.cancel(); _generation++; });
    final session = await ref.read(sessionStoreProvider).readSession();
    if (session == null) {
      final refreshed = await refreshSession();
      if (refreshed) {
        final restored = await ref.read(sessionStoreProvider).readSession();
        if (restored != null) _arm(restored);
        return true;
      }
      if (_refreshDenied) {
        try { await ref.read(sessionStoreProvider).clear(); } catch (_) {}
        return false;
      }
      // An expired access token must not unlock workspace data while offline.
      // Keep the refresh credential so recovery can resume when online.
      try {
        if (await ref.read(sessionStoreProvider).readRefreshToken() == null) {
          await ref.read(sessionStoreProvider).clear();
        }
      } catch (_) {}
      return false;
    }
    _arm(session);
    return true;
  }

  void _arm(LoginSession session) {
    _expiry?.cancel();
    final remaining = session.expiresAtUtc.difference(DateTime.now().toUtc());
    _expiry = Timer(remaining.isNegative ? Duration.zero : remaining, () {
      unawaited(checkSession());
    });
  }

  Future<void> recoverSession() async {
    if (_busy) return;
    if (state.valueOrNull == true) {
      await checkSession();
      return;
    }
    if (await refreshSession()) {
      ref.read(sessionEndReasonProvider.notifier).state = null;
      ref.read(sessionEpochProvider.notifier).state++;
      state = const AsyncData(true);
    }
  }

  Future<void> checkSession() async {
    if (_busy || state.valueOrNull != true) return;
    final generation = _generation;
    final session = await ref.read(sessionStoreProvider).readSession();
    if (generation != _generation || _busy || state.valueOrNull != true) return;
    if (session == null) {
      final refreshed = await refreshSession();
      if (!refreshed && !_refreshDenied) {
        final refreshToken = await ref.read(sessionStoreProvider).readRefreshToken();
        if (refreshToken == null) {
          await sessionExpired(SessionEndReason.expired);
        } else {
          // No expired token can authorize requests. Keep the refresh token
          // for recovery when the device returns online.
          state = const AsyncData(false);
        }
      }
    } else { _arm(session); }
  }

  Future<void> login(String email,String password) async {
    if (_busy || state.valueOrNull == true) return;
    _busy = true;
    final generation = ++_generation;
    state = const AsyncLoading();
    try {
      final response = await ref.read(apiClientProvider).post<LoginSession>(
        '/api/auth/mobile/login',{'email':email.trim(),'password':password},LoginSession.fromJson,anonymous:true);
      final session = response.data;
      if (session == null) throw const ApiFailure('No session returned.');
      if (generation != _generation) return;
      await ref.read(sessionStoreProvider).save(token:session.accessToken,expiresAt:session.expiresAtUtc,
        tenantId:session.tenantId,name:session.name,email:session.email,userId:session.userId,role:session.role,
        refreshToken: session.refreshToken);
      if (generation != _generation) return;
      ref.read(sessionEndReasonProvider.notifier).state = null;
      _refreshDenied = false;
      _arm(session);
      ref.read(sessionEpochProvider.notifier).state++;
      state = const AsyncData(true);
    } catch (e,s) {
      if (generation == _generation) state = AsyncError(e,s);
    } finally { if (generation == _generation) _busy = false; }
  }

  Future<bool> refreshSession() {
    final existing = _refreshing;
    if (existing != null) return existing;
    final future = _doRefresh();
    _refreshing = future;
    return future.whenComplete(() { _refreshing = null; });
  }

  Future<bool> _doRefresh() async {
    final store = ref.read(sessionStoreProvider);
    String? token;
    try { token = await store.readRefreshToken(); }
    catch (_) { return false; }
    if (token == null || token.isEmpty) return false;
    final generation = _generation;
    try {
      final response = await ref.read(apiClientProvider).post<LoginSession>(
        '/api/auth/mobile/refresh', {'refreshToken': token},
        LoginSession.fromJson, anonymous: true,
      );
      final session = response.data;
      if (session == null || session.refreshToken == null ||
          session.refreshToken!.isEmpty || generation != _generation) return false;
      // Refreshed access and refresh credentials must change together.
      await store.save(
        token: session.accessToken, expiresAt: session.expiresAtUtc,
        tenantId: session.tenantId, name: session.name,
        email: session.email, userId: session.userId,
        role: session.role, refreshToken: session.refreshToken,
      );
      _refreshDenied = false;
      _arm(session);
      return true;
    } on ApiFailure catch (error) {
      if (error.statusCode == 401 && generation == _generation) {
        _refreshDenied = true;
        if (state.valueOrNull == true) {
          await sessionExpired(SessionEndReason.unauthorized);
        }
      }
      return false;
    } catch (_) { return false; }
  }

  Future<void> sessionExpired(SessionEndReason reason) async {
    if (_busy || state.valueOrNull != true) return;
    _busy = true;
    _generation++;
    _expiry?.cancel();
    ref.read(sessionEndReasonProvider.notifier).state = reason;
    // Immediately remove authenticated UI and close the old HTTP client.
    state = const AsyncLoading<bool>();
    ref.read(sessionEpochProvider.notifier).state++;
    try { await ref.read(sessionStoreProvider).clear(); }
    catch (_) { ref.read(sessionEndReasonProvider.notifier).state = SessionEndReason.invalid; }
    finally { _busy = false; state = const AsyncData(false); }
  }
  Future<void> logout() async {
    try { await ref.read(pushServiceProvider).unregister(); } catch (_) {}
    // Revoke server-side first when reachable; local sign-out always wins.
    String? token;
    try { token = await ref.read(sessionStoreProvider).readRefreshToken(); }
    catch (_) {}
    if (token != null && token.isNotEmpty) {
      try {
        await ref.read(apiClientProvider).post<Object?>(
          '/api/auth/mobile/revoke', {'refreshToken': token},
          (value) => value, anonymous: true,
        ).timeout(const Duration(seconds: 2));
      } catch (_) {}
    }
    await sessionExpired(SessionEndReason.signedOut);
  }

  Future<void> forgetSavedAccount(String email) async {
    await ref.read(sessionStoreProvider).forgetAccount(email);
    ref.read(savedAccountsRevisionProvider.notifier).state++;
  }
}
