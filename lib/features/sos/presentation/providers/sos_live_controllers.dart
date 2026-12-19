import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../data/sos_location_reader.dart';
import '../../domain/sos_alert.dart';
import '../../domain/sos_backend_contract.dart';
import '../../../family/presentation/providers/family_controller.dart';
import 'own_active_sos_controller.dart';
import 'sos_acknowledgement_events.dart';
import 'sos_api_providers.dart';

// State for the REAL SOS flow (every production build; `EYYE24_SOS_API` in
// development). Without it `sosRemoteDataSourceProvider` is null and every
// action here is a no-op.

enum SosSendStatus { idle, sending, sent, failed }

/// The outcome of one send. [alert] is set only when the server confirmed
/// the alert; [failure] only when it did not.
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
}

class SosSendState {
  const SosSendState({this.status = SosSendStatus.idle, this.result});

  final SosSendStatus status;
  final SosSendResult? result;

  bool get isSending => status == SosSendStatus.sending;
  SosAlert? get alert => result?.alert;
  SosSendFailure? get failure => result?.failure;
}

/// Raises an SOS with `POST /families/{id}/sos`. One request at a time and
/// never retried automatically: a repeat would alert everyone again. Only
/// an explicit [retry] sends again.
class SosSendController extends Notifier<SosSendState> {
  Object _session = Object();
  SosLocationAttempt? _location;
  ({String familyId, String message})? _last;

  @override
  SosSendState build() {
    ref.watch(authSessionProvider.select((s) => s.user?.id));
    _session = Object();
    _location = null;
    _last = null;
    return const SosSendState();
  }

  bool _isStale(Object session) =>
      !ref.mounted || !identical(session, _session);

  /// Starts looking for the device location in the background (no prompt).
  void prepareLocation() {
    if (ref.read(sosRemoteDataSourceProvider) == null) return;
    // Called when the SOS screen opens (warm-up) and when the countdown
    // starts. An attempt that is still looking, or already has a usable
    // fix, is kept; one that ended without a fix (e.g. permission was off
    // and has just been allowed) is replaced.
    final current = _location;
    if (current != null && (current.isRunning || current.hasUsableFix)) {
      return;
    }
    current?.take(); // Close the finished attempt.
    _location = ref.read(sosLocationReaderProvider).start();
  }

  /// Sends the alert, with the location if one is ready (never waits for
  /// it). Returns the outcome, or null when nothing was sent (another send
  /// in flight, the API is off, or the session changed).
  Future<SosSendResult?> send({
    required String familyId,
    String message = '',
  }) async {
    final remote = ref.read(sosRemoteDataSourceProvider);
    if (remote == null || state.isSending) return null;
    final session = _session;
    final userId = ref.read(authSessionProvider).user?.id;
    _last = (familyId: familyId, message: message);
    // Taken now: a fix that arrives after this point is ignored.
    final attempt = _location;
    final location = attempt?.take();
    _location = null;
    state = const SosSendState(status: SosSendStatus.sending);
    SosSendResult result;
    try {
      final text = message.trim();
      final alert = await remote.trigger(
        familyId: familyId,
        message: text.isEmpty ? null : text,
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
    } catch (e) {
      result = SosSendResult.failed(classifySosSendFailure(e));
      if (_isStale(session)) return null;
      state = SosSendState(status: SosSendStatus.failed, result: result);
      if (isSosSessionExpired(e)) {
        // Same as every other feature: a rejected token ends the session
        // and the router returns to Login.
        try {
          await ref.read(authSessionProvider.notifier).expireSession();
        } catch (_) {}
      } else {
        // Ready for a retry: look for a location again meanwhile.
        prepareLocation();
      }
      return result;
    }
    // Remember the confirmed alert for the sender BEFORE anything else, so
    // it stays reachable from Home and Notifications even if this screen
    // is left (or the session changed meanwhile: then it is saved for the
    // account that raised it).
    if (userId != null && ref.mounted) {
      ref
          .read(ownActiveSosProvider.notifier)
          .remember(
            result.alert!,
            userId: userId,
            circleName: ref.read(familyProvider).groupById(familyId)?.name,
          );
    }
    if (_isStale(session)) return null;
    state = SosSendState(status: SosSendStatus.sent, result: result);
    return result;
  }

  /// Sends the last alert again, immediately. Only from an explicit user
  /// action (after "may have been sent" the screen confirms first).
  Future<SosSendResult?> retry() async {
    final last = _last;
    if (last == null) return null;
    return send(familyId: last.familyId, message: last.message);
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
    this.isRefreshing = false,
    this.responsesError = false,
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

  /// A background refresh of the loaded alert is in flight.
  final bool isRefreshing;

  /// The last refresh failed: what is shown may be out of date, so the
  /// responses are reported as "could not check" (with Retry), never
  /// guessed.
  final bool responsesError;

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
    bool? isRefreshing,
    bool? responsesError,
  }) {
    return SosAlertState(
      alert: alert ?? this.alert,
      isLoading: isLoading ?? this.isLoading,
      loadError: clearLoadError ? null : (loadError ?? this.loadError),
      busy: clearBusy ? null : (busy ?? this.busy),
      actionError: clearActionError ? null : (actionError ?? this.actionError),
      acknowledged: acknowledged ?? this.acknowledged,
      isRefreshing: isRefreshing ?? this.isRefreshing,
      responsesError: responsesError ?? this.responsesError,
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

  /// How often the sender's open, active alert is reloaded (to show new
  /// acknowledgements and a resolve made elsewhere).
  static const Duration pollInterval = Duration(seconds: 15);

  /// After failed reloads the gap doubles, up to this.
  static const Duration maxPollInterval = Duration(minutes: 2);

  Timer? _poll;
  int _failures = 0;
  bool _appActive = true;

  @override
  SosAlertState build() {
    ref.watch(authSessionProvider.select((s) => s.user?.id));
    final remote = ref.watch(sosRemoteDataSourceProvider);
    final session = _session = Object();
    _stopPolling();
    _failures = 0;
    ref.onDispose(_stopPolling);
    // An acknowledgement push / inbox record for this alert: reload now.
    ref.listen(sosAcknowledgementEventsProvider, (_, event) {
      if (event != null && event.key == key) unawaited(refresh());
    });
    if (remote == null) return const SosAlertState(loadError: _unavailable);
    Future.microtask(() {
      if (!_isStale(session)) load();
    });
    return const SosAlertState(isLoading: true);
  }

  bool _isStale(Object session) =>
      !ref.mounted || !identical(session, _session);

  /// Reloads the alert without replacing the screen: the polling tick, the
  /// "could not check responses" Retry, app resume and an acknowledgement
  /// signal. A failure keeps the alert and sets
  /// [SosAlertState.responsesError]; it never clears what the server said.
  Future<void> refresh() async {
    final remote = ref.read(sosRemoteDataSourceProvider);
    if (remote == null || state.alert == null) return;
    if (state.isRefreshing) return;
    if (state.isLoading || state.busy != null) {
      // An action or a load is in flight: it reports the new state; try
      // again later.
      _schedulePoll();
      return;
    }
    final session = _session;
    _stopPolling();
    state = state.copyWith(isRefreshing: true);
    try {
      final alert = await remote.fetchDetails(
        familyId: key.familyId,
        sosId: key.sosId,
      );
      if (_isStale(session)) return;
      _failures = 0;
      state = state.copyWith(
        alert: alert,
        isRefreshing: false,
        responsesError: false,
      );
      _reportToOwnSos(alert);
    } catch (e) {
      if (_isStale(session)) return;
      _failures++;
      if (isOwnSosGone(e)) {
        ref.read(ownActiveSosProvider.notifier).reportGone(key);
      }
      state = state.copyWith(isRefreshing: false, responsesError: true);
      await _expireIfUnauthenticated(e);
      if (_isStale(session)) return;
    }
    _schedulePoll();
  }

  /// The app went to the background (false) or came back (true). Polling
  /// pauses meanwhile; coming back reloads at once.
  void setAppActive(bool active) {
    if (_appActive == active) return;
    _appActive = active;
    if (!active) {
      _stopPolling();
    } else {
      unawaited(refresh());
    }
  }

  /// Stops polling (the screen closed).
  void stopPolling() {
    _appActive = false;
    _stopPolling();
  }

  void _stopPolling() {
    _poll?.cancel();
    _poll = null;
  }

  /// Polls only the sender's own alert while it is active, the app is in
  /// the foreground and the screen is open.
  void _schedulePoll() {
    _stopPolling();
    final alert = state.alert;
    final userId = ref.read(authSessionProvider).user?.id;
    if (!ref.mounted || !_appActive || alert == null || !alert.isActive) {
      return;
    }
    if (userId == null || '$userId' != alert.triggeredBy) return;
    var delay = pollInterval * (1 << (_failures < 4 ? _failures : 4));
    if (delay > maxPollInterval) delay = maxPollInterval;
    _poll = Timer(delay, () {
      _poll = null;
      unawaited(refresh());
    });
  }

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
      _failures = 0;
      state = state.copyWith(
        alert: alert,
        isLoading: false,
        responsesError: false,
      );
      _reportToOwnSos(alert);
      _schedulePoll();
    } catch (e) {
      if (_isStale(session)) return;
      if (isOwnSosGone(e)) {
        ref.read(ownActiveSosProvider.notifier).reportGone(key);
      }
      state = state.copyWith(
        isLoading: false,
        // A failed pull to refresh: the alert stays, its responses may be
        // out of date.
        responsesError: state.alert != null,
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
      _stopPolling();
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
    if (!_isStale(session)) _schedulePoll();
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
