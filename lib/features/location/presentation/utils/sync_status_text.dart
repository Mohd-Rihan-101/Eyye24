import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../providers/location_sync_state.dart';

/// One plain-language line about the offline queue, or null when there is
/// nothing worth saying (everything acknowledged). Never technical errors;
/// never "sent" before the server acknowledged it.
(IconData, String, Color)? syncLine(LocationSyncState sync) {
  final n = sync.pendingCount;
  final waiting = n == 1 ? '1 location' : '$n locations';
  // A storage problem matters most: new locations are being lost.
  switch (sync.storageIssue) {
    case StorageIssue.full:
      return (
        Icons.sd_card_alert_outlined,
        'Offline storage is full — new locations are not being saved until '
            'the saved ones are sent.',
        AppColors.error,
      );
    case StorageIssue.unavailable:
      return (
        Icons.sd_card_alert_outlined,
        "Locations can't be saved on this phone right now. Check free "
            'storage space.',
        AppColors.error,
      );
    case null:
      break;
  }
  final line = switch (sync.phase) {
    SyncPhase.authRequired => (
      Icons.lock_outline_rounded,
      n > 0
          ? 'Sign in again to send $waiting saved on this phone.'
          : 'Sign in again to continue sending locations.',
      AppColors.warning,
    ),
    SyncPhase.syncing when n > 0 => (
      Icons.cloud_upload_outlined,
      'Sending $waiting saved on this phone…',
      AppColors.textSecondary,
    ),
    SyncPhase.waitingToRetry when n > 0 => (
      Icons.cloud_off_rounded,
      '$waiting saved on this phone — will send automatically when the '
          'connection is back.',
      AppColors.warning,
    ),
    _ when n > 1 => (
      Icons.cloud_queue_rounded,
      '$waiting waiting to be sent.',
      AppColors.textSecondary,
    ),
    _ => null,
  };
  if (line != null) return line;
  if (sync.rejectedCount > 0) {
    return (
      Icons.info_outline_rounded,
      '${sync.rejectedCount} saved '
          '${sync.rejectedCount == 1 ? 'location was' : 'locations were'} '
          'not accepted by the server and will not be sent.',
      AppColors.textSecondary,
    );
  }
  return null;
}
