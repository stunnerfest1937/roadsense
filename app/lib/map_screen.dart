import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'config.dart';

Color conditionColor(String c) => switch (c) {
      'good' => Colors.green,
      'fair' => Colors.orange,
      'poor' => Colors.red,
      _ => Colors.grey, // insufficient
    };

/// Shows road-condition cells (coloured squares) for the visible map area.
class MapPage extends StatefulWidget {
  const MapPage({super.key});
  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> {
  final _controller = MapController();
  List<dynamic> _cells = [];
  String _msg = 'Pan the map, then tap Refresh.';
  static const _half = 0.000125; // half of CELL_DEG in the backend

  Future<void> _load() async {
    final b = _controller.camera.visibleBounds;
    try {
      final uri = Uri.parse('$kBaseUrl/cells'
          '?min_lat=${b.south}&min_lon=${b.west}&max_lat=${b.north}&max_lon=${b.east}');
      final res = await http.get(uri).timeout(const Duration(seconds: 20));
      final data = jsonDecode(res.body) as List<dynamic>;
      setState(() {
        _cells = data;
        _msg = '${data.length} road cells';
      });
    } catch (e) {
      setState(() => _msg = 'Could not load: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Road map · $_msg')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _load,
        icon: const Icon(Icons.refresh),
        label: const Text('Refresh'),
      ),
      body: Column(children: [
        Expanded(
          child: FlutterMap(
            mapController: _controller,
            options: MapOptions(
              initialCenter: const LatLng(12.9716, 77.5946), // change to your city
              initialZoom: 15,
              onMapReady: _load,
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.example.roadsense_lite',
              ),
              PolygonLayer(polygons: [
                for (final c in _cells)
                  Polygon(
                    points: [
                      LatLng(c['lat'] - _half, c['lon'] - _half),
                      LatLng(c['lat'] - _half, c['lon'] + _half),
                      LatLng(c['lat'] + _half, c['lon'] + _half),
                      LatLng(c['lat'] + _half, c['lon'] - _half),
                    ],
                    color: conditionColor(c['condition']).withOpacity(0.55),
                    borderStrokeWidth: 0,
                  ),
              ]),
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.all(8),
          child: Wrap(spacing: 12, children: [
            _Legend(Colors.green, 'Good'),
            _Legend(Colors.orange, 'Fair'),
            _Legend(Colors.red, 'Poor'),
            _Legend(Colors.grey, 'Insufficient data'),
          ]),
        ),
      ]),
    );
  }
}

class _Legend extends StatelessWidget {
  final Color color;
  final String text;
  const _Legend(this.color, this.text);
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 14, height: 14, color: color),
        const SizedBox(width: 4),
        Text(text),
      ]);
}
