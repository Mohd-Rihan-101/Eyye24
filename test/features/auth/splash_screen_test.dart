import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/auth/domain/auth_user.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_providers.dart';
import 'package:eyye24_app/features/auth/presentation/screens/splash_screen.dart';

import '../../support/demo_test_doubles.dart';
import 'test_doubles.dart';
import '../../support/subscription_test_doubles.dart';

Widget _wrap({
  required FakeAuthRemoteDataSource remote,
  required FakeAuthLocalStorage local,
}) {
  final router = GoRouter(
    initialLocation: RoutePaths.authSplash,
    routes: [
      GoRoute(
        path: RoutePaths.authSplash,
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: RoutePaths.authMobileNumber,
        builder: (context, state) => const Scaffold(body: Text('LOGIN STUB')),
      ),
      GoRoute(
        path: RoutePaths.authProfileSetup,
        builder: (context, state) =>
            const Scaffold(body: Text('PROFILE SETUP STUB')),
      ),
      GoRoute(
        path: RoutePaths.home,
        builder: (context, state) => const Scaffold(body: Text('HOME STUB')),
      ),
    ],
  );
  return ProviderScope(
    overrides: [
      // A subscribed account lands on Home (no optional plan prompt).
      ...activeSubscriptionOverrides,
      authRemoteDataSourceProvider.overrideWithValue(remote),
      authLocalStorageProvider.overrideWithValue(local),
      // Splash loads the account's subscription before leaving.
      localStoreProvider.overrideWithValue(FakeLocalStore()),
    ],
    child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
  );
}

void main() {
  testWidgets('shows the official logo before navigating', (tester) async {
    await tester.pumpWidget(
      _wrap(remote: FakeAuthRemoteDataSource(), local: FakeAuthLocalStorage()),
    );
    final logo = tester.widget<Image>(find.byType(Image));
    expect(
      (logo.image as AssetImage).assetName,
      'assets/images/eyye24_logo.png',
    );
    expect(find.text('LOGIN STUB'), findsNothing);
  });

  testWidgets('no stored token -> Login', (tester) async {
    await tester.pumpWidget(
      _wrap(remote: FakeAuthRemoteDataSource(), local: FakeAuthLocalStorage()),
    );
    await tester.pump(const Duration(milliseconds: 2300));
    await tester.pumpAndSettle();

    expect(find.text('LOGIN STUB'), findsOneWidget);
  });

  testWidgets('valid stored token, complete profile -> Home, no Login flash', (
    tester,
  ) async {
    final remote = FakeAuthRemoteDataSource()
      ..fetchMeImpl = () async =>
          MeResult(user: testAuthUserComplete, isProfileComplete: true);
    final local = FakeAuthLocalStorage()..token = 'stored-token';

    await tester.pumpWidget(_wrap(remote: remote, local: local));
    await tester.pump(const Duration(milliseconds: 2300));
    await tester.pumpAndSettle();

    expect(find.text('HOME STUB'), findsOneWidget);
    expect(find.text('LOGIN STUB'), findsNothing);
  });

  testWidgets('valid stored token, incomplete profile -> Profile Setup', (
    tester,
  ) async {
    final remote = FakeAuthRemoteDataSource()
      ..fetchMeImpl = () async =>
          MeResult(user: testAuthUser, isProfileComplete: false);
    final local = FakeAuthLocalStorage()..token = 'stored-token';

    await tester.pumpWidget(_wrap(remote: remote, local: local));
    await tester.pump(const Duration(milliseconds: 2300));
    await tester.pumpAndSettle();

    expect(find.text('PROFILE SETUP STUB'), findsOneWidget);
  });

  testWidgets('expired token (401) -> token cleared, Login', (tester) async {
    final remote = FakeAuthRemoteDataSource()
      ..fetchMeImpl = () async =>
          throw const UnauthorizedException('Expired.', statusCode: 401);
    final local = FakeAuthLocalStorage()..token = 'stale-token';

    await tester.pumpWidget(_wrap(remote: remote, local: local));
    await tester.pump(const Duration(milliseconds: 2300));
    await tester.pumpAndSettle();

    expect(find.text('LOGIN STUB'), findsOneWidget);
    expect(local.token, isNull);
  });

  testWidgets(
    'network error keeps the user on Splash with a retry, not Login',
    (tester) async {
      final remote = FakeAuthRemoteDataSource()
        ..fetchMeImpl = () async =>
            throw const NetworkException('SocketException: failed');
      final local = FakeAuthLocalStorage()..token = 'still-valid-token';

      await tester.pumpWidget(_wrap(remote: remote, local: local));
      await tester.pump(const Duration(milliseconds: 2300));
      await tester.pumpAndSettle();

      expect(find.text('LOGIN STUB'), findsNothing);
      expect(find.text('HOME STUB'), findsNothing);
      expect(find.text('Retry'), findsOneWidget);
      expect(local.token, 'still-valid-token');

      // Retry can succeed once the network recovers.
      remote.fetchMeImpl = () async =>
          MeResult(user: testAuthUserComplete, isProfileComplete: true);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('HOME STUB'), findsOneWidget);
    },
  );
}
