// TEMPORARY — DEBUG BUILDS ONLY. Shows this device's FCM token so it can be
// pasted into Postman to test `POST /devices/register` by hand.
//
// Only shown when `kDebugMode` is true (a compile-time constant, so release
// and profile builds don't contain it). The token is shown on screen and
// optionally copied to the clipboard — it is NEVER logged, printed or sent
// anywhere by this code.
//
// To remove: delete this file and the `if (kDebugMode) const
// DebugFcmTokenTile()` line (plus its two imports) in
// lib/features/settings/presentation/screens/notification_settings_screen.dart.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/widgets/settings_tile.dart';
import '../providers/notification_providers.dart';

class DebugFcmTokenTile extends ConsumerWidget {
  const DebugFcmTokenTile({super.key});

  Future<void> _show(BuildContext context, WidgetRef ref) async {
    String? token;
    String? problem;
    try {
      // FirebaseMessaging.instance.getToken(), through the app's existing
      // PushMessagingClient wrapper.
      token = await ref.read(pushMessagingClientProvider).getToken();
      if (token == null || token.isEmpty) {
        problem =
            'Firebase returned no token. Check that the device has Google '
            'Play services and an internet connection, then try again.';
      }
    } catch (error) {
      problem = 'Could not get the FCM token: ${error.runtimeType}: $error';
    }
    if (!context.mounted) return;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('FCM token (debug only)'),
        content: SingleChildScrollView(
          child: problem != null
              ? Text(problem)
              : SelectableText(
                  token!,
                  key: const ValueKey('debug-fcm-token-text'),
                ),
        ),
        actions: [
          if (problem == null)
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: token!));
                if (!dialogContext.mounted) return;
                ScaffoldMessenger.of(dialogContext).showSnackBar(
                  const SnackBar(content: Text('FCM token copied')),
                );
              },
              child: const Text('Copy'),
            ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SettingsTile(
      icon: Icons.bug_report_outlined,
      title: 'Show FCM token (debug)',
      subtitle: 'Temporary developer tool — not in release builds',
      onTap: () => _show(context, ref),
    );
  }
}
