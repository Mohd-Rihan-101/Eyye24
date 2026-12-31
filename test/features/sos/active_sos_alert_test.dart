import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/features/sos/domain/active_sos_alert.dart';
import 'package:eyye24_app/features/sos/presentation/providers/active_sos_list_controller.dart';

// Made-up people and places only.
ActiveSosAlert _parse([Map<String, dynamic> overrides = const {}]) =>
    ActiveSosAlert.fromJson({
      'sos_id': 501,
      'family_id': 12,
      'family_name': 'Test Circle',
      'triggered_by': 10,
      'triggered_by_name': 'Test Sender',
      'raised_by_me': false,
      'message': null,
      'latitude': '28.4595000',
      'longitude': '77.0266000',
      'triggered_at': '2026-10-18T10:20:00.000000Z',
      'acknowledged_by_me': true,
      'ack_count': 2,
      ...overrides,
    });

void main() {
  test('parses every field, with string coordinates', () {
    final alert = _parse();
    expect(alert.sosId, '501');
    expect(alert.familyId, '12');
    expect(alert.familyName, 'Test Circle');
    expect(alert.triggeredByName, 'Test Sender');
    expect(alert.raisedByMe, isFalse);
    expect(alert.latitude, 28.4595);
    expect(alert.longitude, 77.0266);
    expect(alert.triggeredAt, DateTime.utc(2026, 10, 18, 10, 20));
    expect(alert.acknowledgedByMe, isTrue);
    expect(alert.ackCount, 2);
  });

  test('number coordinates, whole numbers and zero included', () {
    expect(_parse({'latitude': 28.5, 'longitude': 77}).longitude, 77.0);
    expect(_parse({'latitude': 0, 'longitude': 0}).hasLocation, isTrue);
  });

  test('null name and null coordinates', () {
    final alert = _parse({
      'triggered_by_name': null,
      'latitude': null,
      'longitude': null,
    });
    expect(alert.triggeredByName, isNull);
    expect(alert.hasLocation, isFalse);
  });

  test('invalid or half coordinates: no location, but the alert stays', () {
    for (final overrides in <Map<String, dynamic>>[
      {'latitude': null},
      {'longitude': null},
      {'latitude': 'north'},
      {'latitude': '95'},
      {'longitude': 181},
      {'longitude': ''},
      {'latitude': true},
    ]) {
      final alert = _parse(overrides);
      expect(alert.sosId, '501', reason: '$overrides');
      expect(alert.latitude, isNull, reason: '$overrides');
      expect(alert.longitude, isNull, reason: '$overrides');
    }
  });

  test('other unusable details never hide the alert', () {
    final alert = _parse({
      'family_name': null,
      'triggered_at': 'just now',
      'ack_count': null,
      'acknowledged_by_me': null,
    });
    expect(alert.familyName, isNull);
    expect(alert.triggeredAt, isNull);
    expect(alert.ackCount, 0);
    expect(alert.acknowledgedByMe, isFalse);
  });

  test('an invalid SOS or circle id is an error', () {
    for (final overrides in <Map<String, dynamic>>[
      {'sos_id': null},
      {'sos_id': -1},
      {'family_id': null},
      {'family_id': ''},
    ]) {
      expect(
        () => _parse(overrides),
        throwsFormatException,
        reason: '$overrides',
      );
    }
  });

  test('map link: the documented URL, never in exponent notation', () {
    expect(
      sosMapUri(28.4595, -77.0266).toString(),
      'https://www.google.com/maps/search/?api=1&query=28.459500,-77.026600',
    );
    expect(sosMapUri(0.0000001, 0).queryParameters['query'],
        '0.000000,0.000000');
  });
}
