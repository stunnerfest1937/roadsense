import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../config.dart';
import '../core/theme.dart';

/// Base map: OpenStreetMap tiles, softened to sit behind the coloured road
/// data: less saturated in light mode, inverted dark grey in dark mode.
TileLayer appTileLayer(BuildContext context) => TileLayer(
      urlTemplate: kMapTiles,
      userAgentPackageName: 'com.example.roadsense_lite',
      maxNativeZoom: 19,
      tileBuilder: context.isDark ? _darkTileBuilder : _lightTileBuilder,
    );

/// Colour matrix: keep [s] of the colour (0 = grey, 1 = unchanged), optionally
/// invert, then out = scale * value + lift (0-255 scale).
List<double> _tileMatrix(double s, {bool invert = false, double scale = 1, double lift = 0}) {
  const r = 0.2126, g = 0.7152, b = 0.0722; // luminance weights
  final k = 1 - s;
  final sign = invert ? -scale : scale;
  final offset = (invert ? 255 * scale : 0) + lift;
  List<double> row(double cr, double cg, double cb) => [sign * cr, sign * cg, sign * cb, 0, offset];
  return [
    ...row(r * k + s, g * k, b * k),
    ...row(r * k, g * k + s, b * k),
    ...row(r * k, g * k, b * k + s),
    0, 0, 0, 1, 0,
  ];
}

final ColorFilter _lightFilter = ColorFilter.matrix(_tileMatrix(0.55, lift: 6));
final ColorFilter _darkFilter = ColorFilter.matrix(_tileMatrix(0.12, invert: true, scale: 0.8, lift: 14));

Widget _lightTileBuilder(BuildContext context, Widget tile, TileImage image) =>
    ColorFiltered(colorFilter: _lightFilter, child: tile);

Widget _darkTileBuilder(BuildContext context, Widget tile, TileImage image) =>
    ColorFiltered(colorFilter: _darkFilter, child: tile);

/// Required credit line for the map data and tiles.
class MapAttribution extends StatelessWidget {
  const MapAttribution({super.key});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: context.palette.card.withValues(alpha: 0.75),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(kMapAttribution, style: TextStyle(fontSize: 9.5, color: context.palette.textSecondary)),
      );
}

/// "You are here": soft accuracy halo + dot, as in the reference map.
List<Widget> userLocationLayers(BuildContext context, LatLng me, double? accuracyM) {
  final c = context.colors.primary;
  return [
    if (accuracyM != null && accuracyM > 0)
      CircleLayer(circles: [
        CircleMarker(
          point: me,
          radius: accuracyM.clamp(15, 400),
          useRadiusInMeter: true,
          color: c.withValues(alpha: 0.12),
          borderColor: c.withValues(alpha: 0.25),
          borderStrokeWidth: 1,
        ),
      ]),
    MarkerLayer(markers: [
      Marker(
        point: me,
        width: 26,
        height: 26,
        child: Semantics(
          label: 'Your location',
          child: Container(
            decoration: BoxDecoration(
              color: c,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 4),
              boxShadow: [BoxShadow(color: c.withValues(alpha: 0.45), blurRadius: 10)],
            ),
          ),
        ),
      ),
    ]),
  ];
}

/// Teardrop pin (start / end / bump markers).
Marker pinMarker(LatLng point, Color color, {IconData icon = Icons.location_on, double size = 34}) => Marker(
      point: point,
      width: size,
      height: size,
      alignment: Alignment.topCenter,
      child: Icon(icon, color: color, size: size, shadows: const [Shadow(blurRadius: 4, color: Colors.black38)]),
    );

/// Small round marker with a white ring (bumps on a journey map).
Marker dotMarker(LatLng point, Color color, {double size = 14}) => Marker(
      point: point,
      width: size,
      height: size,
      child: Container(
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2),
        ),
      ),
    );
