// Phase 2 offline synchronisation, against fakes only: an in-memory queue
// with the SQLite store's rules, a scriptable server and network signal.
// No request leaves the process and no account is touched.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/features/auth/domain/auth_user.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_state.dart';
import 'package:eyye24_app/features/auth/presentation/providers/logout_hooks.dart';
import 'package:eyye24_app/features/location/domain/location_update.dart';
import 'package:eyye24_app/features/location/domain/queued_location_event.dart';
import 'package:eyye24_app/features/location/presentation/providers/location_providers.dart';
import 'package:eyye24_app/features/location/presentation/providers/location_sync_controller.dart';
import 'package:eyye24_app/features/location/presentation/providers/location_sync_state.dart';

import '../../support/demo_test_doubles.dart';
import '../auth/test_doubles.dart';
import 'location_test_doubles.dart';

const _otherUser = AuthUser(id: 2, mobile: '+919800000002', name: 'Other');

class _Session extends AuthSessionController {
  int expired = 0;

  @override
  AuthSessionState build() => const AuthSessionState(
    status: AuthSessionStatus.authenticated,
    user: testAuthUserComplete,
    isProfileComplete: true,
  );

  void signInAs(AuthUser user) => state = AuthSessionState(
    status: AuthSessionStatus.authenticated,
    user: user,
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

/// One app process. [queue] can be shared between two harnesses to model
/// the process being killed and recreated with the same database.
class _App {
  _App({
    FakeLocationQueueStore? queue,
    FakeLocationRemoteDataSource? remote,
    this.batchSize = 50,
  }) : queue = queue ?? FakeLocationQueueStore(),
       remote = remote ?? FakeLocationRemoteDataSource() {
    container = ProviderContainer(
      overrides: [
        ...liveLocationOverrides(
          remote: this.remote,
          queue: this.queue,
          connectivity: network,
          clock: () => now,
          syncConfig: LocationSyncConfig(batchSize: batchSize),
          isDeviceRegistered: () => registered,
        ),
        authSessionProvider.overrideWith(() => session),
        localStoreProvider.overrideWithValue(FakeLocalStore()),
      ],
    );
  }

  final FakeLocationQueueStore queue;
  final FakeLocationRemoteDataSource remote;
  final network = FakeConnectivitySignal();
  final session = _Session();
  final int batchSize;
  bool registered = true;
  late final ProviderContainer container;
  DateTime now = DateTime.utc(2026, 11, 19, 12);
  int _seq = 0;

  LocationSyncController get sync =>
      container.read(locationSyncControllerProvider.notifier);
  LocationSyncState get state => container.read(locationSyncControllerProvider);

  Future<void> start() async {
    sync.start();
    await pumpEventQueue();
  }

  /// A fix captured at [now] (or [at]), with a fresh event uuid.
  LocationUpdate fix({DateTime? at}) => LocationUpdate(
    deviceId: 'eyye24-android-test',
    eventUuid: 'evt-${_seq++}',
    latitude: 28.4089,
    longitude: 77.3178,
    accuracy: 9,
    speed: 1.2,
    heading: 90,
    batteryLevel: 80,
    recordedAt: at ?? now,
  );

  Future<void> capture({
    int count = 1,
    Duration spacing = Duration.zero,
  }) async {
    for (var i = 0; i < count; i++) {
      await sync.capture(fix());
      now = now.add(spacing);
    }
    await pumpEventQueue();
  }

  /// Captures [count] events while the server is unreachable.
  Future<void> captureOffline(int count) async {
    for (var i = 0; i < count; i++) {
      remote.nextSendErrors.add(const NetworkException('offline'));
      await sync.capture(fix());
      now = now.add(const Duration(seconds: 45));
      await pumpEventQueue();
    }
    remote.nextSendErrors.clear();
  }

  Set<String> get receivedUuids => {
    for (final e in remote.received) e.eventUuid,
  };
}

void main() {
  group('A. local queue', () {
    test('every accepted fix is persisted before any upload attempt, with '
        'its original uuid and UTC time', () async {
      final app = _App();
      addTearDown(app.container.dispose);
      await app.start();
      app.remote.sendGate = Completer<void>(); // request in flight

      final fix = app.fix(at: DateTime.parse('2026-11-19T17:30:00+05:30'));
      await app.sync.capture(fix);
      await pumpEventQueue();

      final row = app.queue.rows.single;
      expect(row.eventUuid, fix.eventUuid);
      expect(row.recordedAt, DateTime.utc(2026, 11, 19, 12));
      expect(row.speed, 1.2);
      expect(row.heading, 90);
      expect(row.batteryLevel, 80);
      expect(app.remote.received, isEmpty, reason: 'still in flight');

      app.remote.sendGate!.complete();
      await pumpEventQueue();
      expect(app.queue.rows, isEmpty);
    });

    test('process killed mid-sync: the queue is recovered on restart and '
        'sent once, with the same uuids', () async {
      final queue = FakeLocationQueueStore();
      final first = _App(queue: queue);
      await first.start();
      first.remote.sendGate = Completer<void>(); // never answered
      await first.capture(count: 3, spacing: const Duration(seconds: 45));
      final uuids = {for (final r in queue.rows) r.eventUuid};
      first.container.dispose(); // process death

      final second = _App(queue: queue);
      addTearDown(second.container.dispose);
      second.now = first.now.add(const Duration(minutes: 10));
      await second.start();

      expect(queue.rows, isEmpty);
      expect(second.receivedUuids, uuids);
    });
  });

  group('B. network', () {
    for (final (label, error) in [
      ('no internet', const NetworkException('offline') as Object),
      ('timeout', const RequestTimeoutException('timeout')),
      ('server 500', const ServerException('boom', statusCode: 500)),
      ('server 503', const ServerException('down', statusCode: 503)),
    ]) {
      test(
        '$label: kept, retry scheduled with backoff, nothing lost',
        () async {
          final app = _App();
          addTearDown(app.container.dispose);
          await app.start();
          app.remote.nextSendErrors.add(error);

          await app.capture();

          expect(app.queue.rows, hasLength(1));
          expect(app.queue.rows.single.attempts, 1);
          expect(app.state.phase, SyncPhase.waitingToRetry);
          expect(
            app.state.nextRetryAt,
            app.now.add(const Duration(seconds: 5)),
          );
          expect(app.state.lastSuccessAt, isNull);
        },
      );
    }

    test('backoff doubles per failure and is capped; new fixes during the '
        'backoff are queued, not sent', () async {
      final app = _App();
      addTearDown(app.container.dispose);
      await app.start();
      final start = app.now;
      app.remote.nextSendErrors.addAll(
        List.filled(10, const NetworkException('offline')),
      );

      await app.capture();
      expect(app.state.nextRetryAt, start.add(const Duration(seconds: 5)));
      await app.capture(); // during backoff: queued only
      expect(app.remote.nextSendErrors, hasLength(9), reason: 'no request');

      final delays = <Duration>[];
      for (var i = 0; i < 8; i++) {
        app.now = app.state.nextRetryAt!;
        await app.sync.syncNow();
        delays.add(app.state.nextRetryAt!.difference(app.now));
      }
      expect(delays.take(4).map((d) => d.inSeconds), [10, 20, 40, 80]);
      expect(delays.last, const Duration(minutes: 5), reason: 'capped');
      expect(app.queue.rows, hasLength(2));
    });

    test(
      'connection restored: sends at once (backoff reset), oldest first',
      () async {
        final app = _App();
        addTearDown(app.container.dispose);
        await app.start();
        await app.captureOffline(3);
        expect(app.queue.rows, hasLength(3));

        app.network.set(true);
        await pumpEventQueue();

        expect(app.queue.rows, isEmpty);
        expect(app.remote.batches.single.map((e) => e.eventUuid), [
          'evt-0',
          'evt-1',
          'evt-2',
        ]);
        expect(app.state.phase, SyncPhase.idle);
        expect(app.state.lastSuccessAt, app.now);
      },
    );

    test('flapping connectivity never runs two syncs at once', () async {
      final app = _App();
      addTearDown(app.container.dispose);
      await app.start();
      await app.captureOffline(5);
      app.remote.sendGate = Completer<void>();

      for (var i = 0; i < 6; i++) {
        app.network.set(i.isEven);
        app.network.set(true);
      }
      await pumpEventQueue();
      expect(app.remote.maxInFlight, 1);

      app.remote.sendGate!.complete();
      await pumpEventQueue();
      expect(app.queue.rows, isEmpty);
      expect(app.remote.maxInFlight, 1);
      expect(app.remote.received, hasLength(5), reason: 'no duplicates');
    });
  });

  group('C. batch upload', () {
    test('a backlog goes in bounded, chronological batches; a lone fresh '
        'event uses the live endpoint', () async {
      final app = _App(batchSize: 2);
      addTearDown(app.container.dispose);
      await app.start();
      await app.captureOffline(5);

      app.network.set(true);
      await pumpEventQueue();

      // 5 events, batches of 2: two batches, then the last (newest, under
      // 2 min old) alone through the live endpoint — still in order.
      expect(app.remote.batches.map((b) => b.length), [2, 2]);
      final order = [for (final e in app.remote.received) e.recordedAt];
      expect(order, hasLength(5));
      expect(order, [...order]..sort());
      expect(app.remote.received.last.eventUuid, 'evt-4');

      await app.capture(); // online, nothing pending: live path
      expect(app.remote.uploads.last.eventUuid, 'evt-5');
    });

    test('events recorded out of insertion order are still sent oldest '
        'first', () async {
      final app = _App();
      addTearDown(app.container.dispose);
      await app.start();
      final t = app.now;
      app.remote.nextSendErrors.addAll([
        const NetworkException('x'),
        const NetworkException('x'),
      ]);
      await app.sync.capture(app.fix(at: t.add(const Duration(minutes: 2))));
      await app.sync.capture(app.fix(at: t));
      await pumpEventQueue();
      app.remote.nextSendErrors.clear();

      app.network.set(true);
      await pumpEventQueue();
      expect(app.remote.batches.single.map((e) => e.recordedAt), [
        t,
        t.add(const Duration(minutes: 2)),
      ]);
    });

    test('one invalid event in a batch: split until isolated; the valid '
        'ones are acknowledged, the invalid one kept as rejected', () async {
      final app = _App();
      addTearDown(app.container.dispose);
      await app.start();
      await app.captureOffline(4);
      app.remote.invalidEventUuids.add('evt-2');

      app.network.set(true);
      await pumpEventQueue();

      expect(app.receivedUuids, {'evt-0', 'evt-1', 'evt-3'});
      final left = app.queue.rows.single;
      expect(left.eventUuid, 'evt-2');
      expect(left.state, QueuedEventState.rejected);
      expect(left.lastError, 'validation');
      expect(app.state.rejectedCount, 1);
      expect(app.state.pendingCount, 0);

      // Rejected events are never sent again.
      app.remote.batches.clear();
      await app.sync.syncNow(force: true);
      expect(app.remote.batches, isEmpty);
    });

    test('lost response after the server stored the batch: the retry sends '
        'the SAME uuids (backend can de-duplicate), never new ones', () async {
      final app = _App();
      addTearDown(app.container.dispose);
      await app.start();
      await app.captureOffline(3);
      app.remote.nextSendErrors.add(const LostResponse());

      app.network.set(true);
      await pumpEventQueue();
      expect(app.queue.rows, hasLength(3), reason: 'no acknowledgement');

      app.network.set(true);
      await pumpEventQueue();
      expect(app.queue.rows, isEmpty);
      final uuids = [for (final e in app.remote.received) e.eventUuid];
      expect(uuids, ['evt-0', 'evt-1', 'evt-2', 'evt-0', 'evt-1', 'evt-2']);
      expect(uuids.toSet(), hasLength(3));
    });

    test('413 payload too large: the batch size is halved', () async {
      final app = _App(batchSize: 4);
      addTearDown(app.container.dispose);
      await app.start();
      await app.captureOffline(4);
      app.remote.nextSendErrors.add(
        const ServerException('Too large', statusCode: 413),
      );

      app.remote.batchAttempts.clear();
      app.network.set(true);
      await pumpEventQueue();

      expect(app.remote.batchAttempts.map((b) => b.length), [4, 2, 2]);
      expect(app.queue.rows, isEmpty);
    });

    test('429: waits at least retry_after', () async {
      final app = _App();
      addTearDown(app.container.dispose);
      await app.start();
      app.remote.nextSendErrors.add(
        const ServerException(
          'Too many',
          statusCode: 429,
          retryAfterSeconds: 120,
        ),
      );
      await app.capture();
      expect(app.state.nextRetryAt, app.now.add(const Duration(seconds: 120)));
    });

    test('device not registered: nothing sent, kept, retried later', () async {
      final app = _App()..registered = false;
      addTearDown(app.container.dispose);
      await app.start();
      await app.capture();
      expect(app.remote.received, isEmpty);
      expect(app.queue.rows, hasLength(1));

      app.registered = true;
      app.network.set(true);
      await pumpEventQueue();
      expect(app.queue.rows, isEmpty);
    });
  });

  group('D. authentication and accounts', () {
    test('401: sync pauses (no repeated requests), the session ends, the '
        'queue stays with that user', () async {
      final app = _App();
      addTearDown(app.container.dispose);
      await app.start();
      app.remote.nextSendErrors.add(
        const UnauthorizedException('Unauthenticated.', statusCode: 401),
      );

      await app.capture();
      expect(app.session.expired, 1);
      expect(app.queue.rows, hasLength(1));
      expect(app.queue.rows.single.userId, 1);

      final sentBefore = app.remote.received.length;
      app.network.set(true);
      await pumpEventQueue();
      await app.sync.syncNow(force: true);
      expect(app.remote.received.length, sentBefore, reason: 'paused');
    });

    test('after an expiry, the SAME user signing in again sends their saved '
        'events', () async {
      final app = _App();
      addTearDown(app.container.dispose);
      await app.start();
      app.remote.nextSendErrors.add(
        const UnauthorizedException('Unauthenticated.', statusCode: 401),
      );
      await app.capture();

      app.session.signInAs(testAuthUserComplete);
      await pumpEventQueue();
      expect(app.queue.rows, isEmpty);
      expect(app.remote.received, hasLength(1));
    });

    test('another account signing in never sends the previous user\'s '
        'events', () async {
      final app = _App();
      addTearDown(app.container.dispose);
      await app.start();
      await app.captureOffline(2); // user 1

      app.session.signOut();
      await pumpEventQueue();
      app.session.signInAs(_otherUser);
      await pumpEventQueue();
      app.network.set(true);
      await pumpEventQueue();

      expect(app.remote.received, isEmpty);
      expect(app.queue.rows.map((r) => r.userId).toSet(), {1});
      expect(app.state.pendingCount, 0, reason: 'user 2 sees none');

      await app.capture(); // user 2's own event
      expect(app.remote.received.single.eventUuid, 'evt-2');
      expect(app.queue.rows.map((r) => r.userId).toSet(), {1});
    });

    test('explicit logout deletes that user\'s unsent events (approved '
        'policy)', () async {
      final app = _App();
      addTearDown(app.container.dispose);
      await app.start();
      await app.captureOffline(3);

      await app.container.read(logoutHooksProvider).runAll();
      app.session.signOut();
      await pumpEventQueue();

      expect(app.queue.rows, isEmpty);
      expect(app.remote.received, isEmpty);
    });
  });

  group('F. privacy', () {
    test('Stop sharing discards unsent events at once (approved policy) and '
        'nothing more is sent', () async {
      final app = _App();
      addTearDown(app.container.dispose);
      await app.start();
      await app.captureOffline(4);

      await app.sync.discardForPrivacy();
      expect(app.queue.rows, isEmpty);
      expect(app.state.pendingCount, 0);

      app.network.set(true);
      await pumpEventQueue();
      expect(app.remote.received, isEmpty);
    });

    test('Stop during an in-flight batch: its late acknowledgement cannot '
        'resurrect anything, and no further batch is sent', () async {
      final app = _App(batchSize: 2);
      addTearDown(app.container.dispose);
      await app.start();
      await app.captureOffline(4);
      app.remote.sendGate = Completer<void>();
      app.network.set(true);
      await pumpEventQueue();

      await app.sync.discardForPrivacy();
      app.remote.sendGate!.complete();
      await pumpEventQueue();

      expect(app.queue.rows, isEmpty);
      expect(app.remote.batches, hasLength(1), reason: 'no second batch');
    });
  });

  group('G. storage', () {
    test(
      'queue full: new events refused and reported; older ones kept',
      () async {
        final app = _App(queue: FakeLocationQueueStore(maxEvents: 2));
        addTearDown(app.container.dispose);
        await app.start();
        await app.captureOffline(2);

        app.remote.nextSendErrors.add(const NetworkException('offline'));
        final result = await app.sync.capture(app.fix());
        expect(result, CaptureResult.queueFull);
        expect(app.state.storageIssue, StorageIssue.full);
        expect(app.queue.rows.map((r) => r.eventUuid), ['evt-0', 'evt-1']);
      },
    );

    test('database write failure: reported, and one direct upload is tried '
        'so a live location isn\'t lost while online', () async {
      final app = _App();
      addTearDown(app.container.dispose);
      await app.start();
      app.queue.failWrites = true;

      final result = await app.sync.capture(app.fix());
      await pumpEventQueue();

      expect(result, CaptureResult.storageError);
      expect(app.state.storageIssue, StorageIssue.unavailable);
      expect(app.remote.uploads, hasLength(1));
    });

    test(
      'expired rejected events are purged on start; pending never are',
      () async {
        final queue = FakeLocationQueueStore();
        final first = _App(queue: queue);
        await first.start();
        await first.captureOffline(2);
        final rejectedId = queue.rows.first.id!;
        await queue.markRejected([rejectedId], 'validation', first.now);
        first.container.dispose();

        final later = _App(queue: queue)
          ..now = first.now.add(const Duration(days: 8));
        later.remote.nextSendErrors.add(const NetworkException('offline'));
        addTearDown(later.container.dispose);
        await later.start();

        expect(queue.rows.map((r) => r.eventUuid), ['evt-1']);
      },
    );
  });

  group('production audit fixes', () {
    test('B3: a request that FAILS after Stop leaves no backoff, retry or '
        'counters behind for the next session', () async {
      final app = _App();
      addTearDown(app.container.dispose);
      await app.start();
      await app.captureOffline(3);
      app.remote.sendGate = Completer<void>();
      app.remote.nextSendErrors.add(const NetworkException('offline'));
      app.network.set(true);
      await pumpEventQueue();

      await app.sync.discardForPrivacy();
      app.remote.sendGate!.complete();
      await pumpEventQueue();

      expect(app.state.phase, SyncPhase.idle);
      expect(app.state.nextRetryAt, isNull);
      expect(app.state.rejectedCount, 0);

      // Sharing started again: the first new location goes out at once.
      app.remote.sendGate = null;
      await app.capture();
      expect(app.remote.uploads.single.eventUuid, 'evt-3');
    });

    test('B4: a 422 on device_id refuses the REQUEST, not the events — they '
        'stay pending (never rejected) and the device is re-checked', () async {
      final app = _App();
      addTearDown(app.container.dispose);
      await app.start();
      await app.captureOffline(3);
      app.remote.nextSendErrors.add(
        const ValidationException(
          'The selected device id is invalid.',
          fieldErrors: {
            'device_id': ['The selected device id is invalid.'],
          },
        ),
      );
      app.network.set(true);
      await pumpEventQueue();

      expect(app.queue.rows, hasLength(3));
      expect(
        app.queue.rows.every((r) => r.state == QueuedEventState.pending),
        isTrue,
      );
      expect(app.state.rejectedCount, 0);
      expect(app.state.phase, SyncPhase.waitingToRetry);

      // Next attempt (device re-registered by then): all three delivered.
      app.network.set(true);
      await pumpEventQueue();
      expect(app.queue.rows, isEmpty);
      expect(app.remote.received, hasLength(3));
    });

    test('B4: Laravel item errors (locations.N.field) reject exactly those '
        'events; the others are sent', () async {
      final app = _App();
      addTearDown(app.container.dispose);
      await app.start();
      await app.captureOffline(4);
      app.remote.nextSendErrors.add(
        const ValidationException(
          'The given data was invalid.',
          fieldErrors: {
            'locations.1.latitude': ['The latitude field is required.'],
            'locations.3.recorded_at': ['The recorded at is not a date.'],
          },
        ),
      );

      app.network.set(true);
      await pumpEventQueue();

      expect(app.receivedUuids, {'evt-0', 'evt-2'});
      expect(
        {
          for (final r in app.queue.rows)
            if (r.state == QueuedEventState.rejected) r.eventUuid,
        },
        {'evt-1', 'evt-3'},
      );
    });

    test('B4: a 422 on "locations" (e.g. a max-items rule) halves the batch '
        'instead of rejecting events', () async {
      final app = _App(batchSize: 4);
      addTearDown(app.container.dispose);
      await app.start();
      await app.captureOffline(4);
      app.remote.nextSendErrors.add(
        const ValidationException(
          'Too many.',
          fieldErrors: {
            'locations': ['The locations may not have more than 2 items.'],
          },
        ),
      );
      app.remote.batchAttempts.clear();

      app.network.set(true);
      await pumpEventQueue();

      expect(app.remote.batchAttempts.map((b) => b.length), [4, 2, 2]);
      expect(app.queue.rows, isEmpty);
      expect(app.state.rejectedCount, 0);
    });
  });
}
