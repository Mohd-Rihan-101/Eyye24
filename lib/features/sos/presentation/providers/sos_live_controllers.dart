import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../../auth/presentation/providers/auth_error_mapper.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../domain/sos_alert.dart';
import 'sos_api_providers.dart';

// State for the REAL SOS flow (`EYYE24_SOS_API` on). With the flag off
// `sosRemoteDataSourceProvider` is null and every action here is a no-op.

class SosSendState {
  const SosSendState({
    this.isSending = false,
    this.alert,
    this.error,
    this.mayHaveBeenSent = false,
  });

  final bool isSending;

  /// The alert the server confirmed it created.
  final SosAlert? alert;
  final String? error;

  /// True when the request failed in a way that does not prove the alert
  /// was NOT created (timeout, server error, unreadable success response).
  final bool mayHaveBeenSent;
}

/// Raises an SOS with `POST /families/{id}/sos`. One request at a time and
/// never retried automatically: a repeat would alert everyone again.
class SosSendController extends Notifier<SosSendState> {
  Object _session = Object();

  @override
  SosSendState build() {
    ref.watch(authSessionProvider.select((s) => s.user?.id));
    _session = Object();
    return const SosSendState();
  }

  bool _isStale(Object session) =>
      !ref.mounted || !identical(session, _session);

  /// Returns the created alert, or null on failure (see [state]).
  Future<SosAlert?> send({required String familyId, String message = ''}) async {
    final remote = ref.read(sosRemoteDataSourceProvider);
    if (remote == null || state.isSending) return null;
    final session = _session;
    state = const SosSendState(isSending: true);
    try {
      final alert = await remote.trigger(
        familyId: familyId,
        message: message.trim().isEmpty ? null : message.trim(),
      );
      if (_isStale(session)) return null;
      state = SosSendState(alert: alert);
      return alert;
    } catch (e) {
      if (_isStale(session)) return null;
      state = SosSendState(
        error: describeAuthError(e, fallback: 'Could not send the SOS alert.'),
        mayHaveBeenSent: _mayHaveBeenSent(e),
      );
      return null;
    }
  }

  void reset() => state = const SosSendState();

  /// Only failures that prove the server did not accept the request are
  /// "not sent": no connection, auth refused, validation, or another 4xx.
  static bool _mayHaveBeenSent(Object error) {
    if (error is NetworkException ||
        error is UnauthorizedException ||
        error is ValidationException ||
        error is ArgumentError) {
      return false;
    }
    if (error is ServerException) {
      final status = error.statusCode;
      return status == null || status >= 500;
    }
    return true;
  }
}

final sosSendProvider =
    NotifierProvider.autoDispose<SosSendController, SosSendState>(
      SosSendController.new,
    );

/// Which alert a [SosAlertController] is for.
typedef SosAlertKey = ({String familyId, String sosId});

enum SosAlertAction { acknowledge, resolve }

class SosAlertState {
  const SosAlertState({
    this.alert,
    this.isLoading = false,
    this.loadError,
    this.busy,
    this.actionError,
    this.acknowledged = false,
  });

  final SosAlert? alert;
  final bool isLoading;
  final String? loadError;

  /// The action in flight, if any. One at a time.
  final SosAlertAction? busy;
  final String? actionError;

  /// Whether THIS user acknowledged the alert in this session. The details
  /// response does not say who has acknowledged, so it is not known
  /// beyond that.
  final bool acknowledged;

  SosAlertState copyWith({
    SosAlert? alert,
    bool? isLoading,
    String? loadError,
    bool clearLoadError = false,
    SosAlertAction? busy,
    bool clearBusy = false,
    String? actionError,
    bool clearActionError = false,
    bool? acknowledged,
  }) {
    return SosAlertState(
      alert: alert ?? this.alert,
      isLoading: isLoading ?? this.isLoading,
      loadError: clearLoadError ? null : (loadError ?? this.loadError),
      busy: clearBusy ? null : (busy ?? this.busy),
      actionError: clearActionError ? null : (actionError ?? this.actionError),
      acknowledged: acknowledged ?? this.acknowledged,
    );
  }
}

/// One SOS alert: `GET` details, `acknowledge` and `resolve`. Shows only
/// what the server returned; an action changes the screen once confirmed.
class SosAlertController extends Notifier<SosAlertState> {
  SosAlertController(this.key);

  final SosAlertKey key;
  Object _session = Object();

  static const _unavailable = 'SOS alerts are not available in this build.';

  @override
  SosAlertState build() {
    ref.watch(authSessionProvider.select((s) => s.user?.id));
    final remote = ref.watch(sosRemoteDataSourceProvider);
    final session = _session = Object();
    if (remote == null) return const SosAlertState(loadError: _unavailable);
    Future.microtask(() {
      if (!_isStale(session)) load();
    });
    return const SosAlertState(isLoading: true);
  }

  bool _isStale(Object session) =>
      !ref.mounted || !identical(session, _session);

  Future<void> load() async {
    final remote = ref.read(sosRemoteDataSourceProvider);
    if (remote == null) return;
    final session = _session;
    state = state.copyWith(isLoading: true, clearLoadError: true);
    try {
      final alert = await remote.fetchDetails(
        familyId: key.familyId,
        sosId: key.sosId,
      );
      if (_isStale(session)) return;
      state = state.copyWith(alert: alert, isLoading: false);
    } catch (e) {
      if (_isStale(session)) return;
      state = state.copyWith(
        isLoading: false,
        loadError: describeAuthError(e, fallback: 'Could not load this SOS alert.'),
      );
    }
  }

  Future<void> acknowledge() async {
    final remote = ref.read(sosRemoteDataSourceProvider);
    final alert = state.alert;
    if (remote == null || alert == null || state.busy != null) return;
    if (!alert.isActive || state.acknowledged) return;
    final session = _session;
    state = state.copyWith(
      busy: SosAlertAction.acknowledge,
      clearActionError: true,
    );
    try {
      await remote.acknowledge(familyId: key.familyId, sosId: key.sosId);
      if (_isStale(session)) return;
      state = state.copyWith(acknowledged: true, clearBusy: true);
    } catch (e) {
      if (_isStale(session)) return;
      state = state.copyWith(
        clearBusy: true,
        actionError: describeAuthError(
          e,
          fallback: 'Could not acknowledge this SOS alert.',
        ),
      );
      // 409: the alert is no longer active — show its current state.
      if (e is ServerException && e.statusCode == 409) await load();
      return;
    }
    // Acknowledging does not resolve the alert; show what the server now
    // reports for it.
    await _reload(session);
  }

  Future<void> resolve({String? note}) async {
    final remote = ref.read(sosRemoteDataSourceProvider);
    final alert = state.alert;
    if (remote == null || alert == null || state.busy != null) return;
    if (!alert.isActive) return;
    final session = _session;
    state = state.copyWith(busy: SosAlertAction.resolve, clearActionError: true);
    try {
      await remote.resolve(
        familyId: key.familyId,
        sosId: key.sosId,
        resolutionNote: note,
      );
      if (_isStale(session)) return;
      state = state.copyWith(alert: alert.asResolved(), clearBusy: true);
    } catch (e) {
      if (_isStale(session)) return;
      state = state.copyWith(
        clearBusy: true,
        actionError: describeAuthError(
          e,
          fallback: 'Could not resolve this SOS alert.',
        ),
      );
      // 409: already resolved (e.g. by another member) — show its state.
      if (e is ServerException && e.statusCode == 409) await load();
      return;
    }
    // The resolve response has no `resolved_at`; fetch it.
    await _reload(session);
  }

  /// Refreshes the alert after a confirmed action. A failed refresh keeps
  /// what the action confirmed instead of replacing it with an error.
  Future<void> _reload(Object session) async {
    final remote = ref.read(sosRemoteDataSourceProvider);
    if (remote == null || _isStale(session)) return;
    try {
      final alert = await remote.fetchDetails(
        familyId: key.familyId,
        sosId: key.sosId,
      );
      if (_isStale(session)) return;
      state = state.copyWith(alert: alert);
    } catch (_) {
      // Keep the confirmed state; pull to refresh retries.
    }
  }
}

final sosAlertProvider = NotifierProvider.autoDispose
    .family<SosAlertController, SosAlertState, SosAlertKey>(
      SosAlertController.new,
    );
