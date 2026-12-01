import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/subscription/data/payment_ui_preview.dart';
import 'package:eyye24_app/features/subscription/domain/payment.dart';
import 'package:eyye24_app/features/subscription/domain/subscription_plan.dart';
import 'package:eyye24_app/features/subscription/domain/plan_option.dart';
import 'package:eyye24_app/features/subscription/presentation/providers/selected_plan_option_provider.dart';
import 'package:eyye24_app/features/subscription/presentation/providers/subscription_plans_provider.dart';
import 'package:eyye24_app/features/subscription/presentation/providers/subscription_flow_controller.dart';
import 'package:eyye24_app/features/subscription/presentation/providers/subscription_flow_state.dart';
import 'package:eyye24_app/features/subscription/presentation/providers/subscription_status_provider.dart';
import 'package:eyye24_app/features/subscription/presentation/screens/choose_plan_screen.dart';
import 'package:eyye24_app/features/subscription/presentation/screens/demo_payment_success_screen.dart';
import 'package:eyye24_app/features/subscription/presentation/screens/payment_screen.dart';
import 'package:eyye24_app/features/subscription/presentation/screens/payment_success_screen.dart';
import 'package:eyye24_app/features/subscription/presentation/screens/uninstall_protection_screen.dart';
import 'package:eyye24_app/features/subscription/presentation/widgets/security_subscription_entry_card.dart';
import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/features/subscription/data/local_subscription_repository.dart';

import '../../support/demo_test_doubles.dart';
import '../../support/subscription_test_doubles.dart';
import '../auth/test_doubles.dart';

late ProviderContainer container;
late FakeLocalStore store;
final _now = DateTime.utc(2026, 11, 16, 10);

Widget _app({String initial = RoutePaths.home, Override? plans}) {
  store = FakeLocalStore();
  container = ProviderContainer(
    overrides: [
      localStoreProvider.overrideWithValue(store),
      subscriptionClockProvider.overrideWithValue(() => _now),
      // GET /plans in its verified shape (no HTTP in tests).
      plans ?? plansOverride(),
    ],
  );
  addTearDown(container.dispose);
  // Signed-in user whose own number is +919876543210.
  container
      .read(authSessionProvider.notifier)
      .setAuthenticated(user: testAuthUserComplete, isProfileComplete: true);
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp.router(
      routerConfig: GoRouter(
        initialLocation: initial,
        routes: [
          GoRoute(
            path: RoutePaths.home,
            builder: (context, state) => Scaffold(
              body: Column(
                children: [
                  const Text('HOME STUB'),
                  SecuritySubscriptionEntryCard(
                    onTap: () =>
                        context.push(RoutePaths.securityUninstallProtection),
                  ),
                ],
              ),
            ),
          ),
          GoRoute(
            path: RoutePaths.securityUninstallProtection,
            builder: (context, state) => const UninstallProtectionScreen(),
          ),
          GoRoute(
            path: RoutePaths.securityPlans,
            builder: (context, state) => const ChoosePlanScreen(),
          ),
          GoRoute(
            path: RoutePaths.securityPayment,
            builder: (context, state) => const PaymentScreen(),
          ),
          GoRoute(
            path: RoutePaths.securityPaymentSuccess,
            builder: (context, state) => const PaymentSuccessScreen(),
          ),
          GoRoute(
            path: RoutePaths.securityDemoPaymentSuccess,
            builder: (context, state) => const DemoPaymentSuccessScreen(),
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

Finder get _guardian1 => find.byKey(const ValueKey('guardian-1'));
Finder get _guardian2 => find.byKey(const ValueKey('guardian-2'));

ElevatedButton _button(WidgetTester tester, String label) =>
    tester.widget<ElevatedButton>(
      find.ancestor(
        of: find.text(label),
        matching: find.byType(ElevatedButton),
      ),
    );

bool _planSelected(WidgetTester tester, String id) =>
    tester
        .widget<Semantics>(find.byKey(ValueKey('plan-$id')))
        .properties
        .selected ==
    true;

Future<void> _openUninstallProtection(WidgetTester tester) async {
  await tester.pumpWidget(_app());
  await _tap(tester, find.text('Security & Subscription'));
  expect(find.text('Protect Your Account'), findsOneWidget);
}

Future<void> _enterGuardians(
  WidgetTester tester,
  String first,
  String second,
) async {
  await tester.enterText(_guardian1, first);
  await tester.enterText(_guardian2, second);
  await tester.pump();
}

Future<void> _reachPayment(WidgetTester tester, {String plan = 'Trial'}) async {
  await _openUninstallProtection(tester);
  await _enterGuardians(tester, '9123456780', '9000000001');
  await _tap(tester, find.text('Save & Continue'));
  await _tap(tester, find.text(plan));
  await _tap(tester, find.text('Continue'));
  // On Payment: the demo pay button (the method list is hidden in demo).
  expect(find.textContaining('(Demo)'), findsOneWidget);
}

/// Payment Success is no longer reachable from the display-only website
/// plans (Pay Now stays disabled for them), so its tests drive the
/// unchanged legacy flow directly: the controller's preview payment, then
/// go() to Success exactly as the Payment screen does.
Future<void> _reachPaymentSuccessPreview(WidgetTester tester) async {
  await tester.pumpWidget(_app());
  await tester.pumpAndSettle();
  final controller = container.read(subscriptionFlowProvider.notifier)
    ..selectCycle(BillingCycle.yearly)
    ..selectPaymentMethod(PaymentMethod.upi);
  final outcome = controller.payNow();
  await tester.pump(paymentUiPreviewDelay);
  expect(await outcome, PayNowOutcome.uiPreview);
  GoRouter.of(
    tester.element(find.text('HOME STUB')),
  ).go(RoutePaths.securityPaymentSuccess);
  await tester.pumpAndSettle();
}

void main() {
  group('Uninstall Protection', () {
    testWidgets('renders title, copy and both guardian fields', (tester) async {
      await _openUninstallProtection(tester);
      expect(
        find.text('Add 2 guardian numbers for additional security.'),
        findsOneWidget,
      );
      expect(find.text('Guardian Contact 1'), findsOneWidget);
      expect(find.text('Guardian Contact 2'), findsOneWidget);
      expect(find.text('+91'), findsNWidgets(2));
    });

    testWidgets('empty fields -> both show errors, no navigation', (
      tester,
    ) async {
      await _openUninstallProtection(tester);
      await _tap(tester, find.text('Save & Continue'));
      expect(find.text('Enter a mobile number'), findsNWidgets(2));
      expect(find.text('Choose Your Plan'), findsNothing);
      expect(container.read(subscriptionFlowProvider).firstGuardian, isNull);
    });

    testWidgets('invalid numbers -> format errors', (tester) async {
      await _openUninstallProtection(tester);
      await _enterGuardians(tester, '12345', '98765432');
      await _tap(tester, find.text('Save & Continue'));
      expect(
        find.text('Enter a valid 10-digit mobile number'),
        findsNWidgets(2),
      );
      expect(find.text('Choose Your Plan'), findsNothing);
    });

    testWidgets('same number twice -> rejected', (tester) async {
      await _openUninstallProtection(tester);
      await _enterGuardians(tester, '9123456780', '9123456780');
      await _tap(tester, find.text('Save & Continue'));
      expect(find.text('Guardian numbers must be different'), findsOneWidget);
      expect(find.text('Choose Your Plan'), findsNothing);
    });

    testWidgets("the user's own number -> rejected", (tester) async {
      await _openUninstallProtection(tester);
      await _enterGuardians(tester, '9876543210', '9123456780');
      await _tap(tester, find.text('Save & Continue'));
      expect(find.text('Enter a guardian’s number, not your own'), findsOne);
      expect(find.text('Choose Your Plan'), findsNothing);
    });

    testWidgets('valid numbers -> kept in flow state, opens Choose Plan', (
      tester,
    ) async {
      await _openUninstallProtection(tester);
      await _enterGuardians(tester, '9123456780', '9000000001');
      await _tap(tester, find.text('Save & Continue'));
      expect(find.text('Choose Your Plan'), findsOneWidget);
      final flow = container.read(subscriptionFlowProvider);
      expect(flow.firstGuardian?.e164, '+919123456780');
      expect(flow.secondGuardian?.e164, '+919000000001');
    });

    testWidgets('closing Choose Plan (×) returns here with the numbers kept', (
      tester,
    ) async {
      await _openUninstallProtection(tester);
      await _enterGuardians(tester, '9123456780', '9000000001');
      await _tap(tester, find.text('Save & Continue'));
      expect(find.byTooltip('Back'), findsNothing, reason: '× replaces Back');
      await _tap(tester, find.byTooltip('Close subscription plans'));
      expect(find.text('Protect Your Account'), findsOneWidget);
      expect(find.text('9123456780'), findsOneWidget);
      expect(find.text('9000000001'), findsOneWidget);
    });
  });

  group('Close (×) on Choose Plan', () {
    testWidgets('is visible top-right with an accessible label', (
      tester,
    ) async {
      await tester.pumpWidget(_app(initial: RoutePaths.securityPlans));
      await tester.pumpAndSettle();
      final close = find.byTooltip('Close subscription plans');
      expect(close, findsOneWidget);
      // What TalkBack announces for the button, and that it is tappable.
      final semantics = tester
          .getSemantics(find.byKey(const ValueKey('close-plans')))
          .getSemanticsData();
      expect(semantics.tooltip, 'Close subscription plans');
      expect(semantics.hasAction(SemanticsAction.tap), isTrue);
      final screen = tester.getSize(find.byType(ChoosePlanScreen));
      final button = tester.getRect(close);
      expect(button.center.dx, greaterThan(screen.width / 2), reason: 'right');
      expect(button.width, greaterThanOrEqualTo(48), reason: 'tap target');
      // Above the title, not on it.
      expect(
        button.bottom,
        lessThanOrEqualTo(tester.getTopLeft(find.text('Choose Your Plan')).dy),
      );
    });

    testWidgets('as the launch prompt (root): × goes Home, saves nothing', (
      tester,
    ) async {
      await tester.pumpWidget(_app(initial: RoutePaths.securityPlans));
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Trial')); // selecting is not buying
      await _tap(tester, find.byTooltip('Close subscription plans'));
      expect(find.text('HOME STUB'), findsOneWidget);
      expect(store.values, isEmpty);
      expect(container.read(subscriptionStatusProvider).value, isNull);
    });

    testWidgets('as the launch prompt (root): system Back also goes Home', (
      tester,
    ) async {
      await tester.pumpWidget(_app(initial: RoutePaths.securityPlans));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('HOME STUB'), findsOneWidget);
      expect(store.values, isEmpty);
    });
  });

  group('Choose Plan', () {
    testWidgets('shows exactly the two website plans with their details', (
      tester,
    ) async {
      await tester.pumpWidget(_app(initial: RoutePaths.securityPlans));
      await tester.pumpAndSettle();
      expect(find.text('Choose Your Plan'), findsOneWidget);
      expect(
        find.text('Select the safety plan that suits you and your family.'),
        findsOneWidget,
      );

      final trial = find.byKey(const ValueKey('plan-1'));
      final family = find.byKey(const ValueKey('plan-2'));
      expect(trial, findsOneWidget);
      expect(family, findsOneWidget);

      void expectIn(Finder card, String text) => expect(
        find.descendant(
          of: card,
          matching: find.text(text, findRichText: true),
        ),
        findsOneWidget,
        reason: text,
      );

      expectIn(trial, 'Trial');
      expectIn(trial, '₹1 / 15 Days');
      expectIn(trial, '15 Days');
      // Current design: no user-count chip on a single-user plan.
      expect(
        find.descendant(of: trial, matching: find.text('1 User')),
        findsNothing,
      );
      expectIn(
        trial,
        'Single users and small families looking for essential family '
        'safety features.',
      );
      for (final feature in apiTrialPlan.features) {
        expectIn(trial, feature);
      }
      expect(apiTrialPlan.features, const [
        'Real-Time Location Tracking',
        'SOS Emergency Alerts',
        'Lost Phone Tracking',
        'Safety Reminders',
        'WhatsApp & Calling Access',
        'Secure Account Protection',
      ]);

      expectIn(family, 'Family Plan – 2+ Members');
      expectIn(family, '₹199 / 30 Days');
      expectIn(family, '30 Days');
      // Current design: the members chip for a 2-user plan reads "2+ Member".
      expectIn(family, '2+ Member');
      expectIn(
        family,
        'Families who want centralized safety monitoring and emergency '
        'communication for multiple members.',
      );
      for (final feature in apiFamilyPlan.features) {
        expectIn(family, feature);
      }
      expect(apiFamilyPlan.features, const [
        '2 Members',
        'Family Group Management',
        'Live Tracking Access',
        'Emergency SOS Alerts',
        'Special Emergency Ring',
        'Device Protection Features',
        'Priority Family Notifications',
      ]);
    });

    testWidgets('plans come from GET /plans: an inactive plan is never '
        'shown; backend text is shown exactly as sent', (tester) async {
      await tester.pumpWidget(_app(initial: RoutePaths.securityPlans));
      await tester.pumpAndSettle();
      expect(find.text('Retired Plan'), findsNothing);
      expect(find.byKey(const ValueKey('plan-3')), findsNothing);
      // The "2 Members" feature is the backend's text, not rewritten.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('plan-2')),
          matching: find.text('2 Members'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('while plans load: spinner, Continue disabled', (tester) async {
      final never = Completer<List<PlanOption>>();
      await tester.pumpWidget(
        _app(
          initial: RoutePaths.securityPlans,
          plans: subscriptionPlansProvider.overrideWith((_) => never.future),
        ),
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('plans-loading')), findsOneWidget);
      expect(_button(tester, 'Continue').onPressed, isNull);
    });

    testWidgets('plans fail to load: safe message (never the raw error) and '
        'Retry loads them', (tester) async {
      var calls = 0;
      await tester.pumpWidget(
        _app(
          initial: RoutePaths.securityPlans,
          plans: subscriptionPlansProvider.overrideWith((_) async {
            calls++;
            if (calls == 1) {
              throw const ServerException(
                'SQLSTATE[42S02]: table missing',
                statusCode: 500,
              );
            }
            return apiPlans;
          }),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('plans-error')), findsOneWidget);
      expect(find.textContaining('couldn’t load the plans'), findsOneWidget);
      expect(find.textContaining('SQLSTATE'), findsNothing);
      expect(_button(tester, 'Continue').onPressed, isNull);

      await _tap(tester, find.text('Retry'));
      expect(find.byKey(const ValueKey('plan-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('plan-2')), findsOneWidget);
    });

    testWidgets('no active plans -> a calm empty message', (tester) async {
      await tester.pumpWidget(
        _app(initial: RoutePaths.securityPlans, plans: plansOverride(const [])),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('plans-empty')), findsOneWidget);
    });

    testWidgets('card colors alternate by API order, not by id', (
      tester,
    ) async {
      // Reversed order: the Family plan now comes first and is indigo.
      await tester.pumpWidget(
        _app(
          initial: RoutePaths.securityPlans,
          plans: plansOverride([apiFamilyPlan, apiTrialPlan]),
        ),
      );
      await tester.pumpAndSettle();
      // The card's own filled box (the selection outline has no fill).
      Color colorOf(String key) => tester
          .widgetList<DecoratedBox>(
            find.descendant(
              of: find.byKey(ValueKey(key)),
              matching: find.byType(DecoratedBox),
            ),
          )
          .map((box) => box.decoration)
          .whereType<BoxDecoration>()
          .map((d) => d.color)
          .whereType<Color>()
          .first;

      expect(colorOf('plan-2'), const Color(0xFF3B3F9E));
      expect(colorOf('plan-1'), const Color(0xFFC4233D));
    });

    testWidgets('no old plans, billing toggle or discount badge', (
      tester,
    ) async {
      await tester.pumpWidget(_app(initial: RoutePaths.securityPlans));
      await tester.pumpAndSettle();
      for (final text in const [
        'Individual',
        'Individual Plan',
        'Family',
        'Monthly',
        'Yearly',
        'Billing Cycle',
        'Save 15%',
        '₹49 / Month',
        '₹499 / Year',
      ]) {
        expect(find.text(text), findsNothing, reason: text);
      }
      expect(find.textContaining('hasn’t been announced'), findsNothing);
    });

    testWidgets('Continue is disabled until a plan is selected; selection '
        'is single and does not touch the payment flow', (tester) async {
      await tester.pumpWidget(_app(initial: RoutePaths.securityPlans));
      await tester.pumpAndSettle();
      expect(_button(tester, 'Continue').onPressed, isNull);
      expect(_planSelected(tester, '1'), isFalse);
      expect(_planSelected(tester, '2'), isFalse);

      await _tap(tester, find.text('Trial'));
      expect(_button(tester, 'Continue').onPressed, isNotNull);
      expect(_planSelected(tester, '1'), isTrue);
      expect(_planSelected(tester, '2'), isFalse);
      expect(container.read(selectedPlanOptionProvider), apiTrialPlan);

      await _tap(tester, find.text('Family Plan – 2+ Members'));
      expect(_planSelected(tester, '1'), isFalse);
      expect(_planSelected(tester, '2'), isTrue);
      expect(container.read(selectedPlanOptionProvider), apiFamilyPlan);

      // UI-only: the payment flow state is untouched.
      final flow = container.read(subscriptionFlowProvider);
      expect(flow.cycle, isNull);
      expect(flow.amount, isNull);
      expect(flow.paymentRequest, isNull);
    });
  });

  group('Payment', () {
    testWidgets('summary shows the selected Trial plan', (tester) async {
      await _reachPayment(tester);
      expect(find.text('Trial'), findsOneWidget);
      expect(find.text('15 Days'), findsOneWidget);
      expect(find.text('1 User'), findsOneWidget);
      expect(find.text('₹1'), findsOneWidget);
      expect(find.text('Billing Cycle'), findsNothing);
    });

    testWidgets('summary shows the selected Family plan', (tester) async {
      await _reachPayment(tester, plan: 'Family Plan – 2+ Members');
      expect(find.text('Family Plan – 2+ Members'), findsOneWidget);
      expect(find.text('30 Days'), findsOneWidget);
      expect(find.text('2 Users'), findsOneWidget);
      expect(find.text('₹199'), findsOneWidget);
    });

    testWidgets('demo mode: labelled button and notice; no payment methods '
        'and no Razorpay line', (tester) async {
      await _reachPayment(tester);
      expect(find.text('Pay ₹1 (Demo)'), findsOneWidget);
      expect(find.textContaining('No real money'), findsOneWidget);
      for (final text in const [
        'Payment Method',
        'UPI',
        'Card',
        'Net Banking',
        'Wallet',
        'Payments will be processed securely by Razorpay',
      ]) {
        expect(find.text(text), findsNothing, reason: text);
      }
    });

    testWidgets('demo confirmation shows plan and amount; Cancel saves '
        'nothing and stays on Payment', (tester) async {
      await _reachPayment(tester, plan: 'Family Plan – 2+ Members');
      await _tap(tester, find.text('Pay ₹199 (Demo)'));
      final dialog = find.byType(AlertDialog);
      expect(
        find.descendant(of: dialog, matching: find.text('Demo Payment')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: dialog,
          matching: find.text('No real money will be deducted.'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: dialog,
          matching: find.text('Family Plan – 2+ Members'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dialog, matching: find.text('₹199')),
        findsOneWidget,
      );

      await _tap(tester, find.text('Cancel'));
      expect(dialog, findsNothing);
      expect(find.text('Pay ₹199 (Demo)'), findsOneWidget);
      expect(store.values, isEmpty);
      expect(container.read(subscriptionStatusProvider).value, isNull);
    });

    testWidgets('confirming the demo payment saves the plan and opens the '
        'labelled Demo Payment Success; Back goes Home', (tester) async {
      await _reachPayment(tester);
      await _tap(tester, find.text('Pay ₹1 (Demo)'));
      await _tap(tester, find.text('Confirm Demo Payment'));

      expect(find.text('Demo Payment Successful'), findsOneWidget);
      expect(find.text('DEMO'), findsOneWidget);
      expect(find.text('Payment Successful'), findsNothing);
      final subscription = container.read(subscriptionStatusProvider).value!;
      expect(subscription.planName, 'Trial');
      expect(subscription.expiresAt, _now.add(const Duration(days: 15)));
      expect(store.values.keys, [
        LocalSubscriptionRepository.keyFor(testAuthUserComplete.id),
      ]);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('HOME STUB'), findsOneWidget);
    });

    testWidgets('Back from Payment keeps the selected plan', (tester) async {
      await _reachPayment(tester, plan: 'Family Plan – 2+ Members');
      await _tap(tester, find.byTooltip('Back'));
      expect(find.text('Choose Your Plan'), findsOneWidget);
      expect(_planSelected(tester, '2'), isTrue);
    });
  });

  group('Payment Success (legacy UI preview, unchanged screen)', () {
    testWidgets('marked as preview, no transaction ID; Go to Home resets', (
      tester,
    ) async {
      await _reachPaymentSuccessPreview(tester);
      expect(find.text('Payment Successful'), findsOneWidget);
      expect(find.text('Welcome to EYYE24!'), findsOneWidget);
      expect(find.text('UI PREVIEW'), findsOneWidget);
      expect(find.textContaining('No payment was processed'), findsOneWidget);
      expect(
        find.text(
          'Transaction ID will appear after successful Razorpay payment.',
        ),
        findsOneWidget,
      );

      await _tap(tester, find.text('Manage Subscription'));
      expect(find.textContaining('coming next'), findsOneWidget);
      ScaffoldMessenger.of(
        tester.element(find.text('Go to Home')),
      ).hideCurrentSnackBar();
      await tester.pumpAndSettle();

      await _tap(tester, find.text('Go to Home'));
      expect(find.text('HOME STUB'), findsOneWidget);
      expect(
        container.read(subscriptionFlowProvider).completion,
        CheckoutCompletion.none,
      );
    });

    testWidgets('system Back returns Home, not Payment', (tester) async {
      await _reachPaymentSuccessPreview(tester);
      expect(find.text('Payment Successful'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('HOME STUB'), findsOneWidget);
      expect(find.text('Payment Method'), findsNothing);
    });
  });

  group('small screen with keyboard does not overflow', () {
    for (final route in const [
      RoutePaths.securityUninstallProtection,
      RoutePaths.securityPlans,
      RoutePaths.securityPayment,
      RoutePaths.securityPaymentSuccess,
      RoutePaths.securityDemoPaymentSuccess,
    ]) {
      testWidgets(route, (tester) async {
        tester.view.physicalSize = const Size(320, 480);
        tester.view.devicePixelRatio = 1;
        tester.view.viewInsets = const FakeViewPadding(bottom: 200);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(_app(initial: route));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('plan cards do not overflow', () {
    for (final (name, size, ratio) in const [
      ('small phone 320x568, both selected states', Size(320, 568), 1.0),
      ('large phone 1080x2400', Size(1080, 2400), 2.625),
      ('tablet 1600x2560', Size(1600, 2560), 2.0),
    ]) {
      testWidgets(name, (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = ratio;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(_app(initial: RoutePaths.securityPlans));
        await tester.pumpAndSettle();
        await _tap(tester, find.text('Trial'));
        await _tap(tester, find.text('Family Plan – 2+ Members'));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('large text scale (1.6x) on a small phone', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(_app(initial: RoutePaths.securityPlans));
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Trial'));
      expect(tester.takeException(), isNull);
    });
  });
}
