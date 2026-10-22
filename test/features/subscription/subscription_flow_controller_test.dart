import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/features/subscription/data/payment_repository.dart';
import 'package:eyye24_app/features/subscription/data/payment_ui_preview.dart';
import 'package:eyye24_app/features/subscription/domain/guardian_contact.dart';
import 'package:eyye24_app/features/subscription/domain/payment.dart';
import 'package:eyye24_app/features/subscription/domain/subscription_plan.dart';
import 'package:eyye24_app/features/subscription/presentation/providers/subscription_flow_controller.dart';
import 'package:eyye24_app/features/subscription/presentation/providers/subscription_flow_state.dart';

/// Stand-in for the future Razorpay-backed repository.
class _FakePaymentRepository implements PaymentRepository {
  _FakePaymentRepository(this.respond);
  Future<PaymentResult> Function(PaymentRequest) respond;
  final requests = <PaymentRequest>[];

  @override
  Future<PaymentResult> checkout(PaymentRequest request) {
    requests.add(request);
    return respond(request);
  }
}

ProviderContainer _container({PaymentRepository? repository}) {
  final container = ProviderContainer(
    overrides: [
      if (repository != null)
        paymentRepositoryProvider.overrideWithValue(repository),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

SubscriptionFlowController _ctrl(ProviderContainer c) =>
    c.read(subscriptionFlowProvider.notifier);
SubscriptionFlowState _state(ProviderContainer c) =>
    c.read(subscriptionFlowProvider);

void _chooseIndividualMonthly(ProviderContainer c) {
  _ctrl(c)
    ..selectPlan(PlanType.individual)
    ..selectCycle(BillingCycle.monthly);
}

void main() {
  test('starts with Individual and no cycle, so Continue is disabled', () {
    final c = _container();
    expect(_state(c).plan, PlanType.individual);
    expect(_state(c).cycle, isNull);
    expect(_state(c).canContinueToPayment, isFalse);
  });

  test('plan + cycle selection drives the amount', () {
    final c = _container();
    _ctrl(c).selectCycle(BillingCycle.yearly);
    expect(_state(c).amount, 499);
    expect(_state(c).canContinueToPayment, isTrue);
    _ctrl(c).selectCycle(BillingCycle.monthly);
    expect(_state(c).amount, 49);
  });

  test('Family (unpriced) cannot continue to payment', () {
    final c = _container();
    _ctrl(c)
      ..selectCycle(BillingCycle.monthly)
      ..selectPlan(PlanType.family);
    expect(_state(c).amount, isNull);
    expect(_state(c).canContinueToPayment, isFalse);
  });

  test('guardians are kept in flow state only', () {
    final c = _container();
    _ctrl(c).setGuardians(
      const GuardianContact(countryCode: '+91', number: '9876543210'),
      const GuardianContact(countryCode: '+91', number: '9123456780'),
    );
    expect(_state(c).firstGuardian?.e164, '+919876543210');
    expect(_state(c).secondGuardian?.e164, '+919123456780');
  });

  group('payNow', () {
    test('without a payment method -> invalid, error flagged', () async {
      final c = _container();
      _chooseIndividualMonthly(c);
      expect(await _ctrl(c).payNow(), PayNowOutcome.invalid);
      expect(_state(c).showPaymentMethodError, isTrue);
      expect(_state(c).isProcessing, isFalse);

      _ctrl(c).selectPaymentMethod(PaymentMethod.card);
      expect(_state(c).showPaymentMethodError, isFalse);
    });

    test('no repository -> TEMPORARY UI preview: loading, then preview '
        'completion with NO transaction ID', () async {
      expect(paymentUiPreviewEnabled, isTrue); // tests run in debug mode
      final c = _container();
      _chooseIndividualMonthly(c);
      _ctrl(c).selectPaymentMethod(PaymentMethod.upi);

      final pending = _ctrl(c).payNow();
      expect(_state(c).isProcessing, isTrue);

      expect(await pending, PayNowOutcome.uiPreview);
      expect(_state(c).isProcessing, isFalse);
      expect(_state(c).completion, CheckoutCompletion.uiPreview);
      expect(_state(c).transactionId, isNull);
    });

    test('duplicate taps while processing are ignored', () async {
      final c = _container();
      _chooseIndividualMonthly(c);
      _ctrl(c).selectPaymentMethod(PaymentMethod.wallet);
      final first = _ctrl(c).payNow();
      expect(await _ctrl(c).payNow(), PayNowOutcome.busy);
      await first;
    });

    group('with a (future) payment repository', () {
      test('sends plan, cycle, amount and method', () async {
        final repo = _FakePaymentRepository(
          (_) async => const PaymentCancelled(),
        );
        final c = _container(repository: repo);
        _ctrl(c)
          ..selectCycle(BillingCycle.yearly)
          ..selectPaymentMethod(PaymentMethod.netBanking);
        await _ctrl(c).payNow();
        final request = repo.requests.single;
        expect(request.plan, PlanType.individual);
        expect(request.cycle, BillingCycle.yearly);
        expect(request.amountRupees, 499);
        expect(request.method, PaymentMethod.netBanking);
      });

      test('verified payment -> confirmed with its transaction ID', () async {
        final c = _container(
          repository: _FakePaymentRepository(
            (_) async => const PaymentConfirmed(transactionId: 'pay_TEST'),
          ),
        );
        _chooseIndividualMonthly(c);
        _ctrl(c).selectPaymentMethod(PaymentMethod.upi);
        expect(await _ctrl(c).payNow(), PayNowOutcome.confirmed);
        expect(_state(c).completion, CheckoutCompletion.confirmed);
        expect(_state(c).transactionId, 'pay_TEST');
      });

      test('failure -> error, stays incomplete', () async {
        final c = _container(
          repository: _FakePaymentRepository(
            (_) async => const PaymentFailed('Card declined.'),
          ),
        );
        _chooseIndividualMonthly(c);
        _ctrl(c).selectPaymentMethod(PaymentMethod.card);
        expect(await _ctrl(c).payNow(), PayNowOutcome.failed);
        expect(_state(c).paymentError, 'Card declined.');
        expect(_state(c).completion, CheckoutCompletion.none);
      });

      test('a thrown error is a failure, never a success', () async {
        final c = _container(
          repository: _FakePaymentRepository((_) async => throw Exception()),
        );
        _chooseIndividualMonthly(c);
        _ctrl(c).selectPaymentMethod(PaymentMethod.card);
        expect(await _ctrl(c).payNow(), PayNowOutcome.failed);
        expect(_state(c).completion, CheckoutCompletion.none);
      });

      test('cancel -> back to idle, no error', () async {
        final c = _container(
          repository: _FakePaymentRepository(
            (_) async => const PaymentCancelled(),
          ),
        );
        _chooseIndividualMonthly(c);
        _ctrl(c).selectPaymentMethod(PaymentMethod.upi);
        expect(await _ctrl(c).payNow(), PayNowOutcome.cancelled);
        expect(_state(c).isProcessing, isFalse);
        expect(_state(c).paymentError, isNull);
      });
    });
  });

  test('reset clears the whole flow', () {
    final c = _container();
    _chooseIndividualMonthly(c);
    _ctrl(c).selectPaymentMethod(PaymentMethod.upi);
    _ctrl(c).reset();
    expect(_state(c).cycle, isNull);
    expect(_state(c).paymentMethod, isNull);
    expect(_state(c).completion, CheckoutCompletion.none);
  });
}
