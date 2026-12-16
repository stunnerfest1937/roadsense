import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'config.dart';
import 'map_screen.dart' show conditionColor;

class RouteOption {
  final List<LatLng> points;
  final double km;
  final double minutes;
  Map<String, dynamic>? score; // from /route-score
  RouteOption(this.points, this.km, this.minutes);
}

/// Type two places -> up to 3 alternative routes -> condition for each.
/// Geocoding: Nominatim. Routing: public OSRM demo server.
/// Both are free but are DEMO servers (fine for a project, not for production).
class RoutePage extends StatefulWidget {
  const RoutePage({super.key});
  @override
  State<RoutePage> createState() => _RoutePageState();
}

class _RoutePageState extends State<RoutePage> {
  final _from = TextEditingController();
  final _to = TextEditingController();
  List<RouteOption> _routes = [];
  int _selected = 0;
  String _msg = '';
  bool _busy = false;
  static const _headers = {'User-Agent': 'RoadSenseLite-student-project'};

  Future<LatLng> _geocode(String q) async {
    final uri = Uri.https('nominatim.openstreetmap.org', '/search',
        {'q': q, 'format': 'json', 'limit': '1'});
    final res = await http.get(uri, headers: _headers);
    final list = jsonDecode(res.body) as List<dynamic>;
    if (list.isEmpty) throw 'Place not found: $q';
    return LatLng(double.parse(list[0]['lat']), double.parse(list[0]['lon']));
  }

  Future<void> _go() async {
    setState(() {
      _busy = true;
      _msg = 'Finding routes…';
      _routes = [];
    });
    try {
      final a = await _geocode(_from.text);
      await Future.delayed(const Duration(seconds: 1)); // Nominatim: max 1 request/second
      final b = await _geocode(_to.text);

      final osrm = Uri.parse('https://router.project-osrm.org/route/v1/driving/'
          '${a.longitude},${a.latitude};${b.longitude},${b.latitude}'
          '?alternatives=3&overview=full&geometries=geojson');
      final res = await http.get(osrm).timeout(const Duration(seconds: 30));
      final routes = (jsonDecode(res.body)['routes'] as List<dynamic>).take(3);

      final options = <RouteOption>[];
      for (final r in routes) {
        final pts = (r['geometry']['coordinates'] as List<dynamic>)
            .map((c) => LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()))
            .toList();
        final opt = RouteOption(pts, (r['distance'] as num) / 1000, (r['duration'] as num) / 60);
        final sc = await http.post(Uri.parse('$kBaseUrl/route-score'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'points': pts.map((p) => [p.latitude, p.longitude]).toList(),
            }));
        opt.score = jsonDecode(sc.body) as Map<String, dynamic>;
        options.add(opt);
      }
      setState(() {
        _routes = options;
        _selected = 0;
        _msg = options.isEmpty ? 'No routes found.' : '';
      });
    } catch (e) {
      setState(() => _msg = 'Error: $e');
    } finally {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sel = _routes.isEmpty ? null : _routes[_selected];
    return Scaffold(
      appBar: AppBar(title: const Text('Compare routes')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Column(children: [
            TextField(controller: _from, decoration: const InputDecoration(labelText: 'From (place name)')),
            TextField(controller: _to, decoration: const InputDecoration(labelText: 'To (place name)')),
            const SizedBox(height: 8),
            FilledButton(onPressed: _busy ? null : _go, child: const Text('Compare routes')),
            if (_msg.isNotEmpty) Padding(padding: const EdgeInsets.all(4), child: Text(_msg)),
          ]),
        ),
        if (sel != null)
          SizedBox(
            height: 260,
            child: FlutterMap(
              key: ValueKey(_selected),
              options: MapOptions(initialCameraFit: CameraFit.coordinates(
                  coordinates: sel.points, padding: const EdgeInsets.all(30))),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.example.roadsense_lite',
                ),
                PolylineLayer(polylines: [
                  Polyline(
                    points: sel.points,
                    strokeWidth: 5,
                    color: conditionColor(sel.score?['condition'] ?? 'insufficient'),
                  ),
                ]),
              ],
            ),
          ),
        Expanded(
          child: ListView(children: [
            for (var i = 0; i < _routes.length; i++) _card(i, _routes[i]),
          ]),
        ),
      ]),
    );
  }

  Widget _card(int i, RouteOption r) {
    final s = r.score ?? {};
    final cond = (s['condition'] ?? 'insufficient') as String;
    return Card(
      color: i == _selected ? Theme.of(context).colorScheme.primaryContainer : null,
      child: ListTile(
        onTap: () => setState(() => _selected = i),
        leading: CircleAvatar(backgroundColor: conditionColor(cond), child: Text('${i + 1}')),
        title: Text('${r.km.toStringAsFixed(1)} km · ${r.minutes.round()} min'),
        subtitle: Text(cond == 'insufficient'
            ? 'Road condition: Insufficient Data'
            : 'Road condition: ${cond[0].toUpperCase()}${cond.substring(1)} · '
                '${s['strong_impacts']} strong impacts, ${s['small_bumps']} small bumps\n'
                'Data coverage: ${s['coverage_label']}'),
        isThreeLine: cond != 'insufficient',
      ),
    );
  }
}
