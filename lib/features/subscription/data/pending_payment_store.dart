import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/local_store.dart';
import '../domain/payment_provider.dart';
import '../domain/razorpay_payment.dart';
import 'payment_providers.dart' show isProductionBuildProvider;

/// Where a pending order is in the device's view of the checkout.
enum PendingPaymentStage {
  /// Created on the backend; checkout not completed on this device yet
  /// (never opened, cancelled, failed, or the app was killed while it was
  /// open). May be reused if the backend still says it is unpaid.
  created,

  /// Razorpay reported success on this device and the three values were
  /// (or were about to be) sent to `POST /verify-payment`. The outcome is
  /// now the backend's: never pay again for it, only reconcile.
  submitted,
}

/// A Razorpay order whose final outcome the app has not yet learned from
/// the backend. Saved BEFORE checkout opens, so that if the app is killed
/// (or the verify call is lost) the next launch can ask the backend what
/// happened to it, and so that Retry can reopen the SAME order instead of
/// creating another one.
///
/// Holds only non-secret values needed to reopen checkout: order ID,
/// public key ID, amount, currency, the backend plan ID (so an order is
/// never reused for a different plan) and the stage. NEVER a payment ID,
/// signature, key secret, customer name, mobile or email.
class PendingPaymentOrder {
  const PendingPaymentOrder({
    required this.orderId,
    required this.planId,
    required this.keyId,
    required this.amountPaise,
    required this.currency,
    required this.createdAt,
    this.stage = PendingPaymentStage.created,
  });

  factory PendingPaymentOrder.fromOrder(
    RazorpayOrder order, {
    required int planId,
    required DateTime createdAt,
  }) => PendingPaymentOrder(
    orderId: order.orderId,
    planId: planId,
    keyId: order.keyId,
    amountPaise: order.amountPaise,
    currency: order.currency,
    createdAt: createdAt.toUtc(),
  );

  final String orderId;

  /// The backend plan ID (`GET /plans` `id`) the order was created for.
  final int planId;

  /// Public Razorpay key ID (`rzp_test_…` / `rzp_live_…`) — not a secret.
  final String keyId;
  final int amountPaise;
  final String currency;
  final DateTime createdAt;
  final PendingPaymentStage stage;

  /// Razorpay reported success here; only the backend can settle it.
  bool get isAwaitingConfirmation => stage == PendingPaymentStage.submitted;

  /// The order to reopen checkout with (no prefill: customer details are
  /// never stored).
  RazorpayOrder toOrder() => RazorpayOrder(
    orderId: orderId,
    keyId: keyId,
    amountPaise: amountPaise,
    currency: currency,
  );

  PendingPaymentOrder copyWith({PendingPaymentStage? stage}) =>
      PendingPaymentOrder(
        orderId: orderId,
        planId: planId,
        keyId: keyId,
        amountPaise: amountPaise,
        currency: currency,
        createdAt: createdAt,
        stage: stage ?? this.stage,
      );

  Map<String, dynamic> toJson() => {
    'order_id': orderId,
    'plan_id': planId,
    'key_id': keyId,
    'amount': amountPaise,
    'currency': currency,
    'created_at': createdAt.toUtc().toIso8601String(),
    'stage': stage.name,
  };

  /// Null for a malformed record (including one saved by an older build).
  static PendingPaymentOrder? tryParse(String raw) {
    try {
      final json = (jsonDecode(raw) as Map).cast<String, dynamic>();
      final orderId = json['order_id'];
      final planId = json['plan_id'];
      final keyId = json['key_id'];
      final amount = json['amount'];
      final currency = json['currency'];
      final createdAt = DateTime.tryParse(json['created_at'] as String? ?? '');
      final stage = PendingPaymentStage.values
          .where((s) => s.name == json['stage'])
          .firstOrNull;
      if (orderId is! String ||
          orderId.isEmpty ||
          planId is! int ||
          keyId is! String ||
          keyId.isEmpty ||
          amount is! int ||
          currency is! String ||
          createdAt == null ||
          stage == null) {
        return null;
      }
      return PendingPaymentOrder(
        orderId: orderId,
        planId: planId,
        keyId: keyId,
        amountPaise: amount,
        currency: currency,
        createdAt: createdAt.toUtc(),
        stage: stage,
      );
    } catch (_) {
      return null;
    }
  }
}

/// One pending order per account, keyed by the account's server ID, in
/// flutter_secure_storage (via [LocalStore]).
class PendingPaymentStore {
  const PendingPaymentStore(this._store, {this.acceptedKeyPrefixes});

  final LocalStore _store;

  /// Key prefixes this build may use (`allowedRazorpayKeyPrefixes`). A
  /// stored order with any other key — e.g. a `rzp_test_` order left by an
  /// earlier internal build, read by a production build — is deleted and
  /// reported as none: it is never reused, never reconciled and never
  /// shown. Null accepts every key.
  final List<String>? acceptedKeyPrefixes;

  static String keyFor(int userId) => 'eyye24_pending_razorpay_order_$userId';

  /// A malformed record, or one whose key this build does not accept, is
  /// deleted and reported as none.
  Future<PendingPaymentOrder?> read(int userId) async {
    final raw = await _store.read(keyFor(userId));
    if (raw == null) return null;
    final order = PendingPaymentOrder.tryParse(raw);
    final accepted = acceptedKeyPrefixes;
    if (order == null ||
        (accepted != null && !accepted.any(order.keyId.startsWith))) {
      await _store.delete(keyFor(userId));
      return null;
    }
    return order;
  }

  Future<void> save(int userId, PendingPaymentOrder order) =>
      _store.write(keyFor(userId), jsonEncode(order.toJson()));

  /// Marks [orderId] as submitted for verification, if it is still the
  /// stored order.
  Future<void> markSubmitted(int userId, {required String orderId}) async {
    final current = await read(userId);
    if (current != null && current.orderId == orderId) {
      await save(
        userId,
        current.copyWith(stage: PendingPaymentStage.submitted),
      );
    }
  }

  /// Clears it only if it is still [orderId] (a newer order is kept).
  Future<void> clear(int userId, {required String orderId}) async {
    final current = await read(userId);
    if (current == null || current.orderId == orderId) {
      await _store.delete(keyFor(userId));
    }
  }
}

final pendingPaymentStoreProvider = Provider<PendingPaymentStore>(
  (ref) => PendingPaymentStore(
    ref.watch(localStoreProvider),
    acceptedKeyPrefixes: allowedRazorpayKeyPrefixes(
      isProduction: ref.watch(isProductionBuildProvider),
    ),
  ),
);
