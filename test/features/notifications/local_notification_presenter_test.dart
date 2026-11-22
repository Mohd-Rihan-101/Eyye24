import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/features/notifications/data/local_notification_presenter.dart';
import 'package:eyye24_app/features/notifications/domain/push_message.dart';

/// Drives the real [FlutterLocalNotificationPresenter] against the plugin's
/// Android method channel, so the assertions are on exactly what would reach
/// Android: channel ids, sound and vibration.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const pluginChannel = MethodChannel(
    'dexterous.com/flutter/local_notifications',
  );
  late List<MethodCall> calls;

  setUp(() {
    calls = [];
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pluginChannel, (call) async {
          calls.add(call);
          return call.method == 'initialize' ? true : null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pluginChannel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  Map<String, Map<Object?, Object?>> createdChannels() => {
    for (final call in calls)
      if (call.method == 'createNotificationChannel')
        (call.arguments as Map)['id'] as String:
            call.arguments as Map<Object?, Object?>,
  };

  Map<Object?, Object?> shownAndroidDetails() =>
      (calls.singleWhere((c) => c.method == 'show').arguments
              as Map)['platformSpecifics']
          as Map<Object?, Object?>;

  const morseSos = [
    0, 150, 100, 150, 100, 150, //
    300, 400, 100, 400, 100, 400, //
    300, 150, 100, 150, 100, 150,
  ];

  group('initialize', () {
    test('creates the General channel and the versioned SOS channel, never '
        'the legacy SOS channel', () async {
      await FlutterLocalNotificationPresenter().initialize(onTap: (_) {});

      expect(createdChannels().keys, {
        'eyye24_general',
        'eyye24_sos_alerts_v2',
      });
      expect(createdChannels().containsKey(legacySosAlertsChannelId), isFalse);
      expect(
        calls.where((c) => c.method == 'deleteNotificationChannel'),
        isEmpty,
        reason: 'existing channels and their user settings are left alone',
      );
    });

    test('the SOS channel has the SOS sound, the Morse SOS vibration and max '
        'importance, through the normal notification stream', () async {
      await FlutterLocalNotificationPresenter().initialize(onTap: (_) {});

      final sos = createdChannels()['eyye24_sos_alerts_v2']!;
      expect(sos['sound'], 'eyye24_sos_alert');
      expect(sos['soundSource'], 0, reason: 'a raw resource, not a URI');
      expect(sos['playSound'], isTrue);
      expect(sos['enableVibration'], isTrue);
      expect(sos['vibrationPattern'], morseSos);
      expect(sos['importance'], Importance.max.value);
      expect(sos['bypassDnd'], isFalse);
      expect(
        sos['audioAttributesUsage'],
        AudioAttributesUsage.notification.value,
      );
      expect(
        sos['channelAction'],
        AndroidNotificationChannelAction.createIfNotExists.index,
      );
    });

    test('the General channel keeps the default sound and vibration', () async {
      await FlutterLocalNotificationPresenter().initialize(onTap: (_) {});

      final general = createdChannels()['eyye24_general']!;
      expect(general.containsKey('sound'), isFalse);
      expect(general['vibrationPattern'], isNull);
      expect(general['playSound'], isTrue);
      expect(general['enableVibration'], isTrue);
      expect(general['importance'], Importance.high.value);
    });
  });

  test('the SOS sound resource exists as a WAV and is kept from release '
      'resource shrinking', () {
    final wav = File('android/app/src/main/res/raw/eyye24_sos_alert.wav');
    expect(wav.existsSync(), isTrue);
    final header = wav.readAsBytesSync().sublist(0, 12);
    expect(String.fromCharCodes(header.sublist(0, 4)), 'RIFF');
    expect(String.fromCharCodes(header.sublist(8, 12)), 'WAVE');

    expect(
      File('android/app/src/main/res/raw/keep.xml').readAsStringSync(),
      contains('@raw/eyye24_sos_alert'),
    );
  });

  group('show', () {
    test('an SOS notification goes to the SOS channel with its sound and '
        'vibration', () async {
      await FlutterLocalNotificationPresenter().show(
        id: 1,
        channel: AppNotificationChannel.sosAlerts,
        title: 'Emergency SOS',
        body: 'A family member needs assistance.',
        payload: '{"type":"sos"}',
      );

      final details = shownAndroidDetails();
      expect(details['channelId'], 'eyye24_sos_alerts_v2');
      expect(details['sound'], 'eyye24_sos_alert');
      expect(details['vibrationPattern'], morseSos);
      expect(details['importance'], Importance.max.value);
      expect(details['priority'], Priority.max.value);
      expect(details['category'], AndroidNotificationCategory.alarm.name);
    });

    test('a general notification gets no SOS sound or vibration', () async {
      await FlutterLocalNotificationPresenter().show(
        id: 2,
        channel: AppNotificationChannel.general,
        title: 'Family invitation',
        payload: '{"type":"family_invitation"}',
      );

      final details = shownAndroidDetails();
      expect(details['channelId'], 'eyye24_general');
      expect(details.containsKey('sound'), isFalse);
      expect(details['vibrationPattern'], isNull);
      expect(details['priority'], Priority.high.value);
      expect(details['category'], isNull);
    });
  });
}
