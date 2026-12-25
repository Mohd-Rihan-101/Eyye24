import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
// The plugin's own Android half, installed with geolocator: only this test needs
// it by name.
// ignore: depend_on_referenced_packages
import 'package:geolocator_android/geolocator_android.dart';

import 'package:eyye24_app/features/location/data/device_location_service.dart';
import 'package:eyye24_app/features/location/data/shared_device_location_service.dart';
import 'package:eyye24_app/features/location/domain/location_access.dart';
import 'package:eyye24_app/features/location/presentation/providers/location_providers.dart';

import 'location_test_doubles.dart';

const _refused = LocationAccessLostException(
  LocationAccessStatus.serviceDisabled,
);

DeviceFix _fix(double latitude) => DeviceFix(
  latitude: latitude,
  longitude: 77.3178,
  accuracy: 8,
  timestamp: DateTime.utc(2026, 12, 24, 12),
);

/// Cannot open its stream while [broken].
class _BrokenService extends FakeDeviceLocationService {
  bool broken = true;

  @override
  Stream<DeviceFix> watchPositions({bool useLocationManager = false}) {
    if (broken) throw StateError('no provider');
    return super.watchPositions(useLocationManager: useLocationManager);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeDeviceLocationService device;
  late SharedDeviceLocationService shared;

  setUp(() {
    device = FakeDeviceLocationService();
    shared = SharedDeviceLocationService(device);
  });

  test('the app uses the shared service', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final service = container.read(deviceLocationServiceProvider);
    expect(service, isA<SharedDeviceLocationService>());
    expect(container.read(deviceLocationServiceProvider), same(service));
  });

  test('asking for the stream opens nothing until it is listened to', () async {
    final stream = shared.watchPositions();
    expect(device.listenCount, 0);
    final subscription = stream.listen((_) {});
    expect(device.listenCount, 1);
    await subscription.cancel();
    expect(device.activeListeners, 0);
  });

  test('listeners share one real stream, each gets every fix, and the last '
      'one to leave closes it', () async {
    final a = <double>[], b = <double>[];
    final first = shared.watchPositions().listen((f) => a.add(f.latitude));
    final second = shared.watchPositions().listen((f) => b.add(f.latitude));
    expect(device.listenCount, 1);

    device.emit(_fix(1));
    await pumpEventQueue();
    await first.cancel();
    expect(device.activeListeners, 1);
    device.emit(_fix(2));
    await pumpEventQueue();

    expect(a, [1]);
    expect(b, [1, 2]);
    await second.cancel();
    expect(device.activeListeners, 0);

    // A later listener starts a new one.
    final third = shared.watchPositions().listen((_) {});
    expect(device.listenCount, 2);
    await third.cancel();
  });

  test('a listener cancelled by another one during a fix does not get '
      'it', () async {
    final got = <String>[];
    late StreamSubscription<DeviceFix> second;
    final first = shared.watchPositions().listen((_) {
      got.add('first');
      unawaited(second.cancel());
    });
    second = shared.watchPositions().listen((_) => got.add('second'));

    device.emit(_fix(1));
    await pumpEventQueue();
    expect(got, ['first']);
    await first.cancel();
  });

  test('the GPS source wins: the stream is reopened for everyone, and a '
      'later fused request joins it', () async {
    var a = 0, b = 0, c = 0;
    final subscriptions = [
      shared.watchPositions().listen((_) => a++),
      shared.watchPositions(useLocationManager: true).listen((_) => b++),
      shared.watchPositions().listen((_) => c++),
    ];
    expect(device.streamSources, [false, true]);
    await pumpEventQueue();
    expect(device.activeListeners, 1);

    device.emit(_fix(1));
    await pumpEventQueue();
    expect([a, b, c], [1, 1, 1]);

    for (final s in subscriptions) {
      await s.cancel();
    }
    // Closed: the next request decides again.
    final next = shared.watchPositions().listen((_) {});
    expect(device.streamSources.last, isFalse);
    await next.cancel();
  });

  test('an error reaches every listener and ends the stream; listening again '
      'from the error handler opens a new one', () async {
    final errors = <Object>[];
    var again = 0, done = 0;
    late StreamSubscription<DeviceFix> retry;
    shared.watchPositions().listen(
      (_) {},
      onError: (Object e) {
        errors.add(e);
        retry = shared.watchPositions().listen((_) => again++);
      },
      onDone: () => done++,
    );
    shared.watchPositions().listen(
      (_) {},
      onError: errors.add,
      onDone: () => done++,
    );

    device.fail(_refused);
    await pumpEventQueue();
    expect(errors, [_refused, _refused]);
    expect(done, 2);
    expect(device.listenCount, 2);
    expect(device.activeListeners, 1);

    device.emit(_fix(1));
    await pumpEventQueue();
    expect(again, 1);
    await retry.cancel();
    expect(device.activeListeners, 0);
  });

  test('joining a stream silent for too long reopens it, one that delivers '
      'is left alone', () async {
    shared = SharedDeviceLocationService(
      device,
      silentRestartAfter: const Duration(milliseconds: 200),
    );
    final first = shared.watchPositions().listen((_) {});
    final second = shared.watchPositions().listen((_) {});
    expect(device.listenCount, 1);

    await Future<void>.delayed(const Duration(milliseconds: 250));
    device.emit(_fix(1));
    await pumpEventQueue();
    final third = shared.watchPositions().listen((_) {});
    expect(device.listenCount, 1, reason: 'it just delivered');

    await Future<void>.delayed(const Duration(milliseconds: 250));
    final fourth = shared.watchPositions().listen((_) {});
    expect(device.listenCount, 2);
    await pumpEventQueue();
    expect(device.activeListeners, 1);

    for (final s in [first, second, third, fourth]) {
      await s.cancel();
    }
    expect(device.activeListeners, 0);
  });

  test('a stream that cannot be opened throws from listen, and can be tried '
      'again', () async {
    final broken = _BrokenService();
    shared = SharedDeviceLocationService(broken);
    expect(() => shared.watchPositions().listen((_) {}), throwsStateError);

    broken.broken = false;
    final errors = <Object>[];
    shared.watchPositions().listen((_) {}, onError: errors.add);
    broken.broken = true;
    // The reopen on the GPS source fails: the first listener is told.
    expect(
      () => shared.watchPositions(useLocationManager: true).listen((_) {}),
      throwsStateError,
    );
    await pumpEventQueue();
    expect(errors, hasLength(1));
    expect(broken.activeListeners, 0);
  });

  test('everything else goes straight to the device', () async {
    device
      ..lastKnown = _fix(1)
      ..current = _fix(2);
    expect(await shared.checkAccess(), same(device.access));
    await shared.requestAccess();
    expect(device.requestCount, 1);
    expect(await shared.lastKnownPosition(), same(device.lastKnown));
    const limit = Duration(seconds: 7);
    expect(
      await shared.currentPosition(timeLimit: limit),
      same(device.current),
    );
    expect(device.currentPositionCalls, [limit]);
    await shared.openAppSettings();
    await shared.openLocationSettings();
    expect([device.openedAppSettings, device.openedLocationSettings], [1, 1]);
    expect(device.listenCount, 0);
  });

  // The real plugin's Dart side, with the native side recorded: with one
  // listener, Android is asked for exactly the same things in the same order
  // as without the shared service.
  test('one listener: the native calls are identical to the unshared '
      'service', () async {
    const name = 'flutter.baseflow.com/geolocator_updates_android';
    const codec = StandardMethodCodec();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(
      () => messenger.setMockMethodCallHandler(const MethodChannel(name), null),
    );

    Future<List<String>> run(DeviceLocationService service) async {
      GeolocatorAndroid.registerWith();
      final log = <String>[];
      messenger.setMockMethodCallHandler(const MethodChannel(name), (
        call,
      ) async {
        log.add('${call.method} ${call.arguments}');
        return null;
      });
      Future<void> native(ByteData message) async {
        await messenger.handlePlatformMessage(name, message, (_) {});
        await pumpEventQueue();
      }

      final fix = codec.encodeSuccessEnvelope({
        'latitude': 28.4,
        'longitude': 77.3,
        'accuracy': 8.0,
        'timestamp': 1798113600000,
      });

      StreamSubscription<DeviceFix>? subscription;
      void listen({bool gps = false}) => subscription = service
          .watchPositions(useLocationManager: gps)
          .listen(
            (f) => log.add('fix ${f.latitude}'),
            onError: (Object e) {
              log.add('error $e');
              unawaited(subscription?.cancel());
            },
          );

      listen();
      await pumpEventQueue();
      await native(fix);
      // Restart without a pause, like the first-fix watchdog.
      unawaited(subscription!.cancel());
      listen();
      await pumpEventQueue();
      await native(
        codec.encodeErrorEnvelope(code: 'LOCATION_SERVICES_DISABLED'),
      );
      listen(gps: true);
      await pumpEventQueue();
      await native(fix);
      await subscription!.cancel();
      await pumpEventQueue();
      return log;
    }

    final direct = await run(const GeolocatorLocationService());
    final wrapped = await run(
      SharedDeviceLocationService(const GeolocatorLocationService()),
    );

    expect(direct.where((l) => l.startsWith('listen')), hasLength(3));
    expect(direct.where((l) => l.startsWith('cancel')), hasLength(3));
    expect(direct.where((l) => l.startsWith('fix')), hasLength(2));
    expect(direct.where((l) => l.startsWith('error')), hasLength(1));
    expect(wrapped, direct);
  });
}
