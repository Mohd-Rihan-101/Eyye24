import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/features/auth/domain/auth_user.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_providers.dart';
import 'package:eyye24_app/features/family/presentation/providers/family_providers.dart';
import 'package:eyye24_app/main.dart';

import 'features/auth/test_doubles.dart';
import 'features/family/family_test_doubles.dart';
import 'support/subscription_test_doubles.dart';

Widget _app({
  required FakeAuthRemoteDataSource remote,
  FakeAuthLocalStorage? local,
}) => ProviderScope(
  overrides: [
    ...activeSubscriptionOverrides,
    authRemoteDataSourceProvider.overrideWithValue(remote),
    authLocalStorageProvider.overrideWithValue(local ?? FakeAuthLocalStorage()),
    // Home loads the signed-in user's families; keep that off the network.
    familyRemoteDataSourceProvider.overrideWithValue(
      FakeFamilyRemoteDataSource(),
    ),
  ],
  child: const EyyeApp(),
);

void main() {
  testWidgets(
    'Wrong OTP stays on OTP with an error; valid OTP (not the old '
    'hardcoded 123456) opens Profile Setup for an incomplete profile',
    (tester) async {
      final remote = FakeAuthRemoteDataSource()
        ..verifyOtpImpl = ({required mobile, required otp}) async {
          if (otp != '654321') {
            throw const ValidationException('Invalid or expired OTP.');
          }
          return VerifyOtpResult(
            accessToken: 'token-abc',
            tokenType: 'Bearer',
            isProfileComplete: false,
            user: testAuthUser,
          );
        };

      await tester.pumpWidget(_app(remote: remote));
      await tester.pump(const Duration(milliseconds: 2300));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '9876543210');
      await tester.pump();
      await tester.tap(find.text('Send OTP'));
      await tester.pump();
      expect(
        tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
        isNull,
      );
      await tester.pumpAndSettle();
      expect(find.text('We just sent an SMS'), findsOneWidget);

      // The old hardcoded mock OTP must NOT be accepted.
      await tester.enterText(find.byType(TextFormField), '123456');
      await tester.pump();
      await tester.ensureVisible(find.text('Verify'));
      await tester.tap(find.text('Verify'));
      await tester.pumpAndSettle();
      expect(find.text('Invalid or expired OTP.'), findsOneWidget);
      expect(find.text('Create Your Profile'), findsNothing);

      // The real (fake-backend) correct code succeeds.
      await tester.enterText(find.byType(TextFormField), '');
      await tester.enterText(find.byType(TextFormField), '654321');
      await tester.pump();
      await tester.ensureVisible(find.text('Verify'));
      await tester.tap(find.text('Verify'));
      await tester.pumpAndSettle();
      expect(find.text('Create Your Profile'), findsOneWidget);
      expect(find.text('We just sent an SMS'), findsNothing);

      // A real successful login resets the stack (context.go) — there is
      // no OTP/Login screen left to pop back into.
      expect(
        GoRouter.of(tester.element(find.text('Create Your Profile'))).canPop(),
        isFalse,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'A complete profile on verify goes straight to Home, not Profile Setup',
    (tester) async {
      final remote = FakeAuthRemoteDataSource()
        ..verifyOtpImpl = ({required mobile, required otp}) async => VerifyOtpResult(
          accessToken: 'token-abc',
          tokenType: 'Bearer',
          isProfileComplete: true,
          user: testAuthUserComplete,
        );

      await tester.pumpWidget(_app(remote: remote));
      await tester.pump(const Duration(milliseconds: 2300));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '9876543210');
      await tester.pump();
      await tester.tap(find.text('Send OTP'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '654321');
      await tester.pump();
      await tester.ensureVisible(find.text('Verify'));
      await tester.tap(find.text('Verify'));
      await tester.pumpAndSettle();

      expect(find.text('Create Your Profile'), findsNothing);
      expect(find.text('Send Emergency Alert'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'App restart with a stored token restores the session straight to Home',
    (tester) async {
      final remote = FakeAuthRemoteDataSource()
        ..fetchMeImpl = () async =>
            MeResult(user: testAuthUserComplete, isProfileComplete: true);
      final local = FakeAuthLocalStorage()..token = 'stored-token';

      await tester.pumpWidget(_app(remote: remote, local: local));
      await tester.pump(const Duration(milliseconds: 2300));
      await tester.pumpAndSettle();

      expect(find.text('Login'), findsNothing);
      expect(find.text('Send Emergency Alert'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Small screen with keyboard keeps auth scrollable without overflow',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(remote: FakeAuthRemoteDataSource()));
      await tester.pump(const Duration(milliseconds: 2300));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '9876543210');
      await tester.pump();
      await tester.ensureVisible(find.text('Send OTP'));
      await tester.tap(find.text('Send OTP'));
      await tester.pumpAndSettle();
      expect(find.text('We just sent an SMS'), findsOneWidget);
      await tester.ensureVisible(find.byTooltip('Change mobile number'));
      await tester.ensureVisible(find.text('Verify'));
      await tester.ensureVisible(find.textContaining('Resend'));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
