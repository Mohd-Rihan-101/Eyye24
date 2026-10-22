import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_error_mapper.dart';

String _describe(Object e) => describeAuthError(e, fallback: 'FALLBACK');

void main() {
  group('describeAuthError keeps failure categories distinguishable', () {
    test('connection error says "Unable to connect"', () {
      expect(
        _describe(const NetworkException('Failed host lookup')),
        startsWith('Unable to connect.'),
      );
    });

    test('a timeout is NOT reported as a plain connection error', () {
      final text = _describe(const RequestTimeoutException('timed out'));
      expect(text, startsWith('The connection timed out.'));
      expect(text, isNot(startsWith('Unable to connect')));
    });

    test('422 shows the backend validation message', () {
      expect(
        _describe(const ValidationException('The mobile field is invalid.')),
        'The mobile field is invalid.',
      );
    });

    test('429 shows the backend message plus the server retry_after', () {
      expect(
        _describe(
          const ServerException(
            'Too many OTP requests.',
            statusCode: 429,
            retryAfterSeconds: 45,
          ),
        ),
        'Too many OTP requests. Try again in 45 seconds.',
      );
    });

    test('429 does not repeat a wait the backend message already states', () {
      expect(
        _describe(
          const ServerException(
            'Please try again in 45 seconds.',
            statusCode: 429,
            retryAfterSeconds: 45,
          ),
        ),
        'Please try again in 45 seconds.',
      );
    });

    test('429 with no message and no retry_after still explains the limit', () {
      expect(
        _describe(const ServerException('', statusCode: 429)),
        'Too many attempts. Please wait before trying again.',
      );
    });

    test(
      '429 with a backend message and no retry_after shows it unchanged',
      () {
        expect(
          _describe(
            const ServerException(
              'Please wait before requesting another OTP.',
              statusCode: 429,
            ),
          ),
          'Please wait before requesting another OTP.',
        );
      },
    );

    test('5xx is a server problem, never an internet problem', () {
      for (final status in [500, 502, 503]) {
        final text = _describe(
          ServerException('Server Error', statusCode: status),
        );
        expect(text, startsWith('Our server is having trouble'));
        expect(text, isNot(contains('internet')));
      }
    });

    test('401/403 show the backend authentication/account message', () {
      expect(
        _describe(
          const UnauthorizedException('Account suspended.', statusCode: 403),
        ),
        'Account suspended.',
      );
    });

    test('unknown errors use the caller fallback', () {
      expect(_describe(StateError('boom')), 'FALLBACK');
    });
  });
}
