import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/network/api_client.dart';
import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/notification_providers.dart';
import 'package:eyye24_app/features/safety_reminder/data/safety_alert_settings_remote_data_source.dart';
import 'package:eyye24_app/features/safety_reminder/domain/safety_alert_setting.dart';
import 'package:eyye24_app/features/safety_reminder/presentation/providers/safety_alert_settings_controller.dart';
import 'package:eyye24_app/features/settings/presentation/screens/notification_settings_screen.dart';

import '../../support/demo_test_doubles.dart';
import '../family/family_test_doubles.dart';
import 'safety_reminder_test_doubles.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.status, this.body);

  final int status;
  final Object body;
  final List<String> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final bytes = await requestStream?.expand((chunk) => chunk).toList();
    requests.add(
      '${options.method} ${options.uri.path} ${utf8.decode(bytes ?? [])}'
          .trim(),
    );
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

(SafetyAlertSettingsRemoteDataSource, _Adapter) _source(
  Object body, [
  int status = 200,
]) {
  final adapter = _Adapter(status, body);
  final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'))
    ..httpClientAdapter = adapter;
  return (
    SafetyAlertSettingsRemoteDataSourceImpl(ApiClient(dio: dio)),
    adapter,
  );
}

Map<String, Object?> _body(Object? settings) => {
  'success': true,
  'data': {'settings': settings},
};

const _all = {
  SafetyAlertSetting.ringMyPhone: true,
  SafetyAlertSetting.loudMissedCheckIn: true,
  SafetyAlertSetting.atNight: false,
};

const _ring = 'Ring my phone when I miss a check-in';
const _loud = 'Alert me loudly when a circle member misses a check-in';
const _night = 'Allow loud alerts at night';

Future<void> _pump(
  WidgetTester tester,
  FakeSafetyAlertSettingsRemote remote,
) async {
  // Tall enough that the whole (lazily built) settings list is on screen.
  tester.view.physicalSize = const Size(1080, 4200);
  tester.view.devicePixelRatio = 1.5;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      ...familyTestOverrides(FakeFamilyRemoteDataSource()),
      localStoreProvider.overrideWithValue(FakeLocalStore()),
      recordApiCalls(RecordingInterceptor()),
      // A production build: the whole preferences API is off.
      notificationPreferencesRemoteDataSourceProvider.overrideWithValue(null),
      safetyAlertSettingsRemoteDataSourceProvider.overrideWithValue(remote),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.light,
        home: const NotificationSettingsScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Switch _switch(WidgetTester tester, String title) => tester.widget<Switch>(
  find.descendant(
    of: find.widgetWithText(MergeSemantics, title),
    matching: find.byType(Switch),
  ),
);

void main() {
  group('remote data source', () {
    test(
      'GET returns only what the server sent and ignores new keys',
      () async {
        final (source, adapter) = _source(
          _body({'safety_missed_loud': false, 'something_new': 'x'}),
        );
        expect(await source.fetch(), {
          SafetyAlertSetting.loudMissedCheckIn: false,
        });
        expect(adapter.requests, [
          'GET /api/v1/safety-reminder/alert-settings',
        ]);
      },
    );

    test('no settings is an empty map', () async {
      expect(
        await _source(_body(const <String, Object?>{})).$1.fetch(),
        isEmpty,
      );
    });

    test('PATCH sends one key and needs it confirmed', () async {
      final (source, adapter) = _source(_body({'safety_checkin_ring': false}));
      await source.update(SafetyAlertSetting.ringMyPhone, false);
      expect(adapter.requests, [
        'PATCH /api/v1/safety-reminder/alert-settings '
            '{"settings":{"safety_checkin_ring":false}}',
      ]);
      await expectLater(
        source.update(SafetyAlertSetting.ringMyPhone, true),
        throwsA(isA<ServerException>()),
      );
    });

    test('malformed replies are errors, never made-up values', () async {
      for (final body in <Object>[
        _body(const <Object?>[]),
        _body({'safety_checkin_ring': 'yes'}),
        {'success': false},
        {'success': true},
      ]) {
        await expectLater(
          _source(body).$1.fetch(),
          throwsA(isA<ServerException>()),
          reason: '$body',
        );
      }
    });
  });

  group('Settings → Notifications (preferences API off)', () {
    testWidgets('shows the switches the server returned, with its values', (
      tester,
    ) async {
      await _pump(tester, FakeSafetyAlertSettingsRemote(_all));
      expect(_switch(tester, _ring).value, isTrue);
      expect(_switch(tester, _loud).value, isTrue);
      expect(_switch(tester, _night).value, isFalse);
    });

    testWidgets('a switch the server leaves out is not shown', (tester) async {
      await _pump(
        tester,
        FakeSafetyAlertSettingsRemote({
          SafetyAlertSetting.loudMissedCheckIn: true,
          SafetyAlertSetting.atNight: false,
        }),
      );
      expect(find.text(_ring), findsNothing);
      expect(find.text(_loud), findsOneWidget);
    });

    testWidgets('nothing is shown when the features are off or the backend is '
        'older (404)', (tester) async {
      await _pump(tester, FakeSafetyAlertSettingsRemote());
      expect(find.text('Safety check-in alerts'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await _pump(
        tester,
        FakeSafetyAlertSettingsRemote()
          ..fetchError = const ServerException('Not found', statusCode: 404),
      );
      expect(find.text('Safety check-in alerts'), findsNothing);
      expect(
        find.byKey(const ValueKey('safety-alert-settings-load-error')),
        findsNothing,
      );
    });

    testWidgets('a failed load says so and Retry loads the switches', (
      tester,
    ) async {
      final remote = FakeSafetyAlertSettingsRemote(_all)
        ..fetchError = const NetworkException('offline');
      await _pump(tester, remote);
      expect(find.text(_ring), findsNothing);
      expect(
        find.byKey(const ValueKey('safety-alert-settings-load-error')),
        findsOneWidget,
      );

      remote.fetchError = null;
      await tester.tap(
        find.byKey(const ValueKey('safety-alert-settings-retry')),
      );
      await tester.pumpAndSettle();
      expect(find.text(_ring), findsOneWidget);
    });

    testWidgets('a change shows once the server confirms it', (tester) async {
      final remote = FakeSafetyAlertSettingsRemote(_all)
        ..updateGate = Completer<void>();
      await _pump(tester, remote);
      await tester.tap(find.text(_loud));
      await tester.pump();
      expect(_switch(tester, _loud).value, isTrue);
      expect(_switch(tester, _loud).onChanged, isNull);
      expect(_switch(tester, _ring).onChanged, isNull);

      remote.updateGate!.complete();
      await tester.pumpAndSettle();
      expect(remote.updates, [(SafetyAlertSetting.loudMissedCheckIn, false)]);
      expect(_switch(tester, _loud).value, isFalse);
      expect(_switch(tester, _loud).onChanged, isNotNull);
    });

    testWidgets('a failed change keeps the value and shows the error', (
      tester,
    ) async {
      final remote = FakeSafetyAlertSettingsRemote(_all)
        ..updateError = const ServerException('Broken', statusCode: 500);
      await _pump(tester, remote);
      await tester.tap(find.text(_ring));
      await tester.pumpAndSettle();
      expect(_switch(tester, _ring).value, isTrue);
      expect(
        find.byKey(const ValueKey('safety-alert-settings-save-error')),
        findsOneWidget,
      );
    });
  });
}
