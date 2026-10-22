import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/subscription/data/payment_ui_preview.dart';
import 'package:eyye24_app/features/subscription/presentation/providers/subscription_flow_controller.dart';
import 'package:eyye24_app/features/subscription/presentation/providers/subscription_flow_state.dart';
import 'package:eyye24_app/features/subscription/presentation/screens/choose_plan_screen.dart';
import 'package:eyye24_app/features/subscription/presentation/screens/payment_screen.dart';
import 'package:eyye24_app/features/subscription/presentation/screens/payment_success_screen.dart';
import 'package:eyye24_app/features/subscription/presentation/screens/uninstall_protection_screen.dart';
import 'package:eyye24_app/features/subscription/presentation/widgets/security_subscription_entry_card.dart';

import '../auth/test_doubles.dart';

late ProviderContainer container;

Widget _app({String initial = RoutePaths.home}) {
  container = ProviderContainer();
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

Future<void> _reachPayment(WidgetTester tester) async {
  await _openUninstallProtection(tester);
  await _enterGuardians(tester, '9123456780', '9000000001');
  await _tap(tester, find.text('Save & Continue'));
  await _tap(tester, find.text('₹499 / Year'));
  await _tap(tester, find.text('Continue'));
  expect(find.text('Payment Method'), findsOneWidget);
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

    testWidgets('Back from Choose Plan keeps the entered numbers', (
      tester,
    ) async {
      await _openUninstallProtection(tester);
      await _enterGuardians(tester, '9123456780', '9000000001');
      await _tap(tester, find.text('Save & Continue'));
      await _tap(tester, find.byTooltip('Back'));
      expect(find.text('Protect Your Account'), findsOneWidget);
      expect(find.text('9123456780'), findsOneWidget);
      expect(find.text('9000000001'), findsOneWidget);
    });
  });

  group('Choose Plan', () {
    testWidgets('exact Individual prices, Save 15%, features; Continue '
        'disabled until a cycle is chosen', (tester) async {
      await tester.pumpWidget(_app(initial: RoutePaths.securityPlans));
      await tester.pumpAndSettle();
      expect(find.text('Choose Your Plan'), findsOneWidget);
      expect(find.text('Individual Plan'), findsOneWidget);
      expect(find.text('₹49 / Month'), findsOneWidget);
      expect(find.text('₹499 / Year'), findsOneWidget);
      expect(find.text('Save 15%'), findsOneWidget);
      for (final feature in const [
        'Real-time location tracking',
        'Emergency alerts',
        'Family management',
        'Priority support',
      ]) {
        expect(find.text(feature), findsOneWidget);
      }
      expect(_button(tester, 'Continue').onPressed, isNull);

      await _tap(tester, find.text('₹49 / Month'));
      expect(_button(tester, 'Continue').onPressed, isNotNull);
      expect(container.read(subscriptionFlowProvider).amount, 49);

      await _tap(tester, find.text('₹499 / Year'));
      expect(container.read(subscriptionFlowProvider).amount, 499);
    });

    testWidgets('Family shows no invented price and cannot continue', (
      tester,
    ) async {
      await tester.pumpWidget(_app(initial: RoutePaths.securityPlans));
      await tester.pumpAndSettle();
      await _tap(tester, find.text('₹49 / Month'));
      await _tap(tester, find.text('Family'));

      expect(find.textContaining('hasn’t been announced'), findsOneWidget);
      expect(find.textContaining('₹'), findsNothing);
      expect(_button(tester, 'Continue').onPressed, isNull);

      await _tap(tester, find.text('Individual'));
      expect(_button(tester, 'Continue').onPressed, isNotNull);
    });
  });

  group('Payment', () {
    testWidgets('shows the selected plan, cycle and amount', (tester) async {
      await _reachPayment(tester);
      expect(find.text('Individual Plan'), findsOneWidget);
      expect(find.text('Yearly'), findsOneWidget);
      expect(find.text('₹499 / Year'), findsOneWidget);
      for (final method in const ['UPI', 'Card', 'Net Banking', 'Wallet']) {
        expect(find.text(method), findsOneWidget);
      }
      expect(find.textContaining('Development preview'), findsOneWidget);
    });

    testWidgets('Pay Now without a method -> error, no loading', (
      tester,
    ) async {
      await _reachPayment(tester);
      await _tap(tester, find.text('Pay Now'));
      expect(find.text('Select a payment method'), findsOneWidget);
      expect(find.text('Payment Successful'), findsNothing);
      expect(container.read(subscriptionFlowProvider).isProcessing, isFalse);
    });

    testWidgets('only one method can be selected', (tester) async {
      await _reachPayment(tester);
      await _tap(tester, find.text('UPI'));
      await _tap(tester, find.text('Wallet'));
      final selected = tester
          .widgetList<Semantics>(find.byType(Semantics))
          .where((s) => s.properties.selected == true)
          .map((s) => s.properties.label)
          .toList();
      expect(selected, ['Wallet']);
    });

    testWidgets('Pay Now -> loading -> Payment Success (UI preview) -> Home', (
      tester,
    ) async {
      await _reachPayment(tester);
      await _tap(tester, find.text('UPI'));
      await tester.ensureVisible(find.text('Pay Now'));
      await tester.tap(find.text('Pay Now'));
      await tester.pump();

      // Loading: spinner shown, button disabled, not navigated yet.
      expect(find.bySemanticsLabel('Loading'), findsOneWidget);
      expect(
        tester
            .widget<ElevatedButton>(find.byType(ElevatedButton).last)
            .onPressed,
        isNull,
      );
      expect(find.text('Payment Successful'), findsNothing);

      await tester.pump(paymentUiPreviewDelay);
      await tester.pumpAndSettle();

      expect(find.text('Payment Successful'), findsOneWidget);
      expect(find.text('Welcome to EYYE24!'), findsOneWidget);
      expect(find.text('UI PREVIEW'), findsOneWidget);
      expect(find.textContaining('No payment was processed'), findsOneWidget);
      expect(find.text('Individual Plan'), findsOneWidget);
      expect(find.text('Yearly'), findsOneWidget);
      expect(find.text('₹499'), findsOneWidget);
      expect(
        find.text(
          'Transaction ID will appear after successful Razorpay payment.',
        ),
        findsOneWidget,
      );
      expect(
        container.read(subscriptionFlowProvider).completion,
        CheckoutCompletion.uiPreview,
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
  });

  testWidgets('system Back on Payment Success returns Home, not Payment', (
    tester,
  ) async {
    await _reachPayment(tester);
    await _tap(tester, find.text('Card'));
    await _tap(tester, find.text('Pay Now'));
    await tester.pump(paymentUiPreviewDelay);
    await tester.pumpAndSettle();
    expect(find.text('Payment Successful'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('HOME STUB'), findsOneWidget);
    expect(find.text('Payment Method'), findsNothing);
  });

  group('small screen with keyboard does not overflow', () {
    for (final route in const [
      RoutePaths.securityUninstallProtection,
      RoutePaths.securityPlans,
      RoutePaths.securityPayment,
      RoutePaths.securityPaymentSuccess,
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
}
