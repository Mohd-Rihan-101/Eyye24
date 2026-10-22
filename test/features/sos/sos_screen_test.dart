import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/notification_providers.dart';
import 'package:eyye24_app/features/sos/presentation/providers/sos_api_providers.dart';
import 'package:eyye24_app/features/sos/presentation/providers/sos_demo_controller.dart';
import 'package:eyye24_app/features/sos/presentation/screens/sos_screen.dart';

import '../../support/demo_test_doubles.dart';
import '../family/family_test_doubles.dart';
import '../notifications/notification_test_doubles.dart';

late FakeFamilyRemoteDataSource remote;
late FakeLocalStore store;
late RecordingInterceptor api;
late FakeDeviceTokenRemoteDataSource devices;
late FakeLocalNotificationPresenter localNotifications;

/// Home stub → the real SOS screen, for a signed-in user with one family.
Widget _app({bool sosApi = false}) => ProviderScope(
  overrides: [
    ...familyTestOverrides(remote),
    localStoreProvider.overrideWithValue(store),
    recordApiCalls(api),
    sosApiEnabledProvider.overrideWithValue(sosApi),
    deviceTokenRemoteDataSourceProvider.overrideWithValue(devices),
    localNotificationPresenterProvider.overrideWithValue(localNotifications),
  ],
  child: MaterialApp.router(
    theme: AppTheme.light,
    routerConfig: GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => context.push('/sos'),
                child: const Text('OPEN SOS'),
              ),
            ),
          ),
        ),
        GoRoute(path: '/sos', builder: (context, state) => const SosScreen()),
      ],
    ),
  ),
);

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text));
  await tester.pump();
  await tester.tap(find.text(text));
  await tester.pump();
}

List<SosDemoRecord> _records(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(SosScreen)),
).read(sosDemoProvider);

void main() {
  setUp(() {
    remote = FakeFamilyRemoteDataSource([
      const FamilyGroup(id: '10', name: 'The Smiths', typeValue: 'home'),
    ]);
    store = FakeLocalStore();
    api = RecordingInterceptor();
    devices = FakeDeviceTokenRemoteDataSource();
    localNotifications = FakeLocalNotificationPresenter();
  });

  Future<void> open(WidgetTester tester, {bool sosApi = false}) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(sosApi: sosApi));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OPEN SOS'));
    await tester.pumpAndSettle();
  }

  testWidgets('a category is required before review', (tester) async {
    await open(tester);

    expect(find.textContaining('does not send an alert'), findsOneWidget);
    await _tap(tester, 'Review Alert');

    expect(find.text('Choose a category'), findsOneWidget);
    expect(find.text('Review your alert'), findsNothing);
  });

  testWidgets('compose → review → confirm → countdown → a result that says '
      'nothing was sent, with no backend call or notification', (
    tester,
  ) async {
    await open(tester);
    final fetchesBefore = remote.fetchCount;

    await _tap(tester, 'Medical');
    await tester.enterText(find.byType(TextField), 'Need help at home');
    await _tap(tester, 'The Smiths');
    await _tap(tester, 'Review Alert');

    expect(find.text('Review your alert'), findsOneWidget);
    expect(find.text('Medical'), findsOneWidget);
    expect(find.text('The Smiths'), findsOneWidget);
    expect(find.text('Need help at home'), findsOneWidget);

    // Confirming starts a cancelable countdown — nothing happens yet.
    await _tap(tester, 'Confirm Demo Alert');
    expect(find.text('3'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('2'), findsOneWidget);
    expect(_records(tester), isEmpty);

    await tester.pump(const Duration(seconds: 2));
    await tester.pump();

    expect(find.text('Demo complete'), findsOneWidget);
    expect(find.text('No alert was sent'), findsOneWidget);
    expect(find.textContaining('Nobody in your Safe Circle was notified'),
        findsOneWidget);
    expect(find.textContaining('Alert sent'), findsNothing);

    // The only effect: one local record.
    final record = _records(tester).single;
    expect(record.category, SosCategory.medical);
    expect(record.audience, 'The Smiths');
    expect(record.message, 'Need help at home');
    expect(store.values.keys.single, 'eyye24_local_sos_demo_1');

    expect(api.requests, isEmpty);
    expect(remote.createCalls, isEmpty);
    expect(remote.fetchCount, fetchesBefore);
    expect(devices.calls, isEmpty);
    expect(localNotifications.shown, isEmpty);

    await _tap(tester, 'Done');
    await tester.pumpAndSettle();
    expect(find.text('OPEN SOS'), findsOneWidget);
  });

  // The demo screen itself never uses the SOS API, whatever the flag says
  // (with the flag on, `/sos` shows SosLiveScreen instead — see
  // sos_live_flow_test.dart).
  testWidgets('the demo screen sends no HTTP request even with the SOS API '
      'flag on, and only records locally', (tester) async {
    await open(tester, sosApi: true);
    await _tap(tester, 'Medical');
    await _tap(tester, 'Review Alert');
    await _tap(tester, 'Confirm Demo Alert');
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();

    expect(find.text('No alert was sent'), findsOneWidget);
    expect(_records(tester), hasLength(1));
    expect(api.requests, isEmpty);
    expect(localNotifications.shown, isEmpty);
  });

  testWidgets('cancelling the countdown records nothing and returns to '
      'review', (tester) async {
    await open(tester);
    await _tap(tester, 'Fire');
    await _tap(tester, 'Review Alert');
    await _tap(tester, 'Confirm Demo Alert');
    await tester.pump(const Duration(seconds: 1));

    await _tap(tester, 'Cancel');
    await tester.pump(const Duration(seconds: 5));

    expect(find.text('Review your alert'), findsOneWidget);
    expect(find.text('Demo complete'), findsNothing);
    expect(_records(tester), isEmpty);
    expect(store.values, isEmpty);
  });

  testWidgets('Back from review edits the alert; a finished run is listed as '
      'a previous demo run', (tester) async {
    await open(tester);
    await _tap(tester, 'Accident');
    await _tap(tester, 'Review Alert');

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('What is the emergency?'), findsOneWidget);

    await _tap(tester, 'Review Alert');
    await _tap(tester, 'Confirm Demo Alert');
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    await _tap(tester, 'Run the demo again');
    await tester.pumpAndSettle();

    expect(find.text('Previous demo runs'), findsOneWidget);
    expect(find.textContaining('Accident · All my Safe Circles'), findsOneWidget);
  });

  testWidgets('small screen with large text does not overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 560);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await tester.tap(find.text('OPEN SOS'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await _tap(tester, 'Other');
    await _tap(tester, 'Review Alert');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await _tap(tester, 'Confirm Demo Alert');
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(find.text('Demo complete'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
