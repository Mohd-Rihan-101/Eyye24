import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/features/auth/domain/auth_user.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_flow_controller.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_providers.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_state.dart';

import 'test_doubles.dart';

ProviderContainer _makeContainer({
  required FakeAuthRemoteDataSource remote,
  FakeAuthLocalStorage? local,
}) {
  final container = ProviderContainer(
    overrides: [
      authRemoteDataSourceProvider.overrideWithValue(remote),
      authLocalStorageProvider.overrideWithValue(local ?? FakeAuthLocalStorage()),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  group('validateMobileNumber', () {
    test('rejects empty number', () {
      expect(validateMobileNumber('+91', ''), isNotNull);
    });

    test('rejects a +91 number that is not 10 digits', () {
      expect(validateMobileNumber('+91', '12345'), isNotNull);
    });

    test('accepts a valid 10-digit +91 number', () {
      expect(validateMobileNumber('+91', '9876543210'), isNull);
    });

    test('accepts a valid number for another country code', () {
      expect(validateMobileNumber('+1', '5551234567'), isNull);
    });
  });

  group('AuthFlowController.requestOtp', () {
    test('fails validation for an invalid number without calling the API', () async {
      final remote = FakeAuthRemoteDataSource();
      final container = _makeContainer(remote: remote);

      container.read(authFlowProvider.notifier).updateMobileNumber('123');
      final result = await container.read(authFlowProvider.notifier).requestOtp();

      expect(result, isFalse);
      expect(container.read(authFlowProvider).requestError, isNotNull);
      expect(remote.sendOtpCalls, isEmpty);
    });

    test('sends the mobile number in E.164 format', () async {
      final remote = FakeAuthRemoteDataSource();
      final container = _makeContainer(remote: remote);

      container.read(authFlowProvider.notifier).updateMobileNumber('9876543210');
      await container.read(authFlowProvider.notifier).requestOtp();

      expect(remote.sendOtpCalls, ['+919876543210']);
    });

    test('succeeds, marks otpRequested, and starts the server-driven cooldown', () async {
      final remote = FakeAuthRemoteDataSource()
        ..sendOtpImpl = (_) async =>
            const SendOtpResult(expiresIn: 300, resendAfter: 45);
      final container = _makeContainer(remote: remote);

      container.read(authFlowProvider.notifier).updateMobileNumber('9876543210');
      final result = await container.read(authFlowProvider.notifier).requestOtp();

      expect(result, isTrue);
      expect(container.read(authFlowProvider).otpRequested, isTrue);
      expect(container.read(authFlowProvider).resendCooldownSeconds, 45);
    });

    test('a validation (422) API error is shown to the user', () async {
      final remote = FakeAuthRemoteDataSource()
        ..sendOtpImpl = (_) async =>
            throw const ValidationException('The mobile field is invalid.');
      final container = _makeContainer(remote: remote);

      container.read(authFlowProvider.notifier).updateMobileNumber('9876543210');
      final result = await container.read(authFlowProvider.notifier).requestOtp();

      expect(result, isFalse);
      expect(
        container.read(authFlowProvider).requestError,
        'The mobile field is invalid.',
      );
    });

    test('a network failure shows a friendly message, not a raw exception', () async {
      final remote = FakeAuthRemoteDataSource()
        ..sendOtpImpl = (_) async =>
            throw const NetworkException('SocketException: failed');
      final container = _makeContainer(remote: remote);

      container.read(authFlowProvider.notifier).updateMobileNumber('9876543210');
      await container.read(authFlowProvider.notifier).requestOtp();

      expect(
        container.read(authFlowProvider).requestError,
        contains('check your internet connection'),
      );
    });
  });

  group('AuthFlowController.resendOtp', () {
    test('calls the dedicated resend endpoint, not send-otp again', () async {
      final remote = FakeAuthRemoteDataSource()
        ..sendOtpImpl = (_) async =>
            const SendOtpResult(expiresIn: 300, resendAfter: 1);
      final container = _makeContainer(remote: remote);
      container.read(authFlowProvider.notifier).updateMobileNumber('9876543210');
      await container.read(authFlowProvider.notifier).requestOtp();

      await Future<void>.delayed(const Duration(milliseconds: 1100));
      final result = await container.read(authFlowProvider.notifier).resendOtp();

      expect(result, isTrue);
      expect(remote.resendOtpCalls, ['+919876543210']);
      expect(remote.sendOtpCalls, ['+919876543210']); // only the initial send
    });

    test('is refused while the cooldown is still active', () async {
      final remote = FakeAuthRemoteDataSource()
        ..sendOtpImpl = (_) async =>
            const SendOtpResult(expiresIn: 300, resendAfter: 60);
      final container = _makeContainer(remote: remote);
      container.read(authFlowProvider.notifier).updateMobileNumber('9876543210');
      await container.read(authFlowProvider.notifier).requestOtp();

      final result = await container.read(authFlowProvider.notifier).resendOtp();

      expect(result, isFalse);
      expect(remote.resendOtpCalls, isEmpty);
    });
  });

  group('AuthFlowController.verifyOtp', () {
    test('a hardcoded 123456 is NOT accepted automatically', () async {
      final remote = FakeAuthRemoteDataSource(); // default: always rejects
      final container = _makeContainer(remote: remote);
      container.read(authFlowProvider.notifier).updateMobileNumber('9876543210');

      final result = await container.read(authFlowProvider.notifier).verifyOtp('123456');

      expect(result, isNull);
      expect(container.read(authFlowProvider).otpError, isNotNull);
      expect(remote.verifyOtpCalls, [(mobile: '+919876543210', otp: '123456')]);
    });

    test('sends the exact mobile and OTP entered', () async {
      final remote = FakeAuthRemoteDataSource()
        ..verifyOtpImpl = ({required mobile, required otp}) async => VerifyOtpResult(
          accessToken: 'token-abc',
          tokenType: 'Bearer',
          isProfileComplete: false,
          user: testAuthUser,
        );
      final container = _makeContainer(remote: remote);
      container.read(authFlowProvider.notifier).updateMobileNumber('9876543210');

      await container.read(authFlowProvider.notifier).verifyOtp('654321');

      expect(remote.verifyOtpCalls, [(mobile: '+919876543210', otp: '654321')]);
    });

    test('on success, stores the access token locally', () async {
      final remote = FakeAuthRemoteDataSource()
        ..verifyOtpImpl = ({required mobile, required otp}) async => VerifyOtpResult(
          accessToken: 'token-abc',
          tokenType: 'Bearer',
          isProfileComplete: true,
          user: testAuthUserComplete,
        );
      final local = FakeAuthLocalStorage();
      final container = _makeContainer(remote: remote, local: local);
      container.read(authFlowProvider.notifier).updateMobileNumber('9876543210');

      await container.read(authFlowProvider.notifier).verifyOtp('654321');

      expect(local.token, 'token-abc');
      expect(local.tokenType, 'Bearer');
    });

    test('is_profile_complete=false is reported to the caller', () async {
      final remote = FakeAuthRemoteDataSource()
        ..verifyOtpImpl = ({required mobile, required otp}) async => VerifyOtpResult(
          accessToken: 'token-abc',
          tokenType: 'Bearer',
          isProfileComplete: false,
          user: testAuthUser,
        );
      final container = _makeContainer(remote: remote);
      container.read(authFlowProvider.notifier).updateMobileNumber('9876543210');

      final result = await container.read(authFlowProvider.notifier).verifyOtp('654321');

      expect(result?.isProfileComplete, isFalse);
      expect(
        container.read(authSessionProvider).status,
        AuthSessionStatus.authenticated,
      );
      expect(container.read(authSessionProvider).isProfileComplete, isFalse);
    });

    test('is_profile_complete=true is reported to the caller', () async {
      final remote = FakeAuthRemoteDataSource()
        ..verifyOtpImpl = ({required mobile, required otp}) async => VerifyOtpResult(
          accessToken: 'token-abc',
          tokenType: 'Bearer',
          isProfileComplete: true,
          user: testAuthUserComplete,
        );
      final container = _makeContainer(remote: remote);
      container.read(authFlowProvider.notifier).updateMobileNumber('9876543210');

      final result = await container.read(authFlowProvider.notifier).verifyOtp('654321');

      expect(result?.isProfileComplete, isTrue);
      expect(container.read(authSessionProvider).isProfileComplete, isTrue);
    });

    test('an invalid OTP keeps the user on OTP with an error, no token stored', () async {
      final remote = FakeAuthRemoteDataSource(); // default: throws
      final local = FakeAuthLocalStorage();
      final container = _makeContainer(remote: remote, local: local);
      container.read(authFlowProvider.notifier).updateMobileNumber('9876543210');

      final result = await container.read(authFlowProvider.notifier).verifyOtp('000000');

      expect(result, isNull);
      expect(container.read(authFlowProvider).otpError, isNotNull);
      expect(local.token, isNull);
      expect(
        container.read(authSessionProvider).status,
        AuthSessionStatus.unknown,
      );
    });
  });
}
