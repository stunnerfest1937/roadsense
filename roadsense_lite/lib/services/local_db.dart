import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'bump_detector.dart';

/// Everything is stored on the phone first, so nothing is lost when offline.
///
/// Version 2 adds per-journey statistics (distance, active time, bumps, area
/// names), the bumps detected on the phone, and app settings. Existing
/// journeys keep all their readings; their statistics are filled in later by
/// [JourneyStore.backfill] from those readings.
///
/// Version 3 remembers which bump rule counted each journey's bumps
/// ([BumpDetector.ruleVersion]); journeys counted by an older rule are counted
/// again from their readings.
class LocalDb {
  LocalDb._();
  static final LocalDb instance = LocalDb._();
  Database? _db;

  Future<Database> get db async => _db ??= await openDatabase(
        p.join(await getDatabasesPath(), 'roadsense.db'),
        version: 3,
        onCreate: (d, _) async {
          await _createV1(d);
          await _migrateToV2(d);
          await _migrateToV3(d);
        },
        onUpgrade: (d, oldVersion, _) async {
          if (oldVersion < 2) await _migrateToV2(d);
          if (oldVersion < 3) await _migrateToV3(d);
        },
      );

  static Future<void> _createV1(Database d) async {
    await d.execute('CREATE TABLE journeys('
        'id TEXT PRIMARY KEY, started INTEGER, ended INTEGER)');
    await d.execute('CREATE TABLE readings('
        'journey_id TEXT, t INTEGER, x REAL, y REAL, z REAL, '
        'lat REAL, lon REAL, speed REAL, acc REAL, uploaded INTEGER DEFAULT 0)');
    await d.execute('CREATE INDEX ix_r ON readings(journey_id, uploaded, t)');
    await d.execute('CREATE TABLE marks('
        'journey_id TEXT, t INTEGER, label TEXT)');
  }

  static Future<void> _migrateToV2(Database d) async {
    for (final col in const [
      'active_ms INTEGER', // recording time without pauses
      'distance_m REAL DEFAULT 0',
      'small_bumps INTEGER DEFAULT 0',
      'strong_impacts INTEGER DEFAULT 0',
      'start_name TEXT', // area names ("Baner"), '' = looked up, none found
      'end_name TEXT',
      'stats_done INTEGER DEFAULT 0', // 1 = statistics above are final
      'uploaded_at INTEGER',
    ]) {
      await d.execute('ALTER TABLE journeys ADD COLUMN $col');
    }
    await d.execute('CREATE TABLE bump_events('
        'journey_id TEXT, t INTEGER, lat REAL, lon REAL, label TEXT)');
    await d.execute('CREATE INDEX ix_be ON bump_events(journey_id)');
    await d.execute('CREATE TABLE settings(k TEXT PRIMARY KEY, v TEXT)');
  }

  static Future<void> _migrateToV3(Database d) async {
    // 1 = the first, fixed-threshold rule
    await d.execute('ALTER TABLE journeys ADD COLUMN bump_rule INTEGER DEFAULT 1');
  }

  // ------------------------------------------------------------ recording

  Future<void> startJourney(String id, int t) async =>
      (await db).insert('journeys', {'id': id, 'started': t});

  Future<void> finishJourney(
    String id, {
    required int ended,
    required int activeMs,
    required double distanceM,
    required int smallBumps,
    required int strongImpacts,
  }) async =>
      (await db).update(
        'journeys',
        {
          'ended': ended,
          'active_ms': activeMs,
          'distance_m': distanceM,
          'small_bumps': smallBumps,
          'strong_impacts': strongImpacts,
          'stats_done': 1,
          'bump_rule': BumpDetector.ruleVersion,
        },
        where: 'id=?',
        whereArgs: [id],
      );

  Future<void> insertReadings(List<Map<String, Object?>> rows) async {
    final batch = (await db).batch();
    for (final r in rows) {
      batch.insert('readings', r);
    }
    await batch.commit(noResult: true);
  }

  Future<void> insertBumpEvents(List<Map<String, Object?>> rows) async {
    if (rows.isEmpty) return;
    final batch = (await db).batch();
    for (final r in rows) {
      batch.insert('bump_events', r);
    }
    await batch.commit(noResult: true);
  }

  Future<void> addMark(String id, int t, String label) async =>
      (await db).insert('marks', {'journey_id': id, 't': t, 'label': label});

  // ------------------------------------------------------------ reading back

  /// One row per journey with its statistics and reading counts.
  /// Finished journeys whose bumps were counted by an older rule.
  Future<List<String>> journeysWithOldBumpRule() async => [
        for (final r in await (await db).query('journeys',
            columns: ['id'], where: 'ended IS NOT NULL AND stats_done=1 AND bump_rule < ?',
            whereArgs: [BumpDetector.ruleVersion]))
          r['id'] as String
      ];

  Future<List<Map<String, Object?>>> journeySummaries() async =>
      (await db).rawQuery('SELECT j.*, '
          '(SELECT COUNT(*) FROM readings r WHERE r.journey_id=j.id) AS n, '
          '(SELECT COUNT(*) FROM readings r WHERE r.journey_id=j.id AND r.uploaded=0) AS pending '
          'FROM journeys j ORDER BY j.started DESC');

  /// Distinct GPS fixes of a journey in time order (readings repeat the last
  /// fix ~50 times a second, so this is far smaller than the readings table).
  Future<List<Map<String, Object?>>> journeyTrack(String id) async => (await db).rawQuery(
      'SELECT lat, lon, MIN(t) AS t FROM readings WHERE journey_id=? '
      'GROUP BY lat, lon ORDER BY t',
      [id]);

  Future<List<Map<String, Object?>>> bumpEvents(String id) async =>
      (await db).query('bump_events', where: 'journey_id=?', whereArgs: [id], orderBy: 't');

  Future<List<Map<String, Object?>>> readingsAfter(String id, int afterT, int limit) async =>
      (await db).query('readings',
          columns: ['t', 'x', 'y', 'z', 'lat', 'lon', 'speed', 'acc'],
          where: 'journey_id=? AND t>?',
          whereArgs: [id, afterT],
          orderBy: 't',
          limit: limit);

  /// First reading at/after [from] and last at/before [to] (ms). Used for area
  /// names, so the privacy-trimmed start/end of a trip is never looked up.
  Future<(Map<String, Object?>?, Map<String, Object?>?)> endpointsBetween(
      String id, int from, int to) async {
    final d = await db;
    final a = await d.query('readings',
        columns: ['lat', 'lon'], where: 'journey_id=? AND t>=?', whereArgs: [id, from], orderBy: 't', limit: 1);
    final b = await d.query('readings',
        columns: ['lat', 'lon'], where: 'journey_id=? AND t<=?', whereArgs: [id, to], orderBy: 't DESC', limit: 1);
    return (a.isEmpty ? null : a.first, b.isEmpty ? null : b.first);
  }

  Future<void> updateJourney(String id, Map<String, Object?> values) async =>
      (await db).update('journeys', values, where: 'id=?', whereArgs: [id]);

  Future<void> replaceBumpEvents(String id, List<Map<String, Object?>> rows) async {
    final d = await db;
    await d.delete('bump_events', where: 'journey_id=?', whereArgs: [id]);
    await insertBumpEvents(rows);
  }

  // ------------------------------------------------------------ settings

  Future<Map<String, String>> allSettings() async {
    final rows = await (await db).query('settings');
    return {for (final r in rows) r['k'] as String: (r['v'] ?? '') as String};
  }

  Future<void> putSetting(String key, String? value) async {
    final d = await db;
    if (value == null) {
      await d.delete('settings', where: 'k=?', whereArgs: [key]);
    } else {
      await d.insert('settings', {'k': key, 'v': value}, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }
}
