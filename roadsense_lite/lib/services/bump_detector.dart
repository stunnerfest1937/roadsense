import 'dart:collection';
import 'dart:math' as math;

/// A bump found while recording.
class BumpEvent {
  final int t; // epoch ms (centre of the 2 s window)
  final double lat, lon;
  final bool strong;

  /// Shake of the bump and the vehicle's normal shake at that time (m/s²).
  final double shake, normal;
  const BumpEvent(this.t, this.lat, this.lon, this.strong, {this.shake = 0, this.normal = 0});

  Map<String, Object?> toRow(String journeyId) => {
        'journey_id': journeyId,
        't': t,
        'lat': lat,
        'lon': lon,
        'label': strong ? 'strong_impact' : 'small_bump',
      };
}

class _Bin {
  int n = 0;
  double minS = double.infinity, maxS = -double.infinity;
  double speedSum = 0, latSum = 0, lonSum = 0, maxAcc = 0;
}

class _Window {
  final int t; // centre, epoch ms
  final double shake, speed, acc, lat, lon;
  const _Window(this.t, this.shake, this.speed, this.acc, this.lat, this.lon);
}

/// Sorts shocks into small bumps and strong impacts, for any vehicle.
/// Same rule and steps as the server (backend/app/features.py + detect.py), so
/// the Record screen can show bumps while driving:
///
/// - shake = peak-to-peak of the acceleration strength in 2 s windows sliding
///   by 1 s (at least 10 samples); the strength gets a sign from the direction
///   of gravity so hard down-swings are not folded back
/// - normal shake ("floor") = lower quartile of the last 180 driving windows
///   (~3 min), never below 1.0 m/s²
/// - small bump: shake ≥ 2.5 × normal; strong impact: ≥ 6 × normal
/// - the first 20 driving windows only teach the normal shake; they are sorted
///   as soon as it is known (events can arrive ~20 s late at the start)
/// - ignored below 2 m/s (~7 km/h) or with GPS error over 30 m
/// - overlapping bumpy windows are one bump; a missing window (pause, lost
///   GPS) ends a bump
///
/// The server repeats this after upload on the uploaded part of the trip, so
/// its counts can differ slightly; the road map always uses the server's.
class BumpDetector {
  BumpDetector({
    this.smallRatio = 2.5,
    this.strongRatio = 6.0,
    this.floorMin = 1.0,
    this.minSpeed = 2.0,
    this.maxGpsErr = 30,
    this.minSamples = 10,
  });

  /// Bump this when the rule changes: stored journeys are analysed again.
  static const ruleVersion = 2;
  static const floorWarmup = 20;
  static const floorWindows = 180;
  static const gravityAlpha = 0.02;

  final double smallRatio, strongRatio, floorMin, minSpeed, maxGpsErr;
  final int minSamples;

  // which way is down (slow average of the readings)
  double? _gx, _gy, _gz;

  // 1 s bins on a grid starting at the first sample
  int? _t0;
  final Map<int, _Bin> _bins = {};
  int _nextStart = 0; // next window (by start second) to evaluate
  int? _lastWindowT;

  // the vehicle's normal shake
  final ListQueue<double> _recent = ListQueue();
  final List<_Window?> _pending = []; // before the floor is known (null = break)
  bool _ready = false;

  // current bump
  _Window? _best;
  double _bestFloor = 0;
  bool _runStrong = false;

  /// True while the vehicle's normal shake is still being learned.
  bool get calibrating => !_ready;

  /// Feed one accelerometer sample (time order). Returns the bumps that
  /// finished, usually none.
  List<BumpEvent> add(int tMs, double x, double y, double z,
      {required double speed, required double gpsAcc, required double lat, required double lon}) {
    final out = <BumpEvent>[];
    // signed strength, as features.signed_magnitude
    _gx ??= x;
    _gy ??= y;
    _gz ??= z;
    final m = math.sqrt(x * x + y * y + z * z);
    final s = x * _gx! + y * _gy! + z * _gz! < 0 ? -m : m;
    const a = gravityAlpha, b = 1.0 - gravityAlpha;
    _gx = a * x + b * _gx!;
    _gy = a * y + b * _gy!;
    _gz = a * z + b * _gz!;

    _t0 ??= tMs;
    final i = (tMs - _t0!) ~/ 1000;
    if (i < _nextStart) return out; // clock went backwards: too late for its window
    // windows [k, k+2) are complete once a sample of second k+2 arrives
    while (_nextStart + 2 <= i) {
      _evaluate(_nextStart, out);
      _bins.remove(_nextStart);
      _nextStart++;
      if (_bins.isEmpty) _nextStart = math.max(_nextStart, i - 1); // skip a long gap
    }
    final bin = _bins.putIfAbsent(i, _Bin.new);
    bin.n++;
    if (s < bin.minS) bin.minS = s;
    if (s > bin.maxS) bin.maxS = s;
    bin.speedSum += speed;
    bin.latSum += lat;
    bin.lonSum += lon;
    if (gpsAcc > bin.maxAcc) bin.maxAcc = gpsAcc;
    return out;
  }

  /// End of the journey: sorts what is left. The detector is then reset.
  List<BumpEvent> finish() {
    final out = <BumpEvent>[];
    if (!_ready) _replay(_floor(), out); // short trip: the best floor we have
    _endRun(out);
    reset();
    return out;
  }

  void reset() {
    _gx = _gy = _gz = null;
    _t0 = null;
    _bins.clear();
    _nextStart = 0;
    _lastWindowT = null;
    _recent.clear();
    _pending.clear();
    _ready = false;
    _best = null;
    _runStrong = false;
  }

  void _evaluate(int k, List<BumpEvent> out) {
    final b0 = _bins[k], b1 = _bins[k + 1];
    final n = (b0?.n ?? 0) + (b1?.n ?? 0);
    if (n < minSamples) return; // too few samples: no window, like the server
    final maxS = math.max(b0?.maxS ?? -double.infinity, b1?.maxS ?? -double.infinity);
    final minS = math.min(b0?.minS ?? double.infinity, b1?.minS ?? double.infinity);
    final w = _Window(
      _t0! + k * 1000 + 1000,
      maxS - minS,
      ((b0?.speedSum ?? 0) + (b1?.speedSum ?? 0)) / n,
      math.max(b0?.maxAcc ?? 0, b1?.maxAcc ?? 0),
      ((b0?.latSum ?? 0) + (b1?.latSum ?? 0)) / n,
      ((b0?.lonSum ?? 0) + (b1?.lonSum ?? 0)) / n,
    );
    final last = _lastWindowT;
    if (last != null && w.t - last > 1000) _gap(out); // a missing window
    _lastWindowT = w.t;
    _feed(w, out);
  }

  bool _usable(_Window w) => w.speed >= minSpeed && w.acc <= maxGpsErr;

  double _floor() {
    if (_recent.isEmpty) return floorMin;
    final s = _recent.toList()..sort();
    return math.max(floorMin, s[(0.25 * (s.length - 1)).floor()]);
  }

  void _remember(double shake) {
    _recent.addLast(shake);
    if (_recent.length > floorWindows) _recent.removeFirst();
  }

  void _feed(_Window w, List<BumpEvent> out) {
    if (!_ready) {
      _pending.add(w);
      if (_usable(w)) {
        _remember(w.shake);
        if (_recent.length >= floorWarmup) _replay(_floor(), out);
      }
      return;
    }
    _step(w, _floor(), out);
    if (_usable(w)) _remember(w.shake);
  }

  void _gap(List<BumpEvent> out) {
    if (_ready) {
      _endRun(out);
    } else {
      _pending.add(null);
    }
  }

  void _replay(double floor, List<BumpEvent> out) {
    _ready = true;
    for (final w in _pending) {
      if (w == null) {
        _endRun(out);
      } else {
        _step(w, floor, out);
      }
    }
    _pending.clear();
  }

  void _step(_Window w, double floor, List<BumpEvent> out) {
    final ratio = _usable(w) ? w.shake / floor : 0.0;
    if (ratio < smallRatio) {
      _endRun(out);
      return;
    }
    // consecutive bumpy windows overlap: one bump, at its strongest window
    if (_best == null || w.shake > _best!.shake) {
      _best = w;
      _bestFloor = floor;
    }
    _runStrong = _runStrong || ratio >= strongRatio;
  }

  void _endRun(List<BumpEvent> out) {
    final w = _best;
    if (w != null) out.add(BumpEvent(w.t, w.lat, w.lon, _runStrong, shake: w.shake, normal: _bestFloor));
    _best = null;
    _runStrong = false;
  }
}
