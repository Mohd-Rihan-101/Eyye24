import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_state.dart';
import 'package:eyye24_app/features/auth/presentation/providers/logout_hooks.dart';
import 'package:eyye24_app/features/location/domain/location_access.dart';
import 'package:eyye24_app/features/location/domain/location_tracking_status.dart';
import 'package:eyye24_app/features/location/presentation/providers/location_sync_controller.dart';
import 'package:eyye24_app/features/location/presentation/providers/location_sync_state.dart';
import 'package:eyye24_app/features/location/presentation/providers/location_tracking_controller.dart';
import 'package:eyye24_app/features/location/presentation/providers/location_tracking_state.dart';

import '../../support/demo_test_doubles.dart';
import '../auth/test_doubles.dart';
import 'location_test_doubles.dart';

/// A session the test can sign out; `expireSession` (401) signs out too.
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

  @override
  Future<void> expireSession() async {
    expired++;
    signOut();
  }
}

class _Harness {
  _Harness({
    LocationTrackingStatus? status,
    LocationAccess access = grantedPrecise,
    LocationAccess? afterRequest,
    bool deviceRegistered = true,
    Map<String, String>? stored,
    Duration? firstFixTimeout,
  }) : remote = FakeLocationRemoteDataSource(
         status:
             status ??
             const LocationTrackingStatus(
               trackingEnabled: false,
               sharingEnabled: true,
               historyEnabled: false,
             ),
       ),
       device = FakeDeviceLocationService(
         access: access,
         afterRequest: afterRequest,
       ),
       store = FakeLocalStore() {
    store.values.addAll(stored ?? {});
    container = ProviderContainer(
      overrides: [
        ...liveLocationOverrides(
          remote: remote,
          device: device,
          info: info,
          deviceRegistered: deviceRegistered,
          clock: () => now,
          firstFixTimeout: firstFixTimeout,
          queue: queue,
          connectivity: network,
          isDeviceRegistered: registered,
        ),
        authSessionProvider.overrideWith(() => session),
        localStoreProvider.overrideWithValue(store),
      ],
    );
  }

  final FakeLocationRemoteDataSource remote;
  final FakeDeviceLocationService device;
  final info = FakeDeviceInfo();
  final FakeLocalStore store;
  final queue = FakeLocationQueueStore();
  final network = FakeConnectivitySignal();
  bool Function()? registered;
  final session = _Session();
  late final ProviderContainer container;
  DateTime now = DateTime.utc(2026, 11, 16, 12);

  LocationTrackingController get controller =>
      container.read(locationTrackingControllerProvider.notifier);
  LocationTrackingState get state =>
      container.read(locationTrackingControllerProvider);
  LocationSyncState get sync => container.read(locationSyncControllerProvider);
  LocationSyncController get syncer =>
      container.read(locationSyncControllerProvider.notifier);

  Future<void> start() async {
    controller.start();
    await pumpEventQueue();
  }

  /// A real-looking fix at [now], [northMeters] north of a fixed point.
  void fix({double northMeters = 0, bool mocked = false}) {
    device.emit(
      DeviceFix(
        latitude: 28.4089 + northMeters / 111000,
        longitude: 77.3178,
        accuracy: 8,
        timestamp: now,
        isMocked: mocked,
      ),
    );
  }

  void advance(Duration by) => now = now.add(by);
}

const _consentKey = 'eyye24_location_consent_1';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('enable', () {
    test('permission denied: nothing is sent to the backend', () async {
      final h = _Harness(
        access: const LocationAccess(LocationAccessStatus.denied),
      );
      addTearDown(h.container.dispose);
      await h.start();

      final result = await h.controller.enable();

      expect(result, TrackingActionResult.permissionDenied);
      expect(h.device.requestCount, 1);
      expect(h.remote.statusPatches, isEmpty);
      expect(h.device.listenCount, 0);
      expect(h.state.isRunning, isFalse);
    });

    test('permanently denied / location services off are reported', () async {
      final forever = _Harness(
        access: const LocationAccess(LocationAccessStatus.deniedForever),
      );
      addTearDown(forever.container.dispose);
      await forever.start();
      expect(
        await forever.controller.enable(),
        TrackingActionResult.permissionDeniedForever,
      );

      final off = _Harness(
        access: const LocationAccess(LocationAccessStatus.serviceDisabled),
      );
      addTearDown(off.container.dispose);
      await off.start();
      expect(
        await off.controller.enable(),
        TrackingActionResult.serviceDisabled,
      );
      expect(off.remote.statusPatches, isEmpty);
    });

    test('an unregistered device is not enabled', () async {
      final h = _Harness(deviceRegistered: false);
      addTearDown(h.container.dispose);
      await h.start();

      expect(
        await h.controller.enable(),
        TrackingActionResult.deviceNotRegistered,
      );
      expect(h.remote.statusPatches, isEmpty);
      expect(h.state.actionError, isNotNull);
    });

    test('success: PATCH keeps sharing/history as the server has them, then '
        'one stream starts and consent is remembered', () async {
      final h = _Harness(
        access: const LocationAccess(LocationAccessStatus.denied),
        afterRequest: grantedPrecise,
      );
      addTearDown(h.container.dispose);
      await h.start();

      expect(await h.controller.enable(), TrackingActionResult.success);

      expect(h.remote.statusPatches.single, {
        'tracking_enabled': true,
        'sharing_enabled': true,
        'history_enabled': false,
      });
      expect(h.state.isSharingLive, isTrue);
      expect(h.device.listenCount, 1);
      expect(h.store.values[_consentKey], 'true');

      // A second enable (or a reconcile) never adds a second stream.
      await h.controller.enable();
      await h.controller.recheckAccess();
      expect(h.device.activeListeners, 1);
    });

    test('backend rejection never shows tracking as on', () async {
      final h = _Harness();
      addTearDown(h.container.dispose);
      await h.start();
      h.remote.patchError = const ServerException(
        'Tracking unavailable.',
        statusCode: 500,
      );

      expect(await h.controller.enable(), TrackingActionResult.failed);
      expect(h.state.isRunning, isFalse);
      expect(h.state.serverTrackingEnabled, isFalse);
      expect(h.device.listenCount, 0);
      expect(h.state.actionError, isNotNull);
      expect(h.store.values.containsKey(_consentKey), isFalse);
    });

    test(
      'a PATCH the server accepts but does not apply is a failure',
      () async {
        final h = _Harness();
        addTearDown(h.container.dispose);
        await h.start();
        h.remote.acceptPatch = false;

        expect(await h.controller.enable(), TrackingActionResult.failed);
        expect(h.state.isRunning, isFalse);
      },
    );
  });

  group('uploads', () {
    Future<_Harness> tracking() async {
      final h = _Harness();
      await h.start();
      await h.controller.enable();
      return h;
    }

    test('a real fix is uploaded with the registered device id, battery, a '
        'fresh event uuid and its own UTC time', () async {
      final h = await tracking();
      addTearDown(h.container.dispose);

      h.fix();
      await pumpEventQueue();

      final sent = h.remote.uploads.single;
      expect(sent.deviceId, 'eyye24-android-test');
      expect(sent.batteryLevel, 85);
      expect(sent.recordedAt, h.now);
      expect(sent.eventUuid, hasLength(36));
      // "Sent" is recorded only after the server acknowledged it, and the
      // acknowledged event leaves the queue.
      expect(h.sync.lastSuccessAt, h.now);
      expect(h.queue.rows, isEmpty);

      h.advance(const Duration(seconds: 15));
      h.fix(northMeters: 200);
      await pumpEventQueue();
      expect(h.remote.uploads, hasLength(2));
      expect(h.remote.uploads[1].eventUuid, isNot(sent.eventUuid));
    });

    test('throttled: foreground ~12 s, background ~45 s, stationary '
        'heartbeat', () async {
      final h = await tracking();
      addTearDown(h.container.dispose);

      h.fix();
      await pumpEventQueue();
      h.advance(const Duration(seconds: 5));
      h.fix(northMeters: 200);
      await pumpEventQueue();
      expect(h.remote.uploads, hasLength(1), reason: 'too soon');

      h.controller.onLifecycleChanged(AppLifecycleState.paused);
      h.advance(const Duration(seconds: 20));
      h.fix(northMeters: 400);
      await pumpEventQueue();
      expect(h.remote.uploads, hasLength(1), reason: 'background: 45 s');

      h.advance(const Duration(seconds: 30));
      h.fix(northMeters: 600);
      await pumpEventQueue();
      expect(h.remote.uploads, hasLength(2));

      // Not moving: nothing until the 3-minute heartbeat.
      h.advance(const Duration(minutes: 1));
      h.fix(northMeters: 602);
      await pumpEventQueue();
      expect(h.remote.uploads, hasLength(2));
      h.advance(const Duration(minutes: 2));
      h.fix(northMeters: 603);
      await pumpEventQueue();
      expect(h.remote.uploads, hasLength(3));
    });

    test('mock-location fixes are never sent', () async {
      final h = await tracking();
      addTearDown(h.container.dispose);
      h.fix(mocked: true);
      await pumpEventQueue();
      expect(h.remote.uploads, isEmpty);
    });

    test('offline (Phase 2): the fix is kept in the queue, tracking goes on, '
        'and it is sent when the connection is back', () async {
      final h = await tracking();
      addTearDown(h.container.dispose);
      h.remote.nextSendErrors.add(const NetworkException('offline'));

      h.fix();
      await pumpEventQueue();
      expect(h.remote.received, isEmpty);
      expect(h.queue.rows, hasLength(1), reason: 'not lost');
      expect(h.sync.phase, SyncPhase.waitingToRetry);
      expect(h.sync.lastSuccessAt, isNull, reason: 'never shown as sent');
      expect(h.state.isRunning, isTrue, reason: 'GPS continues offline');

      h.network.set(true);
      await pumpEventQueue();
      expect(h.remote.received, hasLength(1));
      expect(h.queue.rows, isEmpty);
      expect(h.sync.phase, SyncPhase.idle);
    });

    test('rejected because tracking was turned off elsewhere: status is '
        're-read and the stream stops', () async {
      final h = await tracking();
      addTearDown(h.container.dispose);
      h.remote.uploadError = const ValidationException('Tracking disabled.');
      h.remote.status = const LocationTrackingStatus(trackingEnabled: false);

      h.fix();
      await pumpEventQueue();

      expect(h.state.isRunning, isFalse);
      expect(h.device.activeListeners, 0);
    });

    test('401 on upload ends the session and stops tracking', () async {
      final h = await tracking();
      addTearDown(h.container.dispose);
      h.remote.uploadError = const UnauthorizedException(
        'Unauthenticated.',
        statusCode: 401,
      );

      h.fix();
      await pumpEventQueue();

      expect(h.session.expired, 1);
      expect(h.state.isRunning, isFalse);
      expect(h.device.activeListeners, 0);
    });
  });

  group('stop, pause, resume', () {
    test(
      'disable stops the stream at once, even if the server call fails',
      () async {
        final h = _Harness();
        addTearDown(h.container.dispose);
        await h.start();
        await h.controller.enable();
        h.remote.patchError = const NetworkException('offline');

        final result = await h.controller.disable();

        expect(result, TrackingActionResult.failed);
        expect(h.device.activeListeners, 0);
        expect(h.state.isRunning, isFalse);
        expect(h.state.actionError, contains('stopped on this phone'));
        expect(h.store.values.containsKey(_consentKey), isFalse);
      },
    );

    test('disable sends tracking_enabled false', () async {
      final h = _Harness();
      addTearDown(h.container.dispose);
      await h.start();
      await h.controller.enable();

      expect(await h.controller.disable(), TrackingActionResult.success);
      expect(h.remote.statusPatches.last['tracking_enabled'], isFalse);
      expect(h.state.serverTrackingEnabled, isFalse);
    });

    test('permission revoked while tracking pauses; returning with it '
        'restored resumes', () async {
      final h = _Harness();
      addTearDown(h.container.dispose);
      await h.start();
      await h.controller.enable();

      h.device.fail(
        const LocationAccessLostException(LocationAccessStatus.denied),
      );
      await pumpEventQueue();
      expect(h.state.isRunning, isFalse);
      expect(h.state.isPaused, isTrue);

      h.device.access = grantedPrecise;
      h.controller.onLifecycleChanged(AppLifecycleState.paused);
      h.controller.onLifecycleChanged(AppLifecycleState.resumed);
      await pumpEventQueue();
      expect(h.state.isSharingLive, isTrue);
      expect(h.device.activeListeners, 1);
    });

    test(
      'after a restart, tracking resumes only with this device\'s consent',
      () async {
        const enabled = LocationTrackingStatus(
          trackingEnabled: true,
          sharingEnabled: true,
          historyEnabled: false,
        );
        final consented = _Harness(
          status: enabled,
          stored: {_consentKey: 'true'},
        );
        addTearDown(consented.container.dispose);
        await consented.start();
        expect(consented.state.isSharingLive, isTrue);

        // On for the account (e.g. enabled on another phone), never chosen
        // here: nothing starts.
        final elsewhere = _Harness(status: enabled);
        addTearDown(elsewhere.container.dispose);
        await elsewhere.start();
        expect(elsewhere.state.isRunning, isFalse);
        expect(elsewhere.device.listenCount, 0);
      },
    );

    test('signing out stops tracking', () async {
      final h = _Harness();
      addTearDown(h.container.dispose);
      await h.start();
      await h.controller.enable();

      h.session.signOut();
      await pumpEventQueue();

      expect(h.device.activeListeners, 0);
      expect(h.state.isRunning, isFalse);
    });
  });

  group('audit fixes', () {
    test('a flag the server did not report is left out of the PATCH, never '
        'sent as false', () async {
      final h = _Harness(
        status: const LocationTrackingStatus(trackingEnabled: false),
      );
      addTearDown(h.container.dispose);
      await h.start();

      await h.controller.enable();

      expect(h.remote.statusPatches.single, {'tracking_enabled': true});
    });

    test(
      'a resumed session confirms device registration before uploading',
      () async {
        final h = _Harness(
          status: const LocationTrackingStatus(
            trackingEnabled: true,
            sharingEnabled: true,
            historyEnabled: false,
          ),
          stored: {_consentKey: 'true'},
          deviceRegistered: false,
        );
        addTearDown(h.container.dispose);
        await h.start();
        expect(h.state.isRunning, isTrue);

        h.fix();
        await pumpEventQueue();

        // Not sent to a device the backend doesn't know — but kept.
        expect(h.remote.received, isEmpty);
        expect(h.queue.rows, hasLength(1));
        expect(h.sync.phase, SyncPhase.waitingToRetry);
      },
    );

    test(
      'a single invalid event is kept as rejected (not retried, not '
      'deleted), the status is re-read, and later fixes still go out',
      () async {
        final h = _Harness(
          status: const LocationTrackingStatus(
            trackingEnabled: true,
            sharingEnabled: true,
            historyEnabled: false,
          ),
          stored: {_consentKey: 'true'},
        );
        addTearDown(h.container.dispose);
        await h.start();
        final statusReads = h.remote.statusFetches;
        h.remote.nextSendErrors.add(const ValidationException('Rejected.'));

        h.fix();
        await pumpEventQueue();
        expect(h.queue.rows.single.state.name, 'rejected');
        expect(h.sync.rejectedCount, 1);
        expect(h.remote.statusFetches, greaterThan(statusReads));
        expect(h.state.isRunning, isTrue, reason: 'server still says on');

        h.advance(const Duration(seconds: 13));
        h.fix(northMeters: 200);
        await pumpEventQueue();
        expect(h.remote.received, hasLength(1));
        expect(h.queue.rows, hasLength(1), reason: 'only the rejected one');
      },
    );

    test('no first fix: the stream is restarted once, then the problem is '
        'shown instead of a silent sharing', () async {
      final h = _Harness(firstFixTimeout: const Duration(milliseconds: 20));
      addTearDown(h.container.dispose);
      await h.start();
      await h.controller.enable();
      expect(h.device.listenCount, 1);

      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(h.device.listenCount, 2);
      expect(h.device.activeListeners, 1);
      expect(h.state.uploadError, isNull);

      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(h.device.listenCount, 2, reason: 'restarted only once');
      expect(h.state.uploadError, contains('No location has been received'));
    });

    test('a fix in time disarms the watchdog', () async {
      final h = _Harness(firstFixTimeout: const Duration(milliseconds: 20));
      addTearDown(h.container.dispose);
      await h.start();
      await h.controller.enable();
      h.fix();
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(h.device.listenCount, 1);
      expect(h.state.uploadError, isNull);
    });
  });

  group('"location services disabled" reported while location is on', () {
    const refused = LocationAccessLostException(
      LocationAccessStatus.serviceDisabled,
    );

    test(
      'fused provider refused (e.g. Google Location Accuracy off): one '
      'retry on the GPS LocationManager source, and its real fixes upload',
      () async {
        final h = _Harness();
        addTearDown(h.container.dispose);
        await h.start();
        h.device.failNextListens.add(refused);

        await h.controller.enable();
        await pumpEventQueue();

        expect(h.device.streamSources, [false, true]);
        expect(h.state.isSharingLive, isTrue);
        expect(h.state.access.status, LocationAccessStatus.granted);

        h.fix();
        await pumpEventQueue();
        expect(h.remote.uploads, hasLength(1));
      },
    );

    test('if the GPS source is refused too: an accurate "settings blocked" '
        'state, never "location services are off"', () async {
      final h = _Harness();
      addTearDown(h.container.dispose);
      await h.start();
      h.device.failNextListens.addAll([refused, refused]);

      await h.controller.enable();
      await pumpEventQueue();

      expect(h.device.streamSources, [false, true], reason: 'retried once');
      expect(h.state.isRunning, isFalse);
      expect(h.state.isPaused, isTrue);
      expect(h.state.access.status, LocationAccessStatus.settingsBlocked);
    });

    test('location really switched off: reported as off, no retry', () async {
      final h = _Harness();
      addTearDown(h.container.dispose);
      await h.start();
      await h.controller.enable();

      h.device.access = const LocationAccess(
        LocationAccessStatus.serviceDisabled,
      );
      h.device.fail(refused);
      await pumpEventQueue();

      expect(h.device.streamSources, [false]);
      expect(h.state.access.status, LocationAccessStatus.serviceDisabled);
      expect(h.state.isPaused, isTrue);
    });
  });

  group('production audit fixes (tracking side)', () {
    test('B2: a fix still being prepared when Stop is tapped never reaches '
        'the queue or the server', () async {
      final h = _Harness();
      addTearDown(h.container.dispose);
      await h.start();
      await h.controller.enable();
      h.info.batteryGate = Completer<void>(); // fix mid-preparation

      h.fix();
      await pumpEventQueue();
      await h.controller.disable();
      h.info.batteryGate!.complete();
      await pumpEventQueue();

      expect(h.queue.rows, isEmpty);
      expect(h.remote.received, isEmpty);
    });

    test('B2: the same race on logout', () async {
      final h = _Harness();
      addTearDown(h.container.dispose);
      await h.start();
      await h.controller.enable();
      h.info.batteryGate = Completer<void>();

      h.fix();
      await pumpEventQueue();
      await h.container.read(logoutHooksProvider).runAll();
      h.info.batteryGate!.complete();
      await pumpEventQueue();

      expect(h.queue.rows, isEmpty);
      expect(h.remote.received, isEmpty);
    });

    test('B5: tracking switched off elsewhere discards this phone\'s unsent '
        'locations (approved Stop policy)', () async {
      final h = _Harness();
      addTearDown(h.container.dispose);
      await h.start();
      await h.controller.enable();
      h.remote.nextSendErrors.add(const NetworkException('offline'));
      h.fix();
      await pumpEventQueue();
      expect(h.queue.rows, hasLength(1));

      // Stopped from another device / the web.
      h.remote.status = const LocationTrackingStatus(trackingEnabled: false);
      await h.controller.refreshStatus();
      await pumpEventQueue();

      expect(h.queue.rows, isEmpty);
      expect(h.state.isRunning, isFalse);
      h.network.set(true);
      await pumpEventQueue();
      expect(h.remote.received, isEmpty);
    });

    test(
      'B5: a status without tracking_enabled never discards anything',
      () async {
        final h = _Harness();
        addTearDown(h.container.dispose);
        await h.start();
        await h.controller.enable();
        h.remote.nextSendErrors.add(const NetworkException('offline'));
        h.fix();
        await pumpEventQueue();

        h.remote.status = const LocationTrackingStatus(isStale: true);
        await h.controller.refreshStatus();
        await pumpEventQueue();
        expect(h.queue.rows, hasLength(1));
      },
    );
  });
}
