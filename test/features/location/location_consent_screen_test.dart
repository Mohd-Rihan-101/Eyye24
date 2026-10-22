import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/features/location/presentation/providers/location_consent_controller.dart';
import 'package:eyye24_app/features/location/presentation/providers/tracking_mode_controller.dart';
import 'package:eyye24_app/features/location/presentation/screens/location_consent_screen.dart';
import 'package:eyye24_app/features/location/presentation/screens/tracking_mode_screen.dart';

const _consentText =
    'I understand and agree to share my location with my Safe Circle '
    'according to my selected tracking mode.';

Widget _app() => ProviderScope(
  child: MaterialApp.router(
    routerConfig: GoRouter(
      initialLocation: RoutePaths.locationConsent,
      routes: [
        GoRoute(
          path: RoutePaths.locationTrackingMode,
          builder: (context, state) =>
              const Scaffold(body: Text('TRACKING MODE STUB')),
        ),
        GoRoute(
          path: RoutePaths.locationConsent,
          builder: (context, state) => const LocationConsentScreen(),
        ),
        GoRoute(
          path: RoutePaths.home,
          builder: (context, state) => const Scaffold(body: Text('HOME STUB')),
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
  testWidgets('renders title, subtitle and all information cards', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(find.text('Location Sharing'), findsOneWidget);
    expect(
      find.textContaining('Stay connected with your Safe Circle'),
      findsOneWidget,
    );
    expect(find.text('Live Location'), findsOneWidget);
    expect(
      find.textContaining('according to your selected tracking mode'),
      findsWidgets,
    );
    expect(find.text('Last Seen'), findsOneWidget);
    expect(
      find.textContaining('when your location was last updated'),
      findsOneWidget,
    );
    expect(find.text('Device Status'), findsOneWidget);
    expect(
      find.textContaining('understand your safety status'),
      findsOneWidget,
    );
  });

  testWidgets('consent is not selected initially and Continue is disabled', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(
      container.read(locationConsentProvider),
      LocationConsentState.notConsented,
    );

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    expect(_continueButton(tester).onPressed, isNull);
  });

  testWidgets('selecting consent enables Continue and records local state', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text(_consentText));
    await tester.tap(find.text(_consentText));
    await tester.pump();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(LocationConsentScreen)),
    );
    expect(
      container.read(locationConsentProvider),
      LocationConsentState.consented,
    );
    expect(_continueButton(tester).onPressed, isNotNull);
  });

  testWidgets('Continue navigates to the existing Home route', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text(_consentText));
    await tester.tap(find.text(_consentText));
    await tester.pump();
    await tester.ensureVisible(find.text('Continue'));
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(find.text('HOME STUB'), findsOneWidget);
  });

  testWidgets(
    'Back returns to Tracking Mode and its earlier selection is kept',
    (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container
          .read(trackingModeProvider.notifier)
          .select(TrackingMode.always);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            routerConfig: GoRouter(
              initialLocation: RoutePaths.locationTrackingMode,
              routes: [
                GoRoute(
                  path: RoutePaths.locationTrackingMode,
                  builder: (context, state) => const TrackingModeScreen(),
                ),
                GoRoute(
                  path: RoutePaths.locationConsent,
                  builder: (context, state) => const LocationConsentScreen(),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Continue'));
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      expect(find.text('Location Sharing'), findsOneWidget);
      expect(find.text('Tracking mode: Always'), findsOneWidget);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();

      expect(find.text('Choose Your Tracking Mode'), findsOneWidget);
      expect(container.read(trackingModeProvider), TrackingMode.always);
    },
  );

  testWidgets('small screen does not overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 560);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
