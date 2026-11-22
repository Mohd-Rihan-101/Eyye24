import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/router/app_router.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/features/auth/domain/auth_user.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_providers.dart';
import 'package:eyye24_app/features/family/presentation/providers/family_providers.dart';
import 'package:eyye24_app/features/notifications/domain/notification_payload.dart';
import 'package:eyye24_app/features/notifications/presentation/notification_tap_router.dart';
import 'package:eyye24_app/main.dart';

import '../auth/test_doubles.dart';
import '../family/family_test_doubles.dart';
import '../../support/subscription_test_doubles.dart';

/// The real app + real router, with only the network/storage faked — so
/// these cover the tap's interaction with Splash and the auth redirect.
ProviderContainer _container({
  required FakeAuthRemoteDataSource remote,
  required FakeAuthLocalStorage local,
}) {
  final container = ProviderContainer(
    overrides: [
      ...activeSubscriptionOverrides,
      authRemoteDataSourceProvider.overrideWithValue(remote),
      authLocalStorageProvider.overrideWithValue(local),
      familyRemoteDataSourceProvider.overrideWithValue(
        FakeFamilyRemoteDataSource(),
      ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

Widget _app(ProviderContainer container) =>
    UncontrolledProviderScope(container: container, child: const EyyeApp());

String _location(ProviderContainer container) => container
    .read(goRouterProvider)
    .routerDelegate
    .currentConfiguration
    .uri
    .path;

NotificationPayload _payload(Map<String, dynamic> data) =>
    NotificationPayload.fromData(data);

FakeAuthRemoteDataSource _remoteReturning(
  AuthUser user, {
  bool isProfileComplete = true,
}) =>
    FakeAuthRemoteDataSource()
      ..fetchMeImpl = () async =>
          MeResult(user: user, isProfileComplete: isProfileComplete);

Future<void> _finishSplash(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 2300));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a tap that launched the app waits for Splash to restore the '
      'session, then opens the target', (tester) async {
    final container = _container(
      remote: _remoteReturning(testAuthUserComplete),
      local: FakeAuthLocalStorage()..token = 'stored-token',
    );
    await tester.pumpWidget(_app(container));

    container
        .read(notificationTapRouterProvider)
        .handleTap(_payload({'type': 'family_invitation'}));
    await tester.pump();
    expect(_location(container), RoutePaths.authSplash);

    await _finishSplash(tester);

    expect(_location(container), RoutePaths.safeCircle);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a tap while already in the app navigates straight away', (
    tester,
  ) async {
    final container = _container(
      remote: _remoteReturning(testAuthUserComplete),
      local: FakeAuthLocalStorage()..token = 'stored-token',
    );
    await tester.pumpWidget(_app(container));
    await _finishSplash(tester);
    container.read(goRouterProvider).go(RoutePaths.map);
    await tester.pumpAndSettle();

    container
        .read(notificationTapRouterProvider)
        .handleTap(_payload({'type': 'sos_alert'}));
    await tester.pumpAndSettle();

    expect(_location(container), RoutePaths.home);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('signed out: the tap opens nothing, and is not replayed after '
      'a later login', (tester) async {
    final remote = FakeAuthRemoteDataSource()
      ..verifyOtpImpl = ({required mobile, required otp}) async =>
          VerifyOtpResult(
            accessToken: 'token-abc',
            tokenType: 'Bearer',
            isProfileComplete: true,
            user: testAuthUserComplete,
          );
    final container = _container(remote: remote, local: FakeAuthLocalStorage());
    await tester.pumpWidget(_app(container));

    container
        .read(notificationTapRouterProvider)
        .handleTap(_payload({'type': 'family_invitation'}));
    await _finishSplash(tester);
    expect(_location(container), RoutePaths.authMobileNumber);

    await tester.enterText(find.byType(TextFormField), '9876543210');
    await tester.pump();
    await tester.tap(find.text('Send OTP'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '654321');
    await tester.pump();
    await tester.ensureVisible(find.text('Verify'));
    await tester.tap(find.text('Verify'));
    await tester.pumpAndSettle();

    expect(_location(container), RoutePaths.home);
    await tester.pumpWidget(const SizedBox.shrink());
    // Stops the OTP resend-cooldown timer the login flow started.
    container.dispose();
  });

  testWidgets('a tap addressed to a different user is dropped', (tester) async {
    final container = _container(
      remote: _remoteReturning(testAuthUserComplete),
      local: FakeAuthLocalStorage()..token = 'stored-token',
    );
    await tester.pumpWidget(_app(container));

    container
        .read(notificationTapRouterProvider)
        .handleTap(
          _payload({'type': 'family_invitation', 'recipient_user_id': '99'}),
        );
    await _finishSplash(tester);

    expect(_location(container), RoutePaths.home);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a tap does not pull a user out of profile setup', (
    tester,
  ) async {
    final container = _container(
      remote: _remoteReturning(testAuthUser, isProfileComplete: false),
      local: FakeAuthLocalStorage()..token = 'stored-token',
    );
    await tester.pumpWidget(_app(container));

    container
        .read(notificationTapRouterProvider)
        .handleTap(_payload({'type': 'family_invitation'}));
    await _finishSplash(tester);

    expect(_location(container), RoutePaths.authProfileSetup);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
