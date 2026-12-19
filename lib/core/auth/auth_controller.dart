import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../api/api_client.dart';
import '../api/api_response.dart';
import 'auth_models.dart';
import 'secure_session_store.dart';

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

  @override
  Future<bool> build() async {
    ref.onDispose(() { _expiry?.cancel(); _generation++; });
    final session = await ref.read(sessionStoreProvider).readSession();
    if (session == null) {
      // Clear invalid credentials only; retain the remembered account identity.
      try { await ref.read(sessionStoreProvider).clear(); } catch (_) {}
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

  Future<void> checkSession() async {
    if (_busy || state.valueOrNull != true) return;
    final generation = _generation;
    final session = await ref.read(sessionStoreProvider).readSession();
    if (generation != _generation || _busy || state.valueOrNull != true) return;
    if (session == null) { await sessionExpired(SessionEndReason.expired); }
    else { _arm(session); }
  }

  Future<void> login(String email,String password) async {
    if (_busy || state.valueOrNull == true) return;
    _busy = true;
    final generation = ++_generation;
    state = const AsyncLoading();
    try {
      final response = await ref.read(apiClientProvider).post<LoginSession>(
        '/api/auth/login',{'email':email.trim(),'password':password},LoginSession.fromJson,anonymous:true);
      final session = response.data;
      if (session == null) throw const ApiFailure('No session returned.');
      if (generation != _generation) return;
      await ref.read(sessionStoreProvider).save(token:session.accessToken,expiresAt:session.expiresAtUtc,
        tenantId:session.tenantId,name:session.name,email:session.email,userId:session.userId,role:session.role);
      if (generation != _generation) return;
      ref.read(sessionEndReasonProvider.notifier).state = null;
      _arm(session);
      ref.read(sessionEpochProvider.notifier).state++;
      state = const AsyncData(true);
    } catch (e,s) {
      if (generation == _generation) state = AsyncError(e,s);
    } finally { if (generation == _generation) _busy = false; }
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
  Future<void> logout() => sessionExpired(SessionEndReason.signedOut);

  Future<void> forgetSavedAccount(String email) async {
    await ref.read(sessionStoreProvider).forgetAccount(email);
    ref.read(savedAccountsRevisionProvider.notifier).state++;
  }
}
