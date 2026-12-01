import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../data/payment_providers.dart';
import '../../domain/plan_option.dart';

/// The plans offered on Choose Plan, from `GET /plans` (active plans only,
/// in the backend's order). Nothing is hardcoded: when the request fails
/// the screen shows an error with Retry (`ref.invalidate`), never stale or
/// invented plans.
///
/// Rebuilds when the signed-in account changes. No automatic retry beyond
/// `ApiClient`'s single connection-level GET retry. A 401 clears the
/// session (the router then returns to Login).
final subscriptionPlansProvider = FutureProvider<List<PlanOption>>((ref) async {
  ref.watch(authSessionProvider.select((s) => s.user?.id));
  try {
    return await ref
        .watch(subscriptionPaymentRemoteDataSourceProvider)
        .fetchPlans();
  } on UnauthorizedException catch (e) {
    if (e.statusCode == 401) {
      await ref.read(authSessionProvider.notifier).expireSession();
    }
    rethrow;
  }
}, retry: (_, _) => null);

/// What Choose Plan says when the plans can't be loaded — never the raw
/// error text.
String describePlansError(Object error) => switch (error) {
  NetworkException() || RequestTimeoutException() =>
    'Unable to connect. Check your internet connection and try again.',
  UnauthorizedException() => 'Your session has ended. Please log in again.',
  _ => 'We couldn’t load the plans right now. Please try again.',
};
