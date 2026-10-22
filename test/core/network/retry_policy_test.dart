import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/network/retry_policy.dart';

void main() {
  late List<Duration> waits;
  late RetryPolicy policy;

  setUp(() {
    waits = [];
    policy = RetryPolicy(sleep: (delay) async => waits.add(delay));
  });

  Future<int> failing(List<Object> errors, {required bool idempotent}) {
    var calls = 0;
    return policy.run(() async {
      calls++;
      if (errors.isNotEmpty) throw errors.removeAt(0);
      return calls;
    }, idempotent: idempotent);
  }

  test('a success is returned without waiting', () async {
    expect(await failing([], idempotent: false), 1);
    expect(waits, isEmpty);
  });

  test('network failures back off exponentially, at most 3 attempts', () async {
    expect(
      await failing([
        const NetworkException('a'),
        const NetworkException('b'),
      ], idempotent: false),
      3,
    );
    expect(waits, const [Duration(seconds: 2), Duration(seconds: 4)]);

    await expectLater(
      failing(
        List.filled(3, const NetworkException('c'), growable: true),
        idempotent: false,
      ),
      throwsA(isA<NetworkException>()),
    );
  });

  test('429 honours retry_after; one above maxDelay is not retried', () async {
    expect(
      await failing([
        const ServerException('slow', statusCode: 429, retryAfterSeconds: 9),
      ], idempotent: false),
      2,
    );
    expect(waits, const [Duration(seconds: 9)]);

    waits.clear();
    await expectLater(
      failing([
        const ServerException('slow', statusCode: 429, retryAfterSeconds: 3600),
      ], idempotent: false),
      throwsA(isA<ServerException>()),
    );
    expect(waits, isEmpty);
  });

  test('429 without retry_after uses the backoff', () async {
    await failing([const ServerException('slow', statusCode: 429)], idempotent: false);
    expect(waits, const [Duration(seconds: 2)]);
  });

  test('timeouts and 502/503/504 are retried only when idempotent', () async {
    for (final error in const <Object>[
      RequestTimeoutException('t'),
      ServerException('bad gateway', statusCode: 502),
      ServerException('unavailable', statusCode: 503),
      ServerException('gateway timeout', statusCode: 504),
    ]) {
      expect(await failing([error], idempotent: true), 2, reason: '$error');
      await expectLater(
        failing([error], idempotent: false),
        throwsA(error),
        reason: '$error',
      );
    }
  });

  test('client errors and 500 are never retried', () async {
    for (final error in const <Object>[
      UnauthorizedException('u', statusCode: 401),
      UnauthorizedException('f', statusCode: 403),
      ServerException('nf', statusCode: 404),
      ServerException('c', statusCode: 409),
      ValidationException('v'),
      ServerException('boom', statusCode: 500),
      UnknownException('?'),
    ]) {
      await expectLater(
        failing([error], idempotent: true),
        throwsA(error),
        reason: '$error',
      );
    }
    expect(waits, isEmpty);
  });

  test('the backoff is capped at maxDelay', () {
    const capped = RetryPolicy(maxAttempts: 10, maxDelay: Duration(seconds: 5));
    expect(
      capped.delayBeforeRetry(
        const NetworkException('x'),
        attempt: 6,
        idempotent: false,
      ),
      const Duration(seconds: 5),
    );
  });
}
