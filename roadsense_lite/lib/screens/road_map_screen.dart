import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../config.dart';
import '../core/format.dart';
import '../core/road_quality.dart';
import '../core/theme.dart';
import '../services/location_helper.dart';
import '../services/recorder.dart';
import '../services/road_api.dart';
import '../widgets/buttons.dart';
import '../widgets/feedback.dart';
import '../widgets/map_parts.dart';
import '../widgets/road_info_sheet.dart';

/// Full-screen road-quality map. Cells load for the visible area after every
/// move; tap a coloured road segment for its details.
class RoadMapScreen extends StatefulWidget {
  final Recorder recorder;
  const RoadMapScreen({super.key, required this.recorder});

  @override
  State<RoadMapScreen> createState() => _RoadMapScreenState();
}

class _RoadMapScreenState extends State<RoadMapScreen> {
  final _controller = MapController();
  final _api = RoadApi();
  static const _half = 0.000125; // half of CELL_DEG in the backend
  static const _squaresFromZoom = 16.5; // below this, cells are drawn as dots

  List<RoadCell> _cells = [];
  bool _loading = false;
  String? _error;
  DateTime? _loadedAt;
  Timer? _debounce;
  int _request = 0;

  LatLng? _me;
  double? _meAcc;
  bool _follow = true; // keep centred on the user while recording
  bool _squares = false;
  RoadCell? _selected;
  bool _legendOpen = true;

  @override
  void initState() {
    super.initState();
    widget.recorder.addListener(_onRecorder);
  }

  @override
  void dispose() {
    widget.recorder.removeListener(_onRecorder);
    _debounce?.cancel();
    super.dispose();
  }

  void _onRecorder() {
    final p = widget.recorder.lastFix;
    if (p == null || !mounted) return;
    final me = LatLng(p.latitude, p.longitude);
    setState(() {
      _me = me;
      _meAcc = p.accuracy;
    });
    if (_follow) _controller.move(me, _controller.camera.zoom);
  }

  /// On open: centre on the last known position without prompting.
  Future<void> _onReady() async {
    _squares = _controller.camera.zoom >= _squaresFromZoom;
    try {
      final perm = await Geolocator.checkPermission();
      if (perm != LocationPermission.denied && perm != LocationPermission.deniedForever) {
        final p = await Geolocator.getLastKnownPosition();
        if (p != null && mounted) {
          setState(() {
            _me = LatLng(p.latitude, p.longitude);
            _meAcc = p.accuracy;
          });
          _controller.move(_me!, 16);
        }
      }
    } catch (_) {}
    await _load();
  }

  Future<void> _locateMe() async {
    final err = await ensureLocationReady();
    if (err != null) {
      if (mounted) showAppSnack(context, err, error: true);
      return;
    }
    final p = await currentPosition();
    if (!mounted) return;
    if (p == null) {
      showAppSnack(context, 'No location yet. Go near a window and try again.', error: true);
      return;
    }
    setState(() {
      _me = LatLng(p.latitude, p.longitude);
      _meAcc = p.accuracy;
      _follow = true;
    });
    _controller.move(_me!, math.max(_controller.camera.zoom, 16));
    _scheduleLoad();
  }

  void _zoom(double by) {
    final cam = _controller.camera;
    _controller.move(cam.center, (cam.zoom + by).clamp(3, 19));
    _scheduleLoad();
  }

  void _scheduleLoad() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), _load);
  }

  Future<void> _load() async {
    final id = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final cells = await _api.cells(_controller.camera.visibleBounds);
      if (!mounted || id != _request) return;
      setState(() {
        _cells = cells;
        _loadedAt = DateTime.now();
      });
    } catch (e) {
      if (mounted && id == _request) setState(() => _error = '$e');
    } finally {
      if (mounted && id == _request) setState(() => _loading = false);
    }
  }

  void _onEvent(MapEvent e) {
    final squares = e.camera.zoom >= _squaresFromZoom;
    if (squares != _squares) setState(() => _squares = squares);
    if (e is MapEventMoveEnd || e is MapEventFlingAnimationEnd || e is MapEventDoubleTapZoomEnd ||
        e is MapEventScrollWheelZoom) {
      _scheduleLoad();
    }
  }

  /// Finds the cell nearest to the tap, within ~28 px.
  void _onTap(TapPosition tap, LatLng at) {
    if (_cells.isEmpty) return;
    final cam = _controller.camera;
    final tapPx = cam.latLngToScreenPoint(at);
    RoadCell? best;
    var bestD = double.infinity;
    for (final c in _cells) {
      final p = cam.latLngToScreenPoint(c.latLng);
      final d = (p - tapPx).magnitude;
      if (d < bestD) {
        bestD = d;
        best = c;
      }
    }
    if (best == null || bestD > 28) return;
    setState(() => _selected = best);
    showAppSheet<void>(context, (c) => RoadInfoSheet(cell: best!)).then((_) {
      if (mounted) setState(() => _selected = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Stack(children: [
      FlutterMap(
        mapController: _controller,
        options: MapOptions(
          initialCenter: const LatLng(kDefaultLat, kDefaultLon),
          initialZoom: 15,
          minZoom: 3,
          maxZoom: 19,
          backgroundColor: context.palette.field,
          interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
          onMapReady: _onReady,
          onMapEvent: _onEvent,
          onTap: _onTap,
          onPositionChanged: (_, hasGesture) {
            if (hasGesture) _follow = false;
          },
        ),
        children: [
          appTileLayer(context),
          if (_squares)
            PolygonLayer(polygons: [
              for (final c in _cells)
                Polygon(
                  points: [
                    LatLng(c.lat - _half, c.lon - _half),
                    LatLng(c.lat - _half, c.lon + _half),
                    LatLng(c.lat + _half, c.lon + _half),
                    LatLng(c.lat + _half, c.lon - _half),
                  ],
                  color: conditionColor(c.condition).withValues(alpha: c.rated ? 0.6 : 0.35),
                  borderColor: c == _selected ? context.colors.primary : Colors.white.withValues(alpha: 0.7),
                  borderStrokeWidth: c == _selected ? 3 : 1,
                ),
            ])
          else
            CircleLayer(circles: [
              for (final c in _cells)
                CircleMarker(
                  point: c.latLng,
                  radius: c == _selected ? 9 : 6,
                  color: conditionColor(c.condition).withValues(alpha: c.rated ? 0.9 : 0.55),
                  borderColor: c == _selected ? context.colors.primary : Colors.white,
                  borderStrokeWidth: c == _selected ? 3 : 1.5,
                ),
            ]),
          if (_me != null) ...userLocationLayers(context, _me!, _meAcc),
        ],
      ),

      // top: title + status, like a floating search bar
      Positioned(
        left: AppSpace.lg,
        right: AppSpace.lg,
        top: top + AppSpace.md,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            padding: const EdgeInsets.fromLTRB(AppSpace.lg, 10, 6, 10),
            decoration: BoxDecoration(
              color: context.palette.card,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              boxShadow: AppShadows.card(context),
            ),
            child: Row(children: [
              Icon(Icons.map_rounded, color: context.colors.primary),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Road quality', style: context.text.titleMedium),
                  Text(_status(), maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodySmall),
                ]),
              ),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.all(14),
                  child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4)),
                )
              else
                IconButton(tooltip: 'Reload road data', icon: const Icon(Icons.refresh_rounded), onPressed: _load),
            ]),
          ),
          if (_error != null) ...[
            const SizedBox(height: AppSpace.sm),
            Material(
              color: Colors.transparent,
              // leave room for the zoom buttons on the right
              child: Container(
                margin: const EdgeInsets.only(right: 48 + AppSpace.sm),
                decoration: BoxDecoration(
                  color: context.palette.card,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  boxShadow: AppShadows.soft(context),
                ),
                child: ErrorState(message: _error!, onRetry: _load),
              ),
            ),
          ] else if (!_loading && _loadedAt != null && _cells.isEmpty) ...[
            const SizedBox(height: AppSpace.sm),
            Padding(
              padding: const EdgeInsets.only(right: 48 + AppSpace.sm), // zoom buttons
              child: _hint(context, 'No road data here yet. Record and upload journeys to colour these roads.'),
            ),
          ],
        ]),
      ),

      // right: zoom controls
      Positioned(
        right: AppSpace.lg,
        top: top + 110,
        child: Column(children: [
          CircleIconButton(icon: Icons.add_rounded, tooltip: 'Zoom in', onPressed: () => _zoom(1)),
          const SizedBox(height: AppSpace.sm),
          CircleIconButton(icon: Icons.remove_rounded, tooltip: 'Zoom out', onPressed: () => _zoom(-1)),
          const SizedBox(height: AppSpace.sm),
          CircleIconButton(
            icon: _legendOpen ? Icons.layers_clear_outlined : Icons.layers_outlined,
            tooltip: _legendOpen ? 'Hide legend' : 'Show legend',
            onPressed: () => setState(() => _legendOpen = !_legendOpen),
          ),
        ]),
      ),

      // bottom-left: legend + attribution
      Positioned(
        left: AppSpace.lg,
        bottom: AppSpace.lg,
        right: 96,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: _legendOpen ? _legend(context) : const SizedBox.shrink(),
          ),
          const SizedBox(height: 6),
          const MapAttribution(),
        ]),
      ),

      // bottom-right: my location
      Positioned(
        right: AppSpace.lg,
        bottom: AppSpace.lg,
        child: CircleIconButton(
          icon: Icons.near_me_rounded,
          tooltip: 'My location',
          filled: true,
          size: 58,
          onPressed: _locateMe,
        ),
      ),
    ]);
  }

  String _status() {
    if (_loading && _loadedAt == null) return 'Loading road data…';
    if (_loadedAt == null) return 'Pan the map to explore';
    final rated = _cells.where((c) => c.rated).length;
    return '${plural(_cells.length, 'segment')} · $rated rated · updated ${timeAgo(_loadedAt!)}';
  }

  Widget _hint(BuildContext context, String text) => Container(
        padding: const EdgeInsets.all(AppSpace.md),
        decoration: BoxDecoration(
          color: context.palette.card,
          borderRadius: BorderRadius.circular(AppRadius.md),
          boxShadow: AppShadows.soft(context),
        ),
        child: Row(children: [
          Icon(Icons.info_outline, color: context.colors.primary, size: 20),
          const SizedBox(width: AppSpace.sm),
          Expanded(child: Text(text, style: context.text.bodySmall?.copyWith(color: context.palette.textPrimary))),
        ]),
      );

  Widget _legend(BuildContext context) => Container(
        key: const ValueKey('legend'),
        padding: const EdgeInsets.fromLTRB(AppSpace.md, 10, AppSpace.md, 10),
        decoration: BoxDecoration(
          color: context.palette.card,
          borderRadius: BorderRadius.circular(AppRadius.md),
          boxShadow: AppShadows.soft(context),
        ),
        child: Wrap(spacing: AppSpace.md, runSpacing: 6, children: [
          for (final k in ['good', 'fair', 'poor', 'insufficient'])
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  color: hasRating(k) ? conditionColor(k) : Colors.transparent,
                  shape: BoxShape.circle,
                  border: hasRating(k) ? null : Border.all(color: conditionColor(k), width: 2),
                ),
              ),
              const SizedBox(width: 5),
              Text(conditionLabel(k), style: context.text.labelMedium?.copyWith(color: context.palette.textPrimary)),
            ]),
        ]),
      );
}
