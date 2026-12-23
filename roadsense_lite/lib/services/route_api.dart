import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../config.dart';
import '../core/road_quality.dart';
import 'app_settings.dart';

/// One alternative route plus its road-condition score from /route-score.
class RouteOption {
  final List<LatLng> points;
  final double km;
  final double minutes;

  /// Main roads of the route from OSRM, e.g. "Mumbai-Pune Expressway, NH48".
  final String summary;
  Map<String, dynamic>? score; // null = the RoadSense server could not score it

  RouteOption(this.points, this.km, this.minutes, {this.score, this.summary = ''});

  String get condition => (score?['condition'] ?? 'insufficient') as String;
  bool get hasRoadData => score != null && condition != 'insufficient';

  /// Bumps per cell per pass, strong impacts counted triple (lower = smoother).
  double? get badRate => (score?['bad_rate'] as num?)?.toDouble();
  int get strongImpacts => (score?['strong_impacts'] as num?)?.toInt() ?? 0;
  int get smallBumps => (score?['small_bumps'] as num?)?.toInt() ?? 0;
  int get bumps => strongImpacts + smallBumps;

  /// 0-100, null when there is not enough road data.
  int? get quality => hasRoadData ? qualityScore(badRate) : null;
  String get coverageLabel => (score?['coverage_label'] ?? 'low') as String;
}

class RouteComparison {
  final int? shortest;
  final int? fastest;

  /// null when no route has enough road data to judge smoothness.
  final int? smoothest;

  /// The route we suggest, and why (shown to the user).
  final int? recommended;
  final String reason;
  const RouteComparison({this.shortest, this.fastest, this.smoothest, this.recommended, this.reason = ''});
}

/// How much slower than the fastest route the smoothest may be and still be recommended.
const kSmoothDetourLimit = 1.2;

const _conditionRank = {'good': 0, 'fair': 1, 'poor': 2};

/// Shortest = least km, fastest = least minutes, smoothest = best road condition,
/// then fewest bumps per pass, then shortest. Routes without enough data never
/// count as smoothest, so a road nobody has driven is not called "smooth".
RouteComparison compareRoutes(List<RouteOption> routes) {
  if (routes.isEmpty) return const RouteComparison();
  int argMin(double Function(RouteOption) f) {
    var best = 0;
    for (var i = 1; i < routes.length; i++) {
      if (f(routes[i]) < f(routes[best])) best = i;
    }
    return best;
  }

  int? smoothest;
  for (var i = 0; i < routes.length; i++) {
    final r = routes[i];
    if (!r.hasRoadData) continue;
    if (smoothest == null || _smoother(r, routes[smoothest])) smoothest = i;
  }
  final fastest = argMin((r) => r.minutes);
  final int recommended;
  final String reason;
  if (routes.length == 1) {
    recommended = 0;
    reason = 'The only route found.';
  } else if (smoothest == null) {
    recommended = fastest;
    reason = 'Fastest route. No road-quality data on these roads yet.';
  } else if (smoothest == fastest) {
    recommended = smoothest;
    reason = 'Smoothest road and the fastest route.';
  } else if (routes[smoothest].minutes <= routes[fastest].minutes * kSmoothDetourLimit) {
    recommended = smoothest;
    final extra = (routes[smoothest].minutes - routes[fastest].minutes).round();
    reason = 'Smoothest road, only $extra min slower than the fastest.';
  } else {
    recommended = fastest;
    reason = 'Fastest route. The smoothest one is over '
        '${((kSmoothDetourLimit - 1) * 100).round()}% slower.';
  }
  return RouteComparison(
    shortest: argMin((r) => r.km),
    fastest: fastest,
    smoothest: smoothest,
    recommended: recommended,
    reason: reason,
  );
}

bool _smoother(RouteOption a, RouteOption b) {
  final ca = _conditionRank[a.condition] ?? 9, cb = _conditionRank[b.condition] ?? 9;
  if (ca != cb) return ca < cb;
  final ra = a.badRate ?? double.infinity, rb = b.badRate ?? double.infinity;
  if (ra != rb) return ra < rb;
  return a.km < b.km;
}

class RouteException implements Exception {
  final String message;
  const RouteException(this.message);
  @override
  String toString() => message;
}

class RouteApi {
  RouteApi({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;

  /// Up to 3 driving routes between two coordinates, each scored by the backend.
  Future<List<RouteOption>> fetchRoutes(LatLng from, LatLng to) async {
    final osrm = Uri.parse('$kOsrmBaseUrl/route/v1/driving/'
        '${from.longitude},${from.latitude};${to.longitude},${to.latitude}'
        '?alternatives=3&overview=full&geometries=geojson');

    final Map<String, dynamic> body;
    try {
      final res = await _client.get(osrm).timeout(const Duration(seconds: 30));
      if (res.statusCode == 429) {
        throw const RouteException('Route service is busy. Wait a few seconds and try again.');
      }
      body = jsonDecode(res.body) as Map<String, dynamic>;
    } on TimeoutException {
      throw const RouteException('Route service timed out. Check your internet connection.');
    } on SocketException {
      throw const RouteException('No internet connection: could not reach the route service.');
    } on http.ClientException {
      throw const RouteException('No internet connection: could not reach the route service.');
    } on FormatException {
      throw const RouteException('Route service sent an unexpected reply. Try again.');
    }

    if (body['code'] != 'Ok') {
      throw RouteException(body['code'] == 'NoRoute'
          ? 'No road route found between these places.'
          : 'Route service error: ${body['message'] ?? body['code']}');
    }

    final options = (body['routes'] as List<dynamic>).take(3).map((r) {
      final pts = (r['geometry']['coordinates'] as List<dynamic>)
          .map((c) => LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()))
          .toList();
      final legs = (r['legs'] as List<dynamic>?) ?? const [];
      final summary = legs.isEmpty ? '' : ((legs.first as Map<String, dynamic>)['summary'] ?? '') as String;
      return RouteOption(pts, (r['distance'] as num) / 1000, (r['duration'] as num) / 60, summary: summary);
    }).toList();

    // Score all routes at the same time. A failed score leaves score == null:
    // routes are still shown, just without road-condition data.
    await Future.wait(options.map((o) async => o.score = await _score(o.points)));
    return options;
  }

  Future<Map<String, dynamic>?> _score(List<LatLng> pts) async {
    try {
      final res = await _client
          .post(Uri.parse('${AppSettings.instance.baseUrl}/route-score'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({'points': pts.map((p) => [p.latitude, p.longitude]).toList()}))
          .timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) return null;
      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }
}
