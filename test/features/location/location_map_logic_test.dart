import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/features/location/domain/location_access.dart';
import 'package:eyye24_app/features/location/domain/location_sharing_settings.dart';
import 'package:eyye24_app/features/location/domain/location_tracking_status.dart';
import 'package:eyye24_app/features/location/domain/member_location.dart';
import 'package:eyye24_app/features/location/presentation/providers/location_tracking_state.dart';
import 'package:eyye24_app/features/location/presentation/utils/location_freshness.dart';
import 'package:eyye24_app/features/location/presentation/utils/map_camera_planner.dart';
import 'package:eyye24_app/features/location/presentation/utils/map_sharing_status.dart';

import 'location_test_doubles.dart';

void main() {
  final now = DateTime.utc(2026, 11, 18, 12);

  group('freshness (recorded_at + documented 10-minute threshold)', () {
    MemberLocation at(Duration ago, {bool? stale, bool coords = true}) =>
        MemberLocation(
          latitude: coords ? 28.4 : null,
          longitude: coords ? 77.3 : null,
          recordedAt: now.subtract(ago),
          isStale: stale,
        );

    test('just updated, recent, outdated by age', () {
      expect(
        freshnessOf(at(const Duration(seconds: 20)), now),
        LocationFreshness.justUpdated,
      );
      final recent = at(const Duration(minutes: 4));
      expect(freshnessOf(recent, now), LocationFreshness.recent);
      expect(
        freshnessLabel(LocationFreshness.recent, recent, now),
        'Updated 4 min ago',
      );
      expect(
        freshnessOf(at(const Duration(minutes: 11)), now),
        LocationFreshness.outdated,
      );
      expect(
        freshnessOf(at(const Duration(days: 1)), now),
        LocationFreshness.outdated,
      );
    });

    test(
      'the server\'s is_stale always wins; a missing time is never fresh',
      () {
        expect(
          freshnessOf(at(const Duration(seconds: 5), stale: true), now),
          LocationFreshness.outdated,
        );
        expect(
          freshnessOf(const MemberLocation(latitude: 1, longitude: 1), now),
          LocationFreshness.outdated,
        );
      },
    );

    test('no position is unavailable', () {
      expect(freshnessOf(null, now), LocationFreshness.unavailable);
      expect(
        freshnessOf(at(Duration.zero, coords: false), now),
        LocationFreshness.unavailable,
      );
    });
  });

  group('camera planner', () {
    const delhi = (lat: 28.6139, lng: 77.2090);
    const noida = (lat: 28.5355, lng: 77.3910); // ~20 km from Delhi
    const london = (lat: 51.5072, lng: -0.1276);

    test('opening: nearby members are fitted together', () {
      final plan = MapCameraPlanner.opening(points: [delhi, noida], me: delhi);
      expect(
        plan,
        const FitBounds(
          (lat: 28.5355, lng: 77.2090),
          (lat: 28.6139, lng: 77.3910),
        ),
      );
    });

    test('opening: a member on another continent never zooms out to the '
        'world — the camera stays on the user', () {
      final plan = MapCameraPlanner.opening(points: [delhi, london], me: delhi);
      expect(plan, const CenterOn(delhi, MapCameraPlanner.memberZoom));
      expect(
        MapCameraPlanner.hasDistantMembers([delhi, london], delhi),
        isTrue,
      );
      expect(
        MapCameraPlanner.hasDistantMembers([delhi, noida], delhi),
        isFalse,
      );
    });

    test('opening without the user: the selected member, else the first', () {
      expect(
        MapCameraPlanner.opening(points: [london, delhi], selected: delhi),
        const CenterOn(delhi, MapCameraPlanner.memberZoom),
      );
      expect(
        MapCameraPlanner.opening(points: [london, delhi]),
        const CenterOn(london, MapCameraPlanner.memberZoom),
      );
    });

    test('fit all includes distant members, with real coordinates', () {
      expect(
        MapCameraPlanner.fitAll([delhi, london]),
        const FitBounds(
          (lat: 28.6139, lng: -0.1276),
          (lat: 51.5072, lng: 77.2090),
        ),
      );
    });

    test('nothing to show: no camera move, no invalid bounds', () {
      expect(MapCameraPlanner.opening(points: const []), isNull);
      expect(MapCameraPlanner.fitAll(const []), isNull);
    });

    test('several people at one spot: centred, not a zero-size fit', () {
      expect(
        MapCameraPlanner.fitAll([delhi, delhi]),
        const CenterOn(delhi, MapCameraPlanner.memberZoom),
      );
    });
  });

  group('sharing status keeps device, tracking, global and family apart', () {
    const onServer = LocationTrackingStatus(trackingEnabled: true);
    const live = LocationTrackingState(
      server: onServer,
      isRunning: true,
      consentedOnThisDevice: true,
      access: grantedPrecise,
    );
    LocationSharingSettings sharing({required bool global, bool? family}) =>
        LocationSharingSettings(
          sharingEnabled: global,
          families: {'16': ?family},
        );

    test('all on: the family can see new locations', () {
      final s = MapSharingStatus.from(
        live,
        sharing(global: true, family: true),
        '16',
      );
      expect(s.tracking, TrackingPhase.active);
      expect(s.familyCanSeeNewLocations, isTrue);
      expect(s.hiddenFromThisFamily, isFalse);
    });

    test('global on, family off: tracking is still active, but the family '
        'is flagged as unable to see', () {
      final s = MapSharingStatus.from(
        live,
        sharing(global: true, family: false),
        '16',
      );
      expect(s.tracking, TrackingPhase.active);
      expect(s.globalSharing, isTrue);
      expect(s.familySharing, isFalse);
      expect(s.familyCanSeeNewLocations, isFalse);
      expect(s.hiddenFromThisFamily, isTrue);
    });

    test('global off: hidden even when the family switch is on', () {
      final s = MapSharingStatus.from(
        live,
        sharing(global: false, family: true),
        '16',
      );
      expect(s.hiddenFromThisFamily, isTrue);
    });

    test('settings not loaded: nothing is claimed either way', () {
      final s = MapSharingStatus.from(live, null, '16');
      expect(s.globalSharing, isNull);
      expect(s.familySharing, isNull);
      expect(s.familyCanSeeNewLocations, isFalse);
      expect(s.hiddenFromThisFamily, isFalse);
    });

    test('paused by GPS off / permission denied / approximate only', () {
      LocationTrackingState paused(LocationAccess access) =>
          LocationTrackingState(
            server: onServer,
            consentedOnThisDevice: true,
            access: access,
          );
      final gps = MapSharingStatus.from(
        paused(const LocationAccess(LocationAccessStatus.serviceDisabled)),
        null,
        '16',
      );
      expect(gps.tracking, TrackingPhase.paused);
      expect(gps.device, DeviceLocationState.gpsOff);

      final denied = MapSharingStatus.from(
        paused(const LocationAccess(LocationAccessStatus.deniedForever)),
        null,
        '16',
      );
      expect(denied.device, DeviceLocationState.permissionDenied);

      final approx = MapSharingStatus.from(
        live.copyWith(
          access: const LocationAccess(LocationAccessStatus.granted),
        ),
        null,
        '16',
      );
      expect(approx.device, DeviceLocationState.approximateOnly);
      expect(approx.tracking, TrackingPhase.active);
    });

    test('off, on elsewhere, unknown', () {
      expect(
        MapSharingStatus.from(
          const LocationTrackingState(),
          null,
          '16',
        ).tracking,
        TrackingPhase.off,
      );
      expect(
        MapSharingStatus.from(
          const LocationTrackingState(server: onServer),
          null,
          '16',
        ).tracking,
        TrackingPhase.onElsewhere,
      );
      expect(
        MapSharingStatus.from(
          const LocationTrackingState(statusError: 'offline'),
          null,
          '16',
        ).tracking,
        TrackingPhase.unknown,
      );
    });
  });
}
