import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/features/location/domain/location_sharing_settings.dart';
import 'package:eyye24_app/features/location/domain/location_tracking_status.dart';
import 'package:eyye24_app/features/location/domain/location_update.dart';
import 'package:eyye24_app/features/location/domain/member_location.dart';
import 'package:eyye24_app/features/location/domain/upload_policy.dart';

void main() {
  group('LocationTrackingStatus', () {
    test('reads the documented fields, at the top level or nested', () {
      final flat = LocationTrackingStatus.fromData({
        'tracking_enabled': true,
        'sharing_enabled': 0,
        'history_enabled': '1',
        'last_recorded_at': '2026-11-16T07:30:00Z',
        'is_stale': false,
      });
      expect(flat.trackingEnabled, isTrue);
      expect(flat.sharingEnabled, isFalse);
      expect(flat.historyEnabled, isTrue);
      expect(flat.lastRecordedAt, DateTime.utc(2026, 11, 16, 7, 30));
      expect(flat.isStale, isFalse);

      final nested = LocationTrackingStatus.fromData({
        'status': {'tracking_enabled': false},
      });
      expect(nested.trackingEnabled, isFalse);
      expect(nested.sharingEnabled, isNull);
    });

    test('an unrecognisable body is an error, never "disabled"', () {
      expect(
        () => LocationTrackingStatus.fromData({'foo': 1}),
        throwsFormatException,
      );
      expect(
        () => LocationTrackingStatus.fromData(null),
        throwsFormatException,
      );
    });
  });

  group('MemberLocation', () {
    test('accepts Laravel decimal strings and a nested location object', () {
      final location = MemberLocation.tryParse({
        'user': {'id': 7, 'name': 'Ravi'},
        'location': {
          'latitude': '28.4089000',
          'longitude': '77.3178000',
          'accuracy': '12.50',
          'battery_level': 78,
          'recorded_at': '2026-11-16T07:30:00Z',
        },
      })!;
      expect(location.userId, '7');
      expect(location.name, 'Ravi');
      expect(location.latitude, 28.4089);
      expect(location.longitude, 77.3178);
      expect(location.accuracy, 12.5);
      expect(location.batteryLevel, 78);
      expect(location.hasCoordinates, isTrue);
    });

    test('an entry without coordinates is kept but not placeable', () {
      final location = MemberLocation.tryParse({
        'user_id': 3,
        'latitude': null,
        'longitude': null,
      })!;
      expect(location.userId, '3');
      expect(location.hasCoordinates, isFalse);
    });

    test('out-of-range coordinates are not placeable', () {
      expect(
        MemberLocation.tryParse({
          'latitude': 91,
          'longitude': 10,
        })!.hasCoordinates,
        isFalse,
      );
    });

    test('listFromData takes data itself or the first list inside it', () {
      expect(
        MemberLocation.listFromData([
          {'user_id': 1},
        ]),
        hasLength(1),
      );
      expect(
        MemberLocation.listFromData({
          'family_id': 12,
          'locations': [
            {'user_id': 1},
            {'user_id': 2},
            'junk',
          ],
        }),
        hasLength(2),
      );
      expect(MemberLocation.listFromData(null), isEmpty);
      expect(
        () => MemberLocation.listFromData({'count': 0}),
        throwsFormatException,
      );
    });
  });

  group('LocationSharingSettings', () {
    // The exact structure GET /locations/sharing returned from the live
    // backend (values are placeholders).
    Map<String, Object?> liveShape({bool global = true}) => {
      'settings': {
        'tracking_enabled': true,
        'sharing_enabled': global,
        'history_enabled': false,
      },
      'families': [
        {
          'family_group_id': 16,
          'sharing_enabled': true,
          'consented_at': '2026-11-17T09:00:00.000000Z',
          'revoked_at': '2026-11-16T09:00:00.000000Z',
        },
        {
          'family_group_id': 12,
          'sharing_enabled': false,
          'consented_at': '2026-11-15T09:00:00.000000Z',
          'revoked_at': '2026-11-17T08:00:00.000000Z',
        },
      ],
    };

    test('live shape: global from data.settings, families keyed by '
        'family_group_id', () {
      final settings = LocationSharingSettings.fromData(liveShape());
      expect(settings.sharingEnabled, isTrue);
      expect(settings.families, {'16': true, '12': false});
      expect(settings.isSharedWith('16'), isTrue);
      expect(settings.isSharedWith('12'), isFalse);
      // No entry: the documented default is disabled.
      expect(settings.isSharedWith('99'), isFalse);
      expect(
        LocationSharingSettings.fromData(
          liveShape(global: false),
        ).sharingEnabled,
        isFalse,
      );
    });

    test('an entry without family_group_id is ignored, not guessed', () {
      final settings = LocationSharingSettings.fromData({
        'settings': {'sharing_enabled': true},
        'families': [
          {'family_id': 16, 'sharing_enabled': true},
          {'sharing_enabled': true},
        ],
      });
      expect(settings.families, isEmpty);
    });

    test('settings without families, or families without settings', () {
      expect(
        LocationSharingSettings.fromData({
          'settings': {'sharing_enabled': false},
        }).families,
        isEmpty,
      );
      expect(
        LocationSharingSettings.fromData({
          'families': <Object>[],
        }).sharingEnabled,
        isNull,
      );
    });

    test('an unrecognisable body is an error', () {
      expect(
        () => LocationSharingSettings.fromData({'x': 1}),
        throwsFormatException,
      );
    });
  });

  group('LocationUpdate', () {
    final now = DateTime.utc(2026, 11, 16, 7, 30, 5);
    LocationUpdate update({
      double lat = 28.4089,
      double lng = 77.3178,
      double accuracy = 10,
      DateTime? at,
      double? speed,
      double? heading,
      int? battery,
    }) => LocationUpdate(
      deviceId: 'eyye24-android-abc',
      eventUuid: 'e1',
      latitude: lat,
      longitude: lng,
      accuracy: accuracy,
      recordedAt: at ?? DateTime.utc(2026, 11, 16, 7, 30),
      speed: speed,
      heading: heading,
      batteryLevel: battery,
    );

    test('toJson matches the Phase 1 contract, in UTC, with no user_id', () {
      final json = update(
        speed: 1.234,
        heading: 90,
        battery: 85,
        at: DateTime.utc(2026, 11, 16, 7, 30),
      ).toJson();
      expect(json, {
        'device_id': 'eyye24-android-abc',
        'event_uuid': 'e1',
        'latitude': 28.4089,
        'longitude': 77.3178,
        'accuracy': 10.0,
        'speed': 1.23,
        'heading': 90.0,
        'battery_level': 85,
        'recorded_at': '2026-11-16T07:30:00.000Z',
      });
      expect(json.containsKey('user_id'), isFalse);
    });

    test('unmeasured speed, heading and battery are omitted, not zero', () {
      final json = update().toJson();
      expect(json.containsKey('speed'), isFalse);
      expect(json.containsKey('heading'), isFalse);
      expect(json.containsKey('battery_level'), isFalse);
    });

    test('validate rejects invalid fixes', () {
      expect(update().validate(now: now), isNull);
      expect(update(lat: 95).validate(now: now), isNotNull);
      expect(update(lng: -181).validate(now: now), isNotNull);
      expect(update(lat: double.nan).validate(now: now), isNotNull);
      expect(update(lat: 0, lng: 0).validate(now: now), isNotNull);
      expect(update(accuracy: -1).validate(now: now), isNotNull);
      expect(
        update(at: now.add(const Duration(minutes: 5))).validate(now: now),
        isNotNull,
      );
      expect(
        update(
          at: now.subtract(const Duration(minutes: 30)),
        ).validate(now: now),
        isNotNull,
      );
    });

    test('newEventUuid is a fresh RFC 4122 v4 UUID each time', () {
      final pattern = RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
      );
      final random = Random(1);
      final ids = {for (var i = 0; i < 50; i++) newEventUuid(random)};
      expect(ids, hasLength(50));
      expect(ids.every(pattern.hasMatch), isTrue);
    });
  });

  group('UploadPolicy', () {
    const policy = UploadPolicy();
    final t0 = DateTime(2026, 11, 16, 12);
    final last = SentFix(latitude: 28.4089, longitude: 77.3178, sentAt: t0);
    // ~111 m north of `last`.
    const movedLat = 28.4099;

    bool upload({
      SentFix? from,
      double lat = movedLat,
      required Duration after,
      bool foreground = true,
      DateTime? lastAttemptAt,
      DateTime? notBefore,
    }) => policy.shouldUpload(
      last: from,
      latitude: lat,
      longitude: 77.3178,
      accuracy: 8,
      now: t0.add(after),
      inForeground: foreground,
      lastAttemptAt: lastAttemptAt,
      notBefore: notBefore,
    );

    test('the first fix is always sent', () {
      expect(upload(after: Duration.zero), isTrue);
    });

    test('moving in the foreground: about every 12 s', () {
      expect(upload(from: last, after: const Duration(seconds: 5)), isFalse);
      expect(upload(from: last, after: const Duration(seconds: 12)), isTrue);
    });

    test('moving in the background: about every 45 s', () {
      expect(
        upload(
          from: last,
          after: const Duration(seconds: 30),
          foreground: false,
        ),
        isFalse,
      );
      expect(
        upload(
          from: last,
          after: const Duration(seconds: 45),
          foreground: false,
        ),
        isTrue,
      );
    });

    test('stationary: only a heartbeat every 3 min', () {
      expect(
        upload(from: last, lat: 28.40891, after: const Duration(minutes: 1)),
        isFalse,
      );
      expect(
        upload(from: last, lat: 28.40891, after: const Duration(minutes: 3)),
        isTrue,
      );
    });

    test('failed attempts are spaced out too, and 429 waits', () {
      expect(
        upload(after: const Duration(seconds: 5), lastAttemptAt: t0),
        isFalse,
      );
      expect(
        upload(
          after: const Duration(seconds: 30),
          notBefore: t0.add(const Duration(minutes: 1)),
        ),
        isFalse,
      );
    });

    test('distanceMeters is a sane haversine', () {
      expect(
        distanceMeters(28.4089, 77.3178, 28.4099, 77.3178),
        closeTo(111, 2),
      );
    });
  });
}
