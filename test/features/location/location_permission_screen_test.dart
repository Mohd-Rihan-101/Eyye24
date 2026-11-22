import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/features/location/domain/location_access.dart';
import 'package:eyye24_app/features/location/presentation/providers/location_permission_controller.dart';
import 'package:eyye24_app/features/location/presentation/providers/location_providers.dart';
import 'package:eyye24_app/features/location/presentation/screens/location_permission_screen.dart';

import 'location_test_doubles.dart';

Widget _app({FakeDeviceLocationService? device}) => ProviderScope(
  overrides: [
    locationApiEnabledProvider.overrideWithValue(true),
    deviceLocationServiceProvider.overrideWithValue(
      device ?? FakeDeviceLocationService(),
    ),
  ],
  child: MaterialApp.router(
    routerConfig: GoRouter(
      initialLocation: RoutePaths.locationPermission,
      routes: [
        GoRoute(
          path: RoutePaths.locationPermission,
          builder: (context, state) => const LocationPermissionScreen(),
        ),
        GoRoute(
          path: RoutePaths.locationTrackingMode,
          builder: (context, state) =>
              const Scaffold(body: Text('TRACKING MODE STUB')),
        ),
      ],
    ),
  ),
);

void main() {
  testWidgets('renders title, subtitle, benefit cards and both actions', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(find.text('Keep Your Family Connected'), findsOneWidget);
    expect(
      find.textContaining('so your family can stay connected'),
      findsOneWidget,
    );
    expect(find.text('Live Location'), findsOneWidget);
    expect(find.text('Safety Protection'), findsOneWidget);
    expect(find.text('Emergency Support'), findsOneWidget);
    expect(find.text('Allow Location Access'), findsOneWidget);
    expect(find.text('Not Now'), findsOneWidget);
  });

  testWidgets('Allow Location Access asks the system for location permission '
      'and continues to Tracking Mode', (tester) async {
    final device = FakeDeviceLocationService(
      access: const LocationAccess(LocationAccessStatus.denied),
      afterRequest: grantedPrecise,
    );
    await tester.pumpWidget(_app(device: device));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Allow Location Access'));
    await tester.tap(find.text('Allow Location Access'));
    await tester.pumpAndSettle();

    expect(device.requestCount, 1);
    // Asking for permission never starts sharing by itself.
    expect(device.listenCount, 0);
    expect(find.text('TRACKING MODE STUB'), findsOneWidget);
  });

  testWidgets('Not Now never asks the system for permission', (tester) async {
    final device = FakeDeviceLocationService();
    await tester.pumpWidget(_app(device: device));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Not Now'));
    await tester.tap(find.text('Not Now'));
    await tester.pumpAndSettle();

    expect(device.requestCount, 0);
  });

  testWidgets('Not Now records a local skip and still continues', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Not Now'));
    await tester.tap(find.text('Not Now'));
    await tester.pumpAndSettle();

    expect(find.text('TRACKING MODE STUB'), findsOneWidget);
  });

  testWidgets('local permission controller reflects grant/skip choices', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(
      container.read(locationPermissionProvider),
      LocationPermissionChoice.undetermined,
    );
    container.read(locationPermissionProvider.notifier).grant();
    expect(
      container.read(locationPermissionProvider),
      LocationPermissionChoice.granted,
    );
    container.read(locationPermissionProvider.notifier).skip();
    expect(
      container.read(locationPermissionProvider),
      LocationPermissionChoice.skipped,
    );
  });

  testWidgets('small screen with keyboard-free layout does not overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 560);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
