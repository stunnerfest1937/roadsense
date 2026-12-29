import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../config.dart';
import 'bump_detector.dart';
import 'local_db.dart';
import 'places_api.dart';

/// tooShort: nothing is left to upload once the privacy trim is taken off both ends.
enum SyncState { uploaded, pending, unfinished, empty, tooShort }

/// One recorded journey, as shown in Home, History and the detail screen.
class JourneySummary {
  final String id;
  final DateTime started;
  final DateTime? ended;
  final Duration duration;
  final double distanceM;
  final int smallBumps, strongImpacts;
  final String? startName, endName;
  final int readings, pending;
  final DateTime? uploadedAt;
  final bool statsDone;

  const JourneySummary({
    required this.id,
    required this.started,
    required this.ended,
    required this.duration,
    required this.distanceM,
    required this.smallBumps,
    required this.strongImpacts,
    required this.startName,
    required this.endName,
    required this.readings,
    required this.pending,
    required this.uploadedAt,
    required this.statsDone,
  });

  factory JourneySummary.fromRow(Map<String, Object?> r) {
    final started = DateTime.fromMillisecondsSinceEpoch(r['started'] as int);
    final endedMs = r['ended'] as int?;
    final activeMs = r['active_ms'] as int?;
    final uploaded = r['uploaded_at'] as int?;
    return JourneySummary(
      id: r['id'] as String,
      started: started,
      ended: endedMs == null ? null : DateTime.fromMillisecondsSinceEpoch(endedMs),
      duration: Duration(milliseconds: activeMs ?? (endedMs == null ? 0 : endedMs - started.millisecondsSinceEpoch)),
      distanceM: ((r['distance_m'] as num?) ?? 0).toDouble(),
      smallBumps: (r['small_bumps'] as int?) ?? 0,
      strongImpacts: (r['strong_impacts'] as int?) ?? 0,
      startName: r['start_name'] as String?,
      endName: r['end_name'] as String?,
      readings: (r['n'] as int?) ?? 0,
      pending: (r['pending'] as int?) ?? 0,
      uploadedAt: uploaded == null ? null : DateTime.fromMillisecondsSinceEpoch(uploaded),
      statsDone: (r['stats_done'] as int?) == 1,
    );
  }

  bool get finished => ended != null;
  bool get tooShort => finished && ended!.difference(started).inMilliseconds <= 2 * kTrimSeconds * 1000;
  int get bumps => smallBumps + strongImpacts;
  String get shortId => id.substring(0, 8);

  SyncState get sync {
    if (!finished) return SyncState.unfinished;
    if (readings == 0) return SyncState.empty;
    if (tooShort) return SyncState.tooShort;
    return pending == 0 ? SyncState.uploaded : SyncState.pending;
  }

  /// Average moving speed in km/h (0 when unknown).
  double get avgKmh => duration.inSeconds < 1 ? 0 : distanceM / duration.inSeconds * 3.6;
}

/// Journeys on this phone, shared by all screens. Call [refresh] after a
/// change (recording stopped, upload finished).
class JourneyStore extends ChangeNotifier {
  JourneyStore._();
  static final JourneyStore instance = JourneyStore._();

  final _db = LocalDb.instance;
  List<JourneySummary> journeys = [];
  bool loaded = false;
  bool _busy = false;

  int get totalJourneys => journeys.where((j) => j.finished).length;
  double get totalDistanceM => journeys.fold(0.0, (s, j) => s + j.distanceM);
  int get totalBumps => journeys.fold(0, (s, j) => s + j.bumps);
  int get pendingReadings => journeys.where((j) => j.sync == SyncState.pending).fold(0, (s, j) => s + j.pending);
  int get pendingJourneys => journeys.where((j) => j.sync == SyncState.pending).length;
  DateTime? get firstJourney => journeys.isEmpty ? null : journeys.last.started;

  Future<void> refresh({bool lookUpNames = false}) async {
    try {
      final rows = await _db.journeySummaries();
      journeys = rows.map(JourneySummary.fromRow).toList();
      loaded = true;
      notifyListeners();
    } catch (e) {
      debugPrint('JourneyStore.refresh: $e');
      return;
    }
    if (_busy) return;
    _busy = true;
    try {
      if (await _backfill()) await _reload();
      if (lookUpNames && await _lookUpNames()) await _reload();
    } finally {
      _busy = false;
    }
  }

  Future<void> _reload() async {
    journeys = (await _db.journeySummaries()).map(JourneySummary.fromRow).toList();
    notifyListeners();
  }

  /// Runs the bump detector over a journey's stored readings.
  Future<List<BumpEvent>> _detectBumps(String id, {void Function(Map<String, Object?> row)? onRow}) async {
    final detector = BumpDetector();
    final events = <BumpEvent>[];
    var lastT = -1;
    while (true) {
      final rows = await _db.readingsAfter(id, lastT, 5000);
      if (rows.isEmpty) break;
      for (final r in rows) {
        events.addAll(detector.add(r['t'] as int, (r['x'] as num).toDouble(), (r['y'] as num).toDouble(),
            (r['z'] as num).toDouble(),
            speed: (r['speed'] as num).toDouble(),
            gpsAcc: (r['acc'] as num).toDouble(),
            lat: (r['lat'] as num).toDouble(),
            lon: (r['lon'] as num).toDouble()));
        onRow?.call(r);
        lastT = r['t'] as int;
      }
    }
    events.addAll(detector.finish());
    return events;
  }

  Map<String, Object?> _bumpCounts(List<BumpEvent> events) => {
        'small_bumps': events.where((e) => !e.strong).length,
        'strong_impacts': events.where((e) => e.strong).length,
        'bump_rule': BumpDetector.ruleVersion,
      };

  /// Journeys recorded before statistics existed: compute distance, active time
  /// and bumps once, from their stored readings. Journeys whose bumps were
  /// counted by an older rule: count them again.
  Future<bool> _backfill() async {
    var changed = false;
    for (final j in journeys.where((j) => j.finished && !j.statsDone)) {
      var distance = 0.0;
      LatLng? anchor;
      final events = await _detectBumps(j.id, onRow: (r) {
        if ((r['acc'] as num) > 30) return;
        final here = LatLng((r['lat'] as num).toDouble(), (r['lon'] as num).toDouble());
        if (anchor == null) {
          anchor = here;
          return;
        }
        final d = const Distance().as(LengthUnit.Meter, anchor!, here);
        if (d >= 8) {
          distance += d;
          anchor = here;
        }
      });
      await _db.replaceBumpEvents(j.id, [for (final e in events) e.toRow(j.id)]);
      await _db.updateJourney(j.id, {
        'distance_m': distance,
        'active_ms': j.ended!.difference(j.started).inMilliseconds,
        ..._bumpCounts(events),
        'stats_done': 1,
      });
      changed = true;
    }
    for (final id in await _db.journeysWithOldBumpRule()) {
      final events = await _detectBumps(id);
      await _db.replaceBumpEvents(id, [for (final e in events) e.toRow(id)]);
      await _db.updateJourney(id, _bumpCounts(events));
      changed = true;
    }
    return changed;
  }

  /// Area names ("Baner → Hinjawadi") for uploaded journeys. Asking the server
  /// for a name sends it a position, so journeys still only on this phone are
  /// never looked up. Uses the points just inside the privacy trim (the same
  /// data that was uploaded). Offline: tried again next time.
  Future<bool> _lookUpNames() async {
    final api = PlacesApi();
    var changed = false;
    for (final j in journeys
        .where((j) => j.sync == SyncState.uploaded && (j.startName == null || j.endName == null))) {
      final trim = kTrimSeconds * 1000;
      final (a, b) = await _db.endpointsBetween(
          j.id, j.started.millisecondsSinceEpoch + trim, j.ended!.millisecondsSinceEpoch - trim);
      if (a == null || b == null) {
        await _db.updateJourney(j.id, {'start_name': '', 'end_name': ''}); // trip too short
        changed = true;
        continue;
      }
      try {
        final start = await api.reverse((a['lat'] as num).toDouble(), (a['lon'] as num).toDouble());
        final end = await api.reverse((b['lat'] as num).toDouble(), (b['lon'] as num).toDouble());
        await _db.updateJourney(j.id, {'start_name': start?.name ?? '', 'end_name': end?.name ?? ''});
        changed = true;
      } catch (_) {
        break; // offline or server busy: try again later
      }
    }
    return changed;
  }
}
