import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/core/theme/app_colors.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/core/widgets/brand_decor.dart';
import 'package:eyye24_app/features/auth/domain/auth_user.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_providers.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_state.dart';
import 'package:eyye24_app/features/auth/presentation/screens/login_screen.dart';
import 'package:eyye24_app/features/auth/presentation/screens/otp_verification_screen.dart';
import 'package:eyye24_app/features/auth/presentation/widgets/auth_layout.dart';

import 'test_doubles.dart';
import '../../support/subscription_test_doubles.dart';

/// Login and OTP screens under real routing, against a fake data source.
class _Harness {
  _Harness(this.remote) : local = FakeAuthLocalStorage();

  final FakeAuthRemoteDataSource remote;
  final FakeAuthLocalStorage local;
  late final ProviderContainer container;

  Future<void> pump(WidgetTester tester) async {
    container = ProviderContainer(
      overrides: [
        // A subscribed account lands on Home (no optional plan prompt).
        ...activeSubscriptionOverrides,
        authRemoteDataSourceProvider.overrideWithValue(remote),
        authLocalStorageProvider.overrideWithValue(local),
      ],
    );
    addTearDown(container.dispose);
    final router = GoRouter(
      initialLocation: RoutePaths.authMobileNumber,
      routes: [
        GoRoute(
          path: RoutePaths.authMobileNumber,
          builder: (_, _) => const LoginScreen(),
        ),
        GoRoute(
          path: RoutePaths.authOtp,
          builder: (_, _) => const OtpVerificationScreen(),
        ),
        GoRoute(path: RoutePaths.home, builder: (_, _) => const Text('HOME')),
        GoRoute(
          path: RoutePaths.authProfileSetup,
          builder: (_, _) => const Text('PROFILE SETUP'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> sendOtp(WidgetTester tester) async {
    await tester.enterText(find.byType(TextFormField), '9876543210');
    await tester.pump();
    await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Send OTP'));
    await tester.tap(find.widgetWithText(ElevatedButton, 'Send OTP'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> enterAndVerify(WidgetTester tester, String code) async {
    await tester.enterText(find.byType(TextFormField), code);
    await tester.pump();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Verify'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  /// Stops the countdown timer before the test ends.
  Future<void> dispose(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
  }
}

VerifyOtpResult _verified({required bool profileComplete}) => VerifyOtpResult(
  accessToken: 'test-access-token',
  tokenType: 'Bearer',
  isProfileComplete: profileComplete,
  user: profileComplete ? testAuthUserComplete : testAuthUser,
);

void main() {
  testWidgets('a successful send moves to OTP entry, masked and empty', (
    tester,
  ) async {
    final h = _Harness(FakeAuthRemoteDataSource());
    await h.pump(tester);

    await h.sendOtp(tester);

    expect(h.remote.sendOtpCalls, ['+919876543210']);
    expect(find.byType(OtpVerificationScreen), findsOneWidget);
    expect(find.textContaining('+91 •••••• 3210'), findsOneWidget);
    expect(find.textContaining('9876543210'), findsNothing);
    expect(find.text('We just sent an SMS'), findsOneWidget);
    // Nothing is pre-filled: the code has to come from the SMS.
    final field = tester.widget<TextFormField>(find.byType(TextFormField));
    expect(field.controller!.text, isEmpty);
    await h.dispose(tester);
  });

  testWidgets('the server expiry surfaces only once the code has expired', (
    tester,
  ) async {
    final remote = FakeAuthRemoteDataSource()
      ..sendOtpImpl = (_) async =>
          const SendOtpResult(expiresIn: 90, resendAfter: 1);
    final h = _Harness(remote);
    await h.pump(tester);
    await h.sendOtp(tester);

    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('expire'), findsNothing);

    await tester.pump(const Duration(seconds: 90));
    expect(find.textContaining('This code has expired'), findsOneWidget);
    expect(find.text('Resend OTP'), findsOneWidget);
    await h.dispose(tester);
  });

  testWidgets('a failed send stays on Login with the backend message', (
    tester,
  ) async {
    final remote = FakeAuthRemoteDataSource()
      ..sendOtpImpl = (_) async =>
          throw const ValidationException('The mobile field is invalid.');
    final h = _Harness(remote);
    await h.pump(tester);

    await h.sendOtp(tester);

    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(OtpVerificationScreen), findsNothing);
    expect(find.text('The mobile field is invalid.'), findsOneWidget);
    await h.dispose(tester);
  });

  testWidgets('a double tap on Send OTP sends one request', (tester) async {
    final gate = Completer<SendOtpResult>();
    final remote = FakeAuthRemoteDataSource()..sendOtpImpl = (_) => gate.future;
    final h = _Harness(remote);
    await h.pump(tester);
    await tester.enterText(find.byType(TextFormField), '9876543210');
    await tester.pump();

    final button = find.widgetWithText(ElevatedButton, 'Send OTP');
    await tester.tap(button);
    await tester.tap(button, warnIfMissed: false);
    await tester.pump();

    expect(remote.sendOtpCalls, hasLength(1));
    gate.complete(const SendOtpResult(expiresIn: 300, resendAfter: 60));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await h.dispose(tester);
  });

  testWidgets('an incorrect OTP stays on OTP entry without a session', (
    tester,
  ) async {
    final h = _Harness(FakeAuthRemoteDataSource()); // Default: verify rejects.
    await h.pump(tester);
    await h.sendOtp(tester);

    await h.enterAndVerify(tester, '123456');

    expect(h.remote.verifyOtpCalls, [(mobile: '+919876543210', otp: '123456')]);
    expect(find.byType(OtpVerificationScreen), findsOneWidget);
    expect(find.text('Invalid or expired OTP.'), findsOneWidget);
    expect(h.local.token, isNull);
    expect(
      h.container.read(authSessionProvider).status,
      isNot(AuthSessionStatus.authenticated),
    );
    await h.dispose(tester);
  });

  testWidgets('a response with no token stays on OTP entry', (tester) async {
    final remote = FakeAuthRemoteDataSource()
      ..verifyOtpImpl = ({required mobile, required otp}) async =>
          const VerifyOtpResult(
            accessToken: '',
            tokenType: 'Bearer',
            isProfileComplete: true,
            user: testAuthUserComplete,
          );
    final h = _Harness(remote);
    await h.pump(tester);
    await h.sendOtp(tester);

    await h.enterAndVerify(tester, '482913');

    expect(find.byType(OtpVerificationScreen), findsOneWidget);
    expect(find.text('HOME'), findsNothing);
    expect(h.local.token, isNull);
    await h.dispose(tester);
  });

  for (final (complete, destination) in [
    (true, 'HOME'),
    (false, 'PROFILE SETUP'),
  ]) {
    testWidgets('is_profile_complete=$complete goes to $destination', (
      tester,
    ) async {
      final remote = FakeAuthRemoteDataSource()
        ..verifyOtpImpl = ({required mobile, required otp}) async =>
            _verified(profileComplete: complete);
      final h = _Harness(remote);
      await h.pump(tester);
      await h.sendOtp(tester);

      await h.enterAndVerify(tester, '482913');
      await tester.pumpAndSettle();

      expect(find.text(destination), findsOneWidget);
      expect(h.local.token, 'test-access-token');
      await h.dispose(tester);
    });
  }

  testWidgets('a double tap on Verify sends one request', (tester) async {
    final gate = Completer<VerifyOtpResult>();
    final remote = FakeAuthRemoteDataSource()
      ..verifyOtpImpl = ({required mobile, required otp}) => gate.future;
    final h = _Harness(remote);
    await h.pump(tester);
    await h.sendOtp(tester);
    await tester.enterText(find.byType(TextFormField), '482913');
    await tester.pump();

    final button = find.widgetWithText(ElevatedButton, 'Verify');
    await tester.tap(button);
    await tester.tap(button, warnIfMissed: false);
    await tester.pump();

    expect(remote.verifyOtpCalls, hasLength(1));
    gate.complete(_verified(profileComplete: true));
    await tester.pumpAndSettle();
    await h.dispose(tester);
  });

  testWidgets('Resend is disabled until the server cooldown ends', (
    tester,
  ) async {
    final h = _Harness(FakeAuthRemoteDataSource());
    await h.pump(tester);
    await h.sendOtp(tester);

    TextButton resend() => tester.widget<TextButton>(
      find.ancestor(
        of: find.textContaining('Resend'),
        matching: find.byType(TextButton),
      ),
    );
    expect(resend().onPressed, isNull);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Resend - 00:59'), findsOneWidget);

    await tester.pump(const Duration(seconds: 61));
    expect(resend().onPressed, isNotNull);

    await tester.ensureVisible(find.text('Resend OTP'));
    await tester.pump();
    await tester.tap(find.text('Resend OTP'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(h.remote.resendOtpCalls, ['+919876543210']);
    expect(h.remote.sendOtpCalls, hasLength(1));
    expect(resend().onPressed, isNull);
    await h.dispose(tester);
  });

  testWidgets('Change mobile number returns to Login without a stale error', (
    tester,
  ) async {
    final remote = FakeAuthRemoteDataSource()
      ..resendOtpImpl = (_) async =>
          throw const ServerException('Too many attempts.', statusCode: 429);
    final h = _Harness(remote);
    await h.pump(tester);
    await h.sendOtp(tester);
    await tester.pump(const Duration(seconds: 61));
    await tester.ensureVisible(find.text('Resend OTP'));
    await tester.pump();
    await tester.tap(find.text('Resend OTP'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('Too many attempts.'), findsOneWidget);

    await tester.tap(find.byTooltip('Change mobile number'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.textContaining('Too many attempts.'), findsNothing);
    await h.dispose(tester);
  });

  group('six-box OTP input', () {
    Finder cell(int i) => find.byKey(ValueKey('otp-cell-$i'));
    final codeField = find.byType(TextFormField);

    ElevatedButton verifyButton(WidgetTester tester) =>
        tester.widget<ElevatedButton>(find.byType(ElevatedButton));

    Color borderColor(WidgetTester tester, int i) {
      final box = tester.widget<Container>(
        find.descendant(of: cell(i), matching: find.byType(Container)),
      );
      return ((box.decoration as BoxDecoration).border as Border).top.color;
    }

    TextEditingController controller(WidgetTester tester) =>
        tester.widget<TextFormField>(codeField).controller!;

    /// What the framework does for a paste or an autofill: an IME update
    /// that runs through the field's formatters, unlike `enterText` on a
    /// fresh value it starts from the text already in the field.
    void imeUpdate(WidgetTester tester, String text) {
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        ),
      );
    }

    testWidgets('renders six boxes and no old screen furniture', (
      tester,
    ) async {
      final h = _Harness(FakeAuthRemoteDataSource());
      await h.pump(tester);
      await h.sendOtp(tester);

      for (var i = 0; i < 6; i++) {
        expect(cell(i), findsOneWidget);
      }
      expect(cell(6), findsNothing);
      // The hidden field must not draw the global theme's outline over them.
      final decoration = tester.widget<TextField>(find.byType(TextField));
      expect(decoration.decoration!.enabledBorder, InputBorder.none);
      expect(decoration.decoration!.focusedBorder, InputBorder.none);
      expect(find.byType(AuthLogo), findsOneWidget);
      expect(find.byType(BrandOrb), findsOneWidget);
      expect(find.byType(BrandDotGrid), findsOneWidget);
      expect(find.byTooltip('Back'), findsOneWidget);
      expect(find.text('Verify OTP'), findsNothing);
      expect(find.text('OTP'), findsNothing);
      expect(find.textContaining('6-digit code'), findsNothing);
      await h.dispose(tester);
    });

    testWidgets('Verify enables only at six digits', (tester) async {
      final h = _Harness(FakeAuthRemoteDataSource());
      await h.pump(tester);
      await h.sendOtp(tester);
      expect(verifyButton(tester).onPressed, isNull);

      await tester.enterText(codeField, '48291');
      await tester.pump();
      expect(verifyButton(tester).onPressed, isNull);

      await tester.enterText(codeField, '482913');
      await tester.pump();
      expect(verifyButton(tester).onPressed, isNotNull);
      await h.dispose(tester);
    });

    testWidgets('each digit lands in its own box and the next box activates', (
      tester,
    ) async {
      final h = _Harness(FakeAuthRemoteDataSource());
      await h.pump(tester);
      await h.sendOtp(tester);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(borderColor(tester, 0), AppColors.primary);

      await tester.enterText(codeField, '48');
      await tester.pump();

      expect(
        find.descendant(of: cell(0), matching: find.text('4')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: cell(1), matching: find.text('8')),
        findsOneWidget,
      );
      expect(borderColor(tester, 2), AppColors.primary);
      expect(borderColor(tester, 1), AppColors.borderStrong);
      await h.dispose(tester);
    });

    testWidgets('backspace clears the last box and moves back to it', (
      tester,
    ) async {
      final h = _Harness(FakeAuthRemoteDataSource());
      await h.pump(tester);
      await h.sendOtp(tester);
      await tester.enterText(codeField, '482');
      await tester.pump();

      imeUpdate(tester, '48');
      await tester.pump();

      expect(controller(tester).text, '48');
      expect(
        find.descendant(of: cell(2), matching: find.text('2')),
        findsNothing,
      );
      expect(borderColor(tester, 2), AppColors.primary);
      await h.dispose(tester);
    });

    testWidgets('a pasted code fills all six boxes', (tester) async {
      final h = _Harness(FakeAuthRemoteDataSource());
      await h.pump(tester);
      await h.sendOtp(tester);
      await tester.showKeyboard(codeField);

      imeUpdate(tester, '482913');
      await tester.pump();

      expect(controller(tester).text, '482913');
      expect(
        find.descendant(of: cell(5), matching: find.text('3')),
        findsOneWidget,
      );
      expect(verifyButton(tester).onPressed, isNotNull);
      await h.dispose(tester);
    });

    testWidgets('a code pasted over partial input replaces it', (tester) async {
      final h = _Harness(FakeAuthRemoteDataSource());
      await h.pump(tester);
      await h.sendOtp(tester);
      await tester.enterText(codeField, '12');
      await tester.pump();

      imeUpdate(tester, '12482913');
      await tester.pump();

      expect(controller(tester).text, '482913');
      await h.dispose(tester);
    });

    testWidgets('non-digits are dropped and a seventh digit is ignored', (
      tester,
    ) async {
      final h = _Harness(FakeAuthRemoteDataSource());
      await h.pump(tester);
      await h.sendOtp(tester);
      await tester.showKeyboard(codeField);

      imeUpdate(tester, 'OTP: 482-913');
      await tester.pump();
      expect(controller(tester).text, '482913');

      imeUpdate(tester, '4829137');
      await tester.pump();
      expect(controller(tester).text, '482913');
      await h.dispose(tester);
    });

    testWidgets('a wrong code shows a compact error and keeps retry open', (
      tester,
    ) async {
      final h = _Harness(FakeAuthRemoteDataSource());
      await h.pump(tester);
      await h.sendOtp(tester);

      await h.enterAndVerify(tester, '123456');

      expect(find.text('Invalid or expired OTP.'), findsOneWidget);
      expect(borderColor(tester, 0), AppColors.error);
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isTrue,
      );

      await tester.enterText(codeField, '12345');
      await tester.pump();
      expect(find.text('Invalid or expired OTP.'), findsNothing);
      await h.dispose(tester);
    });

    testWidgets('all six boxes fit a small phone with the keyboard open', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      addTearDown(tester.view.reset);
      final h = _Harness(FakeAuthRemoteDataSource());
      await h.pump(tester);
      await h.sendOtp(tester);

      expect(tester.takeException(), isNull);
      expect(tester.getRect(cell(5)).right, lessThan(320));

      // Finishing the code brings Verify out from behind the keyboard.
      await tester.enterText(codeField, '482913');
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      final verify = tester.getRect(
        find.widgetWithText(ElevatedButton, 'Verify'),
      );
      expect(verify.bottom, lessThanOrEqualTo(568 - 260));

      await tester.ensureVisible(find.textContaining('Resend'));
      await tester.pump();
      expect(tester.takeException(), isNull);
      await h.dispose(tester);
    });
  });
}
