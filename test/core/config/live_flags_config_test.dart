import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/config/app_config.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/notification_providers.dart';
import 'package:eyye24_app/features/sos/presentation/providers/sos_api_providers.dart';

/// `EYYE24_SOS_API` and `EYYE24_NOTIFICATION_INBOX_API` are compile-time
/// constants, so a test can't switch them; it can only check what THIS test
/// binary was compiled with. Run it both ways:
///
///   flutter test test/core/config/live_flags_config_test.dart
///   flutter test test/core/config/live_flags_config_test.dart \
///     --dart-define-from-file=dart_defines/live_sos.json
void main() {
  Map<String, Object?> liveDefines() =>
      (jsonDecode(File('dart_defines/live_sos.json').readAsStringSync())
              as Map)
          .cast<String, Object?>();

  test('live_sos.json turns on exactly the flag names AppConfig reads', () {
    expect(liveDefines(), {
      'EYYE24_SOS_API': 'true',
      'EYYE24_NOTIFICATION_INBOX_API': 'true',
    });
  });

  test('AppConfig matches the defines this binary was compiled with: live '
      'with live_sos.json, the demo default without it', () {
    const sosDefined = bool.hasEnvironment('EYYE24_SOS_API');
    const inboxDefined = bool.hasEnvironment('EYYE24_NOTIFICATION_INBOX_API');

    expect(AppConfig.sosApiEnabled, sosDefined);
    expect(AppConfig.notificationInboxApiEnabled, inboxDefined);

    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(sosApiEnabledProvider), AppConfig.sosApiEnabled);
    expect(
      container.read(notificationInboxApiEnabledProvider),
      AppConfig.notificationInboxApiEnabled,
    );
  });

  test('the SOS and inbox flags are independent', () {
    for (final sos in [true, false]) {
      final container = ProviderContainer(
        overrides: [sosApiEnabledProvider.overrideWithValue(sos)],
      );
      addTearDown(container.dispose);
      expect(container.read(sosApiEnabledProvider), sos);
      expect(
        container.read(notificationInboxApiEnabledProvider),
        AppConfig.notificationInboxApiEnabled,
        reason: 'the SOS flag must not change the inbox flag',
      );
    }
    for (final inbox in [true, false]) {
      final container = ProviderContainer(
        overrides: [notificationInboxApiEnabledProvider.overrideWithValue(inbox)],
      );
      addTearDown(container.dispose);
      expect(container.read(sosApiEnabledProvider), AppConfig.sosApiEnabled);
    }
  });

  test('with the SOS flag on, the live SOS data source exists (no silent '
      'demo fallback); off, it does not', () {
    for (final sos in [true, false]) {
      final container = ProviderContainer(
        overrides: [sosApiEnabledProvider.overrideWithValue(sos)],
      );
      addTearDown(container.dispose);
      expect(
        container.read(sosRemoteDataSourceProvider) != null,
        sos,
        reason: 'flag=$sos',
      );
    }
  });
}
