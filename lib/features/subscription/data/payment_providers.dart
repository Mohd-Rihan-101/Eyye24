import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../auth/presentation/providers/auth_providers.dart';
import '../../auth/presentation/providers/auth_session_controller.dart';
import '../domain/payment.dart';
import '../domain/payment_provider.dart';
import '../domain/plan_checkout.dart';
import 'local_demo_payment_gateway.dart';
import 'local_subscription_repository.dart';
import 'pending_payment_store.dart';
import 'razorpay_checkout_launcher.dart';
import 'razorpay_test_payment_gateway.dart';
import 'subscription_payment_remote_data_source.dart';

/// Which payment provider this build uses — see [resolvePaymentProvider].
/// Overridable in tests.
final paymentProviderProvider = Provider<PaymentProvider>(
  (ref) => resolvePaymentProvider(
    razorpayTestRequested: AppConfig.razorpayTestEnabled,
    isProduction: AppConfig.isProduction,
    isSupportedPlatform: isRazorpaySupportedPlatform,
  ),
);

/// `GET /plans` and the payment endpoints on the shared authenticated
/// client.
final subscriptionPaymentRemoteDataSourceProvider =
    Provider<SubscriptionPaymentRemoteDataSource>(
      (ref) => SubscriptionPaymentRemoteDataSourceImpl(
        ref.watch(authApiClientProvider),
      ),
    );

/// The official `razorpay_flutter` Standard Checkout. Overridable in tests.
final razorpayCheckoutLauncherProvider = Provider<RazorpayCheckoutLauncher>(
  (ref) => SdkRazorpayCheckoutLauncher(),
);

/// How long the gateway waits between `GET /subscriptions/current` checks
/// after a verified payment. Overridable in tests (no real waiting).
final razorpayConfirmSleepProvider = Provider<Future<void> Function(Duration)>(
  (ref) => Future<void>.delayed,
);

final razorpaySubscriptionReconcilerProvider =
    Provider<RazorpaySubscriptionReconciler>(
      (ref) => RazorpaySubscriptionReconciler(
        remote: ref.watch(subscriptionPaymentRemoteDataSourceProvider),
        pendingStore: ref.watch(pendingPaymentStoreProvider),
      ),
    );

/// The payment gateway for plan purchases:
///  * [PaymentProvider.localDemo] -> the labelled on-device demo (default);
///  * [PaymentProvider.razorpayTest] -> Razorpay TEST MODE — the demo is
///    never used as a fallback in that build;
///  * [PaymentProvider.unavailable] -> refuses every purchase.
final planPaymentGatewayProvider = Provider<PlanPaymentGateway>((ref) {
  switch (ref.watch(paymentProviderProvider)) {
    case PaymentProvider.localDemo:
      return LocalDemoPaymentGateway(ref.read(subscriptionClockProvider));
    case PaymentProvider.razorpayTest:
      return RazorpayTestPaymentGateway(
        remote: ref.watch(subscriptionPaymentRemoteDataSourceProvider),
        launcher: ref.watch(razorpayCheckoutLauncherProvider),
        pendingStore: ref.watch(pendingPaymentStoreProvider),
        clock: ref.read(subscriptionClockProvider),
        sleep: ref.watch(razorpayConfirmSleepProvider),
        // Used only for an order reopened after a restart; a fresh order
        // is prefilled with create-order's customer_name/customer_mobile.
        fallbackPrefill: () {
          final user = ref.read(authSessionProvider).user;
          return (name: user?.name, contact: user?.mobile);
        },
      );
    case PaymentProvider.unavailable:
      return const UnavailablePaymentGateway();
  }
});

/// Used when Razorpay test mode was requested where it is not allowed
/// (production / unsupported platform): every purchase fails visibly.
class UnavailablePaymentGateway implements PlanPaymentGateway {
  const UnavailablePaymentGateway();

  @override
  String get source => 'unavailable';

  @override
  bool get isDemo => false;

  @override
  Future<PaymentResult> pay(CheckoutPlan plan, {required int userId}) async =>
      const PaymentFailed(
        'Online payment is not available in this version of the app.',
      );
}

/// This account's stored Razorpay order, if any. Null outside Razorpay
/// test mode. [PendingPaymentOrder.isAwaitingConfirmation] tells the UI
/// whether a payment for it is waiting for the backend.
final pendingPaymentOrderProvider =
    FutureProvider.autoDispose<PendingPaymentOrder?>((ref) async {
      if (ref.watch(paymentProviderProvider) != PaymentProvider.razorpayTest) {
        return null;
      }
      final userId = ref.watch(authSessionProvider.select((s) => s.user?.id));
      if (userId == null) return null;
      return ref.read(pendingPaymentStoreProvider).read(userId);
    });
