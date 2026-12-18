import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/network/retry_policy.dart';
import '../../../../core/storage/local_store.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../data/device_list_remote_data_source.dart';
import '../../data/device_registration_store.dart';
import '../../data/device_token_remote_data_source.dart';
import '../../data/installation_id_store.dart';
import '../../data/local_notification_presenter.dart';
import '../../data/notification_history_remote_data_source.dart';
import '../../data/push_messaging_client.dart';

/// Dependency wiring for push notifications. Firebase Core must already be
/// initialized (see `main()`) before [pushMessagingClientProvider] is read.
final pushMessagingClientProvider = Provider<PushMessagingClient>((ref) {
  return FirebasePushMessagingClient();
});

final localNotificationPresenterProvider = Provider<LocalNotificationPresenter>(
  (ref) {
    return FlutterLocalNotificationPresenter();
  },
);

/// This installation's `device_id` for `POST /devices/register`.
final installationIdStoreProvider = Provider<InstallationIdStore>(
  (ref) => InstallationIdStore(ref.watch(localStoreProvider)),
);

/// Device registration over the shared authenticated client (contract in
/// [DeviceTokenRemoteDataSource]). Nullable so tests can switch it off; the
/// controller then reports `DeviceTokenSyncStatus.awaitingBackendContract`.
final deviceTokenRemoteDataSourceProvider =
    Provider<DeviceTokenRemoteDataSource?>(
      (ref) => DeviceTokenRemoteDataSourceImpl(
        ref.watch(authApiClientProvider),
        installationIds: ref.watch(installationIdStoreProvider),
        appVersion: AppConfig.appVersion,
      ),
    );

/// Whether Lost Phone lists the user's devices from `GET /devices`
/// ([AppConfig.deviceListApiEnabled], off by default). Overridable in
/// tests.
final deviceListApiEnabledProvider = Provider<bool>(
  (ref) => AppConfig.deviceListApiEnabled,
);

/// `GET /devices` over the shared authenticated client. Null while
/// [deviceListApiEnabledProvider] is false. Independent of
/// [deviceTokenRemoteDataSourceProvider], which registration uses.
final deviceListRemoteDataSourceProvider =
    Provider<DeviceListRemoteDataSource?>((ref) {
      if (!ref.watch(deviceListApiEnabledProvider)) return null;
      return DeviceListRemoteDataSourceImpl(ref.watch(authApiClientProvider));
    });

/// Which backend device record belongs to this installation, per user.
final deviceRegistrationStoreProvider = Provider<DeviceRegistrationStore>(
  (ref) => DeviceRegistrationStore(ref.watch(localStoreProvider)),
);

/// Retry for the background device register/unregister calls.
final pushRetryPolicyProvider = Provider<RetryPolicy>(
  (ref) => const RetryPolicy(),
);

/// Whether the notification inbox API is used: always in production builds,
/// otherwise with [AppConfig.notificationInboxApiEnabled] (see
/// [resolveNotificationInboxEnabled]). Preferences have their own flag.
/// Overridable in tests.
final notificationInboxApiEnabledProvider = Provider<bool>(
  (ref) => resolveNotificationInboxEnabled(
    isProduction: AppConfig.isProduction,
    inboxFlag: AppConfig.notificationInboxApiEnabled,
  ),
);

/// The time source for throttling inbox refreshes (e.g. on app resume).
/// Overridable in tests.
final notificationClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// The one HTTP implementation of the notification endpoints, on the shared
/// authenticated client (Bearer token from secure storage). Null while
/// [notificationInboxApiEnabledProvider] is false.
final _notificationRemoteDataSourceProvider =
    Provider<NotificationRemoteDataSourceImpl?>((ref) {
      if (!ref.watch(notificationInboxApiEnabledProvider)) return null;
      return NotificationRemoteDataSourceImpl(ref.watch(authApiClientProvider));
    });

/// The inbox (FCM-apis.txt APIs 4-7). Null while the API is switched off:
/// the Notification Center then shows only what this device received while
/// the app was open, and says so.
final notificationHistoryRemoteDataSourceProvider =
    Provider<NotificationHistoryRemoteDataSource?>(
      (ref) => ref.watch(_notificationRemoteDataSourceProvider),
    );

/// Whether Settings syncs notification preferences with the server
/// ([AppConfig.notificationPreferencesApiEnabled], off by default). Separate
/// from the inbox flag so either can be enabled on its own.
final notificationPreferencesApiEnabledProvider = Provider<bool>(
  (ref) => AppConfig.notificationPreferencesApiEnabled,
);

/// Server notification preferences (APIs 8, 13). Null while switched off;
/// Settings then keeps every category on this device only, as before.
final notificationPreferencesRemoteDataSourceProvider =
    Provider<NotificationPreferencesRemoteDataSource?>((ref) {
      if (!ref.watch(notificationPreferencesApiEnabledProvider)) return null;
      return NotificationRemoteDataSourceImpl(ref.watch(authApiClientProvider));
    });

/// Acknowledge an actionable notification (API 9). Null while switched
/// off. No screen uses it yet (SOS is out of scope).
final notificationAcknowledgeRemoteDataSourceProvider =
    Provider<NotificationAcknowledgeRemoteDataSource?>(
      (ref) => ref.watch(_notificationRemoteDataSourceProvider),
    );

/// The time recorded as "last registered" for this device. Overridable in
/// tests.
final pushClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);
