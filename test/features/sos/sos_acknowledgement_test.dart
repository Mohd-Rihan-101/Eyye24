import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_providers.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';
import 'package:eyye24_app/features/family/domain/family_member.dart';
import 'package:eyye24_app/features/location/presentation/providers/location_providers.dart';
import 'package:eyye24_app/features/notifications/data/notification_history_remote_data_source.dart';
import 'package:eyye24_app/features/notifications/data/sos_push_fallback.dart';
import 'package:eyye24_app/features/notifications/domain/app_notification.dart';
import 'package:eyye24_app/features/notifications/domain/notification_payload.dart';
import 'package:eyye24_app/features/notifications/domain/push_message.dart';
import 'package:eyye24_app/features/notifications/presentation/notification_tap_router.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/notification_center_controller.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/notification_providers.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/push_notification_controller.dart';
import 'package:eyye24_app/features/notifications/presentation/screens/notification_center_screen.dart';
import 'package:eyye24_app/features/notifications/presentation/widgets/home_alert_banners.dart';
import 'package:eyye24_app/features/sos/domain/own_active_sos.dart';
import 'package:eyye24_app/features/sos/domain/sos_alert.dart';
import 'package:eyye24_app/features/sos/domain/sos_live_location.dart';
import 'package:eyye24_app/features/sos/domain/sos_responses.dart';
import 'package:eyye24_app/features/sos/presentation/providers/own_active_sos_controller.dart';
import 'package:eyye24_app/features/sos/presentation/providers/sos_acknowledgement_events.dart';
import 'package:eyye24_app/features/sos/presentation/providers/sos_api_providers.dart';
import 'package:eyye24_app/features/sos/presentation/providers/sos_live_controllers.dart';
import 'package:eyye24_app/features/sos/presentation/providers/sos_live_location_controller.dart';
import 'package:eyye24_app/features/sos/presentation/screens/sos_alert_screen.dart';
import 'package:eyye24_app/features/sos/presentation/widgets/sos_responses_section.dart';

import '../../support/demo_test_doubles.dart';
import '../auth/test_doubles.dart';
import '../family/family_test_doubles.dart';
import '../location/location_test_doubles.dart';
import '../notifications/notification_test_doubles.dart';
import 'sos_test_doubles.dart';

// Who acknowledged the sender's SOS (docs/SOS_ACKNOWLEDGEMENT_VISIBILITY.md).
// `acknowledgements` / `recipient_count` are as in FCM-apis.txt API 14; an
// older backend sends neither.
// Fakes only: every test asserts the shared API client saw no request.

final _now = DateTime.utc(2026, 12, 19, 10);

Map<String, dynamic> _details({
  String sosId = '501',
  String triggeredBy = sosTestMe,
  String status = 'active',
  Map<String, dynamic> extra = const {},
}) => {
  'sos_id': int.parse(sosId),
  'family_id': 10,
  'triggered_by': int.parse(triggeredBy),
  'status': status,
  'message': 'Need help',
  'latitude': '28.4595',
  'longitude': '77.0266',
  'triggered_at': '2026-12-19T09:50:00Z',
  'resolved_at': null,
  ...extra,
};

SosAlert _alert({
  String triggeredBy = sosTestMe,
  String status = 'active',
  Map<String, dynamic> extra = const {},
}) => SosAlert.fromJson(
  _details(triggeredBy: triggeredBy, status: status, extra: extra),
);

const _ackPayload = {
  'type': 'sos_acknowledged',
  'sos_id': '501',
  'family_id': '10',
  'notification_id': '9002',
};

/// The new fields exactly as `SosController::show` sends them.
Map<String, dynamic> _acks(
  List<(int, String?)> members, {
  required int recipients,
}) => {
  'acknowledgements': [
    for (final (id, name) in members)
      {
        'user_id': id,
        'name': name,
        'acknowledged_at': '2026-12-19T09:58:00.000000Z',
      },
  ],
  'recipient_count': recipients,
};

late FakeFamilyRemoteDataSource families;
late FakeSosRemoteDataSource sos;
late FakeSosLocationRemoteDataSource locations;
late RecordingInterceptor api;

void main() {
  setUp(() {
    families = FakeFamilyRemoteDataSource([
      const FamilyGroup(id: '10', name: 'The Smiths', typeValue: 'home'),
    ]);
    sos = FakeSosRemoteDataSource()..details = _alert();
    locations = FakeSosLocationRemoteDataSource();
    api = RecordingInterceptor();
  });

  group('parser', () {
    test('an older backend (no acknowledgement fields): the alert '
        'parses, responses are not available', () {
      final alert = _alert();
      expect(alert.responses, isNull);
      expect(alert.hasLocation, isTrue);
      expect(
        sosResponsesSummary(alert.responses),
        'Responses are not available yet',
      );
    });

    test('the backend body: names, times and recipient_count', () {
      final responses = _alert(
        extra: _acks([(7, 'Rihan'), (8, null)], recipients: 3),
      ).responses!;
      expect(
        [for (final r in responses.acknowledgements) r.name],
        ['Rihan', null],
      );
      expect(
        responses.acknowledgements.first.acknowledgedAt,
        DateTime.utc(2026, 12, 19, 9, 58),
      );
      expect(responses.recipientCount, 3);
    });

    test('an empty circle: [] and recipient_count 0', () {
      final responses = _alert(extra: _acks([], recipients: 0)).responses!;
      expect(responses.recipientCount, 0);
      expect(sosResponsesSummary(responses), 'Nobody has acknowledged yet');
    });

    test('an empty array means the server says nobody has', () {
      final responses = _alert(extra: {'acknowledgements': []}).responses!;
      expect(responses.isEmpty, isTrue);
      expect(responses.recipientCount, isNull);
    });

    test('reads user_id (int or string), name, acknowledged_at and '
        'recipient_count; newest first; one entry per member', () {
      final responses = _alert(
        extra: {
          'acknowledgements': [
            {
              'user_id': 7,
              'name': ' Rihan ',
              'acknowledged_at': '2026-12-19T09:55:00Z',
            },
            {'user_id': '8', 'acknowledged_at': '2026-12-19T09:58:00Z'},
            {'user_id': 7, 'acknowledged_at': '2026-12-19T09:59:00Z'},
            {'user_id': 9, 'name': '', 'acknowledged_at': 'not a time'},
          ],
          'recipient_count': '3',
        },
      ).responses!;

      expect(
        [for (final r in responses.acknowledgements) r.userId],
        ['8', '7', '9'],
      );
      expect(responses.acknowledgements[1].name, 'Rihan');
      expect(
        responses.acknowledgements[1].acknowledgedAt,
        DateTime.utc(2026, 12, 19, 9, 55),
      );
      expect(responses.acknowledgements[2].name, isNull);
      expect(responses.acknowledgements[2].acknowledgedAt, isNull);
      expect(responses.recipientCount, 3);
    });

    for (final (name, value) in <(String, Object?)>[
      ('not a list', {'user_id': 7}),
      (
        'an item without user_id',
        [
          {'name': 'X'},
        ],
      ),
      ('an item that is not an object', ['7']),
    ]) {
      test('acknowledgements as $name: not available, never fails the '
          'alert', () {
        final alert = _alert(extra: {'acknowledgements': value});
        expect(alert.responses, isNull);
        expect(alert.sosId, '501');
      });
    }

    test('an unreadable or negative recipient_count is ignored', () {
      expect(
        _alert(
          extra: {'acknowledgements': [], 'recipient_count': -1},
        ).responses!.recipientCount,
        isNull,
      );
      expect(
        _alert(
          extra: {'acknowledgements': [], 'recipient_count': 'many'},
        ).responses!.recipientCount,
        isNull,
      );
    });

    test('a resolve keeps the responses the server reported', () {
      final alert = _alert(
        extra: {
          'acknowledgements': [
            {'user_id': 7},
          ],
        },
      );
      expect(alert.asResolved().responses!.count, 1);
    });
  });

  group('summary text', () {
    SosResponses some(int count, {int? total}) => SosResponses(
      acknowledgements: [
        for (var i = 0; i < count; i++) SosResponder(userId: '${i + 7}'),
      ],
      recipientCount: total,
    );

    test('none / some / all, with and without recipient_count', () {
      expect(sosResponsesSummary(null), 'Responses are not available yet');
      expect(sosResponsesSummary(some(0)), 'Nobody has acknowledged yet');
      expect(sosResponsesSummary(some(1)), '1 member has acknowledged');
      expect(sosResponsesSummary(some(2)), '2 members have acknowledged');
      expect(
        sosResponsesSummary(some(2, total: 3)),
        '2 of 3 members have acknowledged',
      );
      expect(
        sosResponsesSummary(some(3, total: 3)),
        '3 of 3 members have acknowledged',
      );
      expect(
        sosResponsesSummary(some(1, total: 1)),
        '1 of 1 member has acknowledged',
      );
    });

    test('a recipient_count below the list is not shown (never an '
        'impossible "3 of 2")', () {
      expect(
        sosResponsesSummary(some(3, total: 2)),
        '3 members have acknowledged',
      );
      expect(sosResponsesShort(some(3, total: 2)), '3 acknowledged');
    });

    test('short forms for the banner and Notifications', () {
      expect(sosResponsesShort(null), 'Responses not available yet');
      expect(sosResponsesShort(some(0)), 'No one has acknowledged yet');
      expect(sosResponsesShort(some(1, total: 3)), '1 of 3 acknowledged');
      expect(sosResponsesShort(some(2)), '2 acknowledged');
    });
  });

  group('names', () {
    const members = [
      FamilyMember(id: 'm1', displayName: 'Rihan', userId: '7'),
      FamilyMember(id: 'm2', displayName: FamilyMember.unnamed, userId: '8'),
    ];

    String name(SosResponder r, {List<FamilyMember>? from = members}) =>
        sosResponderName(r, members: from, myUserId: '1');

    test('the Safe Circle name first, then the server name, then the '
        'fallback; never invented', () {
      expect(name(const SosResponder(userId: '7', name: 'Other')), 'Rihan');
      expect(name(const SosResponder(userId: '8', name: 'Server')), 'Server');
      expect(name(const SosResponder(userId: '8')), sosResponderFallbackName);
      expect(name(const SosResponder(userId: '9')), sosResponderFallbackName);
      expect(
        name(const SosResponder(userId: '7'), from: null),
        sosResponderFallbackName,
      );
      expect(name(const SosResponder(userId: '1')), 'You');
    });
  });

  group('notifications plumbing', () {
    test('sos_acknowledged: an SOS update (not urgent); a tap opens '
        'that alert', () {
      final payload = NotificationPayload.fromData(_ackPayload);
      expect(payload.type, NotificationType.sosAcknowledged);
      expect(
        AppNotificationCategory.fromType(payload.type),
        AppNotificationCategory.sosAcknowledged,
      );
      expect(resolveNotificationDestination(payload, sosApiEnabled: true), (
        route: RoutePaths.home,
        pushed: RoutePaths.sosAlertFor('10', '501'),
      ));
      expect(resolveNotificationDestination(payload, sosApiEnabled: false), (
        route: RoutePaths.home,
        pushed: null,
      ));
    });

    test('inbox records: each unread sos_acknowledged record signals once; '
        'read records and other types do not', () {
      final container = ProviderContainer(
        overrides: familyTestOverrides(families),
      );
      addTearDown(container.dispose);
      final events = <SosAcknowledgementEvent?>[];
      container.listen(
        sosAcknowledgementEventsProvider,
        (_, next) => events.add(next),
      );
      AppNotification record(int id, String type, {String? readAt}) =>
          parseServerNotification({
            'id': id,
            'type': type,
            'title': 'T',
            'body': 'B',
            'data': {'sos_id': '501', 'family_id': '10'},
            'read_at': readAt,
            'created_at': '2026-12-19T10:00:00Z',
          });
      final notifier = container.read(
        sosAcknowledgementEventsProvider.notifier,
      );

      notifier.reportInbox([
        record(1, 'sos_acknowledged'),
        record(2, 'sos_acknowledged', readAt: '2026-12-19T10:01:00Z'),
        record(3, 'sos'),
      ]);
      notifier.reportInbox([record(1, 'sos_acknowledged')]);

      expect(events, hasLength(1));
      expect(events.single!.key, (familyId: '10', sosId: '501'));
    });

    test('a push without valid ids signals nothing', () {
      final container = ProviderContainer(
        overrides: familyTestOverrides(families),
      );
      addTearDown(container.dispose);
      container
          .read(sosAcknowledgementEventsProvider.notifier)
          .report(
            NotificationPayload.fromData({
              'type': 'sos_acknowledged',
              'sos_id': 'abc',
              'family_id': '10',
            }),
          );
      expect(container.read(sosAcknowledgementEventsProvider), isNull);
    });
  });

  group('push (foreground)', () {
    late FakePushMessagingClient messaging;
    late FakeLocalNotificationPresenter local;
    late ProviderContainer container;

    Future<void> start() async {
      messaging = FakePushMessagingClient();
      local = FakeLocalNotificationPresenter();
      container = ProviderContainer(
        overrides: [
          authRemoteDataSourceProvider.overrideWithValue(
            FakeAuthRemoteDataSource(),
          ),
          authLocalStorageProvider.overrideWithValue(FakeAuthLocalStorage()),
          localStoreProvider.overrideWithValue(FakeLocalStore()),
          pushMessagingClientProvider.overrideWithValue(messaging),
          localNotificationPresenterProvider.overrideWithValue(local),
          deviceTokenRemoteDataSourceProvider.overrideWithValue(
            FakeDeviceTokenRemoteDataSource(),
          ),
          notificationTapRouterProvider.overrideWithValue(RecordingTapRouter()),
          pushClockProvider.overrideWithValue(() => _now),
        ],
      );
      addTearDown(container.dispose);
      await container.read(pushNotificationControllerProvider.notifier).start();
      container
          .read(authSessionProvider.notifier)
          .setAuthenticated(
            user: testAuthUserComplete,
            isProfileComplete: true,
          );
      await pumpEventQueue();
    }

    SosAcknowledgementEvent? event() =>
        container.read(sosAcknowledgementEventsProvider);

    test('data-only: shown with fixed app text on the general channel, and '
        'the alert is reloaded', () async {
      await start();
      messaging.emitForeground(
        const PushMessage(messageId: 'a1', data: _ackPayload),
      );
      await pumpEventQueue();

      final shown = local.shown.single;
      expect(shown.channel, AppNotificationChannel.general);
      expect(shown.title, sosAcknowledgedFallbackTitle);
      expect(shown.body, sosAcknowledgedFallbackBody);
      expect(
        NotificationPayload.tryDecode(shown.payload)!.type,
        NotificationType.sosAcknowledged,
      );
      expect(event()!.key, (familyId: '10', sosId: '501'));
    });

    test("with the server's title/body: shown as sent and listed; the "
        'alert is reloaded', () async {
      await start();
      messaging.emitForeground(
        const PushMessage(
          messageId: 'a2',
          title: 'SOS acknowledged',
          body: 'A Safe Circle member has seen your SOS alert.',
          data: _ackPayload,
        ),
      );
      await pumpEventQueue();

      expect(local.shown.single.title, 'SOS acknowledged');
      expect(local.shown.single.channel, AppNotificationChannel.general);
      expect(
        container.read(notificationCenterProvider).items.single.title,
        'SOS acknowledged',
      );
      expect(event(), isNotNull);
    });

    test(
      'addressed to another account: nothing shown, nothing reloaded',
      () async {
        await start();
        messaging.emitForeground(
          const PushMessage(
            messageId: 'a3',
            data: {..._ackPayload, 'recipient_user_id': '2'},
          ),
        );
        await pumpEventQueue();
        expect(local.shown, isEmpty);
        expect(event(), isNull);
      },
    );

    test('the receiver path is unchanged: a data-only SOS still uses the '
        'SOS channel and its own text', () async {
      await start();
      messaging.emitForeground(
        const PushMessage(
          messageId: 's1',
          data: {'type': 'sos', 'sos_id': '24', 'family_id': '29'},
        ),
      );
      await pumpEventQueue();
      expect(local.shown.single.channel, AppNotificationChannel.sosAlerts);
      expect(local.shown.single.title, sosFallbackTitle);
      expect(event(), isNull);
    });
  });

  group('sender alert screen', () {
    Widget app({List<Override> extra = const []}) => ProviderScope(
      overrides: [
        ...familyTestOverrides(families),
        localStoreProvider.overrideWithValue(FakeLocalStore()),
        recordApiCalls(api),
        sosApiEnabledProvider.overrideWithValue(true),
        sosRemoteDataSourceProvider.overrideWithValue(sos),
        sosLocationRemoteDataSourceProvider.overrideWithValue(locations),
        // No platform location plugin in tests: granted, but no fix.
        deviceLocationServiceProvider.overrideWithValue(
          FakeDeviceLocationService(),
        ),
        mapsApiKeyConfiguredProvider.overrideWith((ref) async => false),
        notificationClockProvider.overrideWithValue(() => _now),
        ownSosClockProvider.overrideWithValue(() => _now),
        ...extra,
      ],
      child: MaterialApp.router(
        theme: AppTheme.light,
        routerConfig: GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (context, state) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () =>
                        context.push(RoutePaths.sosAlertFor('10', '501')),
                    child: const Text('OPEN'),
                  ),
                ),
              ),
            ),
            GoRoute(
              path: RoutePaths.sosAlert,
              builder: (context, state) => SosAlertScreen(
                familyId: state.pathParameters['familyId']!,
                sosId: state.pathParameters['sosId']!,
              ),
            ),
          ],
        ),
      ),
    );

    Future<void> open(WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      await tester.tap(find.text('OPEN'));
      await tester.pumpAndSettle();
    }

    ProviderContainer containerOf(WidgetTester tester) =>
        ProviderScope.containerOf(tester.element(find.byType(SosAlertScreen)));

    Future<void> wait(WidgetTester tester, Duration duration) async {
      await tester.pump(duration);
      await tester.pumpAndSettle();
    }

    tearDown(() => expect(api.requests, isEmpty));

    testWidgets("an older backend: 'Responses are not available yet' (never "
        "'nobody has acknowledged')", (tester) async {
      await open(tester);
      expect(
        find.byKey(const ValueKey('sos-responses-section')),
        findsOneWidget,
      );
      expect(find.text('Responses are not available yet'), findsOneWidget);
      expect(find.text('Nobody has acknowledged yet'), findsNothing);

      // Still so after a refresh, without an error.
      await wait(tester, const Duration(seconds: 15));
      expect(sos.detailCalls, hasLength(2));
      expect(find.text('Responses are not available yet'), findsOneWidget);
      expect(find.text('Could not check responses'), findsNothing);
    });

    testWidgets('one of two members: "1 of 2" and the name the server sent', (
      tester,
    ) async {
      sos.details = _alert(extra: _acks([(7, 'Rihan')], recipients: 2));
      await open(tester);
      expect(find.text('1 of 2 members have acknowledged'), findsOneWidget);
      expect(find.text('Rihan acknowledged · 2 min ago'), findsOneWidget);
    });

    testWidgets('fewer than before (a member left the circle): the newest '
        'answer replaces the list and both numbers', (tester) async {
      sos.details = _alert(
        extra: _acks([(8, 'Asha'), (7, 'Rihan')], recipients: 3),
      );
      await open(tester);
      final container = containerOf(tester);
      container
          .read(ownActiveSosProvider.notifier)
          .remember(_alert(), userId: 1);
      expect(find.text('2 of 3 members have acknowledged'), findsOneWidget);

      sos.details = _alert(extra: _acks([(7, 'Rihan')], recipients: 2));
      await wait(tester, const Duration(seconds: 15));
      expect(find.text('1 of 2 members have acknowledged'), findsOneWidget);
      expect(find.textContaining('Rihan acknowledged'), findsOneWidget);
      expect(find.textContaining('Asha'), findsNothing);
      expect(
        container.read(ownActiveSosProvider).single.responseLine,
        '1 of 2 acknowledged',
      );

      sos.details = _alert(extra: _acks([], recipients: 1));
      await wait(tester, const Duration(seconds: 15));
      expect(find.text('Nobody has acknowledged yet'), findsOneWidget);
      expect(find.textContaining('Rihan'), findsNothing);
    });

    testWidgets('responses every 15 s and the live location every 20 s, side '
        'by side', (tester) async {
      await open(tester);
      expect(sos.detailCalls, hasLength(1));
      expect(locations.statusCalls, 1);
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(sos.detailCalls, hasLength(5));
      expect(locations.statusCalls, 4);
    });

    for (final (name, error) in <(String, Object)>[
      ('403', const UnauthorizedException('no', statusCode: 403)),
      ('404', const ServerException('gone', statusCode: 404)),
    ]) {
      testWidgets('access lost, noticed by the 15 s refresh ($name): the '
          'alert and its location leave the screen, the banner goes, nothing '
          'is asked again', (tester) async {
        locations.points = [
          SosLocationPoint(
            latitude: 28.5,
            longitude: 77.2,
            accuracy: 12,
            recordedAt: _now,
          ),
        ];
        sos.details = _alert(extra: _acks([(7, 'Rihan')], recipients: 2));
        await open(tester);
        final container = containerOf(tester);
        const key = (familyId: '10', sosId: '501');
        container
            .read(ownActiveSosProvider.notifier)
            .remember(_alert(), userId: 1);
        expect(container.read(sosLiveLocationProvider(key)).location, isNotNull);

        sos.detailsError = error;
        await wait(tester, const Duration(seconds: 15));

        expect(find.textContaining('no longer available to you'), findsOneWidget);
        expect(find.text('This SOS is active.'), findsNothing);
        expect(find.textContaining('Rihan'), findsNothing);
        expect(container.read(sosAlertProvider(key)).alert, isNull);
        expect(container.read(sosLiveLocationProvider(key)).location, isNull);
        expect(container.read(ownActiveSosProvider), isEmpty);

        final calls = sos.detailCalls.length;
        final statusCalls = locations.statusCalls;
        await wait(tester, const Duration(minutes: 2));
        expect(sos.detailCalls, hasLength(calls));
        expect(locations.statusCalls, statusCalls);
      });
    }

    testWidgets('a refresh that started before Resolve and answers after it is '
        'discarded: never active again', (tester) async {
      sos.detailsAfterResolve = _alert(status: 'resolved');
      await open(tester);

      final gate = sos.detailsGate = Completer<void>();
      await tester.pump(const Duration(seconds: 15));
      expect(sos.detailCalls, hasLength(2));
      sos.detailsGate = null;

      await tester.tap(find.text("I'm Safe — Resolve"));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Resolve'));
      await tester.pumpAndSettle();
      expect(find.text('This SOS has been resolved.'), findsOneWidget);

      gate.complete(); // "active", from before the resolve
      await tester.pumpAndSettle();
      expect(find.text('This SOS has been resolved.'), findsOneWidget);
      expect(find.text('This SOS is active.'), findsNothing);
      const key = (familyId: '10', sosId: '501');
      expect(
        containerOf(tester).read(sosAlertProvider(key)).isRefreshing,
        isFalse,
      );

      final calls = sos.detailCalls.length;
      await wait(tester, const Duration(minutes: 2));
      expect(sos.detailCalls, hasLength(calls));
    });

    testWidgets('a late refresh that fails after Resolve reports no error', (
      tester,
    ) async {
      sos.detailsAfterResolve = _alert(status: 'resolved');
      await open(tester);

      final gate = sos.detailsGate = Completer<void>();
      sos.detailsError = const NetworkException('offline');
      await tester.pump(const Duration(seconds: 15));
      sos.detailsGate = null;
      sos.detailsError = null;

      await tester.tap(find.text("I'm Safe — Resolve"));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Resolve'));
      await tester.pumpAndSettle();
      gate.complete();
      await tester.pumpAndSettle();

      expect(find.text('This SOS has been resolved.'), findsOneWidget);
      expect(find.text('Could not check responses'), findsNothing);
    });

    testWidgets('a late refresh never brings back an alert whose access was '
        'lost meanwhile', (tester) async {
      await open(tester);
      const key = (familyId: '10', sosId: '501');
      final container = containerOf(tester);

      final gate = sos.detailsGate = Completer<void>();
      await tester.pump(const Duration(seconds: 15));
      sos.detailsGate = null;
      sos.detailsError = const UnauthorizedException('no', statusCode: 403);
      await container.read(sosAlertProvider(key).notifier).load();
      gate.complete();
      await tester.pumpAndSettle();

      expect(container.read(sosAlertProvider(key)).alert, isNull);
      expect(find.textContaining('no longer available to you'), findsOneWidget);
    });

    testWidgets("the server's empty list: 'Nobody has acknowledged yet'", (
      tester,
    ) async {
      sos.details = _alert(extra: {'acknowledgements': []});
      await open(tester);
      expect(find.text('Nobody has acknowledged yet'), findsOneWidget);
      expect(find.text('Responses are not available yet'), findsNothing);
    });

    testWidgets('acknowledgements: the count from recipient_count, real '
        'names from the Safe Circle, and times', (tester) async {
      families.membersByFamily['10'] = const [
        FamilyMember(id: 'm1', displayName: 'Rihan', userId: '7'),
      ];
      sos.details = _alert(
        extra: {
          'acknowledgements': [
            {'user_id': 7, 'acknowledged_at': '2026-12-19T09:58:00Z'},
            {'user_id': 8},
          ],
          'recipient_count': 3,
        },
      );
      await open(tester);

      expect(find.text('2 of 3 members have acknowledged'), findsOneWidget);
      expect(find.text('Rihan acknowledged · 2 min ago'), findsOneWidget);
      expect(
        find.text('$sosResponderFallbackName acknowledged'),
        findsOneWidget,
      );
    });

    testWidgets('no recipient_count: "N members", not an estimate from the '
        'member list', (tester) async {
      families.membersByFamily['10'] = const [
        FamilyMember(id: 'm1', displayName: 'Rihan', userId: '7'),
        FamilyMember(id: 'm2', displayName: 'Asha', userId: '1'),
        FamilyMember(id: 'm3', displayName: 'Ravi', userId: '9'),
      ];
      sos.details = _alert(
        extra: {
          'acknowledgements': [
            {'user_id': 7},
          ],
        },
      );
      await open(tester);
      expect(find.text('1 member has acknowledged'), findsOneWidget);
      expect(find.textContaining(' of '), findsNothing);
    });

    testWidgets('only the sender sees responses', (tester) async {
      sos.details = _alert(
        triggeredBy: '7',
        extra: {
          'acknowledgements': [
            {'user_id': 8, 'name': 'Someone'},
          ],
        },
      );
      await open(tester);
      expect(find.byKey(const ValueKey('sos-responses-section')), findsNothing);
      expect(find.textContaining('Someone'), findsNothing);
    });

    testWidgets('live: reloaded every 15 s while open; a new acknowledgement '
        'appears; polling stops when the screen closes', (tester) async {
      await open(tester);
      expect(sos.detailCalls, ['501']);

      await wait(tester, const Duration(seconds: 14));
      expect(sos.detailCalls, hasLength(1));

      sos.details = _alert(
        extra: {
          'acknowledgements': [
            {'user_id': 7, 'name': 'Rihan'},
          ],
          'recipient_count': 3,
        },
      );
      await wait(tester, const Duration(seconds: 1));
      expect(sos.detailCalls, hasLength(2));
      expect(find.text('1 of 3 members have acknowledged'), findsOneWidget);
      expect(find.text('Rihan acknowledged'), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await wait(tester, const Duration(minutes: 2));
      expect(sos.detailCalls, hasLength(2));
    });

    testWidgets('polling stops once the sender resolves', (tester) async {
      sos.detailsAfterResolve = _alert(status: 'resolved');
      await open(tester);
      await tester.tap(find.text("I'm Safe — Resolve"));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Resolve'));
      await tester.pumpAndSettle();
      expect(find.text('This SOS has been resolved.'), findsOneWidget);
      final calls = sos.detailCalls.length;

      await wait(tester, const Duration(minutes: 2));
      expect(sos.detailCalls, hasLength(calls));
    });

    testWidgets("a receiver's open alert is not polled", (tester) async {
      sos.details = _alert(triggeredBy: '7');
      await open(tester);
      await wait(tester, const Duration(minutes: 1));
      expect(sos.detailCalls, ['501']);
    });

    testWidgets('a failed reload: "Could not check responses" + Retry, no '
        'list (never stale or fake); backoff; Retry recovers', (tester) async {
      sos.details = _alert(
        extra: {
          'acknowledgements': [
            {'user_id': 7, 'name': 'Rihan'},
          ],
        },
      );
      await open(tester);
      expect(find.text('Rihan acknowledged'), findsOneWidget);

      sos.detailsError = const NetworkException('offline');
      await wait(tester, const Duration(seconds: 15));
      expect(sos.detailCalls, hasLength(2));
      expect(find.text('Could not check responses'), findsOneWidget);
      expect(find.text('Rihan acknowledged'), findsNothing);
      // The alert itself stays.
      expect(find.text('This SOS is active.'), findsOneWidget);

      // Backoff: the next try is 30 s later, not 15.
      await wait(tester, const Duration(seconds: 15));
      expect(sos.detailCalls, hasLength(2));
      await wait(tester, const Duration(seconds: 15));
      expect(sos.detailCalls, hasLength(3));

      sos.detailsError = null;
      await tester.tap(find.byKey(const ValueKey('sos-responses-retry')));
      await tester.pumpAndSettle();
      expect(sos.detailCalls, hasLength(4));
      expect(find.text('Could not check responses'), findsNothing);
      expect(find.text('Rihan acknowledged'), findsOneWidget);
    });

    testWidgets('an acknowledgement push for this alert reloads it at once', (
      tester,
    ) async {
      await open(tester);
      sos.details = _alert(
        extra: {
          'acknowledgements': [
            {'user_id': 7, 'name': 'Rihan'},
          ],
        },
      );
      containerOf(tester)
          .read(sosAcknowledgementEventsProvider.notifier)
          .report(NotificationPayload.fromData(_ackPayload));
      await tester.pumpAndSettle();

      expect(sos.detailCalls, hasLength(2));
      expect(find.text('Rihan acknowledged'), findsOneWidget);

      // Another alert's push: no reload.
      containerOf(tester)
          .read(sosAcknowledgementEventsProvider.notifier)
          .report(
            NotificationPayload.fromData({..._ackPayload, 'sos_id': '777'}),
          );
      await tester.pumpAndSettle();
      expect(sos.detailCalls, hasLength(2));
    });

    testWidgets('in the background polling pauses; coming back reloads at '
        'once', (tester) async {
      await open(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await wait(tester, const Duration(minutes: 1));
      expect(sos.detailCalls, ['501']);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(sos.detailCalls, ['501', '501']);

      // Polling runs again.
      await wait(tester, const Duration(seconds: 15));
      expect(sos.detailCalls, hasLength(3));
    });

    testWidgets('the own-SOS banner data follows the screen', (tester) async {
      await open(tester);
      final container = containerOf(tester);
      container
          .read(ownActiveSosProvider.notifier)
          .remember(_alert(), userId: 1);
      sos.details = _alert(
        extra: {
          'acknowledgements': [
            {'user_id': 7},
          ],
          'recipient_count': 2,
        },
      );
      await wait(tester, const Duration(seconds: 15));
      expect(
        container.read(ownActiveSosProvider).single.responseLine,
        '1 of 2 acknowledged',
      );
    });
  });

  group('Home banner and Notifications summary', () {
    OwnActiveSosEntry entry({
      OwnSosCheck check = OwnSosCheck.active,
      SosResponses? responses,
    }) => OwnActiveSosEntry(
      OwnActiveSos(
        sosId: '501',
        familyId: '10',
        userId: 1,
        triggeredAt: DateTime.utc(2026, 12, 19, 9, 50),
        circleName: 'The Smiths',
      ),
      check,
      responses: responses,
    );

    const one = SosResponses(
      acknowledgements: [SosResponder(userId: '7')],
      recipientCount: 3,
    );

    test('the banner says the short summary above the usual text', () {
      expect(
        HomeAlertBanners.ownSosBannerMessage([entry(responses: one)]),
        '1 of 3 acknowledged\n'
        'In The Smiths. Tap to open it and mark yourself safe.',
      );
      expect(
        HomeAlertBanners.ownSosBannerMessage([
          entry(responses: const SosResponses(acknowledgements: [])),
        ]),
        'No one has acknowledged yet\n'
        'In The Smiths. Tap to open it and mark yourself safe.',
      );
      expect(
        HomeAlertBanners.ownSosBannerMessage([entry()]),
        'Responses not available yet\n'
        'In The Smiths. Tap to open it and mark yourself safe.',
      );
    });

    test('the summary comes first, then the live location notice', () {
      expect(
        HomeAlertBanners.ownSosBannerMessage([
          entry(responses: one),
        ], sharingLocation: true),
        '1 of 3 acknowledged\n'
        'In The Smiths. Your live location is being shared. '
        'Tap to open it and mark yourself safe.',
      );
    });

    test('while checking or after a failed check: no response claim', () {
      for (final check in [OwnSosCheck.checking, OwnSosCheck.couldNotCheck]) {
        expect(
          HomeAlertBanners.ownSosBannerMessage([
            entry(check: check, responses: one),
          ]),
          'In The Smiths. Tap to open it and mark yourself safe.',
        );
        expect(
          ownSosNotification(entry(check: check, responses: one)).message,
          'Tap to open it and mark yourself safe.',
        );
      }
    });

    test('the Notifications item says the same summary', () {
      expect(
        ownSosNotification(entry(responses: one)).message,
        '1 of 3 acknowledged. Tap to open it and mark yourself safe.',
      );
    });

    test('an acknowledgement signal re-checks the own SOS at once (even '
        'one raised moments ago); responses are kept in memory only', () async {
      final store = FakeLocalStore();
      final container = ProviderContainer(
        overrides: [
          ...familyTestOverrides(families),
          localStoreProvider.overrideWithValue(store),
          recordApiCalls(api),
          sosApiEnabledProvider.overrideWithValue(true),
          sosRemoteDataSourceProvider.overrideWithValue(sos),
          ownSosClockProvider.overrideWithValue(() => _now),
        ],
      );
      addTearDown(container.dispose);
      container.listen(ownActiveSosProvider, (_, _) {});
      await pumpEventQueue();
      container
          .read(ownActiveSosProvider.notifier)
          .remember(_alert(), userId: 1);
      await pumpEventQueue();
      expect(sos.detailCalls, isEmpty);

      sos.details = _alert(
        extra: {
          'acknowledgements': [
            {'user_id': 7},
          ],
        },
      );
      container
          .read(sosAcknowledgementEventsProvider.notifier)
          .report(NotificationPayload.fromData(_ackPayload));
      await pumpEventQueue();

      expect(sos.detailCalls, ['501']);
      expect(
        container.read(ownActiveSosProvider).single.responseLine,
        '1 acknowledged',
      );
      final saved = store.values[OwnActiveSosController.storageKey(1)]!;
      expect(saved, isNot(contains('acknowledg')));
      expect(api.requests, isEmpty);
    });

    testWidgets('the Notifications "Your SOS" item shows the summary', (
      tester,
    ) async {
      final container = ProviderContainer(
        overrides: [
          ...familyTestOverrides(families),
          localStoreProvider.overrideWithValue(FakeLocalStore()),
          recordApiCalls(api),
          sosApiEnabledProvider.overrideWithValue(true),
          sosRemoteDataSourceProvider.overrideWithValue(sos),
          ownSosClockProvider.overrideWithValue(() => _now),
        ],
      );
      addTearDown(container.dispose);
      container
          .read(ownActiveSosProvider.notifier)
          .remember(_alert(), userId: 1, circleName: 'The Smiths');
      container
          .read(ownActiveSosProvider.notifier)
          .reportStatus(
            _alert(
              extra: {
                'acknowledgements': [
                  {'user_id': 7},
                ],
                'recipient_count': 3,
              },
            ),
          );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const NotificationCenterScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(
          '1 of 3 acknowledged. Tap to open it and mark yourself safe.',
        ),
        findsOneWidget,
      );
      expect(api.requests, isEmpty);
    });
  });
}
