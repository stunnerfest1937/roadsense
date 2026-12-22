import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:roadsense_lite/services/places_api.dart';
import 'package:roadsense_lite/services/route_api.dart';

RouteOption route(double km, double min, String condition, {double? badRate}) => RouteOption(
      const [LatLng(18.5, 73.8), LatLng(18.6, 73.9)],
      km,
      min,
      score: {'condition': condition, 'bad_rate': badRate, 'coverage_label': 'high'},
    );

void main() {
  test('shortest, fastest and smoothest can be different routes', () {
    final c = compareRoutes([
      route(10, 25, 'poor', badRate: 2.0),
      route(12, 20, 'fair', badRate: 1.0),
      route(14, 30, 'good', badRate: 0.2),
    ]);
    expect(c.shortest, 0);
    expect(c.fastest, 1);
    expect(c.smoothest, 2);
  });

  test('same condition: fewer bumps wins, then shorter', () {
    final c = compareRoutes([
      route(10, 20, 'good', badRate: 0.4),
      route(11, 21, 'good', badRate: 0.1),
      route(9, 21, 'good', badRate: 0.1),
    ]);
    expect(c.smoothest, 2);
  });

  test('a road with no data is never called smoothest', () {
    final c = compareRoutes([
      route(10, 20, 'insufficient'),
      route(12, 22, 'poor', badRate: 3),
    ]);
    expect(c.smoothest, 1);
    expect(compareRoutes([route(10, 20, 'insufficient')]).smoothest, isNull);
  });

  test('unscored routes (server down) still get shortest/fastest', () {
    final c = compareRoutes([RouteOption(const [], 8, 15), RouteOption(const [], 6, 18)]);
    expect(c.shortest, 1);
    expect(c.fastest, 0);
    expect(c.smoothest, isNull);
  });

  test('Place.fromJson reads the /places format', () {
    final p = Place.fromJson({
      'id': 'N7', 'name': 'Vishwakarma Institute of Technology (VIT)',
      'address': 'Upper Indira Nagar, Pune, Maharashtra', 'lat': 18.4636, 'lon': 73.8682,
      'kind': 'college', 'source': 'photon',
    });
    expect(p.latLng.latitude, closeTo(18.4636, 1e-9));
    expect(p.kind, 'college');
  });

  test('recommended: smoothest when at most 20% slower than the fastest', () {
    final c = compareRoutes([
      route(10, 20, 'poor', badRate: 2.0),
      route(12, 23, 'good', badRate: 0.2), // 15% slower
    ]);
    expect(c.recommended, 1);
    expect(c.reason, contains('3 min slower'));
  });

  test('recommended: fastest when the smoothest is much slower', () {
    final c = compareRoutes([
      route(10, 20, 'poor', badRate: 2.0),
      route(25, 40, 'good', badRate: 0.2), // 100% slower
    ]);
    expect(c.recommended, 0);
    expect(c.smoothest, 1);
  });

  test('recommended: fastest when there is no road data at all', () {
    final c = compareRoutes([route(10, 25, 'insufficient'), route(12, 20, 'insufficient')]);
    expect(c.recommended, 1);
    expect(c.reason, contains('No road-quality data'));
  });

  test('a single route is recommended and named from OSRM', () {
    final r = RouteOption(const [LatLng(18.5, 73.8), LatLng(18.6, 73.9)], 5, 9, summary: 'NH48');
    expect(compareRoutes([r]).recommended, 0);
    expect(r.quality, isNull); // no score at all
  });
}
