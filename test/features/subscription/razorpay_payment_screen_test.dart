import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_providers.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/subscription/data/local_subscription_repository.dart';
import 'package:eyye24_app/features/subscription/data/payment_providers.dart';
import 'package:eyye24_app/features/subscription/data/razorpay_test_payment_gateway.dart';
import 'package:eyye24_app/features/subscription/domain/payment_provider.dart';
import 'package:eyye24_app/features/subscription/data/pending_payment_store.dart';
import 'package:eyye24_app/features/subscription/domain/razorpay_payment.dart';
import 'package:eyye24_app/features/subscription/presentation/providers/selected_plan_option_provider.dart';
import 'package:eyye24_app/features/subscription/presentation/providers/subscription_status_provider.dart';
import 'package:eyye24_app/features/subscription/presentation/screens/confirmed_payment_success_screen.dart';
import 'package:eyye24_app/features/subscription/presentation/screens/payment_screen.dart';

import '../../support/demo_test_doubles.dart';
import '../../support/razorpay_test_doubles.dart';
import '../../support/subscription_test_doubles.dart';
import '../auth/test_doubles.dart';

final _now = DateTime.utc(2026, 11, 20, 10);

late ProviderContainer container;
late FakeSubscriptionPaymentRemote remote;
late FakeCheckoutLauncher launcher;
late FakeLocalStore store;

Widget _app({
  PaymentProvider provider = PaymentProvider.razorpay,
  String initial = RoutePaths.securityPayment,
  FakeLocalStore? localStore,
  void Function(FakeSubscriptionPaymentRemote remote)? backend,
}) {
  remote = FakeSubscriptionPaymentRemote()..onCurrent = (_) => null;
  backend?.call(remote);
  launcher = FakeCheckoutLauncher();
  store = localStore ?? FakeLocalStore();
  container = ProviderContainer(
    overrides: [
      localStoreProvider.overrideWithValue(store),
      subscriptionClockProvider.overrideWithValue(() => _now),
      authLocalStorageProvider.overrideWithValue(FakeAuthLocalStorage()),
      paymentProviderProvider.overrideWithValue(provider),
      subscriptionPaymentRemoteDataSourceProvider.overrideWithValue(remote),
      razorpayCheckoutLauncherProvider.overrideWithValue(launcher),
      razorpayConfirmSleepProvider.overrideWithValue((_) async {}),
      // Buying is admin-only; this account is a Safe Circle admin.
      planAdminOverride,
    ],
  );
  addTearDown(container.dispose);
  container
      .read(authSessionProvider.notifier)
      .setAuthenticated(user: testAuthUserComplete, isProfileComplete: true);
  // The Trial plan exactly as GET /plans returns it (id 1, "1.00").
  container.read(selectedPlanOptionProvider.notifier).select(apiTrialPlan);
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp.router(
      routerConfig: GoRouter(
        initialLocation: initial,
        routes: [
          GoRoute(
            path: RoutePaths.home,
            builder: (_, _) => const Scaffold(body: Text('HOME STUB')),
          ),
          GoRoute(
            path: RoutePaths.securityPayment,
            builder: (_, _) => const PaymentScreen(),
          ),
          GoRoute(
            path: RoutePaths.securityPaymentConfirmed,
            builder: (_, _) => const ConfirmedPaymentSuccessScreen(),
          ),
          GoRoute(
            path: RoutePaths.securityDemoPaymentSuccess,
            builder: (_, _) => const Scaffold(body: Text('DEMO SUCCESS STUB')),
          ),
        ],
      ),
    ),
  );
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Razorpay test mode: TEST MODE notice and Pay Now; no manual '
      'method list, no demo labels', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('razorpay-test-mode')), findsOneWidget);
    expect(find.text('Pay Now'), findsOneWidget);
    expect(
      find.text('Payments are processed securely by Razorpay'),
      findsOneWidget,
    );
    for (final text in const [
      'Payment Method',
      'UPI',
      'Card',
      'Net Banking',
      'Wallet',
    ]) {
      expect(find.text(text), findsNothing, reason: text);
    }
    expect(find.textContaining('(Demo)'), findsNothing);
    expect(find.text('Trial'), findsOneWidget);
    expect(find.text('₹1'), findsOneWidget);
  });

  testWidgets('verified payment -> confirmed Payment Success with the '
      'SERVER transaction ID and expiry; Back goes Home', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    // Before paying the server reports no plan; after verification it
    // reports the activated one.
    container.read(subscriptionStatusProvider);
    await tester.pumpAndSettle();
    expect(container.read(subscriptionStatusProvider).value, isNull);
    remote.onCurrent = (userId) => serverSubscription(userId: userId);
    await _tap(tester, find.text('Pay Now'));

    expect(launcher.opened, hasLength(1));
    expect(remote.verified, hasLength(1));
    expect(find.text('Payment Successful'), findsOneWidget);
    expect(find.text('TEST MODE'), findsOneWidget);
    expect(find.text(testPaymentId), findsOneWidget);
    expect(find.text('Payment ID'), findsOneWidget);
    expect(find.text('Valid until'), findsOneWidget);
    expect(find.text('DEMO SUCCESS STUB'), findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('HOME STUB'), findsOneWidget);
  });

  testWidgets('failure -> error and Retry Payment; no success', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    launcher.result = (_) =>
        const RazorpayCheckoutFailure(description: 'Card declined');
    await _tap(tester, find.text('Pay Now'));

    // CHANGED 2026-12-08: expected Razorpay's 'Card declined' on screen.
    // Only the fixed app text is shown now.
    expect(find.text(paymentFailedMessage), findsOneWidget);
    expect(find.textContaining('Card declined'), findsNothing);
    expect(find.text('Retry Payment'), findsOneWidget);
    expect(find.text('Payment Successful'), findsNothing);
    expect(remote.verified, isEmpty);
  });

  testWidgets('cancel -> stays on Payment with a cancelled notice', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    launcher.result = (_) => const RazorpayCheckoutCancelled();
    await _tap(tester, find.text('Pay Now'));

    expect(find.byKey(const ValueKey('payment-notice')), findsOneWidget);
    expect(find.textContaining('Payment cancelled'), findsOneWidget);
    expect(find.text('Pay Now'), findsOneWidget);
    expect(find.text('Payment Successful'), findsNothing);
  });

  testWidgets('unconfirmed payment -> pending notice and Check Payment '
      'Status; no success', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    remote.onVerify = (_) => throw const NetworkException('offline');
    await _tap(tester, find.text('Pay Now'));

    expect(find.byKey(const ValueKey('payment-pending')), findsOneWidget);
    expect(find.text('Check Payment Status'), findsOneWidget);
    expect(find.text('Payment Successful'), findsNothing);

    // The backend later confirms it (webhook): Check Payment Status
    // reconciles and opens the confirmed success screen.
    remote.onPaymentStatus = (id) => paymentStatus(id, 'paid');
    remote.onCurrent = (userId) => serverSubscription(userId: userId);
    await _tap(tester, find.text('Check Payment Status'));
    expect(find.text('Payment Successful'), findsOneWidget);
  });

  testWidgets('verify OK but not active after polling -> calm "confirming" '
      'notice, no error, no success', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Pay Now'));

    expect(find.byKey(const ValueKey('payment-pending')), findsOneWidget);
    expect(find.textContaining('confirming your payment'), findsOneWidget);
    expect(find.text('Check Payment Status'), findsOneWidget);
    expect(find.text('Retry Payment'), findsNothing);
    expect(find.text('Payment Successful'), findsNothing);
  });

  testWidgets('a cancelled order kept for reuse is NOT shown as "being '
      'confirmed"', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    launcher.result = (_) => const RazorpayCheckoutCancelled();
    await _tap(tester, find.text('Pay Now'));
    expect(find.byKey(const ValueKey('payment-pending')), findsNothing);
    expect(find.text('Check Payment Status'), findsNothing);
  });

  testWidgets('returning to Payment with a payment awaiting the backend '
      '(app killed after paying) reconciles automatically', (tester) async {
    final saved = FakeLocalStore();
    await PendingPaymentStore(saved).save(
      testAuthUserComplete.id,
      PendingPaymentOrder(
        orderId: testOrderId,
        planId: 1,
        keyId: testKeyId,
        amountPaise: 100,
        currency: 'INR',
        createdAt: _now,
        stage: PendingPaymentStage.submitted,
      ),
    );
    // The backend already activated it while the app was closed.
    await tester.pumpWidget(
      _app(
        localStore: saved,
        backend: (r) => r
          ..onPaymentStatus = ((id) => paymentStatus(id, 'paid'))
          ..onCurrent = ((userId) => serverSubscription(userId: userId)),
      ),
    );
    await tester.pumpAndSettle();

    expect(remote.statusChecks, contains(testOrderId));
    expect(find.text('Payment Successful'), findsOneWidget);
    expect(launcher.opened, isEmpty, reason: 'never charged again');
    expect(remote.createdOrdersFor, isEmpty);
  });

  testWidgets('confirmed screen without a server subscription shows no '
      'success', (tester) async {
    await tester.pumpWidget(_app(initial: RoutePaths.securityPaymentConfirmed));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('payment-not-confirmed')), findsOneWidget);
    expect(find.text('Payment Successful'), findsNothing);
  });

  testWidgets('unavailable provider: Pay Now disabled with a notice', (
    tester,
  ) async {
    await tester.pumpWidget(_app(provider: PaymentProvider.unavailable));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('payment-unavailable')), findsOneWidget);
    final button = tester.widget<ElevatedButton>(
      find.ancestor(
        of: find.text('Pay Now'),
        matching: find.byType(ElevatedButton),
      ),
    );
    expect(button.onPressed, isNull);
  });
}
