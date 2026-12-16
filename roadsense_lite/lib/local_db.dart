import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Everything is stored on the phone first, so nothing is lost when offline.
class LocalDb {
  LocalDb._();
  static final LocalDb instance = LocalDb._();
  Database? _db;

  Future<Database> get db async => _db ??= await openDatabase(
        p.join(await getDatabasesPath(), 'roadsense.db'),
        version: 1,
        onCreate: (d, _) async {
          await d.execute('CREATE TABLE journeys('
              'id TEXT PRIMARY KEY, started INTEGER, ended INTEGER)');
          await d.execute('CREATE TABLE readings('
              'journey_id TEXT, t INTEGER, x REAL, y REAL, z REAL, '
              'lat REAL, lon REAL, speed REAL, acc REAL, uploaded INTEGER DEFAULT 0)');
          await d.execute('CREATE INDEX ix_r ON readings(journey_id, uploaded, t)');
          await d.execute('CREATE TABLE marks('
              'journey_id TEXT, t INTEGER, label TEXT)');
        },
      );

  Future<void> startJourney(String id, int t) async => (await db)
      .insert('journeys', {'id': id, 'started': t});

  Future<void> endJourney(String id, int t) async => (await db)
      .update('journeys', {'ended': t}, where: 'id=?', whereArgs: [id]);

  Future<void> insertReadings(List<Map<String, Object?>> rows) async {
    final batch = (await db).batch();
    for (final r in rows) {
      batch.insert('readings', r);
    }
    await batch.commit(noResult: true);
  }

  Future<void> addMark(String id, int t, String label) async => (await db)
      .insert('marks', {'journey_id': id, 't': t, 'label': label});

  Future<List<Map<String, Object?>>> journeys() async =>
      (await db).rawQuery('SELECT j.id, j.started, j.ended, '
          '(SELECT COUNT(*) FROM readings r WHERE r.journey_id=j.id) AS n, '
          '(SELECT COUNT(*) FROM readings r WHERE r.journey_id=j.id AND r.uploaded=0) AS pending '
          'FROM journeys j ORDER BY j.started DESC');
}
