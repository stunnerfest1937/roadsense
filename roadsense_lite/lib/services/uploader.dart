import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../config.dart';
import 'app_settings.dart';
import 'journey_store.dart';
import 'local_db.dart';
import 'road_api.dart';

/// Uploads finished journeys in chunks, only when the user presses an Upload
/// button; until then they stay in the phone's database. Safe to press twice or retry:
/// each chunk has a batch_id the server remembers.
class Uploader {
  static Future<String>? _running;

  /// Returns a short human-readable result. Never throws for network problems.
  /// A second call while an upload runs shares the first one.
  static Future<String> uploadAll() => _running ??= _guarded().whenComplete(() => _running = null);

  static Future<String> _guarded() async {
    try {
      final result = await _uploadAll();
      return result;
    } on SocketException {
      return 'Server not reachable. Check Wi-Fi and the server address in Profile.';
    } on TimeoutException {
      return 'Upload timed out. It will continue next time.';
    } on http.ClientException {
      return 'Server not reachable. Check Wi-Fi and the server address in Profile.';
    } finally {
      await JourneyStore.instance.refresh();
      unawaited(JourneyStore.instance.refresh(lookUpNames: true)); // names appear when they arrive
    }
  }

  static Future<String> _uploadAll() async {
    final db = await LocalDb.instance.db;
    final waiting = await db.query('journeys',
        where: 'ended IS NOT NULL AND EXISTS '
            '(SELECT 1 FROM readings r WHERE r.journey_id=journeys.id AND r.uploaded=0)',
        orderBy: 'started');
    if (waiting.isEmpty) return 'Nothing new to upload.';
    // the privacy trim leaves nothing of these, so they stay on the phone
    final journeys = waiting
        .where((j) => (j['ended'] as int) - (j['started'] as int) > 2 * kTrimSeconds * 1000)
        .toList();
    if (journeys.isEmpty) {
      return 'Nothing to upload. Trips under ${2 * kTrimSeconds} seconds stay on this phone, because the '
          'first and last $kTrimSeconds seconds are never sent.';
    }
    // fail in seconds, not after the 60 s upload timeout, when the address is wrong
    if (!await RoadApi().health()) {
      return 'Server not reachable at ${AppSettings.instance.baseUrl}. '
          'Check Wi-Fi and the server address in Profile.';
    }
    var sent = 0;

    for (final j in journeys) {
      final id = j['id'] as String;
      final started = j['started'] as int;
      final ended = j['ended'] as int;
      final trimFrom = started + kTrimSeconds * 1000;
      final trimTo = ended - kTrimSeconds * 1000;
      var chunks = 0;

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
              .post(Uri.parse('${AppSettings.instance.baseUrl}/upload'),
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
        chunks++;
      }
      if (chunks > 0) {
        await LocalDb.instance.updateJourney(id, {'uploaded_at': DateTime.now().millisecondsSinceEpoch});
      }
    }
    if (sent > 0) await AppSettings.instance.markUploaded(DateTime.now());
    return sent == 0 ? 'Nothing new to upload.' : 'Uploaded $sent readings.';
  }
}
