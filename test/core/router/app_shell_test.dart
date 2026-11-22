import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/demo/demo_mode.dart';
import 'package:eyye24_app/core/router/app_shell.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/family/presentation/screens/safe_circle_screen.dart';
import 'package:eyye24_app/features/home/presentation/screens/home_screen.dart';
import 'package:eyye24_app/features/location/presentation/screens/family_map_screen.dart';
import 'package:eyye24_app/features/profile/presentation/screens/profile_screen.dart';

import '../../features/family/family_test_doubles.dart';
import '../../features/location/location_test_doubles.dart';

/// Mirrors just the shell/tab portion of the real router, so this test can
/// exercise bottom-navigation behavior without going through the Auth flow
/// first.
GoRouter _buildShellOnlyRouter() {
  return GoRouter(
    initialLocation: RoutePaths.home,
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            AppShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RoutePaths.home,
                builder: (context, state) => const HomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RoutePaths.safeCircle,
                builder: (context, state) => const SafeCircleScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RoutePaths.map,
                builder: (context, state) => const FamilyMapScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RoutePaths.profile,
                builder: (context, state) => const ProfileScreen(),
              ),
            ],
          ),
        ],
      ),
    ],
  );
}

void main() {
  testWidgets('Bottom navigation renders all 4 tabs, Home selected first', (
    tester,
  ) async {
    final router = _buildShellOnlyRouter();
    await tester.pumpWidget(
      ProviderScope(
        overrides: familyTestOverrides(FakeFamilyRemoteDataSource()),
        child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
      ),
    );

    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Safe Circle'), findsOneWidget);
    expect(find.text('Map'), findsOneWidget);
    expect(find.text('Profile'), findsOneWidget);

    // Home tab content visible by default.
    expect(find.text('Your family,\nsafer together.'), findsOneWidget);
  });

  testWidgets('Tapping Safe Circle shows its empty state', (tester) async {
    final router = _buildShellOnlyRouter();
    await tester.pumpWidget(
      ProviderScope(
        overrides: familyTestOverrides(FakeFamilyRemoteDataSource()),
        child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
      ),
    );

    await tester.tap(find.text('Safe Circle'));
    await tester.pumpAndSettle();

    expect(find.text('No Safe Circle yet'), findsOneWidget);
    expect(find.text('Create Family Group'), findsOneWidget);
  });

  testWidgets('Tapping Map without demo features shows its placeholder', (
    tester,
  ) async {
    final router = _buildShellOnlyRouter();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...familyTestOverrides(FakeFamilyRemoteDataSource()),
          demoModeProvider.overrideWithValue(false),
          locationApiOff,
        ],
        child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
      ),
    );

    await tester.tap(find.text('Map'));
    await tester.pumpAndSettle();

    expect(find.text('Map'), findsWidgets);
    expect(
      find.textContaining('location tracking is enabled'),
      findsOneWidget,
    );
  });

  testWidgets('Tapping Map in demo mode shows the labelled demo map', (
    tester,
  ) async {
    final router = _buildShellOnlyRouter();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...familyTestOverrides(FakeFamilyRemoteDataSource()),
          locationApiOff,
        ],
        child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
      ),
    );

    await tester.tap(find.text('Map'));
    await tester.pumpAndSettle();

    expect(find.text('DEMO MAP'), findsOneWidget);
    expect(find.textContaining('no real person or device'), findsOneWidget);
  });

  testWidgets('Tapping Profile shows the signed-in user and its entry points', (
    tester,
  ) async {
    final router = _buildShellOnlyRouter();
    await tester.pumpWidget(
      ProviderScope(
        overrides: familyTestOverrides(FakeFamilyRemoteDataSource()),
        child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
      ),
    );

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();

    expect(find.text('Asha Verma'), findsOneWidget);
    expect(find.text('Edit profile'), findsOneWidget);
    expect(find.text('Subscription'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.textContaining('coming next'), findsNothing);
  });
}
