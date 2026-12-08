import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/config/app_config.dart';
import 'package:eyye24_app/features/sos/domain/sos_mode.dart';
import 'package:eyye24_app/features/subscription/domain/payment_provider.dart';

/// What a Play release built with
///   flutter build appbundle --release --dart-define-from-file=dart_defines/production.json
/// resolves to, read from the real `dart_defines/production.json` and fed
/// through the real production rules. Nothing here calls a server.
///
/// Also run it compiled WITH the production defines; the last group then
/// checks the compiled constants themselves:
///   flutter test test/core/config/production_release_config_test.dart \
///     --dart-define-from-file=dart_defines/production.json
void main() {
  final defines =
      (jsonDecode(File('dart_defines/production.json').readAsStringSync())
              as Map)
          .cast<String, Object?>();

  bool? boolDefine(String name) => switch (defines[name]) {
    'true' || true => true,
    'false' || false => false,
    _ => null,
  };

  test('production.json holds only the production switches: no API '
      'override, no SOS/Razorpay-test/demo development flags', () {
    expect(defines, {'APP_ENV': 'production', 'EYYE24_DEMO': 'false'});
    expect(defines.containsKey('API_BASE_URL'), isFalse);
    expect(defines.containsKey('EYYE24_RAZORPAY_TEST'), isFalse);
  });

  group('a release build with production.json', () {
    final isProduction = defines['APP_ENV'] == 'production';
    final demoMode = resolveDemoMode(
      isProduction: isProduction,
      isReleaseBuild: true,
      demoFlag: boolDefine('EYYE24_DEMO'),
    );

    test('is production with demo mode off', () {
      expect(isProduction, isTrue);
      expect(demoMode, isFalse);
    });

    test('runs the LIVE SOS (Home: "Alerts your Safe Circle")', () {
      expect(
        resolveSosMode(
          isProduction: isProduction,
          sosApiFlag: boolDefine('EYYE24_SOS_API') ?? false,
          demoMode: demoMode,
        ),
        SosMode.live,
      );
    });

    test('pays through Razorpay with the backend key, never the demo', () {
      expect(
        resolvePaymentProvider(
          razorpayTestRequested: boolDefine('EYYE24_RAZORPAY_TEST') ?? false,
          isProduction: isProduction,
          isSupportedPlatform: true,
        ),
        PaymentProvider.razorpay,
      );
      // CHANGED 2026-12-08 (production hardening): live keys only (was
      // test or live).
      expect(allowedRazorpayKeyPrefixes(isProduction: isProduction), [
        'rzp_live_',
      ]);
    });
  });

  test('the earlier mistake: a release build WITHOUT production.json is '
      'not production, so SOS is unavailable and payments use the demo', () {
    const isProduction = false; // APP_ENV defaults to development
    final demoMode = resolveDemoMode(
      isProduction: isProduction,
      isReleaseBuild: true,
      demoFlag: null,
    );
    expect(
      resolveSosMode(
        isProduction: isProduction,
        sosApiFlag: false,
        demoMode: demoMode,
      ),
      SosMode.unavailable,
    );
    expect(
      resolvePaymentProvider(
        razorpayTestRequested: false,
        isProduction: isProduction,
        isSupportedPlatform: true,
      ),
      PaymentProvider.localDemo,
    );
  });

  group('compiled constants of THIS test binary', () {
    test('match production.json when it was passed, else development', () {
      const appEnvDefined = bool.hasEnvironment('APP_ENV');
      if (appEnvDefined) {
        expect(AppConfig.environment, defines['APP_ENV']);
        expect(AppConfig.isProduction, isTrue);
        expect(AppConfig.demoFeaturesEnabled, isFalse);
        expect(AppConfig.apiBaseUrl, 'https://eyye24.com/api/v1');
      } else {
        expect(AppConfig.environment, 'development');
      }
    });
  });
}
