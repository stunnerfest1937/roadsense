import 'package:flutter_test/flutter_test.dart';
import 'package:roadsense_lite/services/bump_detector.dart';

const t0 = 1700000000000; // epoch ms
const car = 0.15; // normal shake of a car with the phone in a holder (m/s²)
const scooter = 1.0; // a two-wheeler's handlebar: shakes ~7x more on the same road

typedef Sample = ({int t, double x, double y, double z, double lat, double lon, double speed});

/// Same ride as backend/tests/synthetic.py (bit-identical numbers): a fixed
/// integer generator for the shake and square pulses for the shocks.
/// shocks: (start second, size m/s²) -> 0.1 s up, 0.1 s down by size.
List<Sample> syntheticRide(int seconds, double shake,
    {List<(double, double)> shocks = const [], double speed = 10, int seed = 7}) {
  var state = seed;
  double uniform() {
    state = (state * 1103515245 + 12345) % 2147483648;
    return state / 2147483648;
  }

  double noise() => (uniform() + uniform() + uniform() + uniform() - 2.0) * shake * 1.7320508075688772;

  final rows = <Sample>[];
  for (var i = 0; i < seconds * 50; i++) {
    final offMs = i * 20;
    final x = noise(), y = noise();
    var z = 9.81 + noise();
    for (final (start, size) in shocks) {
      final d = offMs - (start * 1000).toInt();
      if (d >= 0 && d < 200) z += d < 100 ? size : -size;
    }
    rows.add((t: t0 + offMs, x: x, y: y, z: z, lat: 18.5 + speed * offMs / 1000 / 111320, lon: 73.8, speed: speed));
  }
  return rows;
}

List<BumpEvent> detect(List<Sample> ride, [BumpDetector? detector]) {
  final d = detector ?? BumpDetector();
  final out = <BumpEvent>[];
  for (final r in ride) {
    out.addAll(d.add(r.t, r.x, r.y, r.z, speed: r.speed, gpsAcc: 5, lat: r.lat, lon: r.lon));
  }
  return out..addAll(d.finish());
}

/// (second of the ride, label) like the Python tests.
List<(double, String)> summary(List<BumpEvent> events) =>
    [for (final e in events) ((e.t - t0) / 1000, e.strong ? 'strong_impact' : 'small_bump')];

void main() {
  test('normal scooter shake is not a bump (the old fixed rule saw bumps everywhere)', () {
    expect(detect(syntheticRide(120, scooter)), isEmpty);
  });

  test('car: small and strong bumps, at the right place', () {
    expect(detect(syntheticRide(120, car)), isEmpty);
    expect(summary(detect(syntheticRide(120, car, shocks: [(30, 2)]))), [(30.0, 'small_bump')]);
    final strong = detect(syntheticRide(120, car, shocks: [(30, 8)]));
    expect(summary(strong), [(30.0, 'strong_impact')]);
    expect((strong.single.lat - 18.5) * 111320, closeTo(300, 15)); // 30 s at 10 m/s
    expect(strong.single.shake / strong.single.normal, greaterThanOrEqualTo(6));
  });

  test('scooter bumps are judged against its own normal shake', () {
    expect(detect(syntheticRide(120, scooter, shocks: [(60, 3)])), isEmpty);
    expect(summary(detect(syntheticRide(120, scooter, shocks: [(60, 8)]))), [(60.0, 'small_bump')]);
    expect(summary(detect(syntheticRide(120, scooter, shocks: [(60, 18)]))), [(60.0, 'strong_impact')]);
  });

  test('a bump while still learning the vehicle is sorted later, not lost', () {
    final d = BumpDetector();
    final ride = syntheticRide(120, scooter, shocks: [(8, 8)]);
    final out = <BumpEvent>[];
    var calibratingAt10s = false;
    for (final r in ride) {
      out.addAll(d.add(r.t, r.x, r.y, r.z, speed: r.speed, gpsAcc: 5, lat: r.lat, lon: r.lon));
      if (r.t - t0 == 10000) calibratingAt10s = d.calibrating;
    }
    expect(calibratingAt10s, isTrue);
    expect(d.calibrating, isFalse);
    expect(summary(out..addAll(d.finish())), [(8.0, 'small_bump')]);
  });

  test('same events as the server for the same ride', () {
    // backend/tests/test_detect.py::test_same_events_as_the_phone expects this list too
    final ride = syntheticRide(120, scooter, shocks: [(8, 8), (40, 3), (60, 8), (90, 18)]);
    expect(summary(detect(ride)), [(8.0, 'small_bump'), (60.0, 'small_bump'), (90.0, 'strong_impact')]);
  });

  test('slow driving is ignored', () {
    expect(detect(syntheticRide(120, scooter, shocks: [(60, 18)], speed: 1)), isEmpty);
  });

  test('a pause in the data is fine and the detector can be reused', () {
    final d = BumpDetector();
    final ride = syntheticRide(120, car, shocks: [(30, 8), (90, 2)]);
    final paused = [...ride.where((r) => r.t - t0 < 50000 || r.t - t0 >= 70000)]; // 20 s pause
    expect(summary(detect(paused, d)), [(30.0, 'strong_impact'), (90.0, 'small_bump')]);
    expect(summary(detect(syntheticRide(120, scooter, shocks: [(60, 8)]), d)), [(60.0, 'small_bump')]);
  });
}
