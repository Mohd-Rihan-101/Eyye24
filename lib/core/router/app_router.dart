import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/home/presentation/screens/home_screen.dart';
import 'route_paths.dart';

/// Central [GoRouter] configuration.
///
/// Only the initial route is defined for now. Once authentication is
/// implemented, add a `redirect` callback here to guard routes based on
/// auth state — do not add auth logic ahead of that feature being built.
final goRouterProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: RoutePaths.home,
    routes: [
      GoRoute(
        path: RoutePaths.home,
        builder: (context, state) => const HomeScreen(),
      ),
    ],
  );
});
