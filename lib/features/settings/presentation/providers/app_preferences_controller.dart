import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/storage/user_scoped_notifier.dart';

/// Notification categories the user can switch on or off in Settings.
enum NotificationPreference {
  familyInvitations('family_invitations'),
  sosAlerts('sos_alerts'),
  safetyReminders('safety_reminders'),
  general('general');

  const NotificationPreference(this.storageKey);
  final String storageKey;

  /// The `GET/PATCH /notifications/preferences` key this category is synced
  /// with when `EYYE24_NOTIFICATION_PREFERENCES_API` is on, or null when the
  /// documented contract has no matching key (the category then stays on
  /// this device only).
  ///
  /// Mapped only where FCM-apis.txt supports it, pending review:
  ///  * [familyInvitations] -> `family_invitation`: the same string as the
  ///    documented push/event type for family invitations.
  ///  * [safetyReminders] -> `safety_reminder`: the documented safety
  ///    check-in reminders (API 12, "scheduled reminders").
  ///  * [sosAlerts]: no key; the backend must not let users suppress
  ///    emergency events (API 8 rules).
  ///  * [general]: no matching key.
  /// The server keys `join_request` and `subscription_reminder` have no
  /// Settings category and are not shown.
  String? get serverKey => switch (this) {
    familyInvitations => 'family_invitation',
    safetyReminders => 'safety_reminder',
    sosAlerts || general => null,
  };
}

/// The signed-in user's in-app preferences.
///
/// Saved on this device only. When the preferences API is on, the
/// categories with a [NotificationPreference.serverKey] are read from and
/// saved to the server instead (see `NotificationSettingsScreen`); the rest
/// stay here. These never change an Android/iOS system permission.
class AppPreferences {
  const AppPreferences({this.disabledNotifications = const {}});

  /// Categories switched off; everything is on by default.
  final Set<NotificationPreference> disabledNotifications;

  bool isEnabled(NotificationPreference preference) =>
      !disabledNotifications.contains(preference);
}

class AppPreferencesController extends UserScopedNotifier<AppPreferences> {
  @override
  String get storageName => 'preferences';

  @override
  AppPreferences get initial => const AppPreferences();

  @override
  AppPreferences fromJson(Map<String, dynamic> json) {
    final disabled = (json['disabled_notifications'] as List? ?? const [])
        .whereType<String>()
        .toSet();
    return AppPreferences(
      disabledNotifications: {
        for (final preference in NotificationPreference.values)
          if (disabled.contains(preference.storageKey)) preference,
      },
    );
  }

  @override
  Map<String, dynamic> toJson(AppPreferences value) => {
    'disabled_notifications': [
      for (final preference in value.disabledNotifications)
        preference.storageKey,
    ],
  };

  void setNotification(NotificationPreference preference, bool enabled) {
    final disabled = {...state.disabledNotifications};
    enabled ? disabled.remove(preference) : disabled.add(preference);
    commit(AppPreferences(disabledNotifications: disabled));
  }
}

final appPreferencesProvider =
    NotifierProvider<AppPreferencesController, AppPreferences>(
      AppPreferencesController.new,
    );
