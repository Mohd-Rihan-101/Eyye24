import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Local session storage boundary — UI/business logic never talks to
/// secure storage directly, only through this interface.
///
/// Stores only the access token (+ token type). Never stores the OTP or
/// any password, since this flow has neither.
abstract class AuthLocalStorage {
  Future<void> saveToken({required String accessToken, String? tokenType});
  Future<String?> readAccessToken();
  Future<String?> readTokenType();
  Future<void> clear();
}

/// Real implementation backed by `flutter_secure_storage` (Android
/// Keystore / iOS Keychain) — chosen because the project had no existing
/// secure storage and the access token is sensitive enough not to belong
/// in plain SharedPreferences.
class SecureAuthLocalStorage implements AuthLocalStorage {
  SecureAuthLocalStorage({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  static const _accessTokenKey = 'eyye24_access_token';
  static const _tokenTypeKey = 'eyye24_token_type';

  @override
  Future<void> saveToken({required String accessToken, String? tokenType}) async {
    await _storage.write(key: _accessTokenKey, value: accessToken);
    if (tokenType != null) {
      await _storage.write(key: _tokenTypeKey, value: tokenType);
    }
  }

  @override
  Future<String?> readAccessToken() => _storage.read(key: _accessTokenKey);

  @override
  Future<String?> readTokenType() => _storage.read(key: _tokenTypeKey);

  @override
  Future<void> clear() async {
    await _storage.delete(key: _accessTokenKey);
    await _storage.delete(key: _tokenTypeKey);
  }
}
