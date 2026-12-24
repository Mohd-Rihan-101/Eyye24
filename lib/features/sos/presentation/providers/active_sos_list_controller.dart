import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/error/exceptions.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../domain/active_sos_alert.dart';
import '../../domain/sos_backend_contract.dart';
import 'sos_api_providers.dart';

class ActiveSosListState {
  const ActiveSosListState({
    this.alerts,
    this.error,
    this.isRefreshing = false,
  });

  /// The server's last answer; null until one arrives.
  final List<ActiveSosAlert>? alerts;

  /// Fixed text for why the latest load failed. With [alerts] set, the
  /// previous answer is still shown.
  final String? error;
  final bool isRefreshing;
}

/// The active SOS alerts of all the user's Safe Circles
/// (`GET /sos/active`).
///
/// Loads nothing by itself: the screen calls [refresh] on open and on its
/// timer; one runs at a time. The state belongs to the signed-in user and
/// is dropped when the account changes.
class ActiveSosListController extends Notifier<ActiveSosListState> {
  static const _unavailable = 'SOS alerts are not available in this build.';
  static const _fallback = 'Could not load active SOS alerts.';

  /// Identifies the current [build]; work started under an older one must
  /// not touch state.
  Object _session = Object();

  @override
  ActiveSosListState build() {
    ref.watch(authSessionProvider.select((s) => s.user?.id));
    ref.watch(sosRemoteDataSourceProvider);
    _session = Object();
    return const ActiveSosListState();
  }

  Future<void> refresh() async {
    if (state.isRefreshing) return;
    final remote = ref.read(sosRemoteDataSourceProvider);
    if (remote == null) {
      state = const ActiveSosListState(error: _unavailable);
      return;
    }
    final session = _session;
    bool stale() => !ref.mounted || !identical(session, _session);
    final previous = state;
    state = ActiveSosListState(
      alerts: previous.alerts,
      error: previous.error,
      isRefreshing: true,
    );
    try {
      final alerts = await remote.listActive();
      if (stale()) return;
      state = ActiveSosListState(alerts: alerts);
    } catch (error) {
      if (stale()) return;
      state = ActiveSosListState(
        alerts: previous.alerts,
        error: _describe(error),
      );
      // A 401 ends the session, as in every other SOS call.
      if (!isSosSessionExpired(error)) return;
      try {
        await ref.read(authSessionProvider.notifier).expireSession();
      } catch (_) {}
    }
  }

  /// The shared SOS texts, except the 404 one, which is about one alert.
  static String _describe(Object error) =>
      error is ServerException && error.statusCode == 404
      ? _fallback
      : describeSosAlertError(error, fallback: _fallback);
}

final activeSosListProvider =
    NotifierProvider.autoDispose<ActiveSosListController, ActiveSosListState>(
      ActiveSosListController.new,
    );

/// The Google Maps link for a position.
Uri sosMapUri(double latitude, double longitude) => Uri.parse(
  'https://www.google.com/maps/search/?api=1&query='
  // Fixed notation: a tiny value must not become "1e-7".
  '${latitude.toStringAsFixed(6)},${longitude.toStringAsFixed(6)}',
);

/// Opens a map link in another app; false when nothing could open it. As
/// for calls, `canLaunchUrl` is not used (it needs manifest entries).
/// Overridden in tests.
final sosMapLauncherProvider = Provider<Future<bool> Function(Uri uri)>(
  (ref) => (uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  },
);
