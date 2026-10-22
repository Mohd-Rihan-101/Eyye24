import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/config/app_config.dart';
import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/network/api_client.dart';
import 'package:eyye24_app/core/network/interceptors/auth_interceptor.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_providers.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/notifications/data/notification_history_remote_data_source.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/notification_center_controller.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/notification_providers.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/server_notification_preferences_controller.dart';

import '../auth/test_doubles.dart';
import 'notification_test_doubles.dart';

/// Answers every request from [routes] (path -> JSON body), records them.
class _Backend implements HttpClientAdapter {
  _Backend(this.routes);

  final Map<String, Object> routes;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final body = routes[options.uri.path];
    return ResponseBody.fromString(
      jsonEncode(body ?? {'message': 'Not found.'}),
      body == null ? 404 : 200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

const _api = '/api/v1';

void main() {
  test('the inbox and preferences APIs are OFF by default: no build calls '
      'the proposed endpoints unless their flags are set', () {
    expect(AppConfig.notificationInboxApiEnabled, isFalse);
    expect(AppConfig.notificationPreferencesApiEnabled, isFalse);

    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(notificationInboxApiEnabledProvider), isFalse);
    expect(container.read(notificationPreferencesApiEnabledProvider), isFalse);
    expect(container.read(notificationHistoryRemoteDataSourceProvider), isNull);
    expect(
      container.read(notificationPreferencesRemoteDataSourceProvider),
      isNull,
    );
    expect(
      container.read(notificationAcknowledgeRemoteDataSourceProvider),
      isNull,
    );
  });

  test('the inbox flag switches on the inbox and acknowledge providers, not '
      'preferences', () {
    final container = ProviderContainer(
      overrides: [notificationInboxApiEnabledProvider.overrideWithValue(true)],
    );
    addTearDown(container.dispose);

    final history = container.read(notificationHistoryRemoteDataSourceProvider);
    expect(history, isA<NotificationRemoteDataSourceImpl>());
    expect(
      container.read(notificationAcknowledgeRemoteDataSourceProvider),
      same(history),
    );
    expect(
      container.read(notificationPreferencesRemoteDataSourceProvider),
      isNull,
    );
  });

  test('the preferences flag switches on only the preferences provider', () {
    final container = ProviderContainer(
      overrides: [
        notificationPreferencesApiEnabledProvider.overrideWithValue(true),
      ],
    );
    addTearDown(container.dispose);

    expect(
      container.read(notificationPreferencesRemoteDataSourceProvider),
      isA<NotificationRemoteDataSourceImpl>(),
    );
    expect(container.read(notificationHistoryRemoteDataSourceProvider), isNull);
  });

  test(
    'switched on, a signed-in user\'s inbox and preferences load through '
    'the shared authenticated client (fake HTTP, not the real backend)',
    () async {
      final backend = _Backend({
        '$_api/notifications': {
          'success': true,
          'data': [
            {
              'id': 101,
              'type': 'family_invitation',
              'title': 'Family Invitation',
              'body': 'You have been invited to a Safe Circle.',
              'read_at': null,
              'created_at': '2026-10-18T10:00:00Z',
            },
          ],
          'meta': {
            'current_page': 1,
            'per_page': 20,
            'total': 1,
            'last_page': 1,
          },
        },
        '$_api/notifications/unread-count': {
          'success': true,
          'data': {'unread_count': 1},
        },
        '$_api/notifications/preferences': {
          'success': true,
          'data': {'family_invitation': true, 'join_request': false},
        },
      });
      final local = FakeAuthLocalStorage()
        ..token = 'test-token'
        ..tokenType = 'Bearer';
      final dio = Dio(BaseOptions(baseUrl: AppConfig.apiBaseUrl))
        ..httpClientAdapter = backend
        ..interceptors.add(AuthInterceptor(local));
      final container = ProviderContainer(
        overrides: [
          notificationInboxApiEnabledProvider.overrideWithValue(true),
          notificationPreferencesApiEnabledProvider.overrideWithValue(true),
          authLocalStorageProvider.overrideWithValue(local),
          authRemoteDataSourceProvider.overrideWithValue(
            FakeAuthRemoteDataSource(),
          ),
          authApiClientProvider.overrideWithValue(ApiClient(dio: dio)),
        ],
      );
      addTearDown(container.dispose);
      container
        ..listen(notificationCenterProvider, (_, _) {})
        ..listen(serverNotificationPreferencesProvider, (_, _) {});

      container
          .read(authSessionProvider.notifier)
          .setAuthenticated(
            user: testAuthUserComplete,
            isProfileComplete: true,
          );
      await pumpEventQueue();

      final center = container.read(notificationCenterProvider);
      expect(center.source, NotificationHistorySource.server);
      expect(center.items.single.id, '101');
      expect(center.unreadCount, 1);
      expect(container.read(serverNotificationPreferencesProvider).values, {
        'family_invitation': true,
        'join_request': false,
      });
      expect(backend.requests, isNotEmpty);
      for (final request in backend.requests) {
        expect(request.headers['Authorization'], 'Bearer test-token');
      }
    },
  );

  group('server notification preferences', () {
    Future<ProviderContainer> signedIn(
      FakeNotificationPreferencesRemoteDataSource? remote,
    ) async {
      final container = ProviderContainer(
        overrides: [
          notificationPreferencesRemoteDataSourceProvider.overrideWithValue(
            remote,
          ),
          authLocalStorageProvider.overrideWithValue(FakeAuthLocalStorage()),
          authRemoteDataSourceProvider.overrideWithValue(
            FakeAuthRemoteDataSource(),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(serverNotificationPreferencesProvider, (_, _) {});
      container
          .read(authSessionProvider.notifier)
          .setAuthenticated(
            user: testAuthUserComplete,
            isProfileComplete: true,
          );
      await pumpEventQueue();
      return container;
    }

    ServerNotificationPreferencesState stateOf(ProviderContainer c) =>
        c.read(serverNotificationPreferencesProvider);

    ServerNotificationPreferencesController controllerOf(ProviderContainer c) =>
        c.read(serverNotificationPreferencesProvider.notifier);

    test('switched off: nothing is loaded', () async {
      final c = await signedIn(null);
      expect(stateOf(c).values, isNull);
      expect(stateOf(c).isLoading, isFalse);
    });

    test('loads the server keys exactly as sent (no mapping)', () async {
      final remote = FakeNotificationPreferencesRemoteDataSource({
        'family_invitation': true,
        'subscription_reminder': false,
      });
      final c = await signedIn(remote);
      expect(stateOf(c).values, {
        'family_invitation': true,
        'subscription_reminder': false,
      });
    });

    test(
      'a change is sent alone and shown once the server confirms it',
      () async {
        final remote = FakeNotificationPreferencesRemoteDataSource({
          'family_invitation': true,
          'join_request': true,
        });
        final c = await signedIn(remote);

        await controllerOf(c).setEnabled('join_request', false);

        expect(remote.patches, [
          {'join_request': false},
        ]);
        expect(stateOf(c).values?['join_request'], isFalse);
        expect(stateOf(c).isSaving, isFalse);
      },
    );

    test('a rejected change (e.g. 422 for a mandatory key) keeps the old '
        'value and reports it', () async {
      final remote =
          FakeNotificationPreferencesRemoteDataSource({
              'family_invitation': true,
            })
            ..updateError = const ValidationException(
              'This preference cannot be changed.',
            );
      final c = await signedIn(remote);

      await controllerOf(c).setEnabled('family_invitation', false);

      expect(stateOf(c).values?['family_invitation'], isTrue);
      expect(stateOf(c).error, isNotNull);
      expect(stateOf(c).isSaving, isFalse);
    });

    test(
      'unknown keys, unchanged values and concurrent saves send nothing',
      () async {
        final remote = FakeNotificationPreferencesRemoteDataSource({
          'family_invitation': true,
          'join_request': true,
        });
        final c = await signedIn(remote);

        await controllerOf(c).setEnabled('sos_alerts', false);
        await controllerOf(c).setEnabled('family_invitation', true);
        final first = controllerOf(c).setEnabled('join_request', false);
        await controllerOf(c).setEnabled('family_invitation', false);
        await first;

        expect(remote.patches, [
          {'join_request': false},
        ]);
      },
    );

    test('a failed load reports an error; retry recovers', () async {
      final remote = FakeNotificationPreferencesRemoteDataSource({'a': true})
        ..fetchError = const NetworkException('offline');
      final c = await signedIn(remote);
      expect(stateOf(c).error, isNotNull);
      expect(stateOf(c).values, isNull);

      remote.fetchError = null;
      await controllerOf(c).load();
      expect(stateOf(c).values, {'a': true});
      expect(stateOf(c).error, isNull);
    });

    test('logout drops the previous user\'s preferences', () async {
      final remote = FakeNotificationPreferencesRemoteDataSource({'a': true});
      final c = await signedIn(remote);
      await c.read(authSessionProvider.notifier).expireSession();
      await pumpEventQueue();
      expect(stateOf(c).values, isNull);
    });
  });
}
