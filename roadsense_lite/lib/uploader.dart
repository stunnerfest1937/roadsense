import 'dart:convert';

import 'package:http/http.dart' as http;

import 'config.dart';
import 'local_db.dart';

/// Uploads finished journeys in chunks. Safe to press twice or retry:
/// each chunk has a batch_id the server remembers.
class Uploader {
  /// Returns a short human-readable result.
  static Future<String> uploadAll() async {
    final db = await LocalDb.instance.db;
    final journeys = await db.query('journeys',
        where: 'ended IS NOT NULL', orderBy: 'started');
    var sent = 0;

    for (final j in journeys) {
      final id = j['id'] as String;
      final started = j['started'] as int;
      final ended = j['ended'] as int;
      final trimFrom = started + kTrimSeconds * 1000;
      final trimTo = ended - kTrimSeconds * 1000;

      while (true) {
        final rows = await db.query('readings',
            where: 'journey_id=? AND uploaded=0',
            whereArgs: [id], orderBy: 't', limit: kUploadChunk);
        if (rows.isEmpty) break;

        final t0 = rows.first['t'] as int;
        final t1 = rows.last['t'] as int;
        // privacy: do not upload the first/last seconds of a trip
        final keep = rows
            .where((r) => (r['t'] as int) >= trimFrom && (r['t'] as int) <= trimTo)
            .map((r) => {
                  't': r['t'], 'x': r['x'], 'y': r['y'], 'z': r['z'],
                  'lat': r['lat'], 'lon': r['lon'],
                  'speed': r['speed'], 'acc': r['acc'],
                })
            .toList();
        final marks = await db.query('marks',
            where: 'journey_id=? AND t BETWEEN ? AND ?',
            whereArgs: [id, t0, t1]);

        if (keep.isNotEmpty) {
          final res = await http
              .post(Uri.parse('$kBaseUrl/upload'),
                  headers: {'Content-Type': 'application/json'},
                  body: jsonEncode({
                    'batch_id': '$id-$t0',
                    'journey_id': id,
                    'readings': keep,
                    'marks': marks
                        .map((m) => {'t': m['t'], 'label': m['label']})
                        .toList(),
                  }))
              .timeout(const Duration(seconds: 60));
          if (res.statusCode != 200) {
            return 'Upload failed (${res.statusCode}). Will retry later.';
          }
          sent += keep.length;
        }
        await db.update('readings', {'uploaded': 1},
            where: 'journey_id=? AND t BETWEEN ? AND ?',
            whereArgs: [id, t0, t1]);
      }
    }
    return sent == 0 ? 'Nothing new to upload.' : 'Uploaded $sent readings.';
  }
}
