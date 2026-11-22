import 'dart:math' as math;

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../domain/queued_location_event.dart';

/// What happened to an event offered to the queue.
enum EnqueueResult {
  stored,

  /// Same `event_uuid` already queued: nothing changed (no duplicate).
  duplicate,

  /// [LocationQueueStore.maxEventsPerUser] reached. The new event is NOT
  /// stored; nothing already queued is deleted to make room.
  full,
}

/// The persistent offline queue of location events.
///
/// Every query is scoped to one user AND one device: another account's
/// events can never be selected, sent or counted.
abstract class LocationQueueStore {
  /// Upper bound per user. A phone sharing while moving in the background
  /// queues about one event per 45 s (~80/h); stationary, one per 3 min.
  /// 20 000 events is roughly 10 days of continuous movement offline —
  /// about 3-4 MB. Beyond that new events are refused, never older ones
  /// evicted.
  static const maxEventsPerUser = 20000;

  /// Refused events are kept this long for diagnosis, then purged: the
  /// server already rejected them, so they will never be accepted.
  static const rejectedRetention = Duration(days: 7);

  Future<EnqueueResult> enqueue(QueuedLocationEvent event);

  /// The oldest pending events of [userId] on [deviceId], by `recorded_at`
  /// then insertion order — at most [limit].
  Future<List<QueuedLocationEvent>> nextBatch({
    required int userId,
    required String deviceId,
    required int limit,
  });

  /// Removes acknowledged events (one transaction).
  Future<void> deleteAcknowledged(List<int> ids);

  /// Records a failed send (attempts + 1, time, error category).
  Future<void> markAttempt(List<int> ids, String errorCategory, DateTime at);

  /// The server refused these events as invalid: keep, stop retrying.
  Future<void> markRejected(List<int> ids, String reason, DateTime at);

  Future<int> pendingCount({required int userId, required String deviceId});

  Future<int> rejectedCount({required int userId});

  /// Every queued event of [userId] (privacy: Stop sharing, logout).
  /// Returns how many were deleted.
  Future<int> deleteForUser(int userId);

  /// Purges rejected events older than [rejectedRetention].
  Future<int> purgeExpiredRejected(DateTime now);
}

/// [LocationQueueStore] on SQLite (`sqflite`).
///
/// The file lives in the app's private database directory (sandboxed,
/// covered by Android file-based encryption) and is excluded from Android
/// cloud backup and device transfer (res/xml/backup_rules.xml,
/// data_extraction_rules.xml). Coordinates never leave it except in an
/// authenticated upload; acknowledged rows are deleted at once.
class SqfliteLocationQueueStore implements LocationQueueStore {
  SqfliteLocationQueueStore({
    DatabaseFactory? factory,
    String? path,
    this.maxEvents = LocationQueueStore.maxEventsPerUser,
  }) : _factory = factory ?? databaseFactory,
       // ignore: prefer_initializing_formals
       _path = path;

  /// Per-user cap (tests lower it).
  final int maxEvents;

  static const fileName = 'eyye24_location_queue.db';

  /// Bump with a migration step in [_onUpgrade] for every schema change.
  static const schemaVersion = 1;

  final DatabaseFactory _factory;
  final String? _path;
  Future<Database>? _db;

  Future<Database> get _database => _db ??= _open();

  Future<Database> _open() async {
    final path = _path ?? p.join(await _factory.getDatabasesPath(), fileName);
    return _factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        onConfigure: (db) async {
          // Durable writes: an acknowledged-but-not-yet-deleted row is the
          // worst case after a crash (re-sent with the same event_uuid),
          // never a lost row.
          await db.execute('PRAGMA journal_mode=WAL');
          await db.execute('PRAGMA synchronous=FULL');
        },
        onCreate: (db, version) => _onUpgrade(db, 0, version),
        onUpgrade: _onUpgrade,
      ),
    );
  }

  static Future<void> _onUpgrade(Database db, int from, int to) async {
    final batch = db.batch();
    if (from < 1) {
      batch
        ..execute('''
          CREATE TABLE location_events (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            user_id INTEGER NOT NULL,
            device_id TEXT NOT NULL,
            event_uuid TEXT NOT NULL UNIQUE,
            latitude REAL NOT NULL,
            longitude REAL NOT NULL,
            accuracy REAL NOT NULL,
            speed REAL,
            heading REAL,
            battery_level INTEGER,
            recorded_at INTEGER NOT NULL,
            created_at INTEGER NOT NULL,
            state INTEGER NOT NULL DEFAULT 0,
            attempts INTEGER NOT NULL DEFAULT 0,
            last_attempt_at INTEGER,
            last_error TEXT
          )''')
        ..execute(
          'CREATE INDEX idx_location_events_queue '
          'ON location_events (user_id, device_id, state, recorded_at, id)',
        );
    }
    // Future versions: `if (from < 2) { ... }` — never drop the table.
    await batch.commit(noResult: true);
  }

  @override
  Future<EnqueueResult> enqueue(QueuedLocationEvent event) async {
    final db = await _database;
    return db.transaction((txn) async {
      final count = Sqflite.firstIntValue(
        await txn.rawQuery(
          'SELECT COUNT(*) FROM location_events WHERE user_id = ?',
          [event.userId],
        ),
      );
      if ((count ?? 0) >= maxEvents) {
        return EnqueueResult.full;
      }
      final id = await txn.insert(
        'location_events',
        _toRow(event),
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      return id == 0 ? EnqueueResult.duplicate : EnqueueResult.stored;
    });
  }

  @override
  Future<List<QueuedLocationEvent>> nextBatch({
    required int userId,
    required String deviceId,
    required int limit,
  }) async {
    final rows = await (await _database).query(
      'location_events',
      where: 'user_id = ? AND device_id = ? AND state = ?',
      whereArgs: [userId, deviceId, QueuedEventState.pending.index],
      orderBy: 'recorded_at ASC, id ASC',
      limit: limit,
    );
    return [for (final row in rows) _fromRow(row)];
  }

  @override
  Future<void> deleteAcknowledged(List<int> ids) => _forChunks(
    ids,
    (txn, chunk, placeholders) => txn.delete(
      'location_events',
      where: 'id IN ($placeholders)',
      whereArgs: chunk,
    ),
  );

  @override
  Future<void> markAttempt(List<int> ids, String errorCategory, DateTime at) =>
      _forChunks(
        ids,
        (txn, chunk, placeholders) => txn.rawUpdate(
          'UPDATE location_events SET attempts = attempts + 1, '
          'last_attempt_at = ?, last_error = ? WHERE id IN ($placeholders)',
          [at.toUtc().millisecondsSinceEpoch, errorCategory, ...chunk],
        ),
      );

  @override
  Future<void> markRejected(List<int> ids, String reason, DateTime at) =>
      _forChunks(
        ids,
        (txn, chunk, placeholders) => txn.rawUpdate(
          'UPDATE location_events SET state = ?, attempts = attempts + 1, '
          'last_attempt_at = ?, last_error = ? WHERE id IN ($placeholders)',
          [
            QueuedEventState.rejected.index,
            at.toUtc().millisecondsSinceEpoch,
            reason,
            ...chunk,
          ],
        ),
      );

  /// Runs [run] for [ids] in chunks (SQLite caps bound variables), all in
  /// one transaction: either every chunk applies or none does.
  Future<void> _forChunks(
    List<int> ids,
    Future<int> Function(Transaction txn, List<int> chunk, String placeholders)
    run,
  ) async {
    if (ids.isEmpty) return;
    await (await _database).transaction((txn) async {
      for (var i = 0; i < ids.length; i += _chunkSize) {
        final chunk = ids.sublist(i, math.min(i + _chunkSize, ids.length));
        await run(txn, chunk, List.filled(chunk.length, '?').join(','));
      }
    });
  }

  static const _chunkSize = 500;

  @override
  Future<int> pendingCount({
    required int userId,
    required String deviceId,
  }) async =>
      Sqflite.firstIntValue(
        await (await _database).rawQuery(
          'SELECT COUNT(*) FROM location_events '
          'WHERE user_id = ? AND device_id = ? AND state = ?',
          [userId, deviceId, QueuedEventState.pending.index],
        ),
      ) ??
      0;

  @override
  Future<int> rejectedCount({required int userId}) async =>
      Sqflite.firstIntValue(
        await (await _database).rawQuery(
          'SELECT COUNT(*) FROM location_events '
          'WHERE user_id = ? AND state = ?',
          [userId, QueuedEventState.rejected.index],
        ),
      ) ??
      0;

  @override
  Future<int> deleteForUser(int userId) async => (await _database).delete(
    'location_events',
    where: 'user_id = ?',
    whereArgs: [userId],
  );

  @override
  Future<int> purgeExpiredRejected(DateTime now) async =>
      (await _database).delete(
        'location_events',
        where: 'state = ? AND last_attempt_at < ?',
        whereArgs: [
          QueuedEventState.rejected.index,
          now
              .subtract(LocationQueueStore.rejectedRetention)
              .toUtc()
              .millisecondsSinceEpoch,
        ],
      );

  static Map<String, Object?> _toRow(QueuedLocationEvent e) => {
    'user_id': e.userId,
    'device_id': e.deviceId,
    'event_uuid': e.eventUuid,
    'latitude': e.latitude,
    'longitude': e.longitude,
    'accuracy': e.accuracy,
    'speed': e.speed,
    'heading': e.heading,
    'battery_level': e.batteryLevel,
    'recorded_at': e.recordedAt.toUtc().millisecondsSinceEpoch,
    'created_at': e.createdAt.toUtc().millisecondsSinceEpoch,
    'state': e.state.index,
    'attempts': e.attempts,
    'last_attempt_at': e.lastAttemptAt?.toUtc().millisecondsSinceEpoch,
    'last_error': e.lastError,
  };

  static QueuedLocationEvent _fromRow(Map<String, Object?> r) {
    DateTime utc(Object? ms) =>
        DateTime.fromMillisecondsSinceEpoch(ms! as int, isUtc: true);
    return QueuedLocationEvent(
      id: r['id']! as int,
      userId: r['user_id']! as int,
      deviceId: r['device_id']! as String,
      eventUuid: r['event_uuid']! as String,
      latitude: (r['latitude']! as num).toDouble(),
      longitude: (r['longitude']! as num).toDouble(),
      accuracy: (r['accuracy']! as num).toDouble(),
      speed: (r['speed'] as num?)?.toDouble(),
      heading: (r['heading'] as num?)?.toDouble(),
      batteryLevel: r['battery_level'] as int?,
      recordedAt: utc(r['recorded_at']),
      createdAt: utc(r['created_at']),
      state: QueuedEventState.values[r['state']! as int],
      attempts: r['attempts']! as int,
      lastAttemptAt: r['last_attempt_at'] == null
          ? null
          : utc(r['last_attempt_at']),
      lastError: r['last_error'] as String?,
    );
  }
}
