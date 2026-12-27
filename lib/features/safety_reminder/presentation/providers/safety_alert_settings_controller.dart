import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../../auth/presentation/providers/auth_error_mapper.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../data/safety_alert_settings_remote_data_source.dart';
import '../../domain/safety_alert_setting.dart';

/// Always on, in every build: the server decides which switches exist.
/// Overridable in tests.
final safetyAlertSettingsRemoteDataSourceProvider =
    Provider<SafetyAlertSettingsRemoteDataSource>(
      (ref) => SafetyAlertSettingsRemoteDataSourceImpl(
        ref.watch(authApiClientProvider),
      ),
    );

class SafetyAlertSettingsState {
  const SafetyAlertSettingsState(
    this.values, {
    this.isSaving = false,
    this.saveError,
  });

  /// Exactly the switches the server returned; empty = none to show.
  final Map<SafetyAlertSetting, bool> values;
  final bool isSaving;
  final String? saveError;
}

/// The signed-in user's [SafetyAlertSetting]s. Values are only ever what the
/// server confirmed; a failed change keeps the previous one. Loaded each
/// time the settings open, and again when the account changes.
class SafetyAlertSettingsController
    extends AsyncNotifier<SafetyAlertSettingsState> {
  @override
  Future<SafetyAlertSettingsState> build() async {
    final userId = ref.watch(authSessionProvider.select((s) => s.user?.id));
    if (userId == null) return const SafetyAlertSettingsState({});
    final remote = ref.watch(safetyAlertSettingsRemoteDataSourceProvider);
    try {
      return SafetyAlertSettingsState(await remote.fetch());
    } on ServerException catch (error) {
      // An older backend without these settings.
      if (error.statusCode == 404) return const SafetyAlertSettingsState({});
      rethrow;
    }
  }

  /// One change at a time, and only of a switch the server returned.
  Future<void> setEnabled(SafetyAlertSetting setting, bool enabled) async {
    final current = state.value;
    if (current == null || current.isSaving) return;
    if (!current.values.containsKey(setting)) return;
    final userId = ref.read(authSessionProvider).user?.id;
    bool isStale() =>
        !ref.mounted || ref.read(authSessionProvider).user?.id != userId;

    state = AsyncData(SafetyAlertSettingsState(current.values, isSaving: true));
    try {
      final values = await ref
          .read(safetyAlertSettingsRemoteDataSourceProvider)
          .update(setting, enabled);
      if (isStale()) return;
      state = AsyncData(SafetyAlertSettingsState(values));
    } catch (error) {
      if (isStale()) return;
      state = AsyncData(
        SafetyAlertSettingsState(
          current.values,
          saveError: describeAuthError(
            error,
            fallback: 'Could not save your safety alert setting.',
          ),
        ),
      );
    }
  }
}

final safetyAlertSettingsProvider =
    AsyncNotifierProvider.autoDispose<
      SafetyAlertSettingsController,
      SafetyAlertSettingsState
    >(SafetyAlertSettingsController.new, retry: (_, _) => null);
