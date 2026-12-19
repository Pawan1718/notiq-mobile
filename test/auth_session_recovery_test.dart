import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notiq_mobile/core/auth/auth_controller.dart';
import 'package:notiq_mobile/core/auth/auth_models.dart';
import 'package:notiq_mobile/core/auth/secure_session_store.dart';

class FakeSessionStore extends SecureSessionStore {
  FakeSessionStore(this.session) : super(const FlutterSecureStorage());

  LoginSession? session;
  int clearCalls = 0;
  bool storageUnavailable = false;

  @override
  Future<LoginSession?> readSession() async {
    if (storageUnavailable) throw StateError('Temporary secure storage failure');
    return session;
  }

  @override
  Future<String?> readRefreshToken() async => null;

  @override
  Future<void> clear() async {
    clearCalls++;
    session = null;
  }
}

LoginSession _session({Duration validFor = const Duration(hours: 1)}) =>
    LoginSession(
      accessToken: 'test-token',
      expiresAtUtc: DateTime.now().toUtc().add(validFor),
      tenantId: 1,
      name: 'Test User',
      email: 'test@example.com',
    );

void main() {
  test('restores an unexpired session without network access', () async {
    final store = FakeSessionStore(_session());
    final container = ProviderContainer(
      overrides: [sessionStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);

    expect(await container.read(authProvider.future), isTrue);
    expect(store.clearCalls, 0);
    await container.read(authProvider.notifier).checkSession();
    expect(container.read(authProvider).valueOrNull, isTrue);
    expect(store.clearCalls, 0);
  });

  test('offline resume does not discard a valid session', () async {
    final store = FakeSessionStore(_session());
    final container = ProviderContainer(
      overrides: [sessionStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);

    await container.read(authProvider.future);
    // No HTTP client is involved in checking a locally valid session.
    await container.read(authProvider.notifier).checkSession();
    expect(container.read(authProvider).valueOrNull, isTrue);
    expect(store.clearCalls, 0);
  });

  test('missing or expired local session is cleared on startup', () async {
    final store = FakeSessionStore(null);
    final container = ProviderContainer(
      overrides: [sessionStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);

    expect(await container.read(authProvider.future), isFalse);
    expect(store.clearCalls, 1);
  });

  test('temporary storage failure is not treated as a logout', () async {
    final store = FakeSessionStore(_session());
    final container = ProviderContainer(
      overrides: [sessionStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);

    expect(await container.read(authProvider.future), isTrue);
    store.storageUnavailable = true;
    try {
      await container.read(authProvider.notifier).checkSession();
    } on StateError {
      // The failure can surface to diagnostics, but must not end the session.
    }
    expect(container.read(authProvider).valueOrNull, isTrue);
    expect(store.clearCalls, 0);
  });
}
