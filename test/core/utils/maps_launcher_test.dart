import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/utils/maps_launcher.dart';

void main() {
  test('directions link: the documented URL, driving, without an origin', () {
    final uri = directionsUri(28.6139, 77.209)!;
    expect(
      uri.toString(),
      'https://www.google.com/maps/dir/?api=1'
      '&destination=28.613900,77.209000&travelmode=driving',
    );
    expect(uri.queryParameters.keys, ['api', 'destination', 'travelmode']);
  });

  test('negative and tiny values, never in exponent notation', () {
    expect(
      directionsUri(-33.8688, -151.2093)!.queryParameters['destination'],
      '-33.868800,-151.209300',
    );
    expect(
      directionsUri(0.0000001, 0)!.queryParameters['destination'],
      '0.000000,0.000000',
    );
  });

  test('the limits are valid; anything beyond or not a number is not', () {
    expect(directionsUri(90, 180), isNotNull);
    expect(directionsUri(-90, -180), isNotNull);
    for (final (lat, lng) in [
      (90.1, 0.0),
      (-90.1, 0.0),
      (0.0, 180.1),
      (0.0, -180.1),
      (double.nan, 0.0),
      (0.0, double.nan),
      (double.infinity, 0.0),
      (0.0, double.negativeInfinity),
    ]) {
      expect(directionsUri(lat, lng), isNull, reason: '$lat,$lng');
    }
  });
}
