import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/features/location/presentation/providers/tracking_mode_controller.dart';
import 'package:eyye24_app/features/location/presentation/screens/tracking_mode_screen.dart';

Widget _app() => ProviderScope(
  child: MaterialApp.router(
    routerConfig: GoRouter(
      initialLocation: RoutePaths.locationTrackingMode,
      routes: [
        GoRoute(
          path: RoutePaths.locationPermission,
          builder: (context, state) =>
              const Scaffold(body: Text('LOCATION PERMISSION STUB')),
        ),
        GoRoute(
          path: RoutePaths.locationTrackingMode,
          builder: (context, state) => const TrackingModeScreen(),
        ),
        GoRoute(
          path: RoutePaths.locationConsent,
          builder: (context, state) =>
              const Scaffold(body: Text('LOCATION CONSENT STUB')),
        ),
      ],
    ),
  ),
);

ElevatedButton _continueButton(WidgetTester tester) =>
    tester.widget<ElevatedButton>(
      find.ancestor(
        of: find.text('Continue'),
        matching: find.byType(ElevatedButton),
      ),
    );

void main() {
  testWidgets('renders title, subtitle and both tracking mode options', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(find.text('Choose Your Tracking Mode'), findsOneWidget);
    expect(
      find.textContaining('share your location with your Safe Circle'),
      findsOneWidget,
    );
    expect(find.text('Always'), findsOneWidget);
    expect(
      find.textContaining('continuous family safety'),
      findsOneWidget,
    );
    expect(find.text('Emergency Only'), findsOneWidget);
    expect(
      find.textContaining('emergency or SOS situation'),
      findsOneWidget,
    );
    expect(find.text('Continue'), findsOneWidget);
  });

  testWidgets('no option is selected initially and Continue is disabled', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(trackingModeProvider), TrackingMode.undetermined);

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    expect(_continueButton(tester).onPressed, isNull);
  });

  testWidgets('selecting Always selects only Always', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Always'));
    await tester.pump();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(TrackingModeScreen)),
    );
    expect(container.read(trackingModeProvider), TrackingMode.always);
    expect(_continueButton(tester).onPressed, isNotNull);
  });

  testWidgets(
    'selecting Emergency Only switches selection away from Always',
    (tester) async {
      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Always'));
      await tester.pump();
      await tester.tap(find.text('Emergency Only'));
      await tester.pump();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(TrackingModeScreen)),
      );
      expect(
        container.read(trackingModeProvider),
        TrackingMode.emergencyOnly,
      );
      expect(_continueButton(tester).onPressed, isNotNull);
    },
  );

  testWidgets('Continue navigates to Location Consent once enabled', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Emergency Only'));
    await tester.pump();
    await tester.ensureVisible(find.text('Continue'));
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(find.text('LOCATION CONSENT STUB'), findsOneWidget);
  });

  testWidgets('Back returns to Location Permission', (tester) async {
    // Start at Permission and push into Tracking Mode, mirroring the real
    // app's navigation, so there is an actual back-stack entry to pop.
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp.router(
          routerConfig: GoRouter(
            initialLocation: RoutePaths.locationPermission,
            routes: [
              GoRoute(
                path: RoutePaths.locationPermission,
                builder: (context, state) => Scaffold(
                  body: Center(
                    child: TextButton(
                      onPressed: () =>
                          context.push(RoutePaths.locationTrackingMode),
                      child: const Text('LOCATION PERMISSION STUB'),
                    ),
                  ),
                ),
              ),
              GoRoute(
                path: RoutePaths.locationTrackingMode,
                builder: (context, state) => const TrackingModeScreen(),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('LOCATION PERMISSION STUB'));
    await tester.pumpAndSettle();
    expect(find.text('Choose Your Tracking Mode'), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    expect(find.text('LOCATION PERMISSION STUB'), findsOneWidget);
  });

  testWidgets('local tracking mode controller updates on select', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(trackingModeProvider), TrackingMode.undetermined);
    container.read(trackingModeProvider.notifier).select(TrackingMode.always);
    expect(container.read(trackingModeProvider), TrackingMode.always);
    container
        .read(trackingModeProvider.notifier)
        .select(TrackingMode.emergencyOnly);
    expect(container.read(trackingModeProvider), TrackingMode.emergencyOnly);
  });

  testWidgets('small screen does not overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 560);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
