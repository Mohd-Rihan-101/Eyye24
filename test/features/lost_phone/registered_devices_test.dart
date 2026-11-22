import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/auth/domain/auth_user.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/lost_phone/presentation/providers/registered_devices_controller.dart';
import 'package:eyye24_app/features/lost_phone/presentation/screens/lost_phone_screen.dart';
import 'package:eyye24_app/features/lost_phone/presentation/utils/last_seen_time.dart';
import 'package:eyye24_app/features/notifications/data/device_list_remote_data_source.dart';
import 'package:eyye24_app/features/notifications/data/device_registration_store.dart';
import 'package:eyye24_app/features/notifications/data/installation_id_store.dart';
import 'package:eyye24_app/features/notifications/domain/registered_device.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/notification_providers.dart';

import '../../support/demo_test_doubles.dart' show FakeLocalStore;
import '../auth/test_doubles.dart';

class _FakeDeviceList implements DeviceListRemoteDataSource {
  _FakeDeviceList([this.devices = const []]);

  List<RegisteredDevice> devices;
  Object? error;
  Future<void> Function()? gate;

  /// Per-call answer (1-based); [devices] when null.
  List<RegisteredDevice> Function(int call)? respond;
  int fetchCount = 0;

  @override
  Future<List<RegisteredDevice>> fetchDevices() async {
    final call = ++fetchCount;
    await gate?.call();
    final failure = error;
    if (failure != null) throw failure;
    return respond?.call(call) ?? devices;
  }
}

const _installationId = 'eyye24-android-this-install';

final _lastSeen = DateTime.utc(2026, 10, 21, 8, 15);

final _thisPhone = RegisteredDevice(
  id: '31',
  deviceId: _installationId,
  deviceName: 'Android device',
  platform: 'android',
  appVersion: '1.0.0',
  isActive: true,
  lastSeenAt: _lastSeen,
);

const _oldPhone = RegisteredDevice(
  id: '12',
  deviceId: 'eyye24-android-old-install',
  deviceName: 'Old phone',
  platform: 'android',
  isActive: false,
);

const _unknownTablet = RegisteredDevice(
  id: '40',
  deviceId: 'eyye24-ios-other-install',
  platform: 'ios',
);

/// A container with [remote] as the device list (null = flag off) and
/// [store] behind the installation id and registration stores.
ProviderContainer _container(
  DeviceListRemoteDataSource? remote, {
  FakeLocalStore? store,
}) {
  final container = ProviderContainer(
    overrides: [
      deviceListApiEnabledProvider.overrideWithValue(remote != null),
      deviceListRemoteDataSourceProvider.overrideWithValue(remote),
      localStoreProvider.overrideWithValue(store ?? FakeLocalStore()),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void _signIn(ProviderContainer c, [AuthUser user = testAuthUserComplete]) => c
    .read(authSessionProvider.notifier)
    .setAuthenticated(user: user, isProfileComplete: true);

Future<ProviderContainer> _loaded(
  DeviceListRemoteDataSource? remote, {
  FakeLocalStore? store,
}) async {
  final c = _container(remote, store: store);
  c.listen(registeredDevicesProvider, (_, _) {});
  _signIn(c);
  await pumpEventQueue();
  return c;
}

RegisteredDevicesState _state(ProviderContainer c) =>
    c.read(registeredDevicesProvider);

void main() {
  group('RegisteredDevicesController', () {
    test('flag off: nothing is loaded', () async {
      final c = await _loaded(null);
      expect(_state(c).hasLoaded, isFalse);
      expect(_state(c).isLoading, isFalse);
      await c.read(registeredDevicesProvider.notifier).load(); // no-op
      expect(_state(c).devices, isEmpty);
    });

    test('signed out: nothing is requested', () async {
      final remote = _FakeDeviceList([_thisPhone]);
      final c = _container(remote);
      c.listen(registeredDevicesProvider, (_, _) {});
      await pumpEventQueue();
      expect(remote.fetchCount, 0);
      expect(_state(c).hasLoaded, isFalse);
    });

    test('loads the list and marks this installation by device_id', () async {
      final store = FakeLocalStore()
        ..values[InstallationIdStore.storageKey] = _installationId;
      final c = await _loaded(
        _FakeDeviceList([_oldPhone, _thisPhone]),
        store: store,
      );
      expect(_state(c).hasLoaded, isTrue);
      expect([for (final d in _state(c).devices) d.id], ['12', '31']);
      expect(_state(c).thisDeviceId, '31');
    });

    test('falls back to the record id this installation registered for the '
        'user', () async {
      final store = FakeLocalStore();
      await DeviceRegistrationStore(store).write(
        testAuthUserComplete.id,
        const DeviceRegistration(deviceId: '12', token: 'fake-token'),
      );
      final c = await _loaded(
        _FakeDeviceList([_oldPhone, _thisPhone]),
        store: store,
      );
      expect(_state(c).thisDeviceId, '12');
    });

    test('never compares the installation id with a record id, and never '
        'creates an installation id', () async {
      // The installation id happens to equal another record's database id.
      final store = FakeLocalStore()
        ..values[InstallationIdStore.storageKey] = '12';
      final c = await _loaded(_FakeDeviceList([_oldPhone]), store: store);
      expect(_state(c).thisDeviceId, isNull);

      final empty = FakeLocalStore();
      final c2 = await _loaded(_FakeDeviceList([_oldPhone]), store: empty);
      expect(_state(c2).thisDeviceId, isNull);
      expect(empty.values, isEmpty);
    });

    test('an error is reported; Retry loads again', () async {
      final remote = _FakeDeviceList([_thisPhone])
        ..error = const NetworkException('offline');
      final c = await _loaded(remote);
      expect(_state(c).hasLoaded, isFalse);
      expect(_state(c).error, contains('Unable to connect'));

      remote.error = null;
      await c.read(registeredDevicesProvider.notifier).load();
      expect(_state(c).error, isNull);
      expect(_state(c).devices, [_thisPhone]);
      expect(remote.fetchCount, 2);
    });

    test('a failed refresh keeps the loaded list', () async {
      final remote = _FakeDeviceList([_thisPhone]);
      final c = await _loaded(remote);
      remote.error = const ServerException('Server down.');
      await c.read(registeredDevicesProvider.notifier).load();
      expect(_state(c).devices, [_thisPhone]);
      expect(_state(c).hasLoaded, isTrue);
      expect(_state(c).error, isNotNull);
    });

    test('another account gets its own list; the previous account\'s late '
        'answer is ignored', () async {
      final gate = Completer<void>();
      final remote = _FakeDeviceList()..gate = () => gate.future;
      // First request (first user) answers _thisPhone, the second _oldPhone.
      remote.respond = (call) => call == 1 ? [_thisPhone] : [_oldPhone];
      final c = _container(remote);
      c.listen(registeredDevicesProvider, (_, _) {});
      _signIn(c);
      await pumpEventQueue();
      expect(_state(c).isLoading, isTrue);

      _signIn(
        c,
        const AuthUser(
          id: 2,
          mobile: '+919876500000',
          name: 'Other User',
          email: null,
          mobileVerifiedAt: '2026-01-01T00:00:00Z',
          gender: null,
          status: 'active',
        ),
      );
      await pumpEventQueue();
      gate.complete();
      await pumpEventQueue();
      expect(remote.fetchCount, 2);
      expect(_state(c).devices, [_oldPhone]);
    });
  });

  group('formatLastSeen', () {
    final now = DateTime(2026, 10, 24, 18, 0);

    test('today, yesterday, this year, another year', () {
      expect(formatLastSeen(DateTime(2026, 10, 24, 15, 25), now: now),
          'Today, 3:25 PM');
      expect(formatLastSeen(DateTime(2026, 10, 23, 9, 5), now: now),
          'Yesterday, 9:05 AM');
      expect(formatLastSeen(DateTime(2026, 10, 20, 0, 40), now: now),
          '20 Oct, 12:40 AM');
      expect(formatLastSeen(DateTime(2025, 12, 31, 12, 0), now: now),
          '31 Dec 2025, 12:00 PM');
    });

    test('yesterday across a month boundary', () {
      expect(
        formatLastSeen(DateTime(2026, 10, 31, 23, 59), now: DateTime(2026, 11, 1, 1)),
        'Yesterday, 11:59 PM',
      );
    });
  });

  group('Lost Phone screen', () {
    Future<ProviderContainer> pumpScreen(
      WidgetTester tester,
      DeviceListRemoteDataSource? remote, {
      FakeLocalStore? store,
    }) async {
      final c = _container(remote, store: store);
      _signIn(c);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const LostPhoneScreen(),
          ),
        ),
      );
      return c;
    }

    testWidgets('flag off: the sample preview is unchanged and nothing is '
        'fetched', (tester) async {
      await pumpScreen(tester, null);
      await tester.pump();
      expect(find.textContaining('Preview with sample devices'), findsOneWidget);
      expect(find.text('My Phone'), findsOneWidget);
      expect(find.text('Your devices'), findsNothing);
    });

    testWidgets('shows a loader, then the registered devices', (tester) async {
      final gate = Completer<void>();
      final store = FakeLocalStore()
        ..values[InstallationIdStore.storageKey] = _installationId;
      final remote = _FakeDeviceList([_thisPhone, _oldPhone, _unknownTablet])
        ..gate = () => gate.future;
      await pumpScreen(tester, remote, store: store);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      gate.complete();
      await tester.pumpAndSettle();

      expect(find.text('Your devices'), findsOneWidget);
      expect(find.text('Android device'), findsOneWidget);
      expect(find.text('Old phone'), findsOneWidget);
      expect(find.text('iOS device'), findsOneWidget);
      expect(find.text('Android · App 1.0.0'), findsOneWidget);
      expect(find.text('Active'), findsOneWidget);
      expect(find.text('Inactive'), findsOneWidget);
      expect(find.text('Status unknown'), findsOneWidget);
      expect(find.text('This device'), findsOneWidget);
      expect(find.text(formatLastSeen(_lastSeen)), findsOneWidget);
      expect(find.text('Not reported'), findsNWidgets(2));
      // No online-status field exists, so nothing claims one.
      expect(find.text('Online'), findsNothing);
      expect(find.text('Offline'), findsNothing);
      expect(find.textContaining('sample'), findsNothing);
    });

    testWidgets('Track and Ring are disabled and say they are not available', (
      tester,
    ) async {
      await pumpScreen(tester, _FakeDeviceList([_thisPhone]));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Ringing and location tracking are not available'),
        findsOneWidget,
      );
      expect(
        find.text('Not available yet: tracking and ringing are not connected.'),
        findsOneWidget,
      );
      final track = tester.widget<ElevatedButton>(
        find.ancestor(
          of: find.text('Track Location'),
          matching: find.byType(ElevatedButton),
        ),
      );
      final ring = tester.widget<OutlinedButton>(
        find.ancestor(
          of: find.text('Ring Phone'),
          matching: find.byType(OutlinedButton),
        ),
      );
      expect(track.onPressed, isNull);
      expect(ring.onPressed, isNull);
    });

    testWidgets('empty list shows the empty state', (tester) async {
      await pumpScreen(tester, _FakeDeviceList());
      await tester.pumpAndSettle();
      expect(find.text('No device found'), findsOneWidget);
      expect(find.text('Your devices'), findsNothing);
    });

    testWidgets('error shows Retry, which loads the list', (tester) async {
      final remote = _FakeDeviceList([_thisPhone])
        ..error = const NetworkException('offline');
      await pumpScreen(tester, remote);
      await tester.pumpAndSettle();
      expect(find.textContaining('Unable to connect'), findsOneWidget);

      remote.error = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Your devices'), findsOneWidget);
      expect(remote.fetchCount, 2);
    });

    testWidgets('small screen does not overflow', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpScreen(
        tester,
        _FakeDeviceList([_thisPhone, _oldPhone, _unknownTablet]),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
