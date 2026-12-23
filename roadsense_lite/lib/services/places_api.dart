import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'app_settings.dart';

/// A place picked from search suggestions (or the user's own position).
class Place {
  final String id;
  final String name;
  final String address;
  final double lat;
  final double lon;
  final String kind; // e.g. college, station, suburb

  const Place({
    required this.id,
    required this.name,
    required this.address,
    required this.lat,
    required this.lon,
    this.kind = 'place',
  });

  LatLng get latLng => LatLng(lat, lon);

  factory Place.fromJson(Map<String, dynamic> j) => Place(
        id: (j['id'] ?? '').toString(),
        name: j['name'] as String,
        address: (j['address'] ?? '') as String,
        lat: (j['lat'] as num).toDouble(),
        lon: (j['lon'] as num).toDouble(),
        kind: (j['kind'] ?? 'place') as String,
      );

  factory Place.currentLocation(double lat, double lon) => Place(
        id: 'me',
        name: 'Your location',
        address: '${lat.toStringAsFixed(5)}, ${lon.toStringAsFixed(5)}',
        lat: lat,
        lon: lon,
        kind: 'current location',
      );
}

enum SearchFailure { offline, busy, server }

class PlaceSearchException implements Exception {
  final SearchFailure kind;
  final String message;
  const PlaceSearchException(this.kind, this.message);
  @override
  String toString() => message;
}

/// Talks to the backend's /places endpoint. Keeps a small in-app cache so
/// re-typing the same text (or deleting a character and typing it again)
/// does not send another request.
class PlacesApi {
  PlacesApi({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  final Map<String, List<Place>> _cache = {};

  /// [near] ranks places close to the user first. [submit] = the user pressed
  /// the keyboard's search key: the server may then try a slower, wider search.
  Future<List<Place>> search(String query, {LatLng? near, bool submit = false}) async {
    final q = query.trim().replaceAll(RegExp(r'\s+'), ' ');
    final key = '${q.toLowerCase()}|$submit';
    final cached = _cache[key];
    if (cached != null) return cached;

    final params = {
      'q': q,
      'limit': '6',
      if (near != null) 'lat': near.latitude.toStringAsFixed(3),
      if (near != null) 'lon': near.longitude.toStringAsFixed(3),
      if (submit) 'submit': 'true',
    };
    final uri = Uri.parse('${AppSettings.instance.baseUrl}/places').replace(queryParameters: params);

    final http.Response res;
    try {
      res = await _client.get(uri).timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw const PlaceSearchException(
          SearchFailure.offline, 'Search timed out. Check your internet connection.');
    } on SocketException {
      throw const PlaceSearchException(SearchFailure.offline,
          'Cannot reach the RoadSense server. Check Wi-Fi and the server address.');
    } on http.ClientException {
      throw const PlaceSearchException(SearchFailure.offline,
          'Cannot reach the RoadSense server. Check Wi-Fi and the server address.');
    }

    if (res.statusCode == 429) {
      throw const PlaceSearchException(
          SearchFailure.busy, 'Too many searches. Wait a few seconds and try again.');
    }
    if (res.statusCode != 200) {
      throw PlaceSearchException(SearchFailure.server,
          res.statusCode == 503
              ? 'Place search is unavailable right now. Try again shortly.'
              : 'Place search failed (HTTP ${res.statusCode}).');
    }

    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final places = (body['results'] as List<dynamic>)
        .map((e) => Place.fromJson(e as Map<String, dynamic>))
        .toList();
    _cache[key] = places;
    return places;
  }

  /// Area name for a point ("Baner"), or null when none is known there.
  /// Throws [PlaceSearchException] when the server cannot be reached.
  Future<Place?> reverse(double lat, double lon) async {
    final uri = Uri.parse('${AppSettings.instance.baseUrl}/reverse').replace(queryParameters: {
      'lat': lat.toStringAsFixed(3), // ~100 m: area names need no more
      'lon': lon.toStringAsFixed(3),
    });
    final http.Response res;
    try {
      res = await _client.get(uri).timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw const PlaceSearchException(SearchFailure.offline, 'Lookup timed out.');
    } on SocketException {
      throw const PlaceSearchException(SearchFailure.offline, 'Cannot reach the RoadSense server.');
    } on http.ClientException {
      throw const PlaceSearchException(SearchFailure.offline, 'Cannot reach the RoadSense server.');
    }
    if (res.statusCode == 404) return null;
    if (res.statusCode != 200) {
      throw PlaceSearchException(
          res.statusCode == 429 ? SearchFailure.busy : SearchFailure.server, 'Lookup failed (HTTP ${res.statusCode}).');
    }
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    return Place(id: 'area', name: j['name'] as String, address: (j['address'] ?? '') as String, lat: lat, lon: lon, kind: 'area');
  }
}
