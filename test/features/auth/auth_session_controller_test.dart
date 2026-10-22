import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/features/auth/domain/auth_user.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_providers.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_state.dart';

import 'test_doubles.dart';

ProviderContainer _makeContainer({
  required FakeAuthRemoteDataSource remote,
  required FakeAuthLocalStorage local,
}) {
  final container = ProviderContainer(
    overrides: [
      authRemoteDataSourceProvider.overrideWithValue(remote),
      authLocalStorageProvider.overrideWithValue(local),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  group('AuthSessionController.restore', () {
    test('no stored token -> unauthenticated (Login)', () async {
      final container = _makeContainer(
        remote: FakeAuthRemoteDataSource(),
        local: FakeAuthLocalStorage(),
      );

      await container.read(authSessionProvider.notifier).restore();

      final state = container.read(authSessionProvider);
      expect(state.status, AuthSessionStatus.unauthenticated);
    });

    test('valid stored token, complete profile -> authenticated, Home', () async {
      final remote = FakeAuthRemoteDataSource()
        ..fetchMeImpl = () async =>
            MeResult(user: testAuthUserComplete, isProfileComplete: true);
      final local = FakeAuthLocalStorage()..token = 'stored-token';
      final container = _makeContainer(remote: remote, local: local);

      await container.read(authSessionProvider.notifier).restore();

      final state = container.read(authSessionProvider);
      expect(state.status, AuthSessionStatus.authenticated);
      expect(state.isProfileComplete, isTrue);
      expect(state.user?.id, testAuthUserComplete.id);
      expect(remote.fetchMeCallCount, 1);
    });

    test('valid stored token, incomplete profile -> authenticated, Profile Setup', () async {
      final remote = FakeAuthRemoteDataSource()
        ..fetchMeImpl = () async =>
            MeResult(user: testAuthUser, isProfileComplete: false);
      final local = FakeAuthLocalStorage()..token = 'stored-token';
      final container = _makeContainer(remote: remote, local: local);

      await container.read(authSessionProvider.notifier).restore();

      final state = container.read(authSessionProvider);
      expect(state.status, AuthSessionStatus.authenticated);
      expect(state.isProfileComplete, isFalse);
    });

    test('/me 401 -> token cleared, unauthenticated', () async {
      final remote = FakeAuthRemoteDataSource()
        ..fetchMeImpl = () async =>
            throw const UnauthorizedException('Token expired.', statusCode: 401);
      final local = FakeAuthLocalStorage()..token = 'stale-token';
      final container = _makeContainer(remote: remote, local: local);

      await container.read(authSessionProvider.notifier).restore();

      expect(
        container.read(authSessionProvider).status,
        AuthSessionStatus.unauthenticated,
      );
      expect(local.token, isNull);
    });

    test('/me 403 -> token cleared, unauthenticated, account message surfaced', () async {
      final remote = FakeAuthRemoteDataSource()
        ..fetchMeImpl = () async => throw const UnauthorizedException(
          'Your account has been suspended.',
          statusCode: 403,
        );
      final local = FakeAuthLocalStorage()..token = 'stale-token';
      final container = _makeContainer(remote: remote, local: local);

      await container.read(authSessionProvider.notifier).restore();

      final state = container.read(authSessionProvider);
      expect(state.status, AuthSessionStatus.unauthenticated);
      expect(state.error, 'Your account has been suspended.');
      expect(local.token, isNull);
    });

    test('network error during /me does NOT delete a valid token', () async {
      final remote = FakeAuthRemoteDataSource()
        ..fetchMeImpl = () async =>
            throw const NetworkException('SocketException: failed');
      final local = FakeAuthLocalStorage()..token = 'still-valid-token';
      final container = _makeContainer(remote: remote, local: local);

      await container.read(authSessionProvider.notifier).restore();

      final state = container.read(authSessionProvider);
      expect(state.status, AuthSessionStatus.restoreFailed);
      expect(local.token, 'still-valid-token');
    });

    test('retrying after a network failure can still succeed', () async {
      var attempt = 0;
      final remote = FakeAuthRemoteDataSource()
        ..fetchMeImpl = () async {
          attempt++;
          if (attempt == 1) {
            throw const NetworkException('SocketException: failed');
          }
          return MeResult(user: testAuthUserComplete, isProfileComplete: true);
        };
      final local = FakeAuthLocalStorage()..token = 'still-valid-token';
      final container = _makeContainer(remote: remote, local: local);

      await container.read(authSessionProvider.notifier).restore();
      expect(
        container.read(authSessionProvider).status,
        AuthSessionStatus.restoreFailed,
      );

      await container.read(authSessionProvider.notifier).restore();
      expect(
        container.read(authSessionProvider).status,
        AuthSessionStatus.authenticated,
      );
    });
  });

  group('AuthSessionController.logout', () {
    test('calls the backend, clears the token, and returns to unauthenticated', () async {
      final remote = FakeAuthRemoteDataSource();
      final local = FakeAuthLocalStorage()..token = 'token-to-clear';
      final container = _makeContainer(remote: remote, local: local);
      container
          .read(authSessionProvider.notifier)
          .setAuthenticated(user: testAuthUserComplete, isProfileComplete: true);

      await container.read(authSessionProvider.notifier).logout();

      expect(remote.logoutCallCount, 1);
      expect(local.token, isNull);
      expect(
        container.read(authSessionProvider).status,
        AuthSessionStatus.unauthenticated,
      );
    });

    test('a 401 from the logout call still clears the local session', () async {
      final remote = FakeAuthRemoteDataSource()
        ..logoutImpl = () async =>
            throw const UnauthorizedException('Already logged out.', statusCode: 401);
      final local = FakeAuthLocalStorage()..token = 'token-to-clear';
      final container = _makeContainer(remote: remote, local: local);

      await container.read(authSessionProvider.notifier).logout();

      expect(local.token, isNull);
      expect(
        container.read(authSessionProvider).status,
        AuthSessionStatus.unauthenticated,
      );
    });
  });
}
