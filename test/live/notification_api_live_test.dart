// REAL-BACKEND integration test for the notification inbox API. Unlike
// every other test in this project it sends real HTTP requests, so it is
// SKIPPED unless explicitly enabled with an authorized TEST account's
// Sanctum token, set in your own shell (never committed, never printed):
//
//   PowerShell:  $env:EYYE24_LIVE_ACCESS_TOKEN = '<test account token>'
//   bash:        export EYYE24_LIVE_ACCESS_TOKEN='<test account token>'
//   then:        flutter test test/live/notification_api_live_test.dart
//
// Optional:
//   EYYE24_LIVE_API_BASE_URL       default https://eyye24.com/api/v1
//   EYYE24_LIVE_ALLOW_MUTATIONS=true
//       also runs the calls that change the TEST account's own data: mark
//       one of its notifications read, and PATCH a preference to the value
//       it already has. Nothing here triggers SOS or sends notifications,
//       and acknowledge is never called (it needs a real actionable event).
//
// The token is only placed in the Authorization header. Test output shows
// pass/fail and the backend's own error messages, never the token.

import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/config/app_config.dart';
import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/network/api_client.dart';
import 'package:eyye24_app/core/network/interceptors/auth_interceptor.dart';
import 'package:eyye24_app/features/auth/data/auth_local_storage.dart';
import 'package:eyye24_app/features/notifications/data/notification_history_remote_data_source.dart';

class _MemoryAuthStorage implements AuthLocalStorage {
  _MemoryAuthStorage(this._token);

  final String _token;

  @override
  Future<String?> readAccessToken() async => _token;

  @override
  Future<String?> readTokenType() async => 'Bearer';

  @override
  Future<void> saveToken({required String accessToken, String? tokenType}) async {}

  @override
  Future<void> clear() async {}
}

NotificationRemoteDataSourceImpl _source(String token, String baseUrl) {
  final dio = Dio(
    BaseOptions(
      baseUrl: baseUrl,
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(seconds: 30),
    ),
  )..interceptors.add(AuthInterceptor(_MemoryAuthStorage(token)));
  return NotificationRemoteDataSourceImpl(ApiClient(dio: dio));
}

void main() {
  final env = Platform.environment;
  final token = env['EYYE24_LIVE_ACCESS_TOKEN']?.trim();
  final baseUrl = env['EYYE24_LIVE_API_BASE_URL']?.trim().isNotEmpty == true
      ? env['EYYE24_LIVE_API_BASE_URL']!.trim()
      : AppConfig.apiBaseUrl;
  final enabled = token != null && token.isNotEmpty;
  final mutations = env['EYYE24_LIVE_ALLOW_MUTATIONS'] == 'true';
  final skipLive = enabled
      ? false
      : 'Live backend test: set EYYE24_LIVE_ACCESS_TOKEN (test account) to run.';
  final skipMutations = !enabled
      ? skipLive
      : (mutations ? false : 'Set EYYE24_LIVE_ALLOW_MUTATIONS=true to run.');

  group('LIVE ${Uri.parse(baseUrl).host} notification API (read-only)', () {
    test('GET /notifications parses with the documented shape', () async {
      final page = await _source(token!, baseUrl).fetchPage(perPage: 5);
      expect(page.currentPage, 1);
      expect(page.perPage, greaterThan(0));
      expect(page.lastPage, greaterThanOrEqualTo(1));
      expect(page.total, greaterThanOrEqualTo(page.items.length));
    }, skip: skipLive);

    test('GET /notifications?unread_only=1 returns only unread items', () async {
      final page = await _source(token!, baseUrl).fetchPage(
        perPage: 20,
        unreadOnly: true,
      );
      expect(page.items.where((item) => item.isRead), isEmpty);
    }, skip: skipLive);

    test('GET /notifications/unread-count parses', () async {
      final count = await _source(token!, baseUrl).fetchUnreadCount();
      expect(count, greaterThanOrEqualTo(0));
    }, skip: skipLive);

    test('GET /notifications/preferences parses (keys reported as-is)', () async {
      final preferences = await _source(token!, baseUrl).fetchPreferences();
      expect(preferences.values, isNotEmpty);
    }, skip: skipLive);

    test('a rejected token is mapped to UnauthorizedException(401)', () async {
      final error = await _source('invalid-test-token', baseUrl)
          .fetchUnreadCount()
          .then<Object?>((_) => null, onError: (Object e) => e);
      expect(error, isA<UnauthorizedException>());
      expect((error as UnauthorizedException).statusCode, 401);
    }, skip: skipLive);
  });

  group('LIVE notification API (changes the TEST account\'s own data)', () {
    test('PATCH /notifications/{id}/read on the oldest unread notification', () async {
      final source = _source(token!, baseUrl);
      final unread = await source.fetchPage(perPage: 1, unreadOnly: true);
      if (unread.items.isEmpty) {
        markTestSkipped('The test account has no unread notification.');
        return;
      }
      final before = await source.fetchUnreadCount();
      final readAt = await source.markRead(unread.items.single.id);
      expect(readAt.year, greaterThanOrEqualTo(2026));
      expect(await source.fetchUnreadCount(), lessThan(before));
      // Repeating it is documented as an idempotent 200.
      await source.markRead(unread.items.single.id);
    }, skip: skipMutations);

    test('PATCH /notifications/preferences with the current value of one key '
        '(no effective change)', () async {
      final source = _source(token!, baseUrl);
      final current = await source.fetchPreferences();
      final key = current.values.keys.first;
      final updated = await source.updatePreferences({
        key: current.values[key]!,
      });
      expect(updated.values[key], current.values[key]);
    }, skip: skipMutations);
  });
}
