import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/features/subscription/domain/guardian_contact.dart';

GuardianContact _g(String number, {String code = '+91'}) =>
    GuardianContact(countryCode: code, number: number);

void main() {
  group('validateGuardianNumber', () {
    test('empty', () {
      expect(validateGuardianNumber('+91', ''), 'Enter a mobile number');
    });
    test('+91 needs exactly 10 digits', () {
      expect(validateGuardianNumber('+91', '98765'), contains('10-digit'));
      expect(
        validateGuardianNumber('+91', '98765432101'),
        contains('10-digit'),
      );
      expect(validateGuardianNumber('+91', '9876543210'), isNull);
    });
    test('other codes accept 7-15 digits', () {
      expect(validateGuardianNumber('+1', '123456'), isNotNull);
      expect(validateGuardianNumber('+1', '4155550123'), isNull);
    });
  });

  group('validateGuardianPair', () {
    test('two different valid numbers pass', () {
      final errors = validateGuardianPair(
        first: _g('9876543210'),
        second: _g('9123456780'),
      );
      expect(errors.first, isNull);
      expect(errors.second, isNull);
    });

    test('the same number twice is rejected on the second field', () {
      final errors = validateGuardianPair(
        first: _g('9876543210'),
        second: _g('9876543210'),
      );
      expect(errors.first, isNull);
      expect(errors.second, 'Guardian numbers must be different');
    });

    test(
      'same digits under a different country code are different numbers',
      () {
        final errors = validateGuardianPair(
          first: _g('9876543210'),
          second: _g('9876543210', code: '+1'),
        );
        expect(errors.second, isNull);
      },
    );

    test("the user's own number is rejected", () {
      final errors = validateGuardianPair(
        first: _g('9876543210'),
        second: _g('9123456780'),
        ownMobileE164: '+919876543210',
      );
      expect(errors.first, contains('not your own'));
      expect(errors.second, isNull);
    });
  });
}
