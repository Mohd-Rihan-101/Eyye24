import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/features/location/domain/location_access.dart';
import 'package:eyye24_app/features/sos/data/sos_location_reader.dart';
import 'package:eyye24_app/features/sos/domain/sos_backend_contract.dart';

import '../location/location_test_doubles.dart';

void main() {
  group('classifySosSendFailure', () {
    final cases = <Object, SosFailureKind>{
      const NetworkException('x'): SosFailureKind.offline,
      const RequestTimeoutException('x'): SosFailureKind.mayHaveBeenSent,
      const UnauthorizedException('x', statusCode: 401):
          SosFailureKind.sessionExpired,
      const UnauthorizedException('x', statusCode: 403):
          SosFailureKind.forbidden,
      const ValidationException('x'): SosFailureKind.notSent,
      ArgumentError('x'): SosFailureKind.notSent,
      const ServerException('x', statusCode: 404): SosFailureKind.notSent,
      const ServerException('x', statusCode: 409): SosFailureKind.notSent,
      const ServerException('x', statusCode: 429): SosFailureKind.rateLimited,
      const ServerException('x', statusCode: 500):
          SosFailureKind.mayHaveBeenSent,
      const ServerException('x', statusCode: 503):
          SosFailureKind.mayHaveBeenSent,
      const ServerException('x'): SosFailureKind.mayHaveBeenSent,
      const UnknownException('x'): SosFailureKind.mayHaveBeenSent,
      StateError('x'): SosFailureKind.mayHaveBeenSent,
    };
    cases.forEach((error, kind) {
      test('$error -> $kind', () {
        expect(classifySosSendFailure(error).kind, kind);
      });
    });

    test('only an unconfirmed outcome counts as "may have been sent"', () {
      for (final kind in SosFailureKind.values) {
        expect(
          SosSendFailure(kind).mayHaveBeenSent,
          kind == SosFailureKind.mayHaveBeenSent,
        );
      }
    });

    test('retry_after is used only when it is a sane number of seconds', () {
      int? wait(int? seconds) => classifySosSendFailure(
        ServerException('x', statusCode: 429, retryAfterSeconds: seconds),
      ).retryAfterSeconds;
      expect(wait(30), 30);
      expect(wait(null), isNull);
      expect(wait(0), isNull);
      expect(wait(-5), isNull);
      expect(wait(999999), isNull);
    });

    test('no outcome text contains the server message', () {
      const raw = 'SQLSTATE /var/www secret';
      for (final error in <Object>[
        const ServerException(raw, statusCode: 422),
        const ServerException(raw, statusCode: 500),
        const UnauthorizedException(raw, statusCode: 403),
        const ValidationException(raw),
      ]) {
        final failure = classifySosSendFailure(error);
        expect(failure.title, isNot(contains('SQLSTATE')));
        expect(failure.message, isNot(contains('SQLSTATE')));
        expect(
          describeSosAlertError(error, fallback: 'fallback'),
          isNot(contains('SQLSTATE')),
        );
      }
    });

    test('isSosSessionExpired: 401 only', () {
      expect(
        isSosSessionExpired(const UnauthorizedException('x', statusCode: 401)),
        isTrue,
      );
      expect(
        isSosSessionExpired(const UnauthorizedException('x', statusCode: 403)),
        isFalse,
      );
      expect(isSosSessionExpired(const NetworkException('x')), isFalse);
    });
  });

  group('SosLocationReader', () {
    final now = DateTime.utc(2026, 12, 7, 12);
    DeviceFix fix({
      double lat = 10,
      double lng = 20,
      Duration age = const Duration(seconds: 5),
      bool mocked = false,
    }) => DeviceFix(
      latitude: lat,
      longitude: lng,
      accuracy: 10,
      timestamp: now.subtract(age),
      isMocked: mocked,
    );

    Future<SosLocation?> read(
      FakeDeviceLocationService service, {
      bool allowMocked = false,
    }) async {
      final attempt = SosLocationReader(
        service,
        () => now,
        allowMocked,
      ).start();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      return attempt.take();
    }

    test('a fresh fix is used, with a short time limit', () async {
      final service = FakeDeviceLocationService()..current = fix();
      final location = await read(service);
      expect(location?.latitude, 10);
      expect(location?.longitude, 20);
      expect(service.currentPositionCalls, [
        SosLocationReader.currentPositionTimeLimit,
      ]);
      expect(
        SosLocationReader.currentPositionTimeLimit,
        lessThanOrEqualTo(const Duration(seconds: 10)),
      );
    });

    test('without permission nothing is read and nothing prompts', () async {
      final service = FakeDeviceLocationService(
        access: const LocationAccess(LocationAccessStatus.deniedForever),
      )..current = fix();
      expect(await read(service), isNull);
      expect(service.requestCount, 0);
      expect(service.currentPositionCalls, isEmpty);
    });

    test('old, mocked or out-of-range fixes are rejected', () async {
      for (final bad in [
        fix(age: const Duration(minutes: 5)),
        fix(mocked: true),
        fix(lat: 91),
        fix(lng: double.nan),
      ]) {
        final service = FakeDeviceLocationService()..current = bad;
        expect(await read(service), isNull, reason: '$bad');
      }
    });

    test('a mocked fix is allowed only when mock locations are allowed '
        '(debug builds)', () async {
      final service = FakeDeviceLocationService()..current = fix(mocked: true);
      expect(await read(service, allowMocked: true), isNotNull);
    });

    test('take() closes the attempt: a later fix is ignored', () async {
      final service = FakeDeviceLocationService()
        ..currentCompleter = Completer<DeviceFix?>();
      final attempt = SosLocationReader(service, () => now, false).start();
      await Future<void>.delayed(Duration.zero);
      expect(attempt.take(), isNull);
      service.currentCompleter!.complete(fix());
      await Future<void>.delayed(Duration.zero);
      expect(attempt.take(), isNull);
    });
  });
}
