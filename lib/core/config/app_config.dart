import 'package:flutter/foundation.dart';

/// Build-time environment configuration.
///
/// Values are supplied via `--dart-define` (or `--dart-define-from-file`)
/// at build/run time, with a sane default so the app works without extra
/// flags. Override with:
///   flutter run --dart-define=API_BASE_URL=https://other.example.com/api/v1
///
/// Documented base URL (per the OTP Authentication API doc): the doc's
/// individual "Full URL" examples contain a `eyye24.com.com` typo — that is
/// NOT used here. This is the documented base URL, not `.com.com`.
abstract final class AppConfig {
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://eyye24.com/api/v1',
  );

  static const String environment = String.fromEnvironment(
    'APP_ENV',
    defaultValue: 'development',
  );

  /// Whether the local client-demo features are on: features with no
  /// backend yet (SOS, map) run as
  /// clearly labelled on-device demos instead of "not connected" notices.
  /// Nothing in demo mode calls a production API.
  ///
  /// See [resolveDemoMode] for the rules. In short: on by default in
  /// debug/profile builds, OFF by default in release builds, and always off
  /// with `APP_ENV=production`. The client demo build opts in explicitly:
  ///   flutter build apk --release --dart-define-from-file=dart_defines/client_demo.json
  /// Read it through `demoModeProvider`, never directly, so tests can cover
  /// both behaviours.
  static bool get demoFeaturesEnabled => resolveDemoMode(
    isProduction: isProduction,
    isReleaseBuild: kReleaseMode,
    demoFlag: _demoFlagSet ? _demoFlag : null,
  );

  // Environment constructors are only reliable when evaluated as const.
  static const bool _demoFlagSet = bool.hasEnvironment('EYYE24_DEMO');
  static const bool _demoFlag = bool.fromEnvironment('EYYE24_DEMO');

  /// Sent as `app_version` in `POST /devices/register`. The project has no
  /// runtime package-info plugin, so this is a build-time value; keep the
  /// default equal to `version:` in pubspec.yaml (without the `+build`), or
  /// pass `--dart-define=APP_VERSION=x.y.z`.
  static const String appVersion = String.fromEnvironment(
    'APP_VERSION',
    defaultValue: '1.0.0',
  );

  /// The `EYYE24_NOTIFICATION_INBOX_API` define: the backend notification
  /// inbox (FCM-apis.txt APIs 4-7, 9). Ignored in production builds, which
  /// always use the inbox (see [resolveNotificationInboxEnabled]); in
  /// development it is OFF unless built with
  /// `--dart-define=EYYE24_NOTIFICATION_INBOX_API=true`.
  /// Read it through `notificationInboxApiEnabledProvider`.
  static const bool notificationInboxApiEnabled = bool.fromEnvironment(
    'EYYE24_NOTIFICATION_INBOX_API',
  );

  /// Whether Settings syncs the mapped notification categories with
  /// `GET/PATCH /notifications/preferences`. OFF unless built with
  /// `--dart-define=EYYE24_NOTIFICATION_PREFERENCES_API=true`, until the
  /// category-to-key mapping (`NotificationPreference.serverKey`) has been
  /// reviewed. Read it through `notificationPreferencesApiEnabledProvider`.
  static const bool notificationPreferencesApiEnabled = bool.fromEnvironment(
    'EYYE24_NOTIFICATION_PREFERENCES_API',
  );

  /// Whether `POST /families/{id}/safety-check` may be called. OFF unless
  /// built with `--dart-define=EYYE24_SAFETY_CHECK_API=true`: the endpoint
  /// is a proposed contract with an illustrative response, what `need_help`
  /// triggers is unknown, and nothing in the UI uses it yet.
  /// Read it through `safetyCheckApiEnabledProvider`.
  static const bool safetyCheckApiEnabled = bool.fromEnvironment(
    'EYYE24_SAFETY_CHECK_API',
  );

  /// Whether the SOS endpoints (`/families/{id}/sos...`, FCM-apis.txt APIs
  /// 10, 14-16) may be called. OFF unless built with
  /// `--dart-define=EYYE24_SOS_API=true`: a real SOS alerts real family
  /// members and the contract is proposed. Off, `/sos` is the local demo.
  /// Read it through `sosApiEnabledProvider`.
  static const bool sosApiEnabled = bool.fromEnvironment('EYYE24_SOS_API');

  /// Whether the Lost Phone screen lists the signed-in user's registered
  /// devices from `GET /devices`. OFF unless built with
  /// `--dart-define=EYYE24_DEVICE_LIST_API=true`: the response schema comes
  /// from one Postman response and the app's own call has not been verified
  /// against the real backend. With it off, Lost Phone keeps its sample
  /// preview. Read it through `deviceListApiEnabledProvider`.
  static const bool deviceListApiEnabled = bool.fromEnvironment(
    'EYYE24_DEVICE_LIST_API',
  );

  /// Whether live location (Phase 1: tracking status, GPS upload, sharing
  /// preferences and the family map — EYYE24_Location_Tracking_Phase1
  /// Postman collection) is used. ON by default: the routes are deployed.
  /// Build with `--dart-define=EYYE24_LOCATION_API=false` as a kill switch;
  /// the Map tab and Location settings then fall back to the demo /
  /// placeholder. Read it through `locationApiEnabledProvider`.
  static const bool locationApiEnabled = bool.fromEnvironment(
    'EYYE24_LOCATION_API',
    defaultValue: true,
  );

  /// Whether plan purchases go through Razorpay Standard Checkout in TEST
  /// MODE (backend order -> Razorpay Checkout -> backend signature
  /// verification -> backend subscription status). OFF unless built with
  /// `--dart-define=EYYE24_RAZORPAY_TEST=true`. Uses the verified
  /// `/create-order`, `/verify-payment`, `/payments/{id}/status` and
  /// `/subscriptions/current` endpoints (see docs/RAZORPAY_TEST_INTEGRATION
  /// .md). Off, purchases keep using the labelled local demo. Plans (and
  /// their backend IDs) always come from `GET /plans`.
  ///
  /// Never honoured with `APP_ENV=production`, and the app refuses any key
  /// that is not a `rzp_test_` key — there is no live-mode switch. For
  /// internal APK testing only: never set it for a Play Store or App Store
  /// build (see the doc's distribution section). Read it through
  /// `paymentProviderProvider`.
  static const bool razorpayTestEnabled = bool.fromEnvironment(
    'EYYE24_RAZORPAY_TEST',
  );

  static bool get isProduction => environment == 'production';

  static bool get isDevelopment => environment == 'development';
}

/// Decides whether demo features are on. Pure, so the release-safety rules
/// are unit-tested ([AppConfig.demoFeaturesEnabled] feeds it the real build
/// values).
///
///  1. `APP_ENV=production` -> always off, whatever `EYYE24_DEMO` says: a
///     production build can never ship fake SOS alerts, invitations or
///     sample data by accident.
///  2. Otherwise an explicit `EYYE24_DEMO=true|false` wins.
///  3. Otherwise on for debug/profile builds (day-to-day development) and
///     off for release builds, so an unflagged release binary is never a
///     demo build.
bool resolveDemoMode({
  required bool isProduction,
  required bool isReleaseBuild,
  required bool? demoFlag,
}) {
  if (isProduction) return false;
  return demoFlag ?? !isReleaseBuild;
}

/// Whether the notification inbox (`GET /notifications`, unread count,
/// mark read) is used. Pure, so the rule is tested for every combination.
///
///  1. `APP_ENV=production` -> always on: it is the only way a Safe Circle
///     member can see an SOS whose push did not arrive. The backend creates
///     an inbox record for every member on every SOS (verified live
///     2026-12-17 with a receiver account).
///  2. Otherwise the `EYYE24_NOTIFICATION_INBOX_API` define.
bool resolveNotificationInboxEnabled({
  required bool isProduction,
  required bool inboxFlag,
}) => isProduction || inboxFlag;
