import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/location_tracking_controller.dart';
import '../providers/location_tracking_state.dart';

/// Turns live sharing on, with consent first: explains what is shared and
/// why BEFORE the system permission prompt, then guides the user through a
/// denied permission or switched-off location services.
Future<void> startLocationSharing(BuildContext context, WidgetRef ref) async {
  final agreed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Share your live location?'),
      content: const Text(
        'EYYE24 will use this phone\'s location so the Safe Circle members '
        'you choose can see where you are and when it was last updated. '
        'Sharing continues while the screen is locked or the app is in the '
        'background, and a notification stays visible the whole time.\n\n'
        'You can stop sharing at any time in EYYE24 (tap the notification '
        'to open it).',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Not now'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Continue'),
        ),
      ],
    ),
  );
  if (agreed != true || !context.mounted) return;

  final controller = ref.read(locationTrackingControllerProvider.notifier);
  final result = await controller.enable();
  if (!context.mounted) return;

  switch (result) {
    case TrackingActionResult.success:
      _snack(context, 'Live location sharing is on.');
    case TrackingActionResult.permissionDenied:
      _snack(
        context,
        'Location permission was not granted, so nothing is shared.',
      );
    case TrackingActionResult.permissionDeniedForever:
      await _offerSettings(
        context,
        title: 'Location permission is off',
        message:
            'EYYE24 is not allowed to use your location. To share it, open '
            'the app settings and allow Location ("While using the app"). '
            'Choose "Precise" for an exact position.',
        action: 'Open app settings',
        open: controller.openAppSettings,
      );
    case TrackingActionResult.serviceDisabled:
      await _offerSettings(
        context,
        title: 'Location is turned off',
        message:
            'This phone\'s location services are off. Turn them on to share '
            'your location.',
        action: 'Turn on location',
        open: controller.openLocationSettings,
      );
    case TrackingActionResult.deviceNotRegistered:
    case TrackingActionResult.failed:
    case TrackingActionResult.ignored:
      // The screen shows `actionError`.
      break;
  }
}

/// Stops sharing at once (the device stream stops even if the server call
/// fails; the screen then shows the error).
Future<void> stopLocationSharing(BuildContext context, WidgetRef ref) async {
  final result = await ref
      .read(locationTrackingControllerProvider.notifier)
      .disable();
  if (!context.mounted) return;
  if (result == TrackingActionResult.success) {
    _snack(context, 'Location sharing stopped.');
  }
}

Future<void> _offerSettings(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
  required Future<bool> Function() open,
}) async {
  final go = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(action),
        ),
      ],
    ),
  );
  if (go == true) await open();
}

void _snack(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}
