import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/core/utils/maps_launcher.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';
import 'package:eyye24_app/features/family/domain/family_member.dart';
import 'package:eyye24_app/features/location/domain/location_access.dart';
import 'package:eyye24_app/features/location/domain/location_sharing_settings.dart';
import 'package:eyye24_app/features/location/domain/location_tracking_status.dart';
import 'package:eyye24_app/features/location/domain/member_location.dart';
import 'package:eyye24_app/features/location/presentation/providers/location_tracking_controller.dart';
import 'package:eyye24_app/features/location/presentation/providers/location_tracking_state.dart';
import 'package:eyye24_app/features/location/presentation/screens/family_map_screen.dart';
import 'package:eyye24_app/features/settings/presentation/screens/location_settings_screen.dart';

import '../../support/demo_test_doubles.dart';
import '../family/family_test_doubles.dart';
import 'location_test_doubles.dart';

const _family = FamilyGroup(id: '12', name: 'The Vermas', typeValue: 'home');

final _now = DateTime.utc(2026, 11, 16, 12);

Widget _app(
  Widget home, {
  required FakeLocationRemoteDataSource remote,
  FakeDeviceLocationService? device,
  FakeFamilyRemoteDataSource? family,
  LocationTrackingState? tracking,
  List<Uri>? opened,
}) {
  final families =
      family ??
      (FakeFamilyRemoteDataSource([_family])
        ..membersByFamily['12'] = const [
          FamilyMember(
            id: 'm1',
            userId: '1',
            displayName: 'Asha Verma',
            status: 'active',
          ),
          FamilyMember(
            id: 'm2',
            userId: '2',
            displayName: 'Ravi Verma',
            relationship: 'brother',
            status: 'active',
          ),
          FamilyMember(
            id: 'm3',
            userId: '3',
            displayName: 'Meera Verma',
            status: 'active',
          ),
        ]);
  return ProviderScope(
    overrides: [
      ...familyTestOverrides(families),
      ...liveLocationOverrides(
        remote: remote,
        device: device,
        // No Maps key in tests: the map area shows its notice, so no
        // platform view is created; everything else is real.
        info: FakeDeviceInfo(mapsKey: false),
        clock: () => _now,
      ),
      localStoreProvider.overrideWithValue(FakeLocalStore()),
      mapsLauncherProvider.overrideWithValue((uri) async {
        opened?.add(uri);
        return true;
      }),
      if (tracking != null)
        locationTrackingControllerProvider.overrideWith(
          () => _FixedTracking(tracking),
        ),
    ],
    child: MaterialApp(theme: AppTheme.light, home: home),
  );
}

/// A tracking controller frozen in one state, to render status
/// combinations without driving the real stream.
class _FixedTracking extends LocationTrackingController {
  _FixedTracking(this.fixed);

  final LocationTrackingState fixed;

  @override
  LocationTrackingState build() => fixed;
}

final _liveTracking = LocationTrackingState(
  server: const LocationTrackingStatus(trackingEnabled: true),
  isRunning: true,
  consentedOnThisDevice: true,
  access: grantedPrecise,
  lastUploadAt: _now.subtract(const Duration(minutes: 1)),
);

const _refused = UnauthorizedException('Forbidden', statusCode: 403);

/// Location endpoints that can be made to refuse, as when sharing is off.
class _RefusingRemote extends FakeLocationRemoteDataSource {
  _RefusingRemote({super.familyLocations});

  Object? familyError;
  Object? memberError;
  Object? memberStatusError;

  @override
  Future<List<MemberLocation>> fetchFamilyLocations(String familyId) async {
    if (familyError case final error?) throw error;
    return super.fetchFamilyLocations(familyId);
  }

  @override
  Future<MemberLocation?> fetchMemberLocation({
    required String familyId,
    required String userId,
  }) async {
    if (memberError case final error?) throw error;
    return super.fetchMemberLocation(familyId: familyId, userId: userId);
  }

  @override
  Future<LocationTrackingStatus> fetchMemberTrackingStatus({
    required String familyId,
    required String userId,
  }) async {
    if (memberStatusError case final error?) throw error;
    return super.fetchMemberTrackingStatus(familyId: familyId, userId: userId);
  }
}

/// The user and one other member (Ravi, last seen [age] ago) on the map;
/// Meera has no location.
_RefusingRemote _twoOnTheMap(Duration age) {
  final mine = MemberLocation(
    userId: '1',
    latitude: 28.5,
    longitude: 77.2,
    recordedAt: _now,
  );
  return _RefusingRemote(
    familyLocations: {
      '12': [
        mine,
        MemberLocation(
          userId: '2',
          latitude: 28.4089,
          longitude: 77.3178,
          recordedAt: _now.subtract(age),
        ),
      ],
    },
  )..myLocation = mine;
}

void main() {
  group('Map: Directions', () {
    Future<List<Uri>> pump(WidgetTester tester, _RefusingRemote remote) async {
      tester.view.physicalSize = const Size(800, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final opened = <Uri>[];
      await tester.pumpWidget(
        _app(const FamilyMapScreen(), remote: remote, opened: opened),
      );
      await tester.pumpAndSettle();
      return opened;
    }

    testWidgets('on another member only, not on "You" or a member without a '
        'location; the tap does not select the card', (tester) async {
      final opened = await pump(
        tester,
        _twoOnTheMap(const Duration(minutes: 4)),
      );
      expect(find.text('You'), findsOneWidget);
      expect(find.text('Meera Verma'), findsOneWidget);
      expect(find.text('Directions'), findsOneWidget);
      expect(find.text('Last seen 4 min ago'), findsOneWidget);

      await tester.tap(find.text('Directions'));
      await tester.pumpAndSettle();
      expect(opened, [directionsUri(28.4089, 77.3178)]);
      expect(find.byTooltip('Close details'), findsNothing);
    });

    testWidgets('a selected member has them in the panel, "You" never', (
      tester,
    ) async {
      final opened = await pump(
        tester,
        _twoOnTheMap(const Duration(minutes: 4)),
      );
      await tester.tap(find.text('Ravi Verma · Brother'));
      await tester.pumpAndSettle();
      expect(find.text('Directions'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Directions')).dy,
        lessThan(tester.getTopLeft(find.text('Family members')).dy),
      );
      await tester.tap(find.text('Directions'));
      await tester.pump();
      expect(opened, [directionsUri(28.4089, 77.3178)]);

      await tester.tap(find.text('You').last);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Close details'), findsOneWidget);
      // Only Ravi's, back on the card below the panel.
      expect(find.text('Directions'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Directions')).dy,
        greaterThan(tester.getTopLeft(find.text('Family members')).dy),
      );
    });

    testWidgets('an old position: they may have moved, said once', (
      tester,
    ) async {
      await pump(tester, _twoOnTheMap(const Duration(minutes: 30)));
      expect(
        find.text('Last seen 30 min ago. They may have moved since.'),
        findsOneWidget,
      );
      expect(find.textContaining('Last seen'), findsOneWidget);
    });

    testWidgets('sharing turned off (403) for the selected member: gone', (
      tester,
    ) async {
      for (final member in [true, false]) {
        final remote = _twoOnTheMap(const Duration(minutes: 4));
        await pump(tester, remote);
        await tester.tap(find.text('Ravi Verma · Brother'));
        await tester.pumpAndSettle();
        expect(find.text('Directions'), findsOneWidget);

        if (member) {
          remote.memberError = _refused;
        } else {
          remote.memberStatusError = _refused;
        }
        await tester.tap(find.byTooltip('Refresh locations'));
        await tester.pumpAndSettle();
        expect(find.byTooltip('Close details'), findsOneWidget);
        expect(find.text('Directions'), findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('circle access lost (403): gone; only offline: kept', (
      tester,
    ) async {
      final remote = _twoOnTheMap(const Duration(minutes: 4));
      await pump(tester, remote);

      remote.familyError = const NetworkException('offline');
      await tester.tap(find.byTooltip('Refresh locations'));
      await tester.pumpAndSettle();
      expect(find.textContaining('refreshing failed'), findsOneWidget);
      expect(find.text('Directions'), findsOneWidget);

      remote.familyError = _refused;
      await tester.tap(find.byTooltip('Refresh locations'));
      await tester.pumpAndSettle();
      expect(find.text('Ravi Verma · Brother'), findsOneWidget);
      expect(find.text('Directions'), findsNothing);
    });
  });

  testWidgets('Map: lists members the backend returned, with name, '
      'last-updated time and accuracy; members without a location are listed '
      'separately; nothing is invented', (tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final remote = FakeLocationRemoteDataSource(
      familyLocations: {
        '12': [
          MemberLocation(
            userId: '2',
            latitude: 28.4089,
            longitude: 77.3178,
            accuracy: 12,
            batteryLevel: 64,
            recordedAt: _now.subtract(const Duration(minutes: 4)),
          ),
        ],
      },
    );
    await tester.pumpWidget(_app(const FamilyMapScreen(), remote: remote));
    await tester.pumpAndSettle();

    expect(find.text('Ravi Verma · Brother'), findsOneWidget);
    expect(find.text('Updated 4 min ago'), findsOneWidget);
    expect(find.text('±12 m · Battery 64%'), findsOneWidget);
    expect(find.text('RV'), findsOneWidget, reason: 'initials avatar');
    // A member the backend returned no position for: listed, never placed.
    expect(find.text('Meera Verma'), findsOneWidget);
    expect(find.text('Location unavailable'), findsOneWidget);
    // The map notice instead of a Google Map (no key in this build).
    expect(find.textContaining('no Google Maps API key'), findsOneWidget);
    expect(find.text('DEMO MAP'), findsNothing);

    // Selecting a member opens a compact panel with their individual
    // location + tracking status; it can be closed.
    await tester.tap(find.text('Ravi Verma · Brother'));
    await tester.pumpAndSettle();
    expect(find.text('Tracking is on'), findsOneWidget);
    expect(find.text('Accuracy ±12 m'), findsOneWidget);
    expect(find.byTooltip('Close details'), findsOneWidget);
    await tester.tap(find.byTooltip('Close details'));
    await tester.pumpAndSettle();
    expect(find.text('Tracking is on'), findsNothing);
  });

  testWidgets('Map: nobody sharing shows an empty state, not fake people', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        const FamilyMapScreen(),
        remote: FakeLocationRemoteDataSource(),
        family: FakeFamilyRemoteDataSource([_family]),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('No locations yet'), findsOneWidget);
    expect(find.text('Not sharing'), findsOneWidget);
    expect(find.text('Start'), findsOneWidget);
  });

  testWidgets('Map: the signed-in user is "You", without a relationship '
      'label, and listed first', (tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final remote = FakeLocationRemoteDataSource(
      familyLocations: {
        '12': [
          MemberLocation(
            userId: '2',
            latitude: 28.41,
            longitude: 77.31,
            recordedAt: _now.subtract(const Duration(minutes: 2)),
          ),
          MemberLocation(
            userId: '1', // the signed-in test user
            latitude: 28.40,
            longitude: 77.30,
            recordedAt: _now.subtract(const Duration(seconds: 10)),
          ),
        ],
      },
    );
    final family = FakeFamilyRemoteDataSource([_family])
      ..membersByFamily['12'] = const [
        FamilyMember(
          id: 'm1',
          userId: '1',
          displayName: 'Asha Verma',
          relationship: 'brother',
          status: 'active',
        ),
        FamilyMember(
          id: 'm2',
          userId: '2',
          displayName: 'Ravi Verma',
          status: 'active',
        ),
      ];
    await tester.pumpWidget(
      _app(const FamilyMapScreen(), remote: remote, family: family),
    );
    await tester.pumpAndSettle();

    expect(find.text('You'), findsOneWidget);
    expect(find.textContaining('You · '), findsNothing);
    expect(find.text('Just updated'), findsOneWidget);
    final you = tester.getTopLeft(find.text('You')).dy;
    final ravi = tester.getTopLeft(find.text('Ravi Verma')).dy;
    expect(you, lessThan(ravi));
  });

  testWidgets('Map: a compact family dropdown switches circles, keeps the '
      'choice, and loads that circle\'s locations', (tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const other = FamilyGroup(
      id: '16',
      name: 'gadar family',
      typeValue: 'home',
    );
    final remote = FakeLocationRemoteDataSource(
      familyLocations: {
        '12': [
          MemberLocation(
            userId: '2',
            latitude: 28.41,
            longitude: 77.31,
            recordedAt: _now,
          ),
        ],
        '16': [
          MemberLocation(
            userId: '20',
            name: 'waliiii',
            latitude: 28.5,
            longitude: 77.2,
            recordedAt: _now,
          ),
        ],
      },
    );
    final family = FakeFamilyRemoteDataSource([_family, other])
      ..membersByFamily['12'] = const [
        FamilyMember(
          id: 'm2',
          userId: '2',
          displayName: 'Ravi Verma',
          status: 'active',
        ),
      ];
    await tester.pumpWidget(
      _app(const FamilyMapScreen(), remote: remote, family: family),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('family-selector')), findsOneWidget);
    expect(find.text('Ravi Verma'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('family-selector')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('gadar family').last);
    await tester.pumpAndSettle();

    expect(find.text('waliiii'), findsOneWidget);
    expect(find.text('Ravi Verma'), findsNothing);

    // A refresh keeps the chosen circle.
    await tester.tap(find.byTooltip('Refresh locations'));
    await tester.pumpAndSettle();
    expect(find.text('waliiii'), findsOneWidget);
  });

  testWidgets('Map status: tracking active + global sharing on + family '
      'sharing off warns that this family cannot see the user', (tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final remote = FakeLocationRemoteDataSource(
      sharing: const LocationSharingSettings(
        sharingEnabled: true,
        families: {'12': false},
      ),
    );
    await tester.pumpWidget(
      _app(const FamilyMapScreen(), remote: remote, tracking: _liveTracking),
    );
    await tester.pumpAndSettle();

    expect(find.text('Sharing live'), findsOneWidget);
    expect(find.text('Sharing on'), findsOneWidget);
    expect(find.text('Hidden from this family'), findsOneWidget);
    expect(
      find.text(
        'The Vermas can\'t see your new location: sharing with this family '
        'is off.',
      ),
      findsOneWidget,
    );
    expect(find.text('Sharing settings'), findsOneWidget);
    expect(find.text('Visible to this family'), findsNothing);
  });

  testWidgets('Map status: everything on — visible, no warning', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final remote = FakeLocationRemoteDataSource(
      sharing: const LocationSharingSettings(
        sharingEnabled: true,
        families: {'12': true},
      ),
    );
    await tester.pumpWidget(
      _app(const FamilyMapScreen(), remote: remote, tracking: _liveTracking),
    );
    await tester.pumpAndSettle();

    expect(find.text('Visible to this family'), findsOneWidget);
    expect(find.textContaining('can\'t see your new location'), findsNothing);
  });

  testWidgets('Map status: global sharing off is shown separately and warns', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final remote = FakeLocationRemoteDataSource(
      sharing: const LocationSharingSettings(
        sharingEnabled: false,
        families: {'12': true},
      ),
    );
    await tester.pumpWidget(
      _app(const FamilyMapScreen(), remote: remote, tracking: _liveTracking),
    );
    await tester.pumpAndSettle();

    expect(find.text('Sharing off'), findsOneWidget);
    expect(find.text('Visible to this family'), findsOneWidget);
    expect(find.textContaining('"Share my location" is off'), findsOneWidget);
  });

  testWidgets('Map status: permission denied pauses sharing, with its own '
      'chip and fix', (tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        const FamilyMapScreen(),
        remote: FakeLocationRemoteDataSource(),
        tracking: const LocationTrackingState(
          server: LocationTrackingStatus(trackingEnabled: true),
          consentedOnThisDevice: true,
          access: LocationAccess(LocationAccessStatus.deniedForever),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Sharing paused'), findsOneWidget);
    expect(find.text('Permission denied'), findsOneWidget);
    expect(
      find.text('EYYE24 no longer has location permission.'),
      findsOneWidget,
    );
    expect(find.text('Allow in settings'), findsOneWidget);
    expect(find.text('Stop'), findsOneWidget);
  });

  testWidgets('Map status: GPS off is its own state', (tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        const FamilyMapScreen(),
        remote: FakeLocationRemoteDataSource(),
        tracking: const LocationTrackingState(
          server: LocationTrackingStatus(trackingEnabled: true),
          consentedOnThisDevice: true,
          access: LocationAccess(LocationAccessStatus.serviceDisabled),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('GPS off'), findsOneWidget);
    expect(find.text('Permission —'), findsOneWidget);
    expect(find.text('Turn on location'), findsOneWidget);
  });

  testWidgets('Map: no overflow on a small phone with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final remote = FakeLocationRemoteDataSource(
      familyLocations: {
        '12': [
          MemberLocation(
            userId: '2',
            latitude: 28.41,
            longitude: 77.31,
            accuracy: 1800,
            recordedAt: _now.subtract(const Duration(days: 2)),
          ),
        ],
      },
      sharing: const LocationSharingSettings(
        sharingEnabled: true,
        families: {'12': false},
      ),
    );
    await tester.pumpWidget(
      _app(const FamilyMapScreen(), remote: remote, tracking: _liveTracking),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('no Google Maps API key'), findsOneWidget);
  });

  testWidgets('Location settings: Start sharing asks for consent first, then '
      'shows the live indicator; Stop sharing stops it', (tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final remote = FakeLocationRemoteDataSource();
    final device = FakeDeviceLocationService(
      access: const LocationAccess(LocationAccessStatus.denied),
      afterRequest: grantedPrecise,
    );
    await tester.pumpWidget(
      _app(const LocationSettingsScreen(), remote: remote, device: device),
    );
    await tester.pumpAndSettle();
    // The controller follows the session once started (main() does this).
    final container = ProviderScope.containerOf(
      tester.element(find.byType(LocationSettingsScreen)),
    );
    container.read(locationTrackingControllerProvider.notifier).start();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Start sharing my location'));
    await tester.pumpAndSettle();
    expect(find.text('Share your live location?'), findsOneWidget);
    expect(device.requestCount, 0, reason: 'no prompt before consent');

    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(device.requestCount, 1);
    expect(remote.statusPatches.single['tracking_enabled'], isTrue);
    expect(find.text('Sharing your live location'), findsOneWidget);
    expect(device.activeListeners, 1);

    await tester.tap(find.text('Stop sharing'));
    await tester.pumpAndSettle();
    expect(device.activeListeners, 0);
    expect(remote.statusPatches.last['tracking_enabled'], isFalse);
    expect(find.text('You are not sharing your location'), findsOneWidget);
  });

  testWidgets('Location settings: sharing switches save to the backend', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final remote = FakeLocationRemoteDataSource(
      sharing: const LocationSharingSettings(sharingEnabled: true),
    );
    await tester.pumpWidget(
      _app(const LocationSettingsScreen(), remote: remote),
    );
    await tester.pumpAndSettle();

    expect(find.text('Hidden from this circle'), findsOneWidget);
    await tester.tap(find.text('The Vermas'));
    await tester.pumpAndSettle();
    expect(remote.familySharingCalls.single, ('12', true));
    expect(find.text('This circle can see you'), findsOneWidget);

    await tester.tap(find.text('Share my location'));
    await tester.pumpAndSettle();
    expect(remote.globalSharingCalls.single, isFalse);
    expect(find.textContaining('no circle can see you'), findsOneWidget);
  });

  testWidgets('Map: Refresh re-fetches from the backend, and "may be out of '
      'date" follows the backend\'s is_stale — it clears only when a fresh '
      'response says so', (tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    MemberLocation ravi({required bool stale, required Duration ago}) =>
        MemberLocation(
          userId: '2',
          latitude: 28.4089,
          longitude: 77.3178,
          accuracy: 12,
          recordedAt: _now.subtract(ago),
          isStale: stale,
        );
    final remote = FakeLocationRemoteDataSource(
      familyLocations: {
        '12': [ravi(stale: true, ago: const Duration(hours: 3))],
      },
    );
    await tester.pumpWidget(_app(const FamilyMapScreen(), remote: remote));
    await tester.pumpAndSettle();
    final fetchesBefore = remote.familyLocationFetches;
    expect(find.text('Location may be outdated'), findsOneWidget);

    // Still stale on the server: the warning stays after a refresh.
    await tester.tap(find.byTooltip('Refresh locations'));
    await tester.pumpAndSettle();
    expect(remote.familyLocationFetches, fetchesBefore + 1);
    expect(find.text('Location may be outdated'), findsOneWidget);

    // A genuinely new fix reached the server: only now does it clear.
    remote.familyLocations['12'] = [
      ravi(stale: false, ago: const Duration(seconds: 20)),
    ];
    await tester.tap(find.byTooltip('Refresh locations'));
    await tester.pumpAndSettle();
    expect(remote.familyLocationFetches, fetchesBefore + 2);
    expect(find.text('Location may be outdated'), findsNothing);
    expect(find.text('Just updated'), findsOneWidget);
  });
}
