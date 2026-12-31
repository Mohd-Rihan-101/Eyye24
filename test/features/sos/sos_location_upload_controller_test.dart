import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/features/auth/domain/auth_user.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_state.dart';
import 'package:eyye24_app/features/auth/presentation/providers/logout_hooks.dart';
import 'package:eyye24_app/features/location/data/shared_device_location_service.dart';
import 'package:eyye24_app/features/location/domain/location_access.dart';
import 'package:eyye24_app/features/location/presentation/providers/location_tracking_controller.dart';
import 'package:eyye24_app/features/sos/domain/own_active_sos.dart';
import 'package:eyye24_app/features/sos/domain/sos_alert.dart';
import 'package:eyye24_app/features/sos/domain/sos_location_sharing.dart';
import 'package:eyye24_app/features/sos/presentation/providers/own_active_sos_controller.dart';
import 'package:eyye24_app/features/sos/presentation/providers/sos_api_providers.dart';
import 'package:eyye24_app/features/sos/presentation/providers/sos_location_upload_controller.dart';

import '../../support/demo_test_doubles.dart';
import '../auth/test_doubles.dart';
import '../location/location_test_doubles.dart';
import 'sos_test_doubles.dart';

// The sender's phone during their own SOS. Fakes only: no HTTP, no GPS.
// Made-up places.

typedef _Key = ({String familyId, String sosId});

const _a = (familyId: '10', sosId: '501');
const _b = (familyId: '11', sosId: '502');

const _otherUser = AuthUser(
  id: 2,
  mobile: '+919800000002',
  name: 'Ravi',
  mobileVerifiedAt: '2026-01-01T00:00:00Z',
  status: 'active',
);

const _denied = LocationAccess(LocationAccessStatus.denied);
const _gpsOff = LocationAccess(LocationAccessStatus.serviceDisabled);
const _refused = LocationAccessLostException(
  LocationAccessStatus.serviceDisabled,
);

class _Session extends AuthSessionController {
  int expired = 0;

  @override
  AuthSessionState build() => const AuthSessionState(
    status: AuthSessionStatus.authenticated,
    user: testAuthUserComplete,
    isProfileComplete: true,
  );

  void signOut() =>
      state = const AuthSessionState(status: AuthSessionStatus.unauthenticated);

  void signIn(AuthUser user) => state = AuthSessionState(
    status: AuthSessionStatus.authenticated,
    user: user,
    isProfileComplete: true,
  );

  @override
  Future<void> expireSession() async {
    expired++;
    signOut();
  }
}

class _Harness {
  _Harness({
    LocationAccess access = grantedPrecise,
    FakeLocalStore? store,
    Duration? firstFixTimeout,
    Duration silentRestartAfter = const Duration(seconds: 30),
  }) : device = FakeDeviceLocationService(access: access),
       store = store ?? FakeLocalStore() {
    container = ProviderContainer(
      overrides: [
        ...liveLocationOverrides(
          remote: normalRemote,
          sharedDevice: SharedDeviceLocationService(
            device,
            silentRestartAfter: silentRestartAfter,
          ),
          clock: () => now,
          firstFixTimeout: firstFixTimeout,
          connectivity: network,
          deviceId: () async {
            await preparing?.future;
            return 'eyye24-android-test';
          },
        ),
        authSessionProvider.overrideWith(() => session),
        localStoreProvider.overrideWithValue(this.store),
        ownSosClockProvider.overrideWithValue(() => now),
        sosApiEnabledProvider.overrideWithValue(true),
        sosRemoteDataSourceProvider.overrideWithValue(sos),
        sosLocationRemoteDataSourceProvider.overrideWithValue(remote),
      ],
    );
    addTearDown(container.dispose);
  }

  final FakeDeviceLocationService device;
  final FakeLocalStore store;
  final sos = FakeSosRemoteDataSource();
  final remote = FakeSosLocationRemoteDataSource();
  final normalRemote = FakeLocationRemoteDataSource();
  final network = FakeConnectivitySignal();
  final session = _Session();
  late final ProviderContainer container;

  /// One minute after [sosTestAlert] was raised.
  DateTime now = DateTime.utc(2026, 10, 20, 9, 1);
  double _north = 0;

  /// When set, a fix is not ready to send until it completes.
  Completer<void>? preparing;

  SosLocationUploadController get controller =>
      container.read(sosLocationUploadProvider.notifier);
  SosLocationUploadState get state => container.read(sosLocationUploadProvider);
  SosSharingStatus? status([_Key key = _a]) => state.alerts[key];
  OwnActiveSosController get own =>
      container.read(ownActiveSosProvider.notifier);
  LocationTrackingController get normal =>
      container.read(locationTrackingControllerProvider.notifier);
  bool get normalIsLive =>
      container.read(locationTrackingControllerProvider).isSharingLive;

  /// The positions sent for one alert.
  List<double> sent([_Key key = _a]) => [
    for (final upload in remote.uploads)
      if (upload.sosId == key.sosId && upload.familyId == key.familyId)
        upload.update.latitude,
  ];

  /// As `main()` does.
  Future<void> start() async {
    container.listen(sosLocationUploadProvider, (_, _) {});
    controller.start();
    await pumpEventQueue();
  }

  /// The server confirmed a new SOS.
  Future<void> raise([_Key key = _a]) async {
    sos.detailsById[key.sosId] = _alert(key);
    own.remember(_alert(key), userId: 1, circleName: 'Test Circle');
    await pumpEventQueue();
  }

  /// A fix [after] the previous one, [meters] further north. Returns its
  /// latitude.
  Future<double> fix({
    Duration after = const Duration(seconds: 20),
    double meters = 200,
    bool mocked = false,
  }) async {
    now = now.add(after);
    _north += meters;
    final latitude = 28.4 + _north / 111000;
    device.emit(
      DeviceFix(
        latitude: latitude,
        longitude: 77.1,
        accuracy: 8,
        timestamp: now,
        isMocked: mocked,
      ),
    );
    await pumpEventQueue();
    return latitude;
  }

  Future<void> leaveApp() async {
    for (final controller in [
      this.controller.onLifecycleChanged,
      normal.onLifecycleChanged,
    ]) {
      controller(AppLifecycleState.paused);
    }
    await pumpEventQueue();
  }

  Future<void> returnToApp() async {
    normal.onLifecycleChanged(AppLifecycleState.resumed);
    controller.onLifecycleChanged(AppLifecycleState.resumed);
    await pumpEventQueue();
  }

  Future<void> logout() async {
    await container.read(logoutHooksProvider).runAll();
    session.signOut();
    await pumpEventQueue();
  }
}

SosAlert _alert(_Key key, {SosStatus status = SosStatus.active}) =>
    sosTestAlert(sosId: key.sosId, familyId: key.familyId, status: status);

/// A store as an earlier run of the app left it, with [keys] active.
FakeLocalStore _saved(
  List<_Key> keys, {
  List<SosSharingChoice> choices = const [],
}) {
  final store = FakeLocalStore();
  store.values[OwnActiveSosController.storageKey(1)] = jsonEncode({
    'alerts': [
      for (final key in keys)
        OwnActiveSos(
          sosId: key.sosId,
          familyId: key.familyId,
          userId: 1,
          triggeredAt: DateTime.utc(2026, 10, 20, 9),
        ).toJson(),
    ],
  });
  if (choices.isNotEmpty) {
    store.values[SosLocationUploadController.storageKey(1)] = jsonEncode({
      'alerts': [for (final choice in choices) choice.toJson()],
    });
  }
  return store;
}

SosSharingChoice _stopped(_Key key) => SosSharingChoice(
  familyId: key.familyId,
  sosId: key.sosId,
  stoppedByUser: true,
);

const _unauthenticated = UnauthorizedException('401', statusCode: 401);
const _forbidden = UnauthorizedException('403', statusCode: 403);
const _notFound = ServerException('404', statusCode: 404);
const _conflict = ServerException('409', statusCode: 409);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('starting', () {
    test('without an SOS nothing runs', () async {
      final h = _Harness();
      await h.start();
      expect(h.device.listenCount, 0);
      expect(h.state.alerts, isEmpty);
    });

    test('a confirmed SOS shares at once, with normal sharing off', () async {
      final h = _Harness();
      await h.start();
      await h.raise();
      expect(h.status(), SosSharingStatus.starting);
      expect(h.device.activeListeners, 1);

      final latitude = await h.fix();
      final upload = h.remote.uploads.single;
      expect((upload.familyId, upload.sosId), ('10', '501'));
      expect(upload.update.latitude, latitude);
      expect(upload.update.deviceId, 'eyye24-android-test');
      expect(upload.update.recordedAt, h.now);
      expect(upload.update.batteryLevel, isNull);
      expect(h.status(), SosSharingStatus.sharing);
      expect(h.normalRemote.received, isEmpty);
      expect(h.normalRemote.statusPatches, isEmpty);
    });

    test('permission denied: no prompt, no uploads; starts once allowed and '
        'back in the app', () async {
      final h = _Harness(access: _denied);
      await h.start();
      await h.raise();
      expect(h.status(), SosSharingStatus.permissionDenied);
      expect(h.device.requestCount, 0);
      expect(h.device.listenCount, 0);

      h.device.access = grantedPrecise;
      await h.leaveApp();
      await h.returnToApp();
      await h.fix();
      expect(h.sent(), hasLength(1));
    });

    test('recheckAccess starts it without leaving the app', () async {
      final h = _Harness(access: _denied);
      await h.start();
      await h.raise();
      h.device.access = grantedPrecise;
      await h.controller.recheckAccess();
      await h.fix();
      expect(h.sent(), hasLength(1));
    });

    test('never opens the stream in the background; does on return', () async {
      final h = _Harness();
      await h.start();
      await h.leaveApp();
      await h.raise();
      expect(h.device.listenCount, 0);
      expect(h.status(), SosSharingStatus.waiting);
      await h.returnToApp();
      expect(h.device.activeListeners, 1);
    });

    test('mock locations are never sent', () async {
      final h = _Harness();
      await h.start();
      await h.raise();
      await h.fix(mocked: true);
      expect(h.remote.uploads, isEmpty);
    });
  });

  group('intervals', () {
    test('moving: 15 s, the same in the background', () async {
      final h = _Harness();
      await h.start();
      await h.raise();
      await h.fix();
      await h.fix(after: const Duration(seconds: 10));
      expect(h.sent(), hasLength(1));
      await h.fix(after: const Duration(seconds: 10));
      expect(h.sent(), hasLength(2));

      await h.leaveApp();
      await h.fix(after: const Duration(seconds: 10));
      expect(h.sent(), hasLength(2));
      await h.fix(after: const Duration(seconds: 10));
      expect(h.sent(), hasLength(3));
    });

    test('still: 55 s', () async {
      final h = _Harness();
      await h.start();
      await h.raise();
      await h.fix();
      for (var i = 0; i < 5; i++) {
        await h.fix(after: const Duration(seconds: 10), meters: 1);
      }
      expect(h.sent(), hasLength(1), reason: '50 s');
      await h.fix(after: const Duration(seconds: 10), meters: 1);
      expect(h.sent(), hasLength(2), reason: '60 s');
    });
  });

  group('several alerts', () {
    test('each gets its own POST with its own event_uuid', () async {
      final h = _Harness();
      await h.start();
      await h.raise();
      await h.raise(_b);
      expect(h.device.listenCount, 1);
      await h.fix();
      await h.fix();

      expect(h.sent(_a), hasLength(2));
      expect(h.sent(_b), h.sent(_a));
      expect({
        for (final u in h.remote.uploads) u.update.eventUuid,
      }, hasLength(4));
    });

    test('a slow one holds nobody up, and goes on with the newest fix, to '
        'its own alert', () async {
      final h = _Harness();
      await h.start();
      await h.raise();
      await h.raise(_b);
      final gate = h.remote.uploadGates['501'] = Completer<void>();
      final first = await h.fix();
      await h.fix();
      final newest = await h.fix();
      expect(h.sent(_a), [first], reason: 'one request at a time');
      expect(h.sent(_b), hasLength(3));

      gate.complete();
      await pumpEventQueue();
      expect(h.sent(_a), [first, newest]);
      expect(h.sent(_b), hasLength(3));
    });

    test(
      'one failing, stopped or resolved does not affect the other',
      () async {
        final h = _Harness();
        await h.start();
        await h.raise();
        await h.raise(_b);
        h.remote.uploadAnswers['501'] = [const NetworkException('offline')];
        await h.fix();
        expect(h.status(_a), SosSharingStatus.cannotSend);
        expect(h.status(_b), SosSharingStatus.sharing);

        h.controller.stopSharing(_a);
        await h.fix();
        expect(h.sent(_a), hasLength(1));
        expect(h.sent(_b), hasLength(2));
        expect(h.status(_a), SosSharingStatus.stoppedByUser);

        h.own.forget(_b);
        await pumpEventQueue();
        expect(h.state.alerts.keys, [_a]);
        expect(h.device.activeListeners, 0);
      },
    );
  });

  group('stopping', () {
    test('resolved: uploads and GPS end at once', () async {
      final h = _Harness();
      await h.start();
      await h.raise();
      await h.fix();
      h.own.reportStatus(_alert(_a, status: SosStatus.resolved));
      await pumpEventQueue();
      expect(h.device.activeListeners, 0);
      expect(h.state.alerts, isEmpty);
    });

    test(
      'still noticed after a screen that watched the state closed',
      () async {
        final h = _Harness();
        await h.start();
        await h.raise();
        final screen = h.container.listen(sosLocationUploadProvider, (_, _) {});
        screen.close();
        h.own.forget(_a);
        await pumpEventQueue();
        expect(h.device.activeListeners, 0);
      },
    );

    test('a running or failed check does not stop it', () async {
      final h = _Harness();
      await h.start();
      await h.raise();
      await h.fix();
      h.sos.detailsErrorById['501'] = const NetworkException('offline');
      h.now = h.now.add(const Duration(minutes: 1));
      await h.own.recheck(force: true);
      expect(
        h.container.read(ownActiveSosProvider).single.check,
        OwnSosCheck.couldNotCheck,
      );
      await h.fix();
      expect(h.sent(), hasLength(2));
      expect(h.device.listenCount, 1);
    });

    test('stop and resume, remembered across an app restart', () async {
      final h = _Harness();
      await h.start();
      await h.raise();
      await h.fix();
      h.controller.stopSharing(_a);
      await pumpEventQueue();
      expect(h.device.activeListeners, 0);
      expect(h.status(), SosSharingStatus.stoppedByUser);

      final again = _Harness(store: h.store);
      again.sos.detailsById['501'] = _alert(_a);
      await again.start();
      again.controller.alertOpened(_a);
      await pumpEventQueue();
      expect(again.status(), SosSharingStatus.stoppedByUser);
      expect(again.device.listenCount, 0);

      again.controller.resumeSharing(_a);
      await pumpEventQueue();
      await again.fix();
      expect(again.sent(), hasLength(1));
    });

    test('a send in progress when it is stopped changes nothing', () async {
      final h = _Harness();
      await h.start();
      await h.raise();
      final gate = h.remote.uploadGates['501'] = Completer<void>();
      h.remote.uploadAnswers['501'] = [const NetworkException('offline')];
      await h.fix();
      h.controller.stopSharing(_a);
      gate.complete();
      await pumpEventQueue();
      expect(h.status(), SosSharingStatus.stoppedByUser);
      expect(h.sent(), hasLength(1));
    });

    test('logout: stopped by the hook, before the session ends, and the '
        'choices leave the phone', () async {
      final h = _Harness();
      await h.start();
      await h.raise();
      await h.raise(_b);
      h.controller.stopSharing(_b);
      await h.fix();
      final key = SosLocationUploadController.storageKey(1);
      expect(h.store.values, contains(key));

      await h.container.read(logoutHooksProvider).runAll();
      expect(h.device.activeListeners, 0);
      await h.fix();
      expect(h.sent(), hasLength(1));
      expect(h.store.values, isNot(contains(key)));
      h.session.signOut();
      await pumpEventQueue();
      expect(h.state.alerts, isEmpty);
    });

    for (final (name, stop) in <(String, Future<void> Function(_Harness))>[
      ('logout', (h) => h.logout()),
      ('account switch', (h) async => h.session.signIn(_otherUser)),
      ('stop', (h) async => h.controller.stopSharing(_a)),
      ('resolve', (h) async => h.own.forget(_a)),
    ]) {
      test('$name while a fix is being prepared: it is never sent', () async {
        final h = _Harness();
        await h.start();
        await h.raise();
        final preparing = h.preparing = Completer<void>();
        await h.fix();
        await stop(h);
        await pumpEventQueue();
        preparing.complete();
        await pumpEventQueue();
        expect(h.remote.uploads, isEmpty);
      });
    }

    test('another account never sends for the first one, which goes on after '
        'its next sign-in', () async {
      final h = _Harness();
      await h.start();
      await h.raise();
      await h.raise(_b);
      h.controller.stopSharing(_b);
      final gate = h.remote.uploadGates['501'] = Completer<void>();
      await h.fix();

      h.session.signIn(_otherUser);
      await pumpEventQueue();
      gate.complete();
      await h.fix();
      expect(h.sent(), hasLength(1));
      expect(h.device.activeListeners, 0);
      expect(h.state.alerts, isEmpty);

      h.session.signIn(testAuthUserComplete);
      await pumpEventQueue();
      await h.fix();
      expect(h.sent(), hasLength(2));
      expect(h.status(_b), SosSharingStatus.stoppedByUser);
    });
  });

  group('app restart', () {
    test('checked first, then shares', () async {
      final h = _Harness(store: _saved([_a]));
      h.sos.detailsById['501'] = _alert(_a);
      await h.start();
      expect(h.sos.detailCalls, ['501']);
      await h.fix();
      expect(h.sent(), hasLength(1));
    });

    test('resolved meanwhile: nothing starts', () async {
      final h = _Harness(store: _saved([_a]));
      h.sos.detailsById['501'] = _alert(_a, status: SosStatus.resolved);
      await h.start();
      expect(h.device.listenCount, 0);
    });

    test('offline: waits, and starts when the network is back', () async {
      final h = _Harness(store: _saved([_a]));
      h.sos.detailsErrorById['501'] = const NetworkException('offline');
      await h.start();
      expect(h.device.listenCount, 0);
      expect(h.status(), SosSharingStatus.waiting);

      h.sos.detailsErrorById.clear();
      h.sos.detailsById['501'] = _alert(_a);
      h.network.set(true);
      await pumpEventQueue();
      await h.fix();
      expect(h.sent(), hasLength(1));
    });

    test('unreadable choices are ignored', () async {
      final store = _saved([_a]);
      store.values[SosLocationUploadController.storageKey(1)] = '{"alerts":[1';
      final h = _Harness(store: store);
      h.sos.detailsById['501'] = _alert(_a);
      await h.start();
      await h.fix();
      expect(h.sent(), hasLength(1));
    });
  });

  group('share from this phone', () {
    test('only my own active alert, only when asked, remembered from then '
        'on', () async {
      final h = _Harness();
      await h.start();
      h.controller.alertOpened(_a);
      await pumpEventQueue();
      expect(h.device.listenCount, 0);

      h.controller.shareFromThisPhone(sosTestAlert(triggeredBy: '7'));
      h.controller.shareFromThisPhone(_alert(_a, status: SosStatus.resolved));
      await pumpEventQueue();
      expect(h.device.listenCount, 0);

      h.controller.shareFromThisPhone(_alert(_a), circleName: 'Test Circle');
      await pumpEventQueue();
      await h.fix();
      expect(h.sent(), hasLength(1));

      final again = _Harness(store: h.store);
      again.sos.detailsById['501'] = _alert(_a);
      await again.start();
      await again.fix();
      expect(again.sent(), hasLength(1));
    });

    test('raised more than 24 hours ago: a new window', () async {
      final h = _Harness()..now = DateTime.utc(2026, 10, 23);
      await h.start();
      h.controller.shareFromThisPhone(_alert(_a));
      await pumpEventQueue();
      await h.fix();
      expect(h.sent(), hasLength(1));
    });

    test('works after logging out and in again', () async {
      final h = _Harness();
      await h.start();
      await h.raise();
      await h.fix();
      await h.logout();
      h.session.signIn(testAuthUserComplete);
      await pumpEventQueue();
      await h.fix();
      expect(h.sent(), hasLength(1), reason: 'never by itself');
      h.controller.shareFromThisPhone(_alert(_a));
      await pumpEventQueue();
      await h.fix();
      expect(h.sent(), hasLength(2));
    });
  });

  group('24 hours', () {
    test('counted from when the SOS was raised, not from the restart; '
        'opening the alert starts a new window', () async {
      final h = _Harness(store: _saved([_a]));
      h.sos.detailsById['501'] = _alert(_a);
      h.now = DateTime.utc(2026, 10, 21, 8, 59);
      await h.start();
      await h.fix(after: const Duration(seconds: 30));
      expect(h.sent(), hasLength(1));

      await h.fix(after: const Duration(seconds: 30)); // 24 h.
      expect(h.sent(), hasLength(1));
      expect(h.device.activeListeners, 0);
      expect(h.status(), SosSharingStatus.windowEnded);

      h.controller.alertOpened(_a);
      await pumpEventQueue();
      final reopened = h.now;
      await h.fix();
      expect(h.sent(), hasLength(2));

      // Kept over a restart, and again 24 hours long.
      final again = _Harness(store: h.store)
        ..now = reopened.add(const Duration(hours: 23));
      again.sos.detailsById['501'] = _alert(_a);
      await again.start();
      await again.fix();
      expect(again.sent(), hasLength(1));
      await again.fix(after: const Duration(hours: 1));
      expect(again.status(), SosSharingStatus.windowEnded);
    });

    test('opening the alert inside the window changes nothing', () async {
      final h = _Harness();
      await h.start();
      await h.raise();
      h.controller.alertOpened(_a);
      await pumpEventQueue();
      expect(
        h.store.values,
        isNot(contains(SosLocationUploadController.storageKey(1))),
      );
    });

    testWidgets('ends by itself without another fix', (tester) async {
      final h = _Harness();
      h.container.listen(sosLocationUploadProvider, (_, _) {});
      h.controller.start();
      await tester.pump();
      h.own.remember(_alert(_a), userId: 1);
      await tester.pump();
      expect(h.device.activeListeners, 1);
      h.now = h.now.add(const Duration(hours: 24));
      await tester.pump(const Duration(hours: 24));
      expect(h.device.activeListeners, 0);
      h.container.dispose();
    });
  });

  group('answers', () {
    test('409: over for that alert, and the alert is rechecked', () async {
      final h = _Harness();
      await h.start();
      await h.raise();
      h.now = h.now.add(const Duration(minutes: 1));
      h.remote.uploadAnswers['501'] = [_conflict];
      h.sos.detailsById['501'] = _alert(_a, status: SosStatus.resolved);
      await h.fix();
      expect(h.sos.detailCalls, ['501']);
      expect(h.container.read(ownActiveSosProvider), isEmpty);
      expect(h.device.activeListeners, 0);
    });

    test('409 seconds after the trigger: still never sent again', () async {
      final h = _Harness();
      await h.start();
      await h.raise();
      h.remote.uploadAnswers['501'] = [_conflict];
      await h.fix(after: const Duration(seconds: 5));
      await h.fix();
      expect(h.sent(), hasLength(1));
      expect(h.device.activeListeners, 0);
    });

    for (final (name, error) in [('403', _forbidden), ('404', _notFound)]) {
      test('$name and the alert is gone: stopped', () async {
        final h = _Harness();
        await h.start();
        await h.raise();
        h.now = h.now.add(const Duration(minutes: 1));
        h.remote.uploadAnswers['501'] = [error];
        h.sos.detailsErrorById['501'] = error;
        await h.fix();
        expect(h.device.activeListeners, 0);
        expect(h.state.alerts, isEmpty);
      });
    }

    test('403 with the alert still active: this phone is not registered; '
        'tried every minute, or at once after a fix', () async {
      final h = _Harness();
      await h.start();
      await h.raise();
      h.remote.uploadAnswers['501'] = [_forbidden, _forbidden];
      await h.fix();
      expect(h.status(), SosSharingStatus.deviceNotRegistered);
      await h.fix();
      await h.fix();
      expect(h.sent(), hasLength(1));
      await h.fix();
      expect(h.sent(), hasLength(2));
      expect(h.device.listenCount, 1);

      await h.controller.recheckAccess(); // After "Register again".
      await h.fix();
      expect(h.sent(), hasLength(3));
      expect(h.status(), SosSharingStatus.sharing);
    });

    test('404 with the alert still active: waits 5 minutes', () async {
      final h = _Harness();
      await h.start();
      await h.raise();
      h.remote.uploadAnswers['501'] = [_notFound];
      await h.fix();
      await h.fix(after: const Duration(minutes: 4));
      expect(h.sent(), hasLength(1));
      await h.fix(after: const Duration(minutes: 1));
      expect(h.sent(), hasLength(2));
    });

    test('422: that fix is dropped; the third in a row asks to check the '
        'clock; setting it back works at once', () async {
      final h = _Harness();
      await h.start();
      await h.raise();
      const refused = ValidationException('no');
      h.remote.uploadAnswers['501'] = [refused, refused, refused];
      final first = await h.fix();
      await h.fix();
      expect(h.status(), SosSharingStatus.starting);
      await h.fix();
      expect(h.status(), SosSharingStatus.checkClock);
      expect(h.sent().where((latitude) => latitude == first), hasLength(1));

      h.now = h.now.subtract(const Duration(hours: 1));
      await h.fix(after: const Duration(seconds: 10));
      expect(h.sent(), hasLength(4));
      expect(h.status(), SosSharingStatus.sharing);
    });

    test('429: waits as long as asked, else a minute; the network coming '
        'back does not shorten it', () async {
      final h = _Harness();
      await h.start();
      await h.raise();
      h.remote.uploadAnswers['501'] = [
        const ServerException('429', statusCode: 429, retryAfterSeconds: 90),
        const ServerException('429', statusCode: 429),
      ];
      await h.fix();
      h.network.set(true);
      await h.fix(after: const Duration(seconds: 80));
      expect(h.sent(), hasLength(1));
      await h.fix(after: const Duration(seconds: 10));
      expect(h.sent(), hasLength(2));
      await h.fix(after: const Duration(seconds: 50));
      expect(h.sent(), hasLength(2));
      await h.fix(after: const Duration(seconds: 10));
      expect(h.sent(), hasLength(3));
    });

    test('401: signed out and stopped; the alert stays saved', () async {
      final h = _Harness();
      await h.start();
      await h.raise();
      h.remote.uploadAnswers['501'] = [_unauthenticated];
      await h.fix();
      expect(h.session.expired, 1);
      expect(h.device.activeListeners, 0);
      expect(h.store.values, contains(OwnActiveSosController.storageKey(1)));
    });

    test('a 401 for the previous account does not sign out the next', () async {
      final h = _Harness();
      await h.start();
      await h.raise();
      final gate = h.remote.uploadGates['501'] = Completer<void>();
      h.remote.uploadAnswers['501'] = [_unauthenticated];
      await h.fix();
      await h.logout();
      h.session.signIn(_otherUser);
      gate.complete();
      await pumpEventQueue();
      expect(h.session.expired, 0);
    });

    test('offline, timeouts and 5xx: 10, 20, 40, then 60 s; the network '
        'coming back ends the wait; old fixes are not resent', () async {
      final h = _Harness();
      await h.start();
      await h.raise();
      h.remote.uploadAnswers['501'] = [
        const NetworkException('offline'),
        const RequestTimeoutException('slow'),
        const ServerException('500', statusCode: 500),
        const NetworkException('offline'),
        const NetworkException('offline'),
      ];
      await h.fix();
      expect(h.status(), SosSharingStatus.cannotSend);
      var count = 1;
      for (final wait in [10, 20, 40, 60]) {
        await h.fix(after: Duration(seconds: wait - 5));
        expect(h.sent(), hasLength(count), reason: 'before $wait s');
        await h.fix(after: const Duration(seconds: 5));
        expect(h.sent(), hasLength(++count), reason: 'after $wait s');
      }
      h.network.set(true);
      await pumpEventQueue();
      await h.fix(after: const Duration(seconds: 10));
      expect(h.sent(), hasLength(6));
      expect(h.sent().toSet(), hasLength(6));
      expect(h.status(), SosSharingStatus.sharing);
    });
  });

  group('location errors', () {
    test('GPS switched off, then on: resumes on return to the app', () async {
      final h = _Harness();
      await h.start();
      await h.raise();
      h.device
        ..access = _gpsOff
        ..fail(_refused);
      await pumpEventQueue();
      expect(h.status(), SosSharingStatus.locationOff);
      expect(h.device.activeListeners, 0);

      h.device.access = grantedPrecise;
      await h.leaveApp();
      await h.returnToApp();
      await h.fix();
      expect(h.sent(), hasLength(1));
    });

    test('permission taken away: says so', () async {
      final h = _Harness();
      await h.start();
      await h.raise();
      h.device.fail(
        const LocationAccessLostException(LocationAccessStatus.denied),
      );
      await pumpEventQueue();
      expect(h.status(), SosSharingStatus.permissionDenied);
    });

    test(
      'the fused source refused: GPS source; refused too: blocked',
      () async {
        final h = _Harness();
        await h.start();
        h.device.failNextListens.add(_refused);
        await h.raise();
        expect(h.device.streamSources, [false, true]);
        await h.fix();
        expect(h.sent(), hasLength(1));

        h.device.fail(_refused);
        await pumpEventQueue();
        expect(h.status(), SosSharingStatus.settingsBlocked);
      },
    );

    testWidgets('any other error: listens again after 10 s', (tester) async {
      final h = _Harness();
      h.container.listen(sosLocationUploadProvider, (_, _) {});
      h.controller.start();
      await tester.pump();
      h.own.remember(_alert(_a), userId: 1);
      await tester.pump();
      h.device.fail(StateError('boom'));
      await tester.pump();
      expect(h.device.activeListeners, 0);
      await tester.pump(const Duration(seconds: 10));
      await tester.pump();
      expect(h.device.activeListeners, 1);
      h.container.dispose();
    });

    test('no first fix: listens again once', () async {
      final h = _Harness(firstFixTimeout: const Duration(milliseconds: 20));
      await h.start();
      await h.raise();
      expect(h.device.listenCount, 1);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(h.device.listenCount, 2);
    });
  });

  // The real controllers of both features on one shared stream.
  group('next to normal sharing', () {
    Future<_Harness> both({required bool normalFirst}) async {
      final h = _Harness();
      h.normal.start();
      await h.start();
      if (normalFirst) await h.normal.enable();
      await h.raise();
      if (!normalFirst) await h.normal.enable();
      await pumpEventQueue();
      return h;
    }

    for (final normalFirst in [true, false]) {
      final order = normalFirst ? 'normal first' : 'SOS first';

      test('$order: both send on one stream; the SOS ends, normal goes '
          'on', () async {
        final h = await both(normalFirst: normalFirst);
        await h.fix();
        expect(h.sent(), hasLength(1));
        expect(h.normalRemote.received, hasLength(1));
        expect(
          h.normalRemote.received.single.eventUuid,
          isNot(h.remote.uploads.single.update.eventUuid),
        );

        h.own.forget(_a);
        await pumpEventQueue();
        await h.fix();
        expect(h.sent(), hasLength(1));
        expect(h.normalRemote.received, hasLength(2));
        expect(h.normalIsLive, isTrue);
        expect(h.device.listenCount, 1);
      });

      test('$order: normal turned off, the SOS goes on', () async {
        final h = await both(normalFirst: normalFirst);
        await h.fix();
        await h.normal.disable();
        await h.fix();
        expect(h.sent(), hasLength(2));
        expect(h.normalRemote.received, hasLength(1));
        expect(h.device.listenCount, 1);
      });

      test('$order: the fused source refused: both go on, on GPS', () async {
        final h = await both(normalFirst: normalFirst);
        h.device.fail(_refused);
        await pumpEventQueue();
        await h.fix();
        expect(h.normalIsLive, isTrue);
        expect(h.normalRemote.received, hasLength(1));
        expect(h.sent(), hasLength(1));
        expect(h.device.streamSources.last, isTrue);
        expect(h.device.activeListeners, 1);
      });

      test('$order: GPS off and on: both resume', () async {
        final h = await both(normalFirst: normalFirst);
        h.device
          ..access = _gpsOff
          ..fail(_refused);
        await pumpEventQueue();
        expect(h.normalIsLive, isFalse);
        h.device.access = grantedPrecise;
        await h.leaveApp();
        await h.returnToApp();
        await h.fix();
        expect(h.normalRemote.received, hasLength(1));
        expect(h.sent(), hasLength(1));
      });

      test(
        '$order: offline: normal queues, the SOS sends the newest',
        () async {
          final h = await both(normalFirst: normalFirst);
          h.normalRemote.nextSendErrors.add(const NetworkException('offline'));
          h.remote.uploadAnswers['501'] = [const NetworkException('offline')];
          await h.fix();
          h.network.set(true);
          await pumpEventQueue();
          expect(h.normalRemote.received, hasLength(1));
          final newest = await h.fix();
          expect(h.sent(), hasLength(2));
          expect(h.sent().last, newest);
        },
      );

      test('$order: logout stops both', () async {
        final h = await both(normalFirst: normalFirst);
        await h.fix();
        await h.logout();
        expect(h.device.activeListeners, 0);
        await h.fix();
        expect(h.sent(), hasLength(1));
        expect(h.normalRemote.received, hasLength(1));
      });
    }
  });

  test('a stopped choice survives being saved', () {
    final choice = SosSharingChoice.fromJson(
      (jsonDecode(jsonEncode(_stopped(_a).toJson())) as Map)
          .cast<String, dynamic>(),
    );
    expect(choice.key, _a);
    expect(choice.stoppedByUser, isTrue);
    expect(choice.windowStartedAt, isNull);
  });
}
