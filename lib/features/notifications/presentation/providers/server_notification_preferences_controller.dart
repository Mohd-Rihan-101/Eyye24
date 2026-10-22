import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../auth/presentation/providers/auth_error_mapper.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import 'notification_providers.dart';

class ServerNotificationPreferencesState {
  const ServerNotificationPreferencesState({
    this.values,
    this.isLoading = false,
    this.isSaving = false,
    this.error,
  });

  /// Exactly what the server last returned (key -> enabled). Null when not
  /// loaded, or when the preferences API is switched off.
  final Map<String, bool>? values;
  final bool isLoading;
  final bool isSaving;
  final String? error;

  ServerNotificationPreferencesState copyWith({
    Map<String, bool>? values,
    bool? isLoading,
    bool? isSaving,
    String? error,
    bool clearError = false,
  }) {
    return ServerNotificationPreferencesState(
      values: values ?? this.values,
      isLoading: isLoading ?? this.isLoading,
      isSaving: isSaving ?? this.isSaving,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

/// The signed-in user's server-side notification preferences
/// (`GET/PATCH /notifications/preferences`).
///
/// Values are only ever what the server returned: a change is shown once
/// the server confirms it, and a failed change leaves the previous values.
/// Dropped whenever the user changes.
///
/// Used by Settings → Notifications only when built with
/// `EYYE24_NOTIFICATION_PREFERENCES_API=true` (off by default; otherwise
/// the remote data source is null and this stays empty). The keys are
/// exposed as the server sends them; Settings maps its categories onto
/// them through `NotificationPreference.serverKey`.
class ServerNotificationPreferencesController
    extends Notifier<ServerNotificationPreferencesState> {
  Object _session = Object();

  @override
  ServerNotificationPreferencesState build() {
    final userId = ref.watch(authSessionProvider.select((s) => s.user?.id));
    final remote = ref.watch(notificationPreferencesRemoteDataSourceProvider);
    final session = _session = Object();
    if (userId == null || remote == null) {
      return const ServerNotificationPreferencesState();
    }
    Future.microtask(() {
      if (!_isStale(session)) load();
    });
    return const ServerNotificationPreferencesState(isLoading: true);
  }

  bool _isStale(Object session) =>
      !ref.mounted || !identical(session, _session);

  Future<void> load() async {
    final remote = ref.read(notificationPreferencesRemoteDataSourceProvider);
    if (remote == null) return;
    final session = _session;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final preferences = await remote.fetchPreferences();
      if (_isStale(session)) return;
      state = ServerNotificationPreferencesState(values: preferences.values);
    } catch (e) {
      if (_isStale(session)) return;
      state = state.copyWith(
        isLoading: false,
        error: describeAuthError(
          e,
          fallback: 'Could not load your notification preferences.',
        ),
      );
    }
  }

  /// Sends one change; one save at a time. Only a key the server already
  /// returned can be changed.
  Future<void> setEnabled(String key, bool enabled) async {
    final remote = ref.read(notificationPreferencesRemoteDataSourceProvider);
    final values = state.values;
    if (remote == null || values == null || state.isSaving) return;
    if (!values.containsKey(key) || values[key] == enabled) return;
    final session = _session;
    state = state.copyWith(isSaving: true, clearError: true);
    try {
      final updated = await remote.updatePreferences({key: enabled});
      if (_isStale(session)) return;
      state = ServerNotificationPreferencesState(values: updated.values);
    } catch (e) {
      if (_isStale(session)) return;
      state = state.copyWith(
        isSaving: false,
        error: describeAuthError(
          e,
          fallback: 'Could not save your notification preference.',
        ),
      );
    }
  }
}

final serverNotificationPreferencesProvider =
    NotifierProvider<
      ServerNotificationPreferencesController,
      ServerNotificationPreferencesState
    >(ServerNotificationPreferencesController.new);
