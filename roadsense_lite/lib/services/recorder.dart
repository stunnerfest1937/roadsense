import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:uuid/uuid.dart';

import '../config.dart';
import 'bump_detector.dart';
import 'journey_store.dart';
import 'local_db.dart';
import 'location_helper.dart';

enum RecordingPhase { idle, waitingForGps, noGpsYet, recording, paused }

/// Records accelerometer + GPS into SQLite.
///
/// Background collection: the GPS stream runs with a *foreground notification*,
/// which makes Android treat the app as a foreground service. That keeps the
/// process (and our accelerometer stream) alive with the screen off.
/// Pausing keeps that service running; it only stops storing readings.
class Recorder extends ChangeNotifier {
  final _db = LocalDb.instance;
  StreamSubscription<AccelerometerEvent>? _accSub;
  StreamSubscription<Position>? _gpsSub;
  Timer? _flushTimer;
  Timer? _noFixTimer;
  Timer? _ticker;

  final List<Map<String, Object?>> _buffer = [];
  final List<BumpEvent> _pendingEvents = [];
  final _detector = BumpDetector();
  Position? _lastFix;

  /// Latest GPS position (null until the first fix after Start).
  Position? get lastFix => _lastFix;
  bool get hasFix => _lastFix != null;

  /// Still learning this vehicle's normal shake (first ~20 s of driving):
  /// bumps from that time are sorted as soon as it is known.
  bool get calibrating => recording && _detector.calibrating;

  String? journeyId;
  bool get recording => journeyId != null;
  bool paused = false;
  String? gpsError;

  RecordingPhase get phase {
    if (!recording) return RecordingPhase.idle;
    if (paused) return RecordingPhase.paused;
    if (!hasFix) return _noFixWarning ? RecordingPhase.noGpsYet : RecordingPhase.waitingForGps;
    return RecordingPhase.recording;
  }

  bool _noFixWarning = false;

  // shown on screen
  double x = 0, y = 0, z = 0;
  double speed = 0, gpsAcc = 0;
  int samples = 0;
  int smallBumps = 0, strongImpacts = 0;
  double distanceM = 0;

  /// Path driven so far (one point every few metres), for the live map.
  final List<LatLng> track = [];
  LatLng? _anchor;

  DateTime? startedAt;
  int _activeMs = 0;
  int? _resumedAt;

  /// Recording time without pauses.
  Duration get elapsed => Duration(
      milliseconds: _activeMs + (_resumedAt == null ? 0 : DateTime.now().millisecondsSinceEpoch - _resumedAt!));

  static const _minStepM = 8.0; // ignore GPS jitter smaller than this
  static const _maxStepAccuracyM = 30.0;
  static const _maxTrackPoints = 5000;

  Future<String?> start() async {
    if (recording) return null;
    // --- permissions ---
    final err = await ensureLocationReady();
    if (err != null) return err;

    journeyId = const Uuid().v4(); // random id, not linked to the user
    _detector.reset();
    samples = 0;
    smallBumps = 0;
    strongImpacts = 0;
    distanceM = 0;
    track.clear();
    _anchor = null;
    _lastFix = null;
    _noFixWarning = false;
    gpsError = null;
    paused = false;
    _activeMs = 0;
    final now = DateTime.now();
    startedAt = now;
    _resumedAt = now.millisecondsSinceEpoch;
    await _db.startJourney(journeyId!, now.millisecondsSinceEpoch);

    _gpsSub = Geolocator.getPositionStream(
      locationSettings: AndroidSettings(
        accuracy: LocationAccuracy.best,
        distanceFilter: 0,
        intervalDuration: const Duration(seconds: 1),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'RoadSense Lite is recording',
          notificationText: 'Tap to open. Press Stop when your trip ends.',
          enableWakeLock: true,
          setOngoing: true,
        ),
      ),
    ).listen((pos) {
      _lastFix = pos;
      speed = pos.speed < 0 ? 0 : pos.speed;
      gpsAcc = pos.accuracy;
      gpsError = null;
      if (!paused) _addDistance(pos);
      notifyListeners();
    }, onError: (e) {
      gpsError = '$e';
      notifyListeners();
    });

    // Readings are only stored once GPS has a fix. Tell the user if that takes long.
    _noFixTimer = Timer(const Duration(seconds: 20), () {
      if (recording && _lastFix == null) {
        _noFixWarning = true;
        notifyListeners();
      }
    });

    _accSub = accelerometerEventStream(
      samplingPeriod: const Duration(milliseconds: kSamplePeriodMs),
    ).listen((e) {
      x = e.x;
      y = e.y;
      z = e.z;
      final fix = _lastFix;
      if (fix == null || paused) return; // wait for the first GPS fix
      final t = DateTime.now().millisecondsSinceEpoch;
      final spd = fix.speed < 0 ? 0.0 : fix.speed;
      _buffer.add({
        'journey_id': journeyId,
        't': t,
        'x': e.x, 'y': e.y, 'z': e.z,
        'lat': fix.latitude, 'lon': fix.longitude,
        'speed': spd,
        'acc': fix.accuracy,
      });
      samples++;
      _countEvents(_detector.add(t, e.x, e.y, e.z,
          speed: spd, gpsAcc: fix.accuracy, lat: fix.latitude, lon: fix.longitude));
    });

    _flushTimer = Timer.periodic(const Duration(seconds: 2), (_) => _flush());
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => notifyListeners());
    notifyListeners();
    return null;
  }

  void _addDistance(Position pos) {
    if (pos.accuracy > _maxStepAccuracyM) return;
    final here = LatLng(pos.latitude, pos.longitude);
    final a = _anchor;
    if (a == null) {
      _anchor = here;
      if (track.isEmpty) track.add(here);
      return;
    }
    final d = const Distance().as(LengthUnit.Meter, a, here);
    if (d < _minStepM) return;
    distanceM += d;
    _anchor = here;
    if (track.length < _maxTrackPoints) track.add(here);
  }

  void _countEvents(List<BumpEvent> events) {
    for (final e in events) {
      if (e.strong) {
        strongImpacts++;
      } else {
        smallBumps++;
      }
      _pendingEvents.add(e);
    }
  }

  Future<void> _flush() async {
    final id = journeyId;
    if (_pendingEvents.isNotEmpty && id != null) {
      final events = List<BumpEvent>.from(_pendingEvents);
      _pendingEvents.clear();
      await _db.insertBumpEvents([for (final e in events) e.toRow(id)]);
    }
    if (_buffer.isEmpty) return;
    final rows = List<Map<String, Object?>>.from(_buffer);
    _buffer.clear();
    await _db.insertReadings(rows);
    notifyListeners();
  }

  void pause() {
    if (!recording || paused) return;
    paused = true;
    final now = DateTime.now().millisecondsSinceEpoch;
    _activeMs += now - (_resumedAt ?? now);
    _resumedAt = null;
    _anchor = null; // distance driven while paused is not counted
    notifyListeners();
  }

  void resume() {
    if (!recording || !paused) return;
    paused = false;
    _resumedAt = DateTime.now().millisecondsSinceEpoch;
    notifyListeners();
  }

  /// Stops and saves the journey. Returns its id (null if nothing was recording).
  Future<String?> stop() async {
    final id = journeyId;
    if (id == null) return null;
    await _accSub?.cancel();
    await _gpsSub?.cancel(); // also removes the foreground notification
    _flushTimer?.cancel();
    _noFixTimer?.cancel();
    _ticker?.cancel();
    if (!paused) {
      final now = DateTime.now().millisecondsSinceEpoch;
      _activeMs += now - (_resumedAt ?? now);
    }
    _resumedAt = null;
    _countEvents(_detector.finish());
    await _flush();
    await _db.finishJourney(
      id,
      ended: DateTime.now().millisecondsSinceEpoch,
      activeMs: _activeMs,
      distanceM: distanceM,
      smallBumps: smallBumps,
      strongImpacts: strongImpacts,
    );
    journeyId = null;
    paused = false;
    notifyListeners();
    unawaited(JourneyStore.instance.refresh()); // local only: nothing is sent until Upload is pressed
    return id;
  }

  /// Press while driving over a bump so we get a label for training.
  Future<void> mark(String label) async {
    if (journeyId == null) return;
    await _db.addMark(journeyId!, DateTime.now().millisecondsSinceEpoch, label);
  }
}
