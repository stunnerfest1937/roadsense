import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../core/road_quality.dart';
import '../core/theme.dart';
import '../services/location_helper.dart';
import '../services/places_api.dart';
import '../services/route_api.dart';
import '../widgets/animations.dart';
import '../widgets/buttons.dart';
import '../widgets/cards.dart';
import '../widgets/feedback.dart';
import '../widgets/map_parts.dart';
import '../widgets/place_search_field.dart';
import '../widgets/route_card.dart';

/// Pick two places (with autocomplete) -> up to 3 alternative routes -> road
/// condition for each, with Recommended / Smoothest / Shortest / Fastest marked.
/// Place search: our backend's /places. Routing: public OSRM demo server.
class RouteScreen extends StatefulWidget {
  const RouteScreen({super.key});
  @override
  State<RouteScreen> createState() => _RouteScreenState();
}

class _RouteScreenState extends State<RouteScreen> {
  final _places = PlacesApi();
  final _routeApi = RouteApi();

  Place? _from;
  Place? _to;
  LatLng? _near; // ranks suggestions near the user first

  List<RouteOption> _routes = [];
  RouteComparison _cmp = const RouteComparison();
  int _selected = 0;
  String _msg = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadNear();
  }

  /// Uses the phone's last known position for ranking only; never prompts.
  Future<void> _loadNear() async {
    try {
      final perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return;
      final p = await Geolocator.getLastKnownPosition();
      if (p != null && mounted) setState(() => _near = LatLng(p.latitude, p.longitude));
    } catch (_) {/* ranking falls back to all of India */}
  }

  Future<Place?> _myLocation() async {
    if (await ensureLocationReady() != null) return null;
    final p = await currentPosition();
    if (p == null) return null;
    _near = LatLng(p.latitude, p.longitude);
    return Place.currentLocation(p.latitude, p.longitude);
  }

  void _setFrom(Place? p) => setState(() {
        _from = p;
        _clearResults();
      });

  void _setTo(Place? p) => setState(() {
        _to = p;
        _clearResults();
      });

  void _swap() => setState(() {
        final f = _from;
        _from = _to;
        _to = f;
        _clearResults();
      });

  void _clearResults() {
    _routes = [];
    _cmp = const RouteComparison();
    _selected = 0;
    _msg = '';
  }

  bool get _samePlace =>
      _from != null && _to != null && const Distance().as(LengthUnit.Meter, _from!.latLng, _to!.latLng) < 50;

  Future<void> _compare() async {
    final from = _from, to = _to;
    if (from == null || to == null) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _clearResults();
    });
    try {
      final routes = await _routeApi.fetchRoutes(from.latLng, to.latLng);
      if (!mounted) return;
      final cmp = compareRoutes(routes);
      setState(() {
        _routes = routes;
        _cmp = cmp;
        _selected = cmp.recommended ?? 0;
        _msg = routes.isEmpty
            ? 'No routes found.'
            : routes.every((r) => r.score == null)
                ? 'Routes found, but the RoadSense server could not score them (is it running?).'
                : '';
      });
    } on RouteException catch (e) {
      if (mounted) setState(() => _msg = e.message);
    } catch (e) {
      if (mounted) setState(() => _msg = 'Could not get routes: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _viewOnMap(int i) {
    setState(() => _selected = i);
    Navigator.of(context).push(MaterialPageRoute(
      builder: (c) => RouteMapScreen(routes: _routes, comparison: _cmp, initial: i, from: _from!, to: _to!),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final canCompare = _from != null && _to != null && !_samePlace && !_busy;
    return SafeArea(
      bottom: false,
      child: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        behavior: HitTestBehavior.translucent,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(AppSpace.page, AppSpace.md, AppSpace.page, AppSpace.xl),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            Text('Compare routes', style: context.text.headlineSmall),
            const SizedBox(height: 2),
            Text('Find the smoothest way, not just the shortest.', style: context.text.bodySmall),
            const SizedBox(height: AppSpace.lg),
            _endpointsCard(context),
            const SizedBox(height: AppSpace.lg),
            GradientButton(
              label: _busy ? 'Finding routes…' : 'Compare routes',
              icon: Icons.alt_route,
              loading: _busy,
              onPressed: canCompare ? _compare : null,
            ),
            if (!_busy && (_from == null || _to == null))
              _hint('Type a place and pick it from the suggestions, for both From and To.'),
            if (_samePlace) _hint('From and To are the same place.'),
            if (_msg.isNotEmpty && !_busy) ...[
              const SizedBox(height: AppSpace.md),
              ErrorState(message: _msg, onRetry: canCompare ? _compare : null),
            ],
            if (_busy) ...[
              const SizedBox(height: AppSpace.lg),
              const LoadingView(message: 'Finding routes and checking road quality…'),
            ],
            if (_routes.isNotEmpty) ...[
              const SizedBox(height: AppSpace.xl),
              FadeSlideIn(child: _recommendation(context)),
              const SizedBox(height: AppSpace.md),
              FadeSlideIn(delay: FadeSlideIn.stagger(1), child: _preview(context)),
              SectionHeader(title: '${_routes.length} ${_routes.length == 1 ? 'route' : 'routes'}'),
              for (var i = 0; i < _routes.length; i++)
                FadeSlideIn(
                  delay: FadeSlideIn.stagger(i + 2),
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: AppSpace.md),
                    child: RouteCard(
                      route: _routes[i],
                      index: i,
                      comparison: _cmp,
                      selected: i == _selected,
                      onSelect: () => setState(() => _selected = i),
                      onViewMap: () => _viewOnMap(i),
                    ),
                  ),
                ),
              if (_routes.length == 1)
                _hint('The route service offered only one route here. Try places further apart for alternatives.'),
            ],
          ],
        ),
      ),
    );
  }

  Widget _endpointsCard(BuildContext context) => AppCard(
        padding: const EdgeInsets.fromLTRB(AppSpace.md, AppSpace.lg, AppSpace.sm, AppSpace.md),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(padding: EdgeInsets.only(top: 18), child: EndpointConnector(height: 58)),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Column(children: [
              PlaceSearchField(
                label: 'From',
                hint: 'Starting point',
                selected: _from,
                onSelected: _setFrom,
                api: _places,
                near: _near,
                onUseMyLocation: _myLocation,
              ),
              const SizedBox(height: AppSpace.md),
              PlaceSearchField(
                label: 'To',
                hint: 'Destination',
                selected: _to,
                onSelected: _setTo,
                api: _places,
                near: _near,
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 34, left: 2),
            child: IconButton(
              tooltip: 'Swap From and To',
              style: IconButton.styleFrom(backgroundColor: context.palette.field),
              icon: Icon(Icons.swap_vert_rounded, color: context.colors.primary),
              onPressed: (_from != null || _to != null) && !_busy ? _swap : null,
            ),
          ),
        ]),
      );

  Widget _hint(String text) => Padding(
        padding: const EdgeInsets.only(top: AppSpace.md),
        child: Text(text, textAlign: TextAlign.center, style: context.text.bodySmall),
      );

  Widget _recommendation(BuildContext context) {
    final i = _cmp.recommended;
    if (i == null) return const SizedBox.shrink();
    final r = _routes[i];
    return AppCard(
      gradient: AppColors.primaryGradient,
      child: Row(children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), shape: BoxShape.circle),
          child: const Icon(Icons.star_rounded, color: Colors.white),
        ),
        const SizedBox(width: AppSpace.md),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Recommended: Route ${i + 1}',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16)),
            const SizedBox(height: 2),
            Text('${formatMinutes(r.minutes)} · ${r.km.toStringAsFixed(1)} km · ${_cmp.reason}',
                style: TextStyle(color: Colors.white.withValues(alpha: 0.9), fontSize: 13)),
          ]),
        ),
      ]),
    );
  }

  Widget _preview(BuildContext context) => GestureDetector(
        onTap: () => _viewOnMap(_selected),
        child: Container(
          height: 210,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(AppRadius.lg), boxShadow: AppShadows.card(context)),
          clipBehavior: Clip.antiAlias,
          child: Stack(children: [
            IgnorePointer(
              child: RoutesMap(
                key: ValueKey('${_from?.id}-${_to?.id}-${_routes.length}-$_selected'),
                routes: _routes,
                selected: _selected,
              ),
            ),
            Positioned(
              right: 10,
              top: 10,
              child: CircleIconButton(
                icon: Icons.open_in_full_rounded,
                tooltip: 'Full-screen map',
                size: 40,
                onPressed: () => _viewOnMap(_selected),
              ),
            ),
            const Positioned(left: 8, bottom: 6, child: MapAttribution()),
          ]),
        ),
      );
}

/// All routes on a map: the selected one in its road-condition colour, the
/// others in grey, with start and end pins.
class RoutesMap extends StatelessWidget {
  final List<RouteOption> routes;
  final int selected;
  final EdgeInsets padding;
  const RoutesMap({super.key, required this.routes, required this.selected, this.padding = const EdgeInsets.all(36)});

  @override
  Widget build(BuildContext context) {
    final sel = routes[selected];
    return FlutterMap(
      options: MapOptions(
        initialCameraFit: CameraFit.coordinates(coordinates: [for (final r in routes) ...r.points], padding: padding),
        interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
      ),
      children: [
        appTileLayer(context),
        PolylineLayer(polylines: [
          for (var i = 0; i < routes.length; i++)
            if (i != selected)
              Polyline(points: routes[i].points, strokeWidth: 4, color: AppColors.noData.withValues(alpha: 0.7)),
          Polyline(
            points: sel.points,
            strokeWidth: 6,
            color: sel.hasRoadData ? conditionColor(sel.condition) : context.colors.primary,
            borderStrokeWidth: 2,
            borderColor: Colors.white,
          ),
        ]),
        MarkerLayer(markers: [
          dotMarker(sel.points.first, context.colors.primary, size: 18),
          pinMarker(sel.points.last, AppColors.warning),
        ]),
      ],
    );
  }
}

/// Full-screen route view with a details card and a route switcher.
class RouteMapScreen extends StatefulWidget {
  final List<RouteOption> routes;
  final RouteComparison comparison;
  final int initial;
  final Place from, to;
  const RouteMapScreen({
    super.key,
    required this.routes,
    required this.comparison,
    required this.initial,
    required this.from,
    required this.to,
  });

  @override
  State<RouteMapScreen> createState() => _RouteMapScreenState();
}

class _RouteMapScreenState extends State<RouteMapScreen> {
  late int _i = widget.initial;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      body: Stack(children: [
        Positioned.fill(
          child: RoutesMap(
            key: ValueKey(_i),
            routes: widget.routes,
            selected: _i,
            padding: EdgeInsets.fromLTRB(40, top + 80, 40, 320),
          ),
        ),
        Positioned(
          left: AppSpace.lg,
          top: top + AppSpace.md,
          child: CircleIconButton(
            icon: Icons.arrow_back_rounded,
            tooltip: 'Back',
            onPressed: () => Navigator.pop(context),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Container(
            decoration: BoxDecoration(
              color: context.palette.card,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
              boxShadow: AppShadows.card(context),
            ),
            padding: EdgeInsets.fromLTRB(
                AppSpace.page, AppSpace.md, AppSpace.page, AppSpace.lg + MediaQuery.paddingOf(context).bottom),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Center(
                child: Container(
                  width: 40,
                  height: 5,
                  decoration: BoxDecoration(color: context.palette.border, borderRadius: BorderRadius.circular(3)),
                ),
              ),
              const SizedBox(height: AppSpace.md),
              Container(
                padding: const EdgeInsets.all(AppSpace.md),
                decoration: BoxDecoration(color: context.palette.field, borderRadius: BorderRadius.circular(AppRadius.md)),
                child: Row(children: [
                  const EndpointConnector(height: 16),
                  const SizedBox(width: AppSpace.md),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(widget.from.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleSmall),
                      const SizedBox(height: 10),
                      Text(widget.to.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleSmall),
                    ]),
                  ),
                ]),
              ),
              const SizedBox(height: AppSpace.md),
              if (widget.routes.length > 1)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: [
                    for (var i = 0; i < widget.routes.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(right: AppSpace.sm),
                        child: ChoiceChip(
                          label: Text('Route ${i + 1}${i == widget.comparison.recommended ? ' ★' : ''}'),
                          selected: i == _i,
                          onSelected: (_) => setState(() => _i = i),
                        ),
                      ),
                  ]),
                ),
              const SizedBox(height: AppSpace.sm),
              RouteCard(
                route: widget.routes[_i],
                index: _i,
                comparison: widget.comparison,
                selected: true,
                onSelect: () {},
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}
