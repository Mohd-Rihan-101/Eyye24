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

  const checkInRingVibration = [
    0, 200, 150, 200, 700, 200, 150, 200, //
    700, 200, 150, 200, 700, 200, 150, 200,
  ];

  group('initialize', () {
    test('creates the General, SOS and loud check-in channels, never '
        'the legacy SOS channel', () async {
      await FlutterLocalNotificationPresenter().initialize(onTap: (_) {});

      expect(createdChannels().keys, {
        'eyye24_general',
        'eyye24_sos_alerts_v2',
        'eyye24_checkin_ring_v2',
        'eyye24_missed_checkin_v2',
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

    // Android never lets an app change these after the channel exists on a
    // phone. If this test has to change, use a new channel id.
    test('the check-in ring plays its own chime at alarm volume with four '
        'pairs of short pulses', () async {
      await FlutterLocalNotificationPresenter().initialize(onTap: (_) {});

      final ring = createdChannels()['eyye24_checkin_ring_v2']!;
      expect(ring['name'], 'Check-in ring');
      expect(ring['importance'], Importance.high.value);
      expect(ring['playSound'], isTrue);
      expect(ring['sound'], 'eyye24_checkin_ring');
      expect(ring['soundSource'], 0, reason: 'a raw resource, not a URI');
      expect(ring['audioAttributesUsage'], AudioAttributesUsage.alarm.value);
      expect(ring['enableVibration'], isTrue);
      expect(ring['vibrationPattern'], checkInRingVibration);
      expect(ring['bypassDnd'], isFalse);
    });

    test('the missed check-in alert plays the same chime at notification '
        'volume with three short pulses', () async {
      await FlutterLocalNotificationPresenter().initialize(onTap: (_) {});

      final missed = createdChannels()['eyye24_missed_checkin_v2']!;
      expect(missed['name'], 'Missed check-in alerts');
      expect(missed['importance'], Importance.high.value);
      expect(missed['playSound'], isTrue);
      expect(missed['sound'], 'eyye24_checkin_ring');
      expect(missed['soundSource'], 0, reason: 'a raw resource, not a URI');
      expect(
        missed['audioAttributesUsage'],
        AudioAttributesUsage.notification.value,
      );
      expect(missed['enableVibration'], isTrue);
      expect(missed['vibrationPattern'], [0, 250, 200, 250, 200, 250]);
      expect(missed['bypassDnd'], isFalse);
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

  test('the check-in ring sound is a mono 16-bit WAV of 8 to 10 seconds and is '
      'kept from release resource shrinking', () {
    final bytes = File(
      'android/app/src/main/res/raw/eyye24_checkin_ring.wav',
    ).readAsBytesSync();
    expect(String.fromCharCodes(bytes.sublist(0, 4)), 'RIFF');
    expect(String.fromCharCodes(bytes.sublist(8, 12)), 'WAVE');
    final header = ByteData.sublistView(bytes, 0, 44);
    expect(header.getUint16(22, Endian.little), 1, reason: 'channels');
    expect(header.getUint16(34, Endian.little), 16, reason: 'bits');
    final seconds =
        header.getUint32(40, Endian.little) /
        header.getUint32(28, Endian.little);
    expect(seconds, inInclusiveRange(8, 10));

    expect(
      File('android/app/src/main/res/raw/keep.xml').readAsStringSync(),
      contains('@raw/eyye24_checkin_ring'),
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

    test('the check-in ring uses the id and tag Firebase uses, so one cancel '
        'removes it', () async {
      final presenter = FlutterLocalNotificationPresenter();
      await presenter.show(
        id: 7,
        channel: AppNotificationChannel.checkInRing,
        title: 'Safety check-in needed',
        payload: '{"type":"safety_checkin_ring"}',
      );
      await presenter.cancelCheckInRing();

      final shown = calls.singleWhere((c) => c.method == 'show');
      expect((shown.arguments as Map)['id'], 0);
      final details = shownAndroidDetails();
      expect(details['tag'], 'safety_checkin_ring');
      expect(details['channelId'], 'eyye24_checkin_ring_v2');
      expect(details['sound'], 'eyye24_checkin_ring');
      expect(details['vibrationPattern'], checkInRingVibration);
      expect(details['category'], AndroidNotificationCategory.alarm.name);
      expect(details['audioAttributesUsage'], AudioAttributesUsage.alarm.value);
      final cancel = calls.singleWhere((c) => c.method == 'cancel');
      expect(cancel.arguments, {'id': 0, 'tag': 'safety_checkin_ring'});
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
