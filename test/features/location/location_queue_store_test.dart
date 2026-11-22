// Real SQLite (sqflite_common_ffi) tests of the offline location queue.
// Each test uses its own temporary database file; nothing leaves the PC.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:eyye24_app/features/location/data/location_queue_store.dart';
import 'package:eyye24_app/features/location/domain/queued_location_event.dart';

QueuedLocationEvent event(
  String uuid, {
  int userId = 11,
  String deviceId = 'eyye24-android-a',
  required DateTime recordedAt,
  double? speed,
  double? heading,
  int? battery,
}) => QueuedLocationEvent(
  userId: userId,
  deviceId: deviceId,
  eventUuid: uuid,
  latitude: 1.234567,
  longitude: 2.345678,
  accuracy: 8.5,
  speed: speed,
  heading: heading,
  batteryLevel: battery,
  recordedAt: recordedAt,
  createdAt: DateTime.utc(2026, 11, 19, 12),
);

void main() {
  sqfliteFfiInit();
  late Directory dir;
  late String path;

  SqfliteLocationQueueStore open() =>
      SqfliteLocationQueueStore(factory: databaseFactoryFfi, path: path);

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('eyye24_queue_test');
    path = '${dir.path}${Platform.pathSeparator}queue.db';
  });

  tearDown(() async {
    await databaseFactoryFfi.deleteDatabase(path);
    await dir.delete(recursive: true);
  });

  final t0 = DateTime.utc(2026, 11, 19, 10);

  test('stores an event with every original field, in UTC, and it survives '
      'an app restart (a new store on the same file)', () async {
    final first = open();
    expect(
      await first.enqueue(
        event(
          'u-1',
          recordedAt: DateTime.parse('2026-11-19T15:30:00+05:30'),
          speed: 1.5,
          heading: 270,
          battery: 64,
        ),
      ),
      EnqueueResult.stored,
    );

    final restarted = open(); // Process killed and recreated.
    final batch = await restarted.nextBatch(
      userId: 11,
      deviceId: 'eyye24-android-a',
      limit: 10,
    );
    final e = batch.single;
    expect(e.eventUuid, 'u-1');
    expect(e.recordedAt, DateTime.utc(2026, 11, 19, 10));
    expect(e.recordedAt.isUtc, isTrue);
    expect(e.latitude, 1.234567);
    expect(e.longitude, 2.345678);
    expect(e.accuracy, 8.5);
    expect(e.speed, 1.5);
    expect(e.heading, 270);
    expect(e.batteryLevel, 64);
    expect(e.state, QueuedEventState.pending);
  });

  test('the same event_uuid is never queued twice', () async {
    final store = open();
    expect(
      await store.enqueue(event('u-1', recordedAt: t0)),
      EnqueueResult.stored,
    );
    expect(
      await store.enqueue(event('u-1', recordedAt: t0)),
      EnqueueResult.duplicate,
    );
    expect(
      await store.pendingCount(userId: 11, deviceId: 'eyye24-android-a'),
      1,
    );
  });

  test('batches are chronological by recorded_at (not insertion), bounded, '
      'and scoped to one user and device', () async {
    final store = open();
    await store.enqueue(
      event('late', recordedAt: t0.add(const Duration(minutes: 5))),
    );
    await store.enqueue(event('early', recordedAt: t0));
    await store.enqueue(
      event('mid', recordedAt: t0.add(const Duration(minutes: 2))),
    );
    await store.enqueue(event('other-user', userId: 20, recordedAt: t0));
    await store.enqueue(
      event('other-device', deviceId: 'eyye24-android-b', recordedAt: t0),
    );

    final batch = await store.nextBatch(
      userId: 11,
      deviceId: 'eyye24-android-a',
      limit: 2,
    );
    expect(batch.map((e) => e.eventUuid), ['early', 'mid']);
    expect(
      await store.pendingCount(userId: 11, deviceId: 'eyye24-android-a'),
      3,
    );
  });

  test('acknowledged events are deleted; failed attempts are recorded and '
      'kept; an interrupted sync leaves them pending', () async {
    final store = open();
    await store.enqueue(event('a', recordedAt: t0));
    await store.enqueue(
      event('b', recordedAt: t0.add(const Duration(seconds: 45))),
    );
    final batch = await store.nextBatch(
      userId: 11,
      deviceId: 'eyye24-android-a',
      limit: 10,
    );

    // Request sent, then the app died before any answer: nothing changes.
    final afterCrash = await open().nextBatch(
      userId: 11,
      deviceId: 'eyye24-android-a',
      limit: 10,
    );
    expect(afterCrash.map((e) => e.eventUuid), ['a', 'b']);

    await store.markAttempt([batch.first.id!], 'network', t0);
    await store.deleteAcknowledged([batch.last.id!]);
    final left = await store.nextBatch(
      userId: 11,
      deviceId: 'eyye24-android-a',
      limit: 10,
    );
    expect(left.single.eventUuid, 'a');
    expect(left.single.attempts, 1);
    expect(left.single.lastError, 'network');
  });

  test('rejected events are kept but no longer sent, then expire', () async {
    final store = open();
    await store.enqueue(event('bad', recordedAt: t0));
    final id = (await store.nextBatch(
      userId: 11,
      deviceId: 'eyye24-android-a',
      limit: 1,
    )).single.id!;
    await store.markRejected([id], 'validation', t0);

    expect(
      await store.nextBatch(userId: 11, deviceId: 'eyye24-android-a', limit: 5),
      isEmpty,
    );
    expect(await store.rejectedCount(userId: 11), 1);
    expect(
      await store.purgeExpiredRejected(t0.add(const Duration(days: 1))),
      0,
    );
    expect(
      await store.purgeExpiredRejected(t0.add(const Duration(days: 8))),
      1,
    );
    expect(await store.rejectedCount(userId: 11), 0);
  });

  test('deleteForUser removes only that account\'s events', () async {
    final store = open();
    await store.enqueue(event('mine', recordedAt: t0));
    await store.enqueue(event('theirs', userId: 20, recordedAt: t0));
    expect(await store.deleteForUser(11), 1);
    expect(
      await store.pendingCount(userId: 20, deviceId: 'eyye24-android-a'),
      1,
    );
  });

  test(
    'large acknowledgements are applied in chunks, in one transaction',
    () async {
      final store = open();
      // More than one 500-id chunk; durable inserts are slow-ish, so keep
      // it modest and give it an explicit budget for loaded CI machines.
      for (var i = 0; i < 600; i++) {
        await store.enqueue(
          event('u-$i', recordedAt: t0.add(Duration(seconds: i))),
        );
      }
      final batch = await store.nextBatch(
        userId: 11,
        deviceId: 'eyye24-android-a',
        limit: 600,
      );
      expect(batch, hasLength(600));
      await store.deleteAcknowledged([for (final e in batch) e.id!]);
      expect(
        await store.pendingCount(userId: 11, deviceId: 'eyye24-android-a'),
        0,
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'a full queue refuses NEW events and never evicts unsent ones',
    () async {
      final store = SqfliteLocationQueueStore(
        factory: databaseFactoryFfi,
        path: path,
        maxEvents: 2,
      );
      await store.enqueue(event('a', recordedAt: t0));
      await store.enqueue(event('b', recordedAt: t0));
      expect(
        await store.enqueue(event('c', recordedAt: t0)),
        EnqueueResult.full,
      );
      final kept = await store.nextBatch(
        userId: 11,
        deviceId: 'eyye24-android-a',
        limit: 10,
      );
      expect(kept.map((e) => e.eventUuid), ['a', 'b']);
    },
  );

  test('schema version is recorded for future migrations', () async {
    open();
    await open().pendingCount(userId: 1, deviceId: 'x');
    final db = await databaseFactoryFfi.openDatabase(path);
    expect(await db.getVersion(), SqfliteLocationQueueStore.schemaVersion);
    await db.close();
  });
}
