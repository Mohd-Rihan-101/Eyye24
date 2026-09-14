/// Build-time environment configuration.
///
/// Values are supplied via `--dart-define` (or `--dart-define-from-file`)
/// at build/run time so that no secrets or environment-specific values are
/// ever committed to source control.
///
/// Example:
///   flutter run --dart-define=API_BASE_URL=https://api.example.com --dart-define=APP_ENV=development
///
/// The real API base URL will be provided by the client and should never be
/// hardcoded here.
abstract final class AppConfig {
  static const String apiBaseUrl = String.fromEnvironment('API_BASE_URL');

  static const String environment = String.fromEnvironment(
    'APP_ENV',
    defaultValue: 'development',
  );

  static bool get isProduction => environment == 'production';

  static bool get isDevelopment => environment == 'development';
}
