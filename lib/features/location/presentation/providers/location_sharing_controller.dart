import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../../auth/presentation/providers/auth_error_mapper.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../domain/location_sharing_settings.dart';
import 'location_providers.dart';
import 'location_tracking_controller.dart';

class LocationSharingState {
  const LocationSharingState({
    this.settings,
    this.isLoading = false,
    this.loadError,
    this.saving = const {},
    this.actionError,
  });

  /// From `GET /locations/sharing`; null until loaded.
  final LocationSharingSettings? settings;
  final bool isLoading;
  final String? loadError;

  /// What is being saved: [globalKey] and/or family ids.
  final Set<String> saving;
  final String? actionError;

  static const globalKey = '__global__';

  LocationSharingState copyWith({
    LocationSharingSettings? settings,
    bool? isLoading,
    String? loadError,
    bool clearLoadError = false,
    Set<String>? saving,
    String? actionError,
    bool clearActionError = false,
  }) => LocationSharingState(
    settings: settings ?? this.settings,
    isLoading: isLoading ?? this.isLoading,
    loadError: clearLoadError ? null : (loadError ?? this.loadError),
    saving: saving ?? this.saving,
    actionError: clearActionError ? null : (actionError ?? this.actionError),
  );
}

/// Who can see the signed-in user's location: the global switch
/// (`PATCH /locations/sharing`) and one switch per family
/// (`PUT /families/{family}/location-sharing`). A switch only changes after
/// the backend accepted the change. Belongs to the signed-in user: rebuilt
/// (and reloaded) when the account changes.
class LocationSharingController extends Notifier<LocationSharingState> {
  @override
  LocationSharingState build() {
    final userId = ref.watch(authSessionProvider.select((s) => s.user?.id));
    if (userId == null) return const LocationSharingState();
    Future.microtask(load);
    return const LocationSharingState(isLoading: true);
  }

  Future<void> load() async {
    state = state.copyWith(isLoading: true, clearLoadError: true);
    try {
      final settings = await ref
          .read(locationRemoteDataSourceProvider)
          .fetchSharing();
      if (!ref.mounted) return;
      state = state.copyWith(settings: settings, isLoading: false);
    } catch (error) {
      if (!ref.mounted) return;
      if (await _expireOn401(error)) return;
      state = state.copyWith(
        isLoading: false,
        loadError: describeAuthError(
          error,
          fallback: 'Could not load your sharing settings.',
        ),
      );
    }
  }

  Future<bool> setGlobalSharing(bool enabled) => _save(
    LocationSharingState.globalKey,
    () => ref
        .read(locationRemoteDataSourceProvider)
        .updateGlobalSharing(enabled: enabled),
    (settings) => settings.copyWith(sharingEnabled: enabled),
  );

  Future<bool> setFamilySharing(String familyId, bool enabled) => _save(
    familyId,
    () => ref
        .read(locationRemoteDataSourceProvider)
        .updateFamilySharing(familyId: familyId, enabled: enabled),
    (settings) =>
        settings.copyWith(families: {...settings.families, familyId: enabled}),
  );

  Future<bool> _save(
    String key,
    Future<void> Function() request,
    LocationSharingSettings Function(LocationSharingSettings) apply,
  ) async {
    if (state.saving.contains(key)) return false;
    state = state.copyWith(
      saving: {...state.saving, key},
      clearActionError: true,
    );
    try {
      await request();
      if (!ref.mounted) return false;
      final current =
          state.settings ?? const LocationSharingSettings(sharingEnabled: null);
      state = state.copyWith(
        settings: apply(current),
        saving: {...state.saving}..remove(key),
      );
      // The tracking status carries `sharing_enabled` too; keep it current
      // so a later Enable/Stop doesn't send an outdated value.
      unawaited(
        ref.read(locationTrackingControllerProvider.notifier).refreshStatus(),
      );
      unawaited(load());
      return true;
    } catch (error) {
      if (!ref.mounted) return false;
      if (await _expireOn401(error)) return false;
      state = state.copyWith(
        saving: {...state.saving}..remove(key),
        actionError: describeAuthError(
          error,
          fallback: 'Could not update sharing. Please try again.',
        ),
      );
      return false;
    }
  }

  Future<bool> _expireOn401(Object error) async {
    if (error is UnauthorizedException && error.statusCode == 401) {
      await ref.read(authSessionProvider.notifier).expireSession();
      return true;
    }
    return false;
  }
}

final locationSharingControllerProvider =
    NotifierProvider<LocationSharingController, LocationSharingState>(
      LocationSharingController.new,
    );
