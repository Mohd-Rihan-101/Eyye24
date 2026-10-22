import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/app_logger.dart';

/// Work other features need done BEFORE the logout request is sent, while
/// the bearer token is still valid — e.g. detaching this device's push
/// token from the user.
///
/// Features register here instead of `AuthSessionController` calling them
/// directly, so auth never depends on a feature that itself depends on the
/// auth session.
class LogoutHooks {
  final List<Future<void> Function()> _hooks = [];

  void add(Future<void> Function() hook) => _hooks.add(hook);

  /// Runs every hook in registration order. A hook that throws is logged
  /// and skipped: nothing registered here may prevent the user from
  /// logging out.
  Future<void> runAll() async {
    for (final hook in List.of(_hooks)) {
      try {
        await hook();
      } catch (error, stackTrace) {
        AppLogger.error('A pre-logout step failed.', error, stackTrace);
      }
    }
  }
}

final logoutHooksProvider = Provider<LogoutHooks>((ref) => LogoutHooks());
