import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/features/subscription/domain/guardian_contact.dart';
import 'package:eyye24_app/features/subscription/domain/payment.dart';
import 'package:eyye24_app/features/subscription/domain/subscription_plan.dart';

GuardianContact _g(String number, {String code = '+91'}) =>
    GuardianContact(countryCode: code, number: number);

void main() {
  group('plans', () {
    test('Individual uses the exact reference prices', () {
      expect(PlanType.individual.priceFor(BillingCycle.monthly), 49);
      expect(PlanType.individual.priceFor(BillingCycle.yearly), 499);
      expect(PlanType.individual.isPurchasable, isTrue);
    });

    test('"Save 15%" is derived from the prices, not hardcoded', () {
      // 12 x 49 = 588; (588 - 499) / 588 = 15.1%.
      expect(PlanType.individual.yearlySavingsPercent, 15);
    });

    test('Family pricing is not invented', () {
      expect(PlanType.family.priceFor(BillingCycle.monthly), isNull);
      expect(PlanType.family.priceFor(BillingCycle.yearly), isNull);
      expect(PlanType.family.isPurchasable, isFalse);
      expect(PlanType.family.yearlySavingsPercent, isNull);
    });

    test('only the two documented plans exist', () {
      expect(PlanType.values, [PlanType.individual, PlanType.family]);
    });

    test('labels', () {
      expect(formatRupees(49), '₹49');
      expect(BillingCycle.monthly.periodLabel, 'Month');
      expect(BillingCycle.yearly.periodLabel, 'Year');
      expect(PlanType.individual.planName, 'Individual Plan');
    });
  });

  test('payment methods: exactly UPI, Card, Net Banking, Wallet', () {
    expect(PaymentMethod.values.map((m) => m.label), [
      'UPI',
      'Card',
      'Net Banking',
      'Wallet',
    ]);
  });

  test('payment request converts rupees to paise for Razorpay', () {
    const request = PaymentRequest(
      plan: PlanType.individual,
      cycle: BillingCycle.yearly,
      amountRupees: 499,
      method: PaymentMethod.upi,
    );
    expect(request.amountPaise, 49900);
  });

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
