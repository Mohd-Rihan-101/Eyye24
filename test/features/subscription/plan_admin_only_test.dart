/// Plan purchase is for Safe Circle admins only (2026-12-18,
/// docs/PLAN_ADMIN_ONLY_AUDIT.md).
///
/// Admin = `is_owner: true` or `my_permission: admin` in at least one
/// circle of `GET /families` (unknown = not admin). Everything runs on
/// fakes: no real payment, no HTTP.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/router/app_router.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';
import 'package:eyye24_app/features/family/presentation/providers/family_controller.dart';
import 'package:eyye24_app/features/family/presentation/providers/family_state.dart';
import 'package:eyye24_app/features/subscription/data/local_subscription_repository.dart';
import 'package:eyye24_app/features/subscription/data/payment_providers.dart';
import 'package:eyye24_app/features/subscription/data/pending_payment_store.dart';
import 'package:eyye24_app/features/subscription/domain/payment.dart';
import 'package:eyye24_app/features/subscription/domain/plan_checkout.dart';
import 'package:eyye24_app/features/subscription/presentation/providers/plan_access_provider.dart';
import 'package:eyye24_app/features/subscription/presentation/providers/plan_prompt_controller.dart';
import 'package:eyye24_app/features/subscription/presentation/providers/plan_purchase_controller.dart';
import 'package:eyye24_app/features/subscription/presentation/providers/selected_plan_option_provider.dart';
import 'package:eyye24_app/features/subscription/presentation/screens/plan_status_screen.dart';

import '../../support/demo_test_doubles.dart';
import '../../support/subscription_test_doubles.dart';
import '../family/family_test_doubles.dart';
import '../location/location_test_doubles.dart';

final _now = DateTime.utc(2026, 12, 18, 10);

FamilyGroup _circle(
  String id, {
  bool? isOwner,
  String? permission,
  String? ownerId,
}) => FamilyGroup(
  id: id,
  name: 'Circle $id',
  isOwner: isOwner,
  myPermission: permission,
  ownerId: ownerId,
);

final _owned = _circle('1', isOwner: true, permission: 'admin');
final _adminNotOwner = _circle('2', isOwner: false, permission: 'admin');
final _viewer = _circle('3', isOwner: false, permission: 'view');
final _emergencyOnly = _circle(
  '4',
  isOwner: false,
  permission: 'emergency_only',
);

FamilyState _loaded(List<FamilyGroup> groups) =>
    FamilyState(groups: groups, listStatus: FamilyListStatus.loaded);

/// Records whether checkout was ever started.
class _RecordingGateway implements PlanPaymentGateway {
  int payCalls = 0;

  @override
  String get source => 'local_demo';

  @override
  bool get isDemo => true;

  @override
  Future<PaymentResult> pay(CheckoutPlan plan, {required int userId}) async {
    payCalls++;
    return const PaymentCancelled();
  }
}

/// A checkout that stays open until [result] completes.
class _HeldGateway implements PlanPaymentGateway {
  _HeldGateway(this.result);

  final Future<PaymentResult> result;

  @override
  String get source => 'local_demo';

  @override
  bool get isDemo => true;

  @override
  Future<PaymentResult> pay(CheckoutPlan plan, {required int userId}) => result;
}

List<Override> _overrides(
  FakeFamilyRemoteDataSource remote, {
  List<Override> extra = const [],
}) => [
  ...familyTestOverrides(remote),
  localStoreProvider.overrideWithValue(FakeLocalStore()),
  subscriptionClockProvider.overrideWithValue(() => _now),
  locationApiOff,
  plansOverride(),
  ...extra,
];

/// The REAL app router (redirect + guards). Like the app, it starts on
/// Home (which loads the Safe Circle list), then goes to [location].
/// [settle] false opens [location] directly, before any list arrives.
Future<ProviderContainer> _openApp(
  WidgetTester tester,
  FakeFamilyRemoteDataSource remote,
  String location, {
  List<Override> extra = const [],
  bool settle = true,
}) async {
  final container = ProviderContainer(
    overrides: _overrides(remote, extra: extra),
  );
  addTearDown(container.dispose);
  final router = container.read(goRouterProvider)
    ..go(settle ? RoutePaths.home : location);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
    ),
  );
  if (!settle) {
    await tester.pump();
    await tester.pump();
    return container;
  }
  await tester.pumpAndSettle();
  if (location != RoutePaths.home) {
    router.go(location);
    await tester.pumpAndSettle();
  }
  return container;
}

GoRouter _router(ProviderContainer c) => c.read(goRouterProvider);

/// The top-most page's location (pushed pages included).
String _topLocation(ProviderContainer c) =>
    _router(c).routerDelegate.currentConfiguration.last.matchedLocation;

Finder get _choosePlan => find.text('Choose Your Plan');
Finder get _memberText => find.text(planManagedByAdminText);

/// No purchase or payment wording anywhere on screen.
void _expectNoPaymentUi() {
  expect(_choosePlan, findsNothing);
  expect(find.textContaining('Pay'), findsNothing);
  expect(find.textContaining('Razorpay'), findsNothing);
  expect(find.text('Continue'), findsNothing);
}

void main() {
  group('admin rule (planAccessFrom)', () {
    test('owner or admin permission in at least one circle is admin', () {
      expect(planAccessFrom(_loaded([_owned])), PlanAccess.admin);
      expect(planAccessFrom(_loaded([_adminNotOwner])), PlanAccess.admin);
      expect(
        planAccessFrom(_loaded([_circle('5', isOwner: true)])),
        PlanAccess.admin,
        reason: 'owner without my_permission',
      );
      expect(
        planAccessFrom(_loaded([_circle('6', permission: ' ADMIN ')])),
        PlanAccess.admin,
      );
    });

    test('member in one circle and admin in another is admin', () {
      expect(planAccessFrom(_loaded([_viewer, _owned])), PlanAccess.admin);
      expect(
        planAccessFrom(_loaded([_emergencyOnly, _viewer, _adminNotOwner])),
        PlanAccess.admin,
      );
    });

    test('view / emergency only / missing / unknown values are not admin', () {
      expect(planAccessFrom(_loaded([_viewer])), PlanAccess.member);
      expect(planAccessFrom(_loaded([_emergencyOnly])), PlanAccess.member);
      expect(planAccessFrom(_loaded([_circle('7')])), PlanAccess.member);
      expect(
        planAccessFrom(_loaded([_circle('8', permission: 'owner')])),
        PlanAccess.member,
        reason: 'unknown permission value',
      );
      expect(
        planAccessFrom(_loaded([_circle('9', isOwner: false, ownerId: '101')])),
        PlanAccess.member,
        reason: 'owner_id is never used to derive ownership',
      );
    });

    test('16 circles, admin only in the last one', () {
      final circles = [
        for (var i = 0; i < 15; i++) _circle('$i', permission: 'view'),
        _circle('15', permission: 'admin'),
      ];
      expect(planAccessFrom(_loaded(circles)), PlanAccess.admin);
    });

    test('no circle, loading and a failed first load are never admin', () {
      expect(planAccessFrom(_loaded(const [])), PlanAccess.noCircle);
      expect(planAccessFrom(const FamilyState()), PlanAccess.loading);
      expect(
        planAccessFrom(const FamilyState(listStatus: FamilyListStatus.loading)),
        PlanAccess.loading,
      );
      expect(
        planAccessFrom(
          const FamilyState(listStatus: FamilyListStatus.error, listError: 'x'),
        ),
        PlanAccess.error,
      );
    });

    test('a failed refresh keeps the last known role', () {
      final state = _loaded([_owned]).copyWith(refreshWarning: 'stale');
      expect(planAccessFrom(state), PlanAccess.admin);
    });
  });

  group('route rule (planRouteRedirect)', () {
    String? redirect(
      String location,
      PlanAccess access, {
      bool inFlight = false,
      bool active = false,
    }) => planRouteRedirect(
      location: location,
      access: access,
      paymentInFlight: inFlight,
      hasActivePlan: active,
    );

    test('admins reach every plan and payment route', () {
      for (final location in planGuardedRoutes) {
        expect(redirect(location, PlanAccess.admin), isNull, reason: location);
      }
    });

    test('everyone else is sent to Plan Status', () {
      for (final access in [
        PlanAccess.loading,
        PlanAccess.error,
        PlanAccess.noCircle,
        PlanAccess.member,
      ]) {
        for (final location in planGuardedRoutes) {
          expect(
            redirect(location, access),
            RoutePaths.securityPlanStatus,
            reason: '$access $location',
          );
        }
      }
    });

    test('money safety: a payment under way keeps Payment reachable', () {
      for (final access in [
        PlanAccess.loading,
        PlanAccess.error,
        PlanAccess.member,
      ]) {
        expect(
          redirect(RoutePaths.securityPayment, access, inFlight: true),
          isNull,
        );
        // Never Choose Plan, whatever is in flight.
        expect(
          redirect(RoutePaths.securityPlans, access, inFlight: true),
          RoutePaths.securityPlanStatus,
        );
      }
    });

    test('money safety: success screens stay reachable once the plan is '
        'active', () {
      for (final location in const [
        RoutePaths.securityPaymentConfirmed,
        RoutePaths.securityDemoPaymentSuccess,
      ]) {
        expect(
          redirect(location, PlanAccess.member, active: true),
          isNull,
          reason: location,
        );
      }
    });

    test('other routes are never touched', () {
      for (final location in const [
        RoutePaths.home,
        RoutePaths.profile,
        RoutePaths.securityUninstallProtection,
        RoutePaths.securityPlanStatus,
        RoutePaths.sos,
      ]) {
        expect(redirect(location, PlanAccess.member), isNull);
      }
    });

    test('in flight = processing, pending, or a stored paid order', () {
      const idle = PlanPurchaseState();
      expect(isPaymentInFlight(idle, null), isFalse);
      expect(
        isPaymentInFlight(const PlanPurchaseState(isProcessing: true), null),
        isTrue,
      );
      expect(
        isPaymentInFlight(const PlanPurchaseState(isPending: true), null),
        isTrue,
      );
      PendingPaymentOrder order(PendingPaymentStage stage) =>
          PendingPaymentOrder(
            orderId: 'order_1',
            planId: 1,
            keyId: 'rzp_test_x',
            amountPaise: 100,
            currency: 'INR',
            createdAt: _now,
            stage: stage,
          );
      expect(
        isPaymentInFlight(idle, order(PendingPaymentStage.submitted)),
        isTrue,
      );
      expect(
        isPaymentInFlight(idle, order(PendingPaymentStage.created)),
        isFalse,
        reason: 'an unpaid order kept for reuse is not a payment under way',
      );
    });
  });

  group('purchase guard (PlanPurchaseController)', () {
    Future<(ProviderContainer, _RecordingGateway)> make(
      List<FamilyGroup> circles, {
      List<Override> extra = const [],
    }) async {
      final gateway = _RecordingGateway();
      final c = ProviderContainer(
        overrides: _overrides(
          FakeFamilyRemoteDataSource(circles),
          extra: [
            planPaymentGatewayProvider.overrideWithValue(gateway),
            ...extra,
          ],
        ),
      );
      addTearDown(c.dispose);
      c.listen(planAccessProvider, (_, _) {});
      await c.read(familyProvider.notifier).loadFamilies();
      return (c, gateway);
    }

    test(
      'a non-admin cannot START a purchase: no checkout, fixed text',
      () async {
        final (c, gateway) = await make([_viewer]);
        final outcome = await c
            .read(planPurchaseProvider.notifier)
            .purchase(apiTrialPlan);
        expect(outcome, PlanPurchaseOutcome.failed);
        expect(gateway.payCalls, 0);
        expect(c.read(planPurchaseProvider).error, planManagedByAdminText);
      },
    );

    test('no circle, and an unknown role, cannot start a purchase', () async {
      final (c, gateway) = await make(const []);
      await c.read(planPurchaseProvider.notifier).purchase(apiTrialPlan);
      expect(gateway.payCalls, 0);

      final remote = FakeFamilyRemoteDataSource()
        ..fetchFamiliesImpl = () => Completer<List<FamilyGroup>>().future;
      final unknownGateway = _RecordingGateway();
      final u = ProviderContainer(
        overrides: _overrides(
          remote,
          extra: [planPaymentGatewayProvider.overrideWithValue(unknownGateway)],
        ),
      );
      addTearDown(u.dispose);
      expect(u.read(planAccessProvider), PlanAccess.loading);
      await u.read(planPurchaseProvider.notifier).purchase(apiTrialPlan);
      expect(unknownGateway.payCalls, 0);
    });

    test('an admin purchase reaches the gateway exactly as before', () async {
      final (c, gateway) = await make([_viewer, _owned]);
      await c.read(planPurchaseProvider.notifier).purchase(apiTrialPlan);
      expect(gateway.payCalls, 1);
    });

    test('money safety: checkStatus works for a non-admin', () async {
      final (c, gateway) = await make(
        [_viewer],
        extra: [
          localSubscriptionRepositoryProvider.overrideWithValue(
            AlwaysSubscribedRepository(),
          ),
        ],
      );
      final outcome = await c.read(planPurchaseProvider.notifier).checkStatus();
      expect(outcome, PlanPurchaseOutcome.activated);
      expect(gateway.payCalls, 0);
    });
  });

  group('launch prompt (landingRoute)', () {
    Future<String> landing(
      FakeFamilyRemoteDataSource remote, {
      List<Override> extra = const [],
    }) {
      final c = ProviderContainer(overrides: _overrides(remote, extra: extra));
      addTearDown(c.dispose);
      return c.read(planPromptProvider.notifier).landingRoute();
    }

    test('admin with no plan -> Choose Plan', () async {
      expect(
        await landing(FakeFamilyRemoteDataSource([_owned])),
        RoutePaths.securityPlans,
      );
    });

    test('admin with an active plan -> Home', () async {
      expect(
        await landing(
          FakeFamilyRemoteDataSource([_owned]),
          extra: [
            localSubscriptionRepositoryProvider.overrideWithValue(
              AlwaysSubscribedRepository(),
            ),
          ],
        ),
        RoutePaths.home,
      );
    });

    test('member, new user without a circle, or failed role -> Home', () async {
      expect(
        await landing(FakeFamilyRemoteDataSource([_viewer, _emergencyOnly])),
        RoutePaths.home,
      );
      expect(await landing(FakeFamilyRemoteDataSource()), RoutePaths.home);
      expect(
        await landing(
          FakeFamilyRemoteDataSource()
            ..fetchFamiliesImpl = () async =>
                throw const NetworkException('offline'),
        ),
        RoutePaths.home,
      );
    });

    test('waits for a slow role, then decides from it', () async {
      final families = Completer<List<FamilyGroup>>();
      final remote = FakeFamilyRemoteDataSource()
        ..fetchFamiliesImpl = () => families.future;
      final route = landing(remote);
      var done = false;
      unawaited(route.then((_) => done = true));
      await Future<void>.delayed(Duration.zero);
      expect(done, isFalse, reason: 'never decided while the role is unknown');
      families.complete([_owned]);
      expect(await route, RoutePaths.securityPlans);
    });
  });

  group('router + screens', () {
    testWidgets('admin: Choose Plan opens (owner)', (tester) async {
      await _openApp(
        tester,
        FakeFamilyRemoteDataSource([_owned]),
        RoutePaths.securityPlans,
      );
      expect(_choosePlan, findsOneWidget);
      expect(_memberText, findsNothing);
    });

    testWidgets('admin permission without ownership: Choose Plan opens', (
      tester,
    ) async {
      await _openApp(
        tester,
        FakeFamilyRemoteDataSource([_viewer, _adminNotOwner]),
        RoutePaths.securityPlans,
      );
      expect(_choosePlan, findsOneWidget);
    });

    testWidgets('member: every plan/payment route leads to Plan Status, with '
        'no payment UI', (tester) async {
      for (final location in planGuardedRoutes) {
        await _openApp(
          tester,
          FakeFamilyRemoteDataSource([_viewer, _emergencyOnly]),
          location,
        );
        expect(find.byType(PlanStatusScreen), findsOneWidget, reason: location);
        expect(find.text('Plan managed by your admin'), findsOneWidget);
        expect(_memberText, findsOneWidget);
        expect(find.text('Back to Home'), findsOneWidget);
        expect(find.text('View plans'), findsNothing);
        _expectNoPaymentUi();
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('member with their own active plan sees it read-only', (
      tester,
    ) async {
      await _openApp(
        tester,
        FakeFamilyRemoteDataSource([_viewer]),
        RoutePaths.securityPlans,
        extra: [
          localSubscriptionRepositoryProvider.overrideWithValue(
            AlwaysSubscribedRepository(),
          ),
        ],
      );
      expect(_memberText, findsOneWidget);
      expect(find.text('Your plan is active'), findsOneWidget);
      expect(find.textContaining('Valid until'), findsOneWidget);
      _expectNoPaymentUi();
    });

    testWidgets('no circle: Create / Join next step, no payment UI', (
      tester,
    ) async {
      await _openApp(
        tester,
        FakeFamilyRemoteDataSource(),
        RoutePaths.securityPlans,
      );
      expect(
        find.text('Create or join a Safe Circle to get started.'),
        findsOne,
      );
      expect(find.text('Create Safe Circle'), findsOneWidget);
      expect(find.text('Join with a code'), findsOneWidget);
      _expectNoPaymentUi();
    });

    testWidgets('role loading: a neutral loader, never the plans; then the '
        'admin gets "View plans" (no automatic switch)', (tester) async {
      final families = Completer<List<FamilyGroup>>();
      final remote = FakeFamilyRemoteDataSource()
        ..fetchFamiliesImpl = () => families.future;
      await _openApp(tester, remote, RoutePaths.securityPlans, settle: false);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('plan-status-loading')), findsOneWidget);
      _expectNoPaymentUi();
      expect(_memberText, findsNothing);

      families.complete([_owned]);
      await tester.pumpAndSettle();
      expect(_choosePlan, findsNothing, reason: 'no automatic switch');
      await tester.tap(find.text('View plans'));
      await tester.pumpAndSettle();
      expect(_choosePlan, findsOneWidget);
    });

    testWidgets('role fails to load: fail closed with Retry', (tester) async {
      var fail = true;
      final remote = FakeFamilyRemoteDataSource([_owned]);
      remote.fetchFamiliesImpl = () async {
        if (fail) throw const NetworkException('offline');
        return [_owned];
      };
      await _openApp(tester, remote, RoutePaths.securityPlans);
      expect(find.text(PlanStatusScreen.loadErrorText), findsOneWidget);
      _expectNoPaymentUi();

      fail = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('View plans'), findsOneWidget);
      expect(_choosePlan, findsNothing);
    });

    testWidgets('role changes while Choose Plan is open: moved to Plan '
        'Status', (tester) async {
      final remote = FakeFamilyRemoteDataSource([_owned]);
      final c = await _openApp(tester, remote, RoutePaths.securityPlans);
      expect(_choosePlan, findsOneWidget);

      // Ownership transferred elsewhere; the next list says "view".
      remote.families
        ..clear()
        ..add(_circle('1', isOwner: false, permission: 'view'));
      await c.read(familyProvider.notifier).loadFamilies();
      await tester.pumpAndSettle();
      expect(_choosePlan, findsNothing);
      expect(_memberText, findsOneWidget);
      expect(_topLocation(c), RoutePaths.securityPlanStatus);
    });

    testWidgets('D4: the role drops during a payment: Payment stays open '
        'until it finishes, then the user is moved', (tester) async {
      final checkout = Completer<PaymentResult>();
      final gateway = _HeldGateway(checkout.future);
      final remote = FakeFamilyRemoteDataSource([_owned]);
      final c = await _openApp(
        tester,
        remote,
        RoutePaths.securityPlans,
        extra: [planPaymentGatewayProvider.overrideWithValue(gateway)],
      );
      c.read(selectedPlanOptionProvider.notifier).select(apiTrialPlan);
      _router(c).push(RoutePaths.securityPayment);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('(Demo)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm Demo Payment'));
      await tester.pump();
      expect(c.read(planPurchaseProvider).isProcessing, isTrue);

      remote.families
        ..clear()
        ..add(_viewer);
      await c.read(familyProvider.notifier).loadFamilies();
      await tester.pump();
      await tester.pump();
      expect(c.read(planAccessProvider), PlanAccess.member);
      expect(_topLocation(c), RoutePaths.securityPayment);
      expect(
        find.byKey(const ValueKey('plan-route-guard-blocked')),
        findsNothing,
      );

      checkout.complete(const PaymentCancelled());
      await tester.pumpAndSettle();
      expect(_topLocation(c), RoutePaths.securityPlanStatus);
      expect(_memberText, findsOneWidget);
    });

    testWidgets('Choose Plan refreshes the role when opened', (tester) async {
      final remote = FakeFamilyRemoteDataSource([_owned]);
      final c = await _openApp(tester, remote, RoutePaths.home);
      final before = remote.fetchCount;
      _router(c).push(RoutePaths.securityPlans);
      await tester.pumpAndSettle();
      expect(remote.fetchCount, before + 1);
    });

    testWidgets('money safety: a member with a payment awaiting the backend '
        'can still open Payment and check its status', (tester) async {
      final pending = PendingPaymentOrder(
        orderId: 'order_1',
        planId: 1,
        keyId: 'rzp_test_x',
        amountPaise: 100,
        currency: 'INR',
        createdAt: _now,
        stage: PendingPaymentStage.submitted,
      );
      final c = await _openApp(
        tester,
        FakeFamilyRemoteDataSource([_viewer]),
        RoutePaths.securityPlanStatus,
        extra: [
          pendingPaymentOrderProvider.overrideWith((ref) async => pending),
        ],
      );
      expect(
        find.byKey(const ValueKey('plan-status-payment-awaiting')),
        findsOneWidget,
      );
      await tester.tap(find.text('Check payment status'));
      await tester.pumpAndSettle();
      expect(_topLocation(c), RoutePaths.securityPayment);
      // Payment checked the status on open (recovery ran for a member).
      expect(c.read(planPurchaseProvider).isPending, isTrue);
    });

    testWidgets('Home card: admins only', (tester) async {
      await _openApp(
        tester,
        FakeFamilyRemoteDataSource([_owned]),
        RoutePaths.home,
      );
      await tester.scrollUntilVisible(
        find.text('Security & Subscription'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Security & Subscription'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());

      for (final circles in [
        [_viewer],
        <FamilyGroup>[],
      ]) {
        await _openApp(
          tester,
          FakeFamilyRemoteDataSource(circles),
          RoutePaths.home,
        );
        await tester.drag(
          find.byType(Scrollable).first,
          const Offset(0, -4000),
        );
        await tester.pumpAndSettle();
        expect(find.text('Security & Subscription'), findsNothing);
        expect(find.textContaining('choose your plan'), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('Profile "Subscription" stays visible; a member gets Plan '
        'Status, an admin Choose Plan', (tester) async {
      for (final (circles, admin) in [
        ([_viewer], false),
        ([_owned], true),
      ]) {
        await _openApp(
          tester,
          FakeFamilyRemoteDataSource(circles),
          RoutePaths.profile,
        );
        expect(find.text('Subscription'), findsOneWidget);
        await tester.tap(find.text('Subscription'));
        await tester.pumpAndSettle();
        if (admin) {
          expect(_choosePlan, findsOneWidget);
        } else {
          expect(_memberText, findsOneWidget);
          _expectNoPaymentUi();
        }
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('Uninstall Protection: a member keeps the numbers and goes '
        'back, never to the plans', (tester) async {
      final c = await _openApp(
        tester,
        FakeFamilyRemoteDataSource([_viewer]),
        RoutePaths.home,
      );
      _router(c).push(RoutePaths.securityUninstallProtection);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('guardian-1')),
        '9123456780',
      );
      await tester.enterText(
        find.byKey(const ValueKey('guardian-2')),
        '9000000001',
      );
      await tester.pump();
      await tester.ensureVisible(find.text('Save & Continue'));
      await tester.tap(find.text('Save & Continue'));
      await tester.pumpAndSettle();
      expect(_choosePlan, findsNothing);
      expect(find.text('Guardian numbers entered on this device.'), findsOne);
      expect(_topLocation(c), RoutePaths.home);
    });

    testWidgets('Uninstall Protection: an admin still continues to Choose '
        'Plan', (tester) async {
      final c = await _openApp(
        tester,
        FakeFamilyRemoteDataSource([_owned]),
        RoutePaths.home,
      );
      _router(c).push(RoutePaths.securityUninstallProtection);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('guardian-1')),
        '9123456780',
      );
      await tester.enterText(
        find.byKey(const ValueKey('guardian-2')),
        '9000000001',
      );
      await tester.pump();
      await tester.ensureVisible(find.text('Save & Continue'));
      await tester.tap(find.text('Save & Continue'));
      await tester.pumpAndSettle();
      expect(_choosePlan, findsOneWidget);
    });
  });
}
