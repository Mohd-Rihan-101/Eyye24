import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';
import 'package:eyye24_app/features/location/domain/location_access.dart';
import 'package:eyye24_app/features/location/presentation/providers/location_tracking_controller.dart';
import 'package:eyye24_app/features/location/presentation/providers/location_tracking_state.dart';
import 'package:eyye24_app/features/location/domain/location_tracking_status.dart';
import 'package:eyye24_app/features/location/presentation/screens/live_location_settings_view.dart';
import 'package:eyye24_app/features/notifications/domain/push_message.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/notification_providers.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/push_notification_controller.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/push_notification_state.dart';
import 'package:eyye24_app/features/notifications/presentation/widgets/home_alert_banners.dart';
import 'package:eyye24_app/features/settings/domain/legal_document.dart';
import 'package:eyye24_app/features/sos/domain/sos_alert.dart';
import 'package:eyye24_app/features/sos/domain/sos_location_sharing.dart';
import 'package:eyye24_app/features/sos/presentation/providers/own_active_sos_controller.dart';
import 'package:eyye24_app/features/sos/presentation/providers/sos_api_providers.dart';
import 'package:eyye24_app/features/sos/presentation/providers/sos_location_upload_controller.dart';
import 'package:eyye24_app/features/sos/presentation/screens/sos_alert_screen.dart';
import 'package:eyye24_app/features/sos/presentation/screens/sos_live_screen.dart';

import '../../support/container_owner.dart';
import '../../support/demo_test_doubles.dart';
import '../family/family_test_doubles.dart';
import '../location/location_test_doubles.dart';
import '../notifications/notification_test_doubles.dart';
import 'sos_test_doubles.dart';

// What the sender sees about sharing their location during their own SOS.
// Fakes only: every test asserts that no HTTP request was made.

typedef _Key = ({String familyId, String sosId});

const _mine = (familyId: '10', sosId: '501');
const _approximate = LocationAccess(LocationAccessStatus.granted);
const _denied = LocationAccess(LocationAccessStatus.denied);
const _deniedForever = LocationAccess(LocationAccessStatus.deniedForever);
const _off = LocationAccess(LocationAccessStatus.serviceDisabled);
final _card = find.byKey(const ValueKey('sos-sharing-card'));

/// Uploads frozen in one state, recording what the UI asks for.
class _FixedUploads extends SosLocationUploadController {
  _FixedUploads(this.fixed);

  final SosLocationUploadState fixed;
  final calls = <String>[];

  @override
  SosLocationUploadState build() => fixed;

  @override
  void stopSharing(_Key key) => calls.add('stop ${key.sosId}');

  @override
  void resumeSharing(_Key key) => calls.add('resume ${key.sosId}');

  @override
  void alertOpened(_Key key) => calls.add('opened ${key.sosId}');

  @override
  Future<void> recheckAccess() async => calls.add('recheck');
}

class _Push extends PushNotificationController {
  int registered = 0;

  @override
  PushNotificationState build() => const PushNotificationState(
    permission: PushPermissionStatus.granted,
    tokenSync: DeviceTokenSyncStatus.registered,
  );

  @override
  Future<void> refreshDeliveryHealth({bool includePermission = true}) async {}

  @override
  Future<void> registerAgain() async => registered++;
}

class _Tracking extends LocationTrackingController {
  @override
  LocationTrackingState build() => const LocationTrackingState(
    server: LocationTrackingStatus(trackingEnabled: true),
    isRunning: true,
    access: grantedPrecise,
  );
}

late FakeSosRemoteDataSource sos;
late FakeSosLocationRemoteDataSource remote;
late FakeDeviceLocationService device;
late RecordingInterceptor api;
late PushNotificationController push;
late ProviderContainer container;

/// The app at [initial]; the real upload controller unless [uploads] is
/// given.
Future<void> _open(
  WidgetTester tester,
  String initial, {
  _FixedUploads? uploads,
  bool normalSharing = false,
  Size size = const Size(800, 2400),
  double scale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  container = ProviderContainer(
    overrides: [
      ...familyTestOverrides(
        FakeFamilyRemoteDataSource([
          const FamilyGroup(id: '10', name: 'Test Circle', membersCount: 2),
        ]),
      ),
      ...liveLocationOverrides(
        remote: FakeLocationRemoteDataSource(),
        device: device,
        clock: () => DateTime.utc(2026, 10, 20, 9, 1),
      ),
      ownSosClockProvider.overrideWithValue(
        () => DateTime.utc(2026, 10, 20, 9, 1),
      ),
      localStoreProvider.overrideWithValue(FakeLocalStore()),
      recordApiCalls(api),
      sosApiEnabledProvider.overrideWithValue(true),
      sosRemoteDataSourceProvider.overrideWithValue(sos),
      sosLocationRemoteDataSourceProvider.overrideWithValue(remote),
      notificationHistoryRemoteDataSourceProvider.overrideWithValue(
        FakeNotificationHistoryRemoteDataSource(const []),
      ),
      pushNotificationControllerProvider.overrideWith(() => push),
      if (uploads != null)
        sosLocationUploadProvider.overrideWith(() => uploads),
      if (normalSharing)
        locationTrackingControllerProvider.overrideWith(_Tracking.new),
    ],
  );
  addTearDown(container.dispose);
  if (uploads == null) {
    container.listen(sosLocationUploadProvider, (_, _) {});
    container.read(sosLocationUploadProvider.notifier).start();
  }
  await tester.pumpWidget(
    ContainerOwner(
      container: container,
      child: MaterialApp.router(
        theme: AppTheme.light,
        routerConfig: GoRouter(
          initialLocation: initial,
          routes: [
            GoRoute(
              path: RoutePaths.home,
              builder: (context, state) => const Scaffold(
                body: SingleChildScrollView(child: HomeAlertBanners()),
              ),
            ),
            GoRoute(
              path: RoutePaths.sos,
              builder: (context, state) => const SosRouteScreen(),
            ),
            GoRoute(
              path: RoutePaths.sosAlert,
              builder: (context, state) => SosAlertScreen(
                familyId: state.pathParameters['familyId']!,
                sosId: state.pathParameters['sosId']!,
              ),
            ),
            GoRoute(
              path: '/sharing',
              builder: (context, state) => const LiveLocationSettingsView(),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<_FixedUploads> _openAlert(
  WidgetTester tester,
  SosSharingStatus status, {
  LocationAccess access = grantedPrecise,
  Map<_Key, SosSharingStatus> others = const {},
  bool normalSharing = false,
  Size size = const Size(800, 2400),
  double scale = 1,
}) async {
  final uploads = _FixedUploads(
    SosLocationUploadState(alerts: {_mine: status, ...others}, access: access),
  );
  await _open(
    tester,
    RoutePaths.sosAlertFor('10', '501'),
    uploads: uploads,
    normalSharing: normalSharing,
    size: size,
    scale: scale,
  );
  return uploads;
}

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.ensureVisible(find.text(label));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

/// The real flow: raise the SOS and wait for the sent screen.
Future<void> _raise(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 3));
  await tester.pumpAndSettle();
}

const _states = <(SosSharingStatus, LocationAccess, String, String)>[
  (
    SosSharingStatus.starting,
    grantedPrecise,
    'Finding your location… It will be shared with Test Circle. Keep EYYE24 '
        'running: swiping it away stops sharing.',
    'Stop sharing',
  ),
  (
    SosSharingStatus.sharing,
    grantedPrecise,
    'Your live location is being shared with Test Circle until you resolve '
        'this SOS, for up to 24 hours. Keep EYYE24 running: swiping it away '
        'stops sharing.',
    'Stop sharing',
  ),
  (
    SosSharingStatus.sharing,
    _approximate,
    'Your live location is being shared with Test Circle until you resolve '
        'this SOS, for up to 24 hours. Keep EYYE24 running: swiping it away '
        'stops sharing. Only your approximate location is shared.',
    'Stop sharing',
  ),
  (
    SosSharingStatus.stoppedByUser,
    grantedPrecise,
    'You stopped sharing your location with this SOS. The SOS is still '
        'active, and Test Circle can still see the last location sent.',
    'Resume sharing',
  ),
  (
    SosSharingStatus.windowEnded,
    grantedPrecise,
    'Location sharing stopped after 24 hours. Your SOS is still active.',
    'Resume sharing',
  ),
  (
    SosSharingStatus.permissionDenied,
    _denied,
    "Location permission is off, so Test Circle can't see where you are now.",
    'Allow Location',
  ),
  (
    SosSharingStatus.permissionDenied,
    _deniedForever,
    "Location permission is off, so Test Circle can't see where you are now.",
    'Open Settings',
  ),
  (
    SosSharingStatus.locationOff,
    _off,
    "Location is turned off on this phone, so Test Circle can't see where "
        'you are now.',
    'Turn On Location',
  ),
  (
    SosSharingStatus.settingsBlocked,
    LocationAccess(LocationAccessStatus.settingsBlocked, precise: true),
    "This phone's location settings are blocking updates. Turn on \"Google "
        'Location Accuracy".',
    'Open Location Settings',
  ),
  (
    SosSharingStatus.cannotSend,
    grantedPrecise,
    "Your location isn't reaching the server. Trying again automatically.",
    'Stop sharing',
  ),
  (
    SosSharingStatus.deviceNotRegistered,
    grantedPrecise,
    "This phone isn't registered with EYYE24, so your location can't be "
        'shared.',
    'Register again',
  ),
  (
    SosSharingStatus.checkClock,
    grantedPrecise,
    "Your location is not being accepted. Check your phone's date and time.",
    'Stop sharing',
  ),
];

void main() {
  setUp(() {
    sos = FakeSosRemoteDataSource();
    remote = FakeSosLocationRemoteDataSource();
    device = FakeDeviceLocationService();
    api = RecordingInterceptor();
    push = _Push();
  });

  tearDown(() => expect(api.requests, isEmpty));

  group('the card', () {
    for (final (status, access, message, button) in _states) {
      final name =
          '${status.name}, ${access.status.name}'
          '${access.precise ? '' : ', not precise'}';

      testWidgets('$name: its text and one button', (tester) async {
        await _openAlert(tester, status, access: access);
        expect(find.text(message), findsOneWidget);
        expect(
          find.descendant(of: _card, matching: find.text(button)),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: _card,
            matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
          ),
          findsOneWidget,
        );
        expect(find.text("I'm Safe — Resolve"), findsOneWidget);
      });

      testWidgets('$name: fits 320 px with large text', (tester) async {
        await _openAlert(
          tester,
          status,
          access: access,
          size: const Size(320, 640),
          scale: 2,
        );
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(
          find.text(button),
          100,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text(button).hitTestable(), findsOneWidget);
      });
    }

    testWidgets('sits above the map', (tester) async {
      sos.details = SosAlert(
        sosId: '501',
        familyId: '10',
        triggeredBy: sosTestMe,
        status: SosStatus.active,
        latitude: 28.4,
        longitude: 77.1,
        triggeredAt: DateTime.utc(2026, 10, 20, 9),
      );
      await _openAlert(tester, SosSharingStatus.sharing);
      expect(
        tester.getBottomLeft(_card).dy,
        lessThanOrEqualTo(
          tester.getTopLeft(find.text('Where the SOS started')).dy,
        ),
      );
    });

    for (final (name, alert) in [
      ("another member's SOS", sosTestAlert(triggeredBy: '7')),
      ('my resolved SOS', sosTestAlert(status: SosStatus.resolved)),
    ]) {
      testWidgets('none on $name', (tester) async {
        sos.details = alert;
        await _openAlert(tester, SosSharingStatus.sharing);
        expect(_card, findsNothing);
      });
    }

    testWidgets('opening the active alert tells the uploads, once', (
      tester,
    ) async {
      final uploads = await _openAlert(tester, SosSharingStatus.sharing);
      expect(uploads.calls, ['opened 501']);
    });

    testWidgets('Register again, then the uploads try at once', (tester) async {
      final uploads = await _openAlert(
        tester,
        SosSharingStatus.deviceNotRegistered,
      );
      await _tap(tester, 'Register again');
      expect((push as _Push).registered, 1);
      expect(uploads.calls.last, 'recheck');
    });

    testWidgets('location settings are opened for location off', (
      tester,
    ) async {
      final uploads = await _openAlert(
        tester,
        SosSharingStatus.locationOff,
        access: _off,
      );
      await _tap(tester, 'Turn On Location');
      expect(device.openedLocationSettings, 1);
      expect(uploads.calls.last, 'recheck');
    });

    testWidgets('refused for good in the prompt: the button opens Settings '
        'instead of doing nothing', (tester) async {
      device = FakeDeviceLocationService(
        access: _denied,
        afterRequest: _deniedForever,
      );
      await _openAlert(
        tester,
        SosSharingStatus.permissionDenied,
        access: _denied,
      );
      await _tap(tester, 'Allow Location');
      expect(device.openedAppSettings, 0);
      expect(find.text('Allow Location'), findsNothing);
      await _tap(tester, 'Open Settings');
      expect(device.openedAppSettings, 1);
      expect(device.requestCount, 1);
    });
  });

  group('the Stop confirmation', () {
    testWidgets('Keep sharing changes nothing; Stop stops this alert '
        'only', (tester) async {
      final uploads = await _openAlert(tester, SosSharingStatus.sharing);
      await _tap(tester, 'Stop sharing');
      expect(find.text('Stop sharing your location?'), findsOneWidget);
      expect(
        find.textContaining('The SOS stays active until it is resolved.'),
        findsOneWidget,
      );
      expect(find.textContaining('other Safe Circle'), findsNothing);
      expect(find.textContaining('Normal location sharing'), findsNothing);
      await tester.tap(find.text('Keep sharing'));
      await tester.pumpAndSettle();
      expect(uploads.calls, isNot(contains('stop 501')));

      await _tap(tester, 'Stop sharing');
      await tester.tap(find.byKey(const ValueKey('sos-stop-sharing-confirm')));
      await tester.pumpAndSettle();
      expect(uploads.calls.last, 'stop 501');
    });

    testWidgets('counts the other circles still receiving, not alerts or '
        'stopped ones, and mentions normal sharing', (tester) async {
      await _openAlert(
        tester,
        SosSharingStatus.sharing,
        normalSharing: true,
        others: const {
          (familyId: '11', sosId: '502'): SosSharingStatus.sharing,
          (familyId: '11', sosId: '503'): SosSharingStatus.sharing,
          (familyId: '12', sosId: '504'): SosSharingStatus.cannotSend,
          (familyId: '13', sosId: '505'): SosSharingStatus.stoppedByUser,
        },
      );
      await _tap(tester, 'Stop sharing');
      expect(
        find.textContaining(
          '2 other Safe Circles still receive your live location.',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('Normal location sharing is separate'),
        findsOneWidget,
      );
    });

    testWidgets('one other circle', (tester) async {
      await _openAlert(
        tester,
        SosSharingStatus.sharing,
        others: const {
          (familyId: '11', sosId: '502'): SosSharingStatus.sharing,
        },
      );
      await _tap(tester, 'Stop sharing');
      expect(
        find.textContaining(
          '1 other Safe Circle still receives your live location.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('another SOS to the same circle: never claims they stop '
        'seeing me', (tester) async {
      await _openAlert(
        tester,
        SosSharingStatus.sharing,
        others: const {
          (familyId: '10', sosId: '499'): SosSharingStatus.sharing,
        },
      );
      await _tap(tester, 'Stop sharing');
      expect(
        find.textContaining('another active SOS of yours'),
        findsOneWidget,
      );
      expect(find.textContaining('no longer get'), findsNothing);
    });

    testWidgets('fits 320 px with large text', (tester) async {
      await _openAlert(
        tester,
        SosSharingStatus.sharing,
        normalSharing: true,
        others: const {
          (familyId: '11', sosId: '502'): SosSharingStatus.sharing,
        },
        size: const Size(320, 640),
        scale: 2,
      );
      await tester.scrollUntilVisible(
        find.text('Stop sharing'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await _tap(tester, 'Stop sharing');
      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey('sos-stop-sharing-confirm')).hitTestable(),
        findsOneWidget,
      );
    });
  });

  // The real upload controller behind the screens.
  group('with the real uploads', () {
    Future<void> fix(WidgetTester tester) async {
      device.emit(
        DeviceFix(
          latitude: 28.4,
          longitude: 77.1,
          accuracy: 8,
          timestamp: DateTime.utc(2026, 10, 20, 9, 1),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('an SOS this phone does not remember: shared only after '
        '"Share from this phone"', (tester) async {
      await _open(tester, RoutePaths.sosAlertFor('10', '501'));
      expect(
        find.text(
          'This phone is not sharing your location with this SOS. Share only '
          'from the phone you have with you.',
        ),
        findsOneWidget,
      );
      expect(device.listenCount, 0);

      await _tap(tester, 'Share from this phone');
      expect(device.activeListeners, 1);
      expect(find.textContaining('Finding your location'), findsOneWidget);
      await fix(tester);
      expect(remote.uploads.single.sosId, '501');
      expect(find.textContaining('is being shared with'), findsOneWidget);

      await _tap(tester, 'Stop sharing');
      await tester.tap(find.byKey(const ValueKey('sos-stop-sharing-confirm')));
      await tester.pumpAndSettle();
      expect(device.activeListeners, 0);
      expect(find.textContaining('You stopped sharing'), findsOneWidget);

      await _tap(tester, 'Resume sharing');
      expect(device.activeListeners, 1);
      container.dispose();
    });

    testWidgets('"Share from this phone" fits 320 px with large text', (
      tester,
    ) async {
      await _open(
        tester,
        RoutePaths.sosAlertFor('10', '501'),
        size: const Size(320, 640),
        scale: 2,
      );
      await tester.scrollUntilVisible(
        find.text('Share from this phone'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('sent screen: sharing is announced, then confirmed', (
      tester,
    ) async {
      await _open(tester, RoutePaths.sos);
      await _raise(tester);
      const notice = ValueKey('sos-sent-sharing-notice');
      expect(find.text('SOS alert sent'), findsOneWidget);
      expect(find.byKey(notice), findsOneWidget);
      expect(find.textContaining('Finding your location'), findsOneWidget);

      await fix(tester);
      expect(
        find.text(
          'Your live location is being shared with your Safe Circle until '
          'you resolve the SOS, for up to 24 hours. You can stop sharing in '
          'the alert. Keep EYYE24 running: swiping it away stops sharing.',
        ),
        findsOneWidget,
      );
      container.dispose();
    });

    testWidgets('sent screen: Allow Location starts sharing this SOS', (
      tester,
    ) async {
      device = FakeDeviceLocationService(
        access: _denied,
        afterRequest: grantedPrecise,
      );
      await _open(tester, RoutePaths.sos);
      await _raise(tester);
      expect(
        find.text(
          'Allow location so your Safe Circle can see where you are now.',
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('sos-sent-sharing-notice')),
        findsNothing,
        reason: 'nothing is shared yet',
      );
      expect(device.requestCount, 0);

      await _tap(tester, 'Allow Location');
      expect(device.requestCount, 1);
      expect(device.activeListeners, 1);
      await fix(tester);
      expect(remote.uploads, hasLength(1));
      container.dispose();
    });

    testWidgets('sent screen fits 320 px with large text', (tester) async {
      await _open(tester, RoutePaths.sos, size: const Size(320, 640), scale: 2);
      await _raise(tester);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('sos-sent-sharing-notice')),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.takeException(), isNull);
      container.dispose();
    });
  });

  group('elsewhere', () {
    for (final (status, shown) in [
      (SosSharingStatus.sharing, true),
      (SosSharingStatus.starting, false),
      (SosSharingStatus.stoppedByUser, false),
      (SosSharingStatus.cannotSend, false),
    ]) {
      testWidgets('Home banner, ${status.name}: '
          '${shown ? 'says so' : 'does not claim it'}', (tester) async {
        await _open(
          tester,
          RoutePaths.home,
          uploads: _FixedUploads(
            SosLocationUploadState(alerts: {_mine: status}),
          ),
        );
        container
            .read(ownActiveSosProvider.notifier)
            .remember(sosTestAlert(), userId: 1, circleName: 'Test Circle');
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Responses not available yet\n'
            'In Test Circle. ${shown ? 'Your live location is being shared. ' : ''}'
            'Tap to open it and mark yourself safe.',
          ),
          findsOneWidget,
        );
      });
    }

    for (final (status, shown) in [
      (SosSharingStatus.sharing, true),
      (SosSharingStatus.cannotSend, true),
      (SosSharingStatus.stoppedByUser, false),
      (SosSharingStatus.windowEnded, false),
      (null, false),
    ]) {
      testWidgets('Location sharing settings, ${status?.name ?? 'no SOS'}: '
          '${shown ? 'the notice' : 'nothing'}', (tester) async {
        await _open(
          tester,
          '/sharing',
          uploads: _FixedUploads(
            SosLocationUploadState(alerts: {_mine: ?status}),
          ),
        );
        const notice = ValueKey('sos-sharing-settings-notice');
        expect(find.byKey(notice), shown ? findsOneWidget : findsNothing);
        if (!shown) return;
        await _tap(tester, 'Open your SOS');
        expect(find.byType(SosAlertScreen), findsOneWidget);
      });
    }

    testWidgets('the settings notice fits 320 px with large text', (
      tester,
    ) async {
      await _open(
        tester,
        '/sharing',
        uploads: _FixedUploads(
          const SosLocationUploadState(
            alerts: {_mine: SosSharingStatus.sharing},
          ),
        ),
        size: const Size(320, 640),
        scale: 2,
      );
      await tester.scrollUntilVisible(
        find.text('Open your SOS'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.byKey(const ValueKey('sos-sharing-settings-notice')),
        findsOneWidget,
      );
    });

    test('privacy text: who sees an SOS location, and no deletion time for '
        'it', () {
      final sections = {
        for (final (heading, body) in LegalDocument.privacy.sections)
          heading: body,
      };
      final sos = sections['Location during an SOS']!;
      expect(sos, contains('visible only to members of that Safe Circle'));
      expect(sos, contains('even if normal location sharing is off'));
      for (final word in ['12 hours', 'delete', 'kept', 'stored', 'remove']) {
        expect(sos, isNot(contains(word)));
      }
      expect(
        sections['Location data'],
        contains('history of normal sharing is kept for 12 hours'),
      );
    });
  });
}
