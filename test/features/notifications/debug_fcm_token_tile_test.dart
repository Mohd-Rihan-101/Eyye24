// Tests for the TEMPORARY debug-only FCM token viewer. Delete together with
// lib/features/notifications/presentation/widgets/debug_fcm_token_tile.dart.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/features/notifications/presentation/providers/notification_providers.dart';
import 'package:eyye24_app/features/notifications/presentation/widgets/debug_fcm_token_tile.dart';

import 'notification_test_doubles.dart';

Widget _wrap(FakePushMessagingClient messaging) => ProviderScope(
  overrides: [pushMessagingClientProvider.overrideWithValue(messaging)],
  child: const MaterialApp(home: Scaffold(body: DebugFcmTokenTile())),
);

void main() {
  testWidgets('shows the token and copies it to the clipboard', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final messaging = FakePushMessagingClient()..token = 'fake-fcm-token';
    await tester.pumpWidget(_wrap(messaging));

    await tester.tap(find.text('Show FCM token (debug)'));
    await tester.pumpAndSettle();
    expect(find.text('fake-fcm-token'), findsOneWidget);

    await tester.tap(find.text('Copy'));
    await tester.pumpAndSettle();
    expect(copied, 'fake-fcm-token');
    expect(find.text('FCM token copied'), findsOneWidget);
  });

  testWidgets('a null token is explained, with nothing to copy', (
    tester,
  ) async {
    final messaging = FakePushMessagingClient()..token = null;
    await tester.pumpWidget(_wrap(messaging));

    await tester.tap(find.text('Show FCM token (debug)'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Firebase returned no token'), findsOneWidget);
    expect(find.text('Copy'), findsNothing);
  });

  testWidgets('an exception is shown, not thrown', (tester) async {
    final messaging = FakePushMessagingClient()
      ..getTokenError = StateError('SERVICE_NOT_AVAILABLE');
    await tester.pumpWidget(_wrap(messaging));

    await tester.tap(find.text('Show FCM token (debug)'));
    await tester.pumpAndSettle();

    expect(find.textContaining('SERVICE_NOT_AVAILABLE'), findsOneWidget);
    expect(find.text('Copy'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
