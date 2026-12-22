import 'dart:async';
import 'dart:convert';

import 'package:flutter_map/flutter_map.dart' show LatLngBounds;
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../core/road_quality.dart';
import 'app_settings.dart';

/// One ~28 m road cell from GET /cells.
class RoadCell {
  final String id;
  final double lat, lon;
  final String condition; // good | fair | poor | insufficient
  final double? badRate;
  final double confidence; // 0..1 (journeys / 5)
  final int journeys, smallBumps, strongImpacts;
  final DateTime? lastUpdated;

  const RoadCell({
    required this.id,
    required this.lat,
    required this.lon,
    required this.condition,
    required this.badRate,
    required this.confidence,
    required this.journeys,
    required this.smallBumps,
    required this.strongImpacts,
    required this.lastUpdated,
  });

  factory RoadCell.fromJson(Map<String, dynamic> j) {
    final last = j['last_updated'] as num?;
    return RoadCell(
      id: (j['cell'] ?? '${j['lat']},${j['lon']}').toString(),
      lat: (j['lat'] as num).toDouble(),
      lon: (j['lon'] as num).toDouble(),
      condition: (j['condition'] ?? 'insufficient') as String,
      badRate: (j['bad_rate'] as num?)?.toDouble(),
      confidence: ((j['confidence'] as num?) ?? 0).toDouble(),
      journeys: ((j['passes'] as num?) ?? 0).toInt(),
      smallBumps: ((j['small'] as num?) ?? 0).toInt(),
      strongImpacts: ((j['strong'] as num?) ?? 0).toInt(),
      lastUpdated: last == null ? null : DateTime.fromMillisecondsSinceEpoch(last.toInt()),
    );
  }

  LatLng get latLng => LatLng(lat, lon);
  int get bumps => smallBumps + strongImpacts;
  bool get rated => hasRating(condition);
  int? get quality => rated ? qualityScore(badRate) : null;
}

/// What the server found in one uploaded journey.
class ServerJourney {
  final int readings, smallBumps, strongImpacts, cells;
  const ServerJourney(this.readings, this.smallBumps, this.strongImpacts, this.cells);
}

class RoadApiException implements Exception {
  final String message;
  const RoadApiException(this.message);
  @override
  String toString() => message;
}

class RoadApi {
  RoadApi({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;

  String get _base => AppSettings.instance.baseUrl;

  Future<List<RoadCell>> cells(LatLngBounds b) async {
    final uri = Uri.parse('$_base/cells').replace(queryParameters: {
      'min_lat': '${b.south}',
      'min_lon': '${b.west}',
      'max_lat': '${b.north}',
      'max_lon': '${b.east}',
    });
    final body = await _get(uri);
    return (jsonDecode(body) as List<dynamic>)
        .map((e) => RoadCell.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// null when the journey is not on the server (not uploaded yet).
  Future<ServerJourney?> journey(String id) async {
    try {
      final j = jsonDecode(await _get(Uri.parse('$_base/journeys/$id'))) as Map<String, dynamic>;
      return ServerJourney((j['readings'] as num).toInt(), (j['small_bumps'] as num).toInt(),
          (j['strong_impacts'] as num).toInt(), (j['cells'] as num).toInt());
    } on _NotFound {
      return null;
    }
  }

  /// True when a RoadSense server answers at [baseUrl] (default: the saved one).
  Future<bool> health([String? baseUrl]) async {
    try {
      final res = await _client
          .get(Uri.parse('${baseUrl ?? _base}/health'))
          .timeout(const Duration(seconds: 5));
      return res.statusCode == 200 && res.body.contains('ok');
    } catch (_) {
      return false;
    }
  }

  Future<String> _get(Uri uri) async {
    final http.Response res;
    try {
      res = await _client.get(uri).timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const RoadApiException('The RoadSense server did not answer in time.');
    } catch (_) {
      throw const RoadApiException('Cannot reach the RoadSense server. Check Wi-Fi and the server address.');
    }
    if (res.statusCode == 404) throw const _NotFound();
    if (res.statusCode != 200) throw RoadApiException('Server error (HTTP ${res.statusCode}).');
    return res.body;
  }
}

class _NotFound implements Exception {
  const _NotFound();
}
