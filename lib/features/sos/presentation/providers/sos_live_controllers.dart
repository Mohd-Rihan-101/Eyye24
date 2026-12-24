import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../../family/domain/family_group.dart';
import '../../data/sos_location_reader.dart';
import '../../domain/sos_alert.dart';
import '../../domain/sos_backend_contract.dart';
import '../../domain/sos_targets.dart';
import 'own_active_sos_controller.dart';
import 'sos_api_providers.dart';

// State for the REAL SOS flow (every production build; `EYYE24_SOS_API` in
// development). Without it `sosRemoteDataSourceProvider` is null and every
// action here is a no-op.

enum SosSendStatus { idle, sending, done }

/// The outcome of one request for one circle. [alert] is set only when the
/// server confirmed the alert; [failure] only when it did not.
class SosSendResult {
  const SosSendResult.sent(
    SosAlert this.alert, {
    required this.locationIncluded,
    this.locationMissingReason,
  }) : failure = null;
  const SosSendResult.failed(SosSendFailure this.failure)
    : alert = null,
      locationIncluded = false,
      locationMissingReason = null;

  final SosAlert? alert;
  final SosSendFailure? failure;

  /// Whether coordinates were sent with the confirmed alert.
  final bool locationIncluded;

  /// Why no coordinates were sent (null when they were, or unknown).
  final SosLocationMissingReason? locationMissingReason;

  bool get isSent => alert != null;
}

/// One circle's outcome in a one-tap SOS.
class SosCircleResult {
  const SosCircleResult({
    required this.familyId,
    required this.circleName,
    required this.result,
  });

  final String familyId;
  final String? circleName;
  final SosSendResult result;
}

class SosSendState {
  const SosSendState({
    this.status = SosSendStatus.idle,
    this.results = const [],
  });

  final SosSendStatus status;

  /// One entry per circle the SOS was sent to, in the order sent. A retry
  /// replaces the failed entries it sent again.
  final List<SosCircleResult> results;

  bool get isSending => status == SosSendStatus.sending;
  List<SosCircleResult> get sent => [
    for (final r in results)
      if (r.result.isSent) r,
  ];
  List<SosCircleResult> get failed => [
    for (final r in results)
      if (!r.result.isSent) r,
  ];
}

/// Raises a one-tap SOS: `POST /families/{id}/sos` for every target circle
/// ([sosTargetsFor]), in parallel, with [sosDefaultMessage] and the
/// location if one is ready (never waited for). One send at a time and
/// never retried automatically: a repeat would alert everyone again. Only
/// [retryFailed], from a user tap, sends again — and only to the circles
/// that failed.
class SosSendController extends Notifier<SosSendState> {
  Object _session = Object();
  SosLocationAttempt? _location;
  Object? _screenOwner;

  @override
  SosSendState build() {
    ref.watch(authSessionProvider.select((s) => s.user?.id));
    _session = Object();
    _location = null;
    return const SosSendState();
  }

  bool _isStale(Object session) =>
      !ref.mounted || !identical(session, _session);

  /// One SOS screen at a time: a second screen (a double tap on the Home
  /// card pushing `/sos` twice) gets false and must close without sending.
  bool claimScreen(Object owner) {
    if (_screenOwner != null && !identical(_screenOwner, owner)) return false;
    _screenOwner = owner;
    return true;
  }

  void releaseScreen(Object owner) {
    if (identical(_screenOwner, owner)) _screenOwner = null;
  }

  /// Starts looking for the device location in the background (no prompt).
  void prepareLocation() {
    if (ref.read(sosRemoteDataSourceProvider) == null) return;
    // Called when the SOS screen opens and before a retry. An attempt that
    // is still looking, or already has a usable fix, is kept; one that
    // ended without a fix (e.g. permission was off and has just been
    // allowed) is replaced.
    final current = _location;
    if (current != null && (current.isRunning || current.hasUsableFix)) {
      return;
    }
    current?.take(); // Close the finished attempt.
    _location = ref.read(sosLocationReaderProvider).start();
  }

  /// Sends the SOS to [circles]. Returns the new state, or null when
  /// nothing was sent (another send in flight, the API is off, no circle)
  /// or the session changed meanwhile.
  Future<SosSendState?> sendToCircles(List<FamilyGroup> circles) =>
      _send([for (final c in circles) (id: c.id, name: c.name)]);

  /// Sends again to the circles whose request failed. Only from an
  /// explicit user action (after "may have been sent" the screen confirms
  /// first).
  Future<SosSendState?> retryFailed() => _send([
    for (final r in state.failed) (id: r.familyId, name: r.circleName),
  ]);

  Future<SosSendState?> _send(List<({String id, String? name})> circles) async {
    final remote = ref.read(sosRemoteDataSourceProvider);
    if (remote == null || state.isSending || circles.isEmpty) return null;
    final session = _session;
    final userId = ref.read(authSessionProvider).user?.id;
    // Taken now: a fix that arrives after this point is ignored. The same
    // fix goes to every circle.
    final attempt = _location;
    final location = attempt?.take();
    _location = null;
    final previous = state.results;
    state = SosSendState(status: SosSendStatus.sending, results: previous);

    Future<SosCircleResult> one(({String id, String? name}) circle) async {
      SosSendResult result;
      try {
        final alert = await remote.trigger(
          familyId: circle.id,
          message: sosDefaultMessage,
          latitude: location?.latitude,
          longitude: location?.longitude,
        );
        result = SosSendResult.sent(
          alert,
          locationIncluded: location != null,
          locationMissingReason: location == null
              ? (attempt?.missingReason ?? SosLocationMissingReason.noFix)
              : null,
        );
        // Remember the confirmed alert for the sender at once, so it stays
        // reachable from Home and Notifications even if this screen is
        // left (or the session changed: then it is saved for the account
        // that raised it).
        if (userId != null && ref.mounted) {
          ref
              .read(ownActiveSosProvider.notifier)
              .remember(alert, userId: userId, circleName: circle.name);
        }
      } catch (e) {
        result = SosSendResult.failed(classifySosSendFailure(e));
      }
      return SosCircleResult(
        familyId: circle.id,
        circleName: circle.name,
        result: result,
      );
    }

    final outcomes = await Future.wait(circles.map(one));
    if (_isStale(session)) return null;
    final byId = {for (final o in outcomes) o.familyId: o};
    final merged = [
      for (final r in previous) byId.remove(r.familyId) ?? r,
      ...byId.values,
    ];
    state = SosSendState(status: SosSendStatus.done, results: merged);
    final done = state;
    if (outcomes.any(
      (o) => o.result.failure?.kind == SosFailureKind.sessionExpired,
    )) {
      // Same as every other feature: a rejected token ends the session and
      // the router returns to Login.
      try {
        await ref.read(authSessionProvider.notifier).expireSession();
      } catch (_) {}
    } else if (done.failed.isNotEmpty) {
      // Ready for a retry: look for a location again meanwhile.
      prepareLocation();
    }
    return done;
  }

  void reset() {
    _location?.take();
    _location = null;
    state = const SosSendState();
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
  static const _accessLost =
      'This SOS alert is no longer available to you. You may no longer be a '
      'member of this Safe Circle.';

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
      _reportToOwnSos(alert);
    } catch (e) {
      if (_isStale(session)) return;
      if (isOwnSosGone(e)) {
        ref.read(ownActiveSosProvider.notifier).reportGone(key);
        if (state.alert != null) {
          // Shown until now, e.g. the user was removed from the circle
          // meanwhile: the alert and its location must not stay on screen.
          state = const SosAlertState(loadError: _accessLost);
          return;
        }
      }
      state = state.copyWith(
        isLoading: false,
        loadError: describeSosAlertError(
          e,
          fallback: 'Could not load this SOS alert.',
        ),
      );
      await _expireIfUnauthenticated(e);
    }
  }

  /// A 401 ends the session (the router then opens Login), as in every
  /// other feature. A 403 is a permission answer and changes nothing.
  Future<void> _expireIfUnauthenticated(Object error) async {
    if (!isSosSessionExpired(error)) return;
    try {
      await ref.read(authSessionProvider.notifier).expireSession();
    } catch (_) {}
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
        actionError: describeSosAlertError(
          e,
          fallback: 'Could not acknowledge this SOS alert.',
        ),
      );
      await _expireIfUnauthenticated(e);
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
      // Confirmed by the server: the sender's banner and bell item go.
      ref.read(ownActiveSosProvider.notifier).forget(key);
    } catch (e) {
      if (_isStale(session)) return;
      state = state.copyWith(
        clearBusy: true,
        actionError: describeSosAlertError(
          e,
          fallback: 'Could not resolve this SOS alert.',
        ),
      );
      await _expireIfUnauthenticated(e);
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
      _reportToOwnSos(alert);
    } catch (_) {
      // Keep the confirmed state; pull to refresh retries.
    }
  }

  /// Keeps the sender's remembered alert (if this is one) in step with
  /// what the server just said about it.
  void _reportToOwnSos(SosAlert alert) =>
      ref.read(ownActiveSosProvider.notifier).reportStatus(alert);
}

final sosAlertProvider = NotifierProvider.autoDispose
    .family<SosAlertController, SosAlertState, SosAlertKey>(
      SosAlertController.new,
    );
