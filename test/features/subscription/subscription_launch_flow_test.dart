import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/features/auth/domain/auth_user.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_providers.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/family/presentation/providers/family_providers.dart';
import 'package:eyye24_app/features/profile/presentation/providers/profile_providers.dart';
import 'package:eyye24_app/features/subscription/data/local_subscription_repository.dart';
import 'package:eyye24_app/features/subscription/domain/plan_checkout.dart';
import 'package:eyye24_app/features/subscription/domain/user_subscription.dart';
import 'package:eyye24_app/main.dart';

import '../../support/demo_test_doubles.dart';
import '../../support/subscription_test_doubles.dart';
import '../auth/test_doubles.dart';
import '../family/family_test_doubles.dart';

/// App-launch subscription flow, end to end: the real app, router guard,
/// screens and local subscription storage. Only the backend (auth/profile/
/// family), device storage and the clock are faked.

const _userA = AuthUser(
  id: 101,
  mobile: '+919876543210',
  name: 'User A',
  status: 'active',
);
const _userB = AuthUser(
  id: 202,
  mobile: '+919123456780',
  name: 'User B',
  status: 'active',
);

const _familyPlan = CheckoutPlan(
  planId: 2,
  name: 'Family Plan – 2 Member',
  amountPaise: 19900,
  durationDays: 30,
  totalUsers: 2,
);

/// Everything that survives an app restart (device storage, the stored
/// token) plus what the fake backend answers.
class _Device {
  final store = FakeLocalStore();
  final authStorage = FakeAuthLocalStorage();
  final recorder = RecordingInterceptor();
  final profileRemote = FakeProfileRemoteDataSource();
  DateTime now = DateTime.utc(2026, 11, 16, 10);

  /// Who the backend says is signing in, and whether their profile is done.
  AuthUser user = _userA;
  bool profileComplete = true;

  late final remote = FakeAuthRemoteDataSource()
    ..verifyOtpImpl = (({required mobile, required otp}) async =>
        VerifyOtpResult(
          accessToken: 'token-${user.id}',
          tokenType: 'Bearer',
          isProfileComplete: profileComplete,
          user: user,
        ))
    ..fetchMeImpl = (() async =>
        MeResult(user: user, isProfileComplete: profileComplete));

  UserSubscription? saved(int userId) {
    final raw = store.values[LocalSubscriptionRepository.keyFor(userId)];
    if (raw == null) return null;
    return UserSubscription.fromJson(
      (jsonDecode(raw) as Map).cast<String, dynamic>(),
    );
  }

  void seed(UserSubscription subscription) =>
      store.values[LocalSubscriptionRepository.keyFor(subscription.userId)] =
          jsonEncode(subscription.toJson());

  /// No request about payments, orders or subscriptions ever left the app.
  void expectNoPaymentApiCalls() => expect(
    recorder.requests.where(
      (r) => RegExp(
        r'payment|order|razorpay|subscription|checkout',
        caseSensitive: false,
      ).hasMatch(r),
    ),
    isEmpty,
  );
}

/// Opens the app fresh (a new ProviderScope = a cold start), keeping only
/// what [device] persists, and waits for Splash to finish.
Future<void> _launch(WidgetTester tester, _Device device) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authRemoteDataSourceProvider.overrideWithValue(device.remote),
        authLocalStorageProvider.overrideWithValue(device.authStorage),
        familyRemoteDataSourceProvider.overrideWithValue(
          FakeFamilyRemoteDataSource(),
        ),
        // The plan prompt is for Safe Circle admins; this account is one.
        planAdminOverride,
        profileRemoteDataSourceProvider.overrideWithValue(device.profileRemote),
        profilePhotoPickerProvider.overrideWithValue(FakeProfilePhotoPicker()),
        localStoreProvider.overrideWithValue(device.store),
        subscriptionClockProvider.overrideWithValue(() => device.now),
        recordApiCalls(device.recorder),
        plansOverride(),
      ],
      child: const EyyeApp(),
    ),
  );
  await tester.pump(const Duration(milliseconds: 2300));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _loginWithOtp(WidgetTester tester) async {
  expect(find.text('Send OTP'), findsOneWidget);
  await tester.enterText(find.byType(TextFormField), '9876543210');
  await tester.pump();
  await _tap(tester, find.text('Send OTP'));
  await tester.enterText(find.byType(TextFormField), '654321');
  await tester.pump();
  await _tap(tester, find.text('Verify'));
}

/// Fills the required Profile Setup fields (as profile_setup_screen_test).
Future<void> _fillProfile(WidgetTester tester) async {
  await tester.enterText(find.byType(TextFormField), 'User A');
  for (final (hint, option) in const [
    ('Select Age Group', 'Adult'),
    ('Select Relationship', 'Mother'),
  ]) {
    await tester.ensureVisible(find.text(hint));
    await tester.pumpAndSettle();
    // The hint sits under the field's tap target, so the hit lands on
    // the field itself; the warning would be a false alarm.
    await tester.tap(find.text(hint), warnIfMissed: false);
    await tester.pumpAndSettle();
    await tester.tap(find.text(option).last);
    await tester.pumpAndSettle();
  }
}

Future<void> _logOutFromProfile(WidgetTester tester) async {
  GoRouter.of(
    tester.element(find.byType(Scaffold).first),
  ).go(RoutePaths.profile);
  await tester.pumpAndSettle();
  // The Profile list is lazy: scroll until the Log Out row is built.
  await tester.scrollUntilVisible(
    find.text('Log Out'),
    200,
    scrollable: find
        .descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await _tap(tester, find.text('Log Out'));
  await _tap(tester, find.text('Log Out').last); // the dialog's confirm
}

Future<void> _closePlans(WidgetTester tester) =>
    _tap(tester, find.byTooltip('Close subscription plans'));

/// Choose Plan -> plan -> Payment -> demo dialog -> confirm.
Future<void> _buyWithDemoPayment(
  WidgetTester tester, {
  required String planName,
  required String price,
}) async {
  await _tap(tester, find.text(planName));
  await _tap(tester, find.text('Continue'));
  await _tap(tester, find.text('Pay $price (Demo)'));
  expect(find.text('Demo Payment'), findsOneWidget);
  expect(find.text('No real money will be deducted.'), findsOneWidget);
  await _tap(tester, find.text('Confirm Demo Payment'));
}

Future<void> _go(WidgetTester tester, String location) async {
  GoRouter.of(tester.element(find.byType(Scaffold).first)).go(location);
  await tester.pumpAndSettle();
}

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(EyyeApp)));

Finder get _home => find.text('Send Emergency Alert');
Finder get _choosePlan => find.text('Choose Your Plan');

void main() {
  testWidgets('1. not logged in -> Login, never the plans', (tester) async {
    final device = _Device();
    await _launch(tester, device);
    expect(find.text('Send OTP'), findsOneWidget);
    expect(_choosePlan, findsNothing);
    expect(_home, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('2 + 3. new user: profile saved -> Choose Plan with x; '
      'x -> Home without buying', (tester) async {
    final device = _Device()..profileComplete = false;
    await _launch(tester, device);
    await _loginWithOtp(tester);
    expect(find.text('Create Your Profile'), findsOneWidget);

    // The profile save makes the backend report a complete profile.
    device.profileRemote.updateProfileImpl = (_) async {
      device.profileComplete = true;
    };
    await _fillProfile(tester);
    await _tap(tester, find.text('Continue'));

    expect(device.profileRemote.updateProfileCalls, hasLength(1));
    expect(_choosePlan, findsOneWidget);
    expect(find.byTooltip('Close subscription plans'), findsOneWidget);

    await _closePlans(tester);
    expect(_home, findsOneWidget);
    expect(device.saved(_userA.id), isNull, reason: 'skip creates nothing');
    expect(find.text('Demo Payment Successful'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a failed profile save stays on Profile Setup (no plans)', (
    tester,
  ) async {
    final device = _Device()..profileComplete = false;
    device.profileRemote.updateProfileImpl = (_) async =>
        throw Exception('offline');
    await _launch(tester, device);
    await _loginWithOtp(tester);
    await _fillProfile(tester);
    await _tap(tester, find.text('Continue'));
    expect(find.text('Create Your Profile'), findsOneWidget);
    expect(_choosePlan, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('4-7. no plan: launch -> Choose Plan; x -> Home (free mode, '
      'no re-prompt on navigation, auth refresh or resume); next launch -> '
      'Choose Plan again', (tester) async {
    final device = _Device()..authStorage.token = 'token-101';
    await _launch(tester, device);
    expect(_choosePlan, findsOneWidget, reason: '4. prompted at launch');

    await _closePlans(tester);
    expect(_home, findsOneWidget, reason: '5. skipped to Home');
    expect(device.store.values, isEmpty, reason: 'nothing saved on skip');

    // Free mode: every tab and the SOS screen open normally.
    for (final location in const [
      RoutePaths.map,
      RoutePaths.safeCircle,
      RoutePaths.profile,
      RoutePaths.sos,
      RoutePaths.home,
    ]) {
      await _go(tester, location);
      expect(_choosePlan, findsNothing, reason: location);
    }

    // 7. Same session: auth notifications, rebuilds, background/resume.
    await _container(
      tester,
    ).read(authSessionProvider.notifier).refreshCurrentUser();
    await tester.pumpAndSettle();
    for (final state in const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(_home, findsOneWidget);
    expect(_choosePlan, findsNothing);

    // 6. Close and reopen the app, still without a plan: prompted again.
    await _launch(tester, device);
    expect(_choosePlan, findsOneWidget);
    expect(device.store.values, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('8. active Family Plan: Home on every launch, never the '
      'plans; prompted again once it expires', (tester) async {
    final device = _Device()..authStorage.token = 'token-101';
    device.seed(
      testSubscription(
        userId: _userA.id,
        confirmedAt: device.now,
        plan: _familyPlan,
      ),
    );
    for (var launch = 1; launch <= 3; launch++) {
      device.now = device.now.add(const Duration(days: 9));
      await _launch(tester, device);
      expect(_home, findsOneWidget, reason: 'launch $launch');
      expect(_choosePlan, findsNothing);
    }
    // Day 30 (= expiresAt) counts as expired.
    device.now = device.now.add(const Duration(days: 3));
    await _launch(tester, device);
    expect(_choosePlan, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('9 + 11. expired: Choose Plan; x leaves the record as is; '
      'next launch the Family demo payment gives 30 days', (tester) async {
    final device = _Device()..authStorage.token = 'token-101';
    device.seed(
      testSubscription(
        userId: _userA.id,
        confirmedAt: device.now.subtract(const Duration(days: 16)),
      ),
    );
    final key = LocalSubscriptionRepository.keyFor(_userA.id);
    final before = device.store.values[key];
    await _launch(tester, device);

    expect(_choosePlan, findsOneWidget);
    expect(find.text('Your plan has expired'), findsOneWidget);
    await _closePlans(tester);
    expect(_home, findsOneWidget);
    expect(
      device.store.values[key],
      before,
      reason: 'skipping never modifies the record',
    );
    expect(device.saved(_userA.id)!.isActiveFor(_userA.id, device.now), false);

    await _launch(tester, device);
    await _buyWithDemoPayment(
      tester,
      planName: 'Family Plan – 2+ Members',
      price: '₹199',
    );
    expect(find.text('Demo Payment Successful'), findsOneWidget);
    final saved = device.saved(_userA.id)!;
    expect(saved.planId, '2'); // the backend plan id from GET /plans
    expect(saved.amountPaise, 19900);
    expect(saved.totalUsers, 2);
    expect(saved.startedAt, device.now);
    expect(saved.expiresAt, device.now.add(const Duration(days: 30)));
    expect(saved.isActiveFor(_userA.id, device.now), isTrue);

    await _tap(tester, find.text('Continue to Home'));
    expect(_home, findsOneWidget);
    device.expectNoPaymentApiCalls();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('10. Trial demo payment -> active 15 days; restart -> Home '
      'directly; saved record is correct', (tester) async {
    final device = _Device();
    await _launch(tester, device);
    await _loginWithOtp(tester);
    expect(_choosePlan, findsOneWidget);

    await _tap(tester, find.text('Trial'));
    await _tap(tester, find.text('Continue'));
    expect(find.text('Trial'), findsOneWidget);
    expect(find.text('₹1'), findsOneWidget);
    expect(find.text('15 Days'), findsOneWidget);
    expect(find.text('1 User'), findsOneWidget);
    expect(find.textContaining('No real money'), findsOneWidget);
    expect(device.saved(_userA.id), isNull, reason: 'selection != activation');

    await _tap(tester, find.text('Pay ₹1 (Demo)'));
    final dialog = find.byType(AlertDialog);
    expect(find.text('Demo Payment'), findsOneWidget);
    expect(find.text('No real money will be deducted.'), findsOneWidget);
    expect(
      find.descendant(of: dialog, matching: find.text('Trial')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: find.text('₹1')),
      findsOneWidget,
    );
    await _tap(tester, find.text('Confirm Demo Payment'));

    expect(find.text('Demo Payment Successful'), findsOneWidget);
    expect(find.text('DEMO'), findsOneWidget);
    expect(find.text('Payment Successful'), findsNothing);

    final saved = device.saved(_userA.id)!;
    expect(saved.userId, _userA.id);
    expect(saved.planId, '1'); // the backend plan id from GET /plans
    expect(saved.planName, 'Trial');
    expect(saved.amountPaise, 100);
    expect(saved.durationDays, 15);
    expect(saved.totalUsers, 1);
    expect(saved.transactionId, startsWith('DEMO-'));
    expect(saved.startedAt, device.now);
    expect(saved.expiresAt, device.now.add(const Duration(days: 15)));
    expect(saved.paymentStatus, SubscriptionPaymentStatus.success);
    expect(saved.status, SubscriptionStatus.active);
    expect(saved.source, 'local_demo');

    await _tap(tester, find.text('Continue to Home'));
    expect(_home, findsOneWidget);

    device.now = device.now.add(const Duration(days: 1));
    await _launch(tester, device);
    expect(_home, findsOneWidget);
    expect(_choosePlan, findsNothing);
    expect(device.saved(_userA.id)!.expiresAt, saved.expiresAt);
    device.expectNoPaymentApiCalls();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('12. cancelling the demo payment activates nothing; restart '
      '-> Choose Plan', (tester) async {
    final device = _Device();
    await _launch(tester, device);
    await _loginWithOtp(tester);
    await _tap(tester, find.text('Trial'));
    await _tap(tester, find.text('Continue'));
    await _tap(tester, find.text('Pay ₹1 (Demo)'));
    await _tap(tester, find.text('Cancel'));

    expect(find.text('Demo Payment Successful'), findsNothing);
    expect(find.text('Pay ₹1 (Demo)'), findsOneWidget);
    expect(device.saved(_userA.id), isNull);

    await _launch(tester, device);
    expect(_choosePlan, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('13. User A skips and logs out; User B (subscribed) logs in '
      '-> Home on their own plan; A logs back in -> prompted again', (
    tester,
  ) async {
    final device = _Device();
    device.seed(testSubscription(userId: _userB.id, confirmedAt: device.now));
    await _launch(tester, device);
    await _loginWithOtp(tester);
    expect(_choosePlan, findsOneWidget, reason: 'A has no plan');
    await _closePlans(tester);
    expect(_home, findsOneWidget);

    await _logOutFromProfile(tester);
    device.user = _userB;
    await _loginWithOtp(tester);
    expect(_home, findsOneWidget, reason: 'B is subscribed');
    expect(_choosePlan, findsNothing);

    await _logOutFromProfile(tester);
    device.user = _userA;
    await _loginWithOtp(tester);
    expect(_choosePlan, findsOneWidget, reason: 'new account session');
    expect(device.saved(_userA.id), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('14. User A plan is never used for User B', (tester) async {
    final device = _Device();
    device.seed(testSubscription(userId: _userA.id, confirmedAt: device.now));
    await _launch(tester, device);
    await _loginWithOtp(tester);
    expect(_home, findsOneWidget, reason: 'A is subscribed');

    await _logOutFromProfile(tester);
    device.user = _userB;
    await _loginWithOtp(tester);
    expect(_choosePlan, findsOneWidget, reason: 'B has no plan');
    expect(find.text('Your current plan'), findsNothing);
    await _closePlans(tester);
    expect(_home, findsOneWidget);
    expect(device.saved(_userB.id), isNull);
    expect(device.saved(_userA.id)!.userId, _userA.id);

    await _logOutFromProfile(tester);
    device.user = _userA;
    await _loginWithOtp(tester);
    expect(_home, findsOneWidget, reason: 'A record is still on device');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('15. opened manually from Profile, x returns to Profile '
      '(with and without a plan)', (tester) async {
    final device = _Device()..authStorage.token = 'token-101';
    await _launch(tester, device);
    await _closePlans(tester); // the launch prompt
    await _go(tester, RoutePaths.profile);
    await _tap(tester, find.text('Subscription'));
    expect(_choosePlan, findsOneWidget);
    await _closePlans(tester);
    expect(find.text('Subscription'), findsOneWidget, reason: 'on Profile');
    expect(_choosePlan, findsNothing);

    // With an active plan: shows it, no purchase; x still goes back.
    device.seed(testSubscription(userId: _userA.id, confirmedAt: device.now));
    await _launch(tester, device);
    expect(_home, findsOneWidget);
    await _go(tester, RoutePaths.profile);
    await _tap(tester, find.text('Subscription'));
    expect(find.text('Your current plan'), findsOneWidget);
    expect(find.textContaining('Active until'), findsOneWidget);
    // ADDED 2026-12-08: the date is shown without a time.
    expect(
      find.textContaining(RegExp(r'Active until .*(AM|PM)')),
      findsNothing,
    );
    expect(
      find.textContaining(RegExp(r'Active until \d{1,2} \w{3} \d{4}$')),
      findsOneWidget,
    );
    expect(find.text('Continue'), findsNothing);
    await _closePlans(tester);
    expect(find.text('Subscription'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
