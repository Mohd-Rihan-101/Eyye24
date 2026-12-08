import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/features/subscription/domain/payment_backend_contract.dart';
import 'package:eyye24_app/features/subscription/domain/payment_provider.dart';
import 'package:eyye24_app/features/subscription/domain/plan_option.dart';
import 'package:eyye24_app/features/subscription/domain/razorpay_payment.dart';
import 'package:eyye24_app/features/subscription/domain/user_subscription.dart';

import '../../support/razorpay_test_doubles.dart';
import '../../support/subscription_test_doubles.dart';

void main() {
  group('plans from GET /plans: amounts (paise) and plan IDs', () {
    test('Trial "1.00" = 100 paise; Family "199.00" = 19900 paise', () {
      expect(apiTrialPlan.checkoutPlan.amountPaise, 100);
      expect(apiFamilyPlan.checkoutPlan.amountPaise, 19900);
    });

    test('Trial 15 days/1 user, Family 30 days/2 users — from the API', () {
      expect(apiTrialPlan.durationDays, 15);
      expect(apiTrialPlan.totalUsers, 1);
      expect(apiFamilyPlan.durationDays, 30);
      expect(apiFamilyPlan.totalUsers, 2);
    });

    test('the backend plan ID is the API id — never hardcoded', () {
      expect(apiTrialPlan.checkoutPlan.planId, 1);
      expect(apiFamilyPlan.checkoutPlan.planId, 2);
    });

    test('backend names and features are kept exactly as sent', () {
      expect(apiFamilyPlan.name, 'Family Plan – 2+ Members');
      expect(apiFamilyPlan.features.first, '2 Members');
      expect(apiTrialPlan.features, hasLength(6));
      expect(apiFamilyPlan.features, hasLength(7));
    });

    test('only status "1" is offered (int 1 accepted; "0"/missing not)', () {
      final plans = parsePlans([
        {...plansJson()[0], 'status': 1},
        {...plansJson()[1], 'status': '0'},
        {...plansJson()[1]}..remove('status'),
      ]);
      expect(plans.map((p) => p.id), [1]);
    });

    test('a malformed plan is skipped, the rest are kept', () {
      final plans = parsePlans([
        {...plansJson()[0], 'price': 'free'},
        plansJson()[1],
        'not a plan',
      ]);
      expect(plans.map((p) => p.id), [2]);
    });

    test('missing items / description -> empty, not invented', () {
      final plan = PlanOption.fromJson(
        {...plansJson()[0]}
          ..remove('items')
          ..remove('short_description'),
      );
      expect(plan.features, isEmpty);
      expect(plan.description, isEmpty);
    });

    test('data that is not a list -> FormatException', () {
      expect(() => parsePlans({'id': 1}), throwsA(isA<FormatException>()));
    });
  });

  group('money: string prices to integer paise (no double arithmetic)', () {
    for (final (input, paise) in <(Object?, int?)>[
      ('1.00', 100),
      ('199.00', 19900),
      ('199', 19900),
      ('199.5', 19950),
      ('0.99', 99),
      (199, 19900),
      (199.0, 19900),
      ('1.005', null),
      ('-1.00', null),
      ('₹1', null),
      ('', null),
      (null, null),
    ]) {
      test('$input -> $paise', () => expect(parseRupeesToPaise(input), paise));
    }

    test('formatPaise: "₹1", "₹199", "₹1.50", "₹0.05"', () {
      expect(formatPaise(100), '₹1');
      expect(formatPaise(19900), '₹199');
      expect(formatPaise(150), '₹1.50');
      expect(formatPaise(5), '₹0.05');
    });
  });

  group('RazorpayOrder.fromData (verified create-order body)', () {
    test('parses order, key, paise amount, currency and prefill', () {
      final order = RazorpayOrder.fromData(createOrderJson(amount: 19900));
      expect(order.orderId, testOrderId);
      expect(order.keyId, testKeyId);
      expect(order.amountPaise, 19900);
      expect(order.currency, 'INR');
      expect(order.customerName, testCustomerName);
      expect(order.customerMobile, testCustomerMobile);
      expect(order.subscriptionId, 77);
      expect(order.isTestKey, isTrue);
    });

    for (final (name, body) in [
      ('no order_id', {...createOrderJson()}..remove('order_id')),
      ('no key', {...createOrderJson()}..remove('key')),
      ('fractional paise', {...createOrderJson(), 'amount': 1.5}),
      ('amount as string', {...createOrderJson(), 'amount': '100'}),
      ('no currency', {...createOrderJson()}..remove('currency')),
    ]) {
      test('rejects $name', () {
        expect(
          () => RazorpayOrder.fromData(body),
          throwsA(isA<FormatException>()),
        );
      });
    }
  });

  group('validateRazorpayOrder', () {
    String? check(RazorpayOrder order, {int expected = 100}) =>
        validateRazorpayOrder(order, expectedAmountPaise: expected);

    test('a test-mode Trial order (100 paise INR) is accepted', () {
      expect(check(testOrder()), isNull);
    });

    test('a test-mode Family order (19900 paise INR) is accepted', () {
      expect(check(testOrder(amountPaise: 19900), expected: 19900), isNull);
    });

    test('a LIVE key is refused — no live payment can start', () {
      expect(
        check(testOrder(keyId: 'rzp_live_EXAMPLE')),
        // CHANGED 2026-12-08: wording only (was 'No payment was started');
        // a refused key now gets the fixed "temporarily unavailable" text.
        paymentsUnavailableMessage,
      );
    });

    test('a key that is neither test nor live is refused', () {
      expect(check(testOrder(keyId: 'something_else')), isNotNull);
    });

    test('a non-INR currency is refused', () {
      expect(check(testOrder(currency: 'USD')), contains('currency'));
    });

    test('an order ID without the order_ prefix is refused', () {
      expect(check(testOrder(orderId: 'abc123')), isNotNull);
    });

    test('a different server amount stops the purchase (never corrected)', () {
      expect(check(testOrder(amountPaise: 200)), contains('price'));
    });

    test('zero amount is refused', () {
      expect(check(testOrder(amountPaise: 0), expected: 0), isNotNull);
    });
  });

  group('RazorpayCheckoutRequest.toOptions', () {
    test('server key, order, paise amount and INR; brand name and theme; '
        'prefill from create-order', () {
      final order = testOrder();
      final options = RazorpayCheckoutRequest(
        order: order,
        planName: 'Trial',
        prefillName: order.customerName,
        prefillContact: order.customerMobile,
      ).toOptions();
      expect(options['key'], testKeyId);
      expect(options['order_id'], testOrderId);
      expect(options['amount'], 100);
      expect(options['currency'], 'INR');
      expect(options['name'], 'EYYE24');
      expect(options['description'], 'Trial');
      expect(options['prefill'], {
        'name': testCustomerName,
        'contact': testCustomerMobile,
      });
      expect((options['theme'] as Map)['color'], startsWith('#'));
    });

    test('no prefill is invented when none is known; no email is sent', () {
      final options = RazorpayCheckoutRequest(
        order: testOrder(),
        planName: 'Trial',
        prefillName: '  ',
      ).toOptions();
      expect(options.containsKey('prefill'), isFalse);
      expect(options.toString(), isNot(contains('email')));
    });

    test('never restricts methods, never carries a secret', () {
      final options = RazorpayCheckoutRequest(
        order: testOrder(),
        planName: 'Trial',
      ).toOptions();
      expect(options.containsKey('method'), isFalse);
      expect(options.toString().toLowerCase(), isNot(contains('secret')));
    });
  });

  test('verify body has exactly the three checkout values', () {
    const success = RazorpayCheckoutSuccess(
      paymentId: testPaymentId,
      orderId: testOrderId,
      signature: testSignature,
    );
    expect(success.toVerifyJson(), {
      'razorpay_order_id': testOrderId,
      'razorpay_payment_id': testPaymentId,
      'razorpay_signature': testSignature,
    });
  });

  group('parseCurrentSubscription (is_active is the only source of truth)', () {
    test('is_active:true -> active server record with the details sent', () {
      final s = parseCurrentSubscription(activeCurrentJson(), userId: 7)!;
      expect(s.userId, 7);
      expect(s.serverIsActive, isTrue);
      expect(s.planName, 'Trial');
      expect(s.planId, '1');
      expect(s.startedAt, DateTime.utc(2026, 11, 16, 10));
      expect(s.expiresAt, DateTime.utc(2026, 12, 1, 10));
      expect(s.source, razorpayPaymentSource);
    });

    test('is_active:true stays active even past a reported end date (the '
        'device clock never overrides the backend)', () {
      final s = parseCurrentSubscription(activeCurrentJson(), userId: 7)!;
      expect(s.isActiveFor(7, DateTime.utc(2099)), isTrue);
      expect(s.isActiveFor(8, DateTime.utc(2026)), isFalse);
    });

    test('is_active:true with an unknown/empty subscription shape -> '
        'active, details simply unknown', () {
      for (final subscription in [null, 'x', <String, dynamic>{}]) {
        final s = parseCurrentSubscription({
          'is_active': true,
          'subscription': subscription,
        }, userId: 7)!;
        expect(s.isActiveFor(7, DateTime.utc(2026)), isTrue);
        expect(s.planName, isNull);
        expect(s.expiresAt, isNull);
      }
    });

    test('the subscription "amount" is never read (unknown unit)', () {
      final s = parseCurrentSubscription(
        activeCurrentJson(subscription: {'amount': '199.00'}),
        userId: 7,
      )!;
      expect(s.amountPaise, isNull);
    });

    test('is_active:false -> none, even with a subscription object', () {
      expect(parseCurrentSubscription(inactiveCurrentJson, userId: 7), isNull);
      expect(
        parseCurrentSubscription({
          'is_active': false,
          'subscription': {'status': 'pending'},
        }, userId: 7),
        isNull,
      );
    });

    test('missing or unreadable is_active -> FormatException (an error, '
        'not "none" and never "active")', () {
      for (final data in [
        {'subscription': null},
        {'is_active': 'yes'},
        'not an object',
      ]) {
        expect(
          () => parseCurrentSubscription(data, userId: 7),
          throwsA(isA<FormatException>()),
        );
      }
    });
  });

  group('payment status values', () {
    test('"pending" (confirmed) -> unpaid', () {
      expect(classifyPaymentStatus('pending'), PaymentOrderState.unpaid);
    });

    test('assumed values map as documented; unknown stays unknown', () {
      expect(classifyPaymentStatus('paid'), PaymentOrderState.paid);
      expect(classifyPaymentStatus('captured'), PaymentOrderState.paid);
      expect(classifyPaymentStatus('failed'), PaymentOrderState.closed);
      expect(classifyPaymentStatus('expired'), PaymentOrderState.closed);
      expect(classifyPaymentStatus('weird'), PaymentOrderState.unknown);
      expect(classifyPaymentStatus(null), PaymentOrderState.unknown);
      expect(classifyPaymentStatus(1), PaymentOrderState.unknown);
    });
  });

  group('verify-payment success body', () {
    test('any 2xx body counts as submitted, except explicit success:false', () {
      expect(isVerifySubmitted({'success': true}), isTrue);
      expect(isVerifySubmitted({'data': {}}), isTrue);
      expect(isVerifySubmitted(null), isTrue);
      expect(isVerifySubmitted({'success': false}), isFalse);
    });
  });

  group('resolvePaymentProvider', () {
    test('not requested -> local demo (unchanged default)', () {
      expect(
        resolvePaymentProvider(
          razorpayTestRequested: false,
          isProduction: false,
          isSupportedPlatform: true,
        ),
        PaymentProvider.localDemo,
      );
    });

    test('requested on Android/iOS outside production -> Razorpay test', () {
      expect(
        resolvePaymentProvider(
          razorpayTestRequested: true,
          isProduction: false,
          isSupportedPlatform: true,
        ),
        PaymentProvider.razorpay,
      );
    });

    // CHANGED 2026-12-05 (live payments): production now ALWAYS uses
    // Razorpay on Android/iOS (was: unavailable). The "never the demo"
    // guarantee is kept and now checked for every flag/platform combination.
    test(
      'production -> Razorpay (with or without the flag), never the demo',
      () {
        for (final flag in [true, false]) {
          expect(
            resolvePaymentProvider(
              razorpayTestRequested: flag,
              isProduction: true,
              isSupportedPlatform: true,
            ),
            PaymentProvider.razorpay,
            reason: 'flag=$flag',
          );
          expect(
            resolvePaymentProvider(
              razorpayTestRequested: flag,
              isProduction: true,
              isSupportedPlatform: false,
            ),
            PaymentProvider.unavailable,
            reason: 'unsupported platform, flag=$flag',
          );
        }
      },
    );

    test('requested on an unsupported platform -> unavailable', () {
      expect(
        resolvePaymentProvider(
          razorpayTestRequested: true,
          isProduction: false,
          isSupportedPlatform: false,
        ),
        PaymentProvider.unavailable,
      );
    });
  });
}
