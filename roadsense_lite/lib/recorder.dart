import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:uuid/uuid.dart';

import 'config.dart';
import 'local_db.dart';

/// Records accelerometer + GPS into SQLite.
///
/// Background collection: the GPS stream runs with a *foreground notification*,
/// which makes Android treat the app as a foreground service. That keeps the
/// process (and our accelerometer stream) alive with the screen off.
class Recorder extends ChangeNotifier {
  final _db = LocalDb.instance;
  StreamSubscription<AccelerometerEvent>? _accSub;
  StreamSubscription<Position>? _gpsSub;
  Timer? _flushTimer;

  final List<Map<String, Object?>> _buffer = [];
  Position? _lastFix;

  String? journeyId;
  bool get recording => journeyId != null;

  // shown on screen
  double x = 0, y = 0, z = 0;
  double speed = 0, gpsAcc = 0;
  int samples = 0;
  String status = 'Idle';

  Future<String?> start() async {
    // --- permissions ---
    if (!await Geolocator.isLocationServiceEnabled()) {
      return 'Turn on GPS (location) first.';
    }
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.denied ||
        perm == LocationPermission.deniedForever) {
      return 'Location permission is required to record a journey.';
    }

    journeyId = const Uuid().v4(); // random id, not linked to the user
    samples = 0;
    _lastFix = null;
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.startJourney(journeyId!, now);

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
      speed = pos.speed;
      gpsAcc = pos.accuracy;
      notifyListeners();
    });

    _accSub = accelerometerEventStream(
      samplingPeriod: const Duration(milliseconds: kSamplePeriodMs),
    ).listen((e) {
      x = e.x;
      y = e.y;
      z = e.z;
      final fix = _lastFix;
      if (fix == null) return; // wait for the first GPS fix
      _buffer.add({
        'journey_id': journeyId,
        't': DateTime.now().millisecondsSinceEpoch,
        'x': e.x, 'y': e.y, 'z': e.z,
        'lat': fix.latitude, 'lon': fix.longitude,
        'speed': fix.speed < 0 ? 0.0 : fix.speed,
        'acc': fix.accuracy,
      });
      samples++;
    });

    _flushTimer = Timer.periodic(const Duration(seconds: 2), (_) => _flush());
    status = 'Recording';
    notifyListeners();
    return null;
  }

  Future<void> _flush() async {
    if (_buffer.isEmpty) return;
    final rows = List<Map<String, Object?>>.from(_buffer);
    _buffer.clear();
    await _db.insertReadings(rows);
    notifyListeners();
  }

  Future<void> stop() async {
    await _accSub?.cancel();
    await _gpsSub?.cancel(); // also removes the foreground notification
    _flushTimer?.cancel();
    await _flush();
    if (journeyId != null) {
      await _db.endJourney(journeyId!, DateTime.now().millisecondsSinceEpoch);
    }
    journeyId = null;
    status = 'Stopped';
    notifyListeners();
  }

  /// Press while driving over a bump so we get a label for training.
  Future<void> mark(String label) async {
    if (journeyId == null) return;
    await _db.addMark(journeyId!, DateTime.now().millisecondsSinceEpoch, label);
    status = 'Marked: $label';
    notifyListeners();
  }
}
