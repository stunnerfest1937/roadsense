import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart' show LatLngBounds;
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../config.dart';
import '../core/format.dart';
import '../core/road_quality.dart';
import '../core/theme.dart';
import '../services/app_settings.dart';
import '../services/journey_store.dart';
import '../services/location_helper.dart';
import '../services/places_api.dart';
import '../services/recorder.dart';
import '../services/road_api.dart';
import '../widgets/animations.dart';
import '../widgets/cards.dart';
import '../widgets/feedback.dart';
import '../widgets/journey_card.dart';
import 'history_screen.dart';
import 'home_shell.dart';
import 'journey_actions.dart';
import 'journey_detail_screen.dart';

/// Dashboard: where you are, start a journey, your totals, nearby road
/// quality, shortcuts and recent journeys.
class HomeScreen extends StatefulWidget {
  final Recorder recorder;
  final ValueChanged<int> onNavigate;
  const HomeScreen({super.key, required this.recorder, required this.onNavigate});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

enum _LocState { loading, ok, needsPermission, off, unknown }

class _HomeScreenState extends State<HomeScreen> {
  final _road = RoadApi();
  _LocState _locState = _LocState.loading;
  LatLng? _here;
  String? _areaName;

  List<RoadCell>? _nearby;
  String? _nearbyError;
  bool _nearbyLoading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshAll());
  }

  Future<void> _refreshAll() async {
    await Future.wait([
      JourneyStore.instance.refresh(lookUpNames: true),
      _loadLocation().then((_) => _loadNearby()),
    ]);
  }

  /// Never prompts by itself: shows an "Allow" button instead.
  Future<void> _loadLocation({bool ask = false}) async {
    if (ask) {
      final err = await ensureLocationReady();
      if (err != null && mounted) showAppSnack(context, err, error: true);
    }
    setState(() => _locState = _LocState.loading);
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        if (mounted) setState(() => _locState = _LocState.off);
        return;
      }
      final perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        if (mounted) setState(() => _locState = _LocState.needsPermission);
        return;
      }
      final p = await currentPosition(timeout: const Duration(seconds: 8));
      if (!mounted) return;
      if (p == null) {
        setState(() => _locState = _LocState.unknown);
        return;
      }
      setState(() {
        _here = LatLng(p.latitude, p.longitude);
        _locState = _LocState.ok;
      });
      try {
        final area = await PlacesApi().reverse(p.latitude, p.longitude);
        if (mounted) setState(() => _areaName = area == null ? null : '${area.name}${area.address.isEmpty ? '' : ', ${area.address.split(',').first}'}');
      } catch (_) {/* coordinates are shown instead */}
    } catch (_) {
      if (mounted) setState(() => _locState = _LocState.unknown);
    }
  }

  /// Road cells within ~5 km of the user (or the default city).
  Future<void> _loadNearby() async {
    setState(() {
      _nearbyLoading = true;
      _nearbyError = null;
    });
    final c = _here ?? const LatLng(kDefaultLat, kDefaultLon);
    const d = 0.045; // ≈ 5 km
    try {
      final cells = await _road.cells(LatLngBounds(LatLng(c.latitude - d, c.longitude - d), LatLng(c.latitude + d, c.longitude + d)));
      if (mounted) setState(() => _nearby = cells);
    } catch (e) {
      if (mounted) setState(() => _nearbyError = '$e');
    } finally {
      if (mounted) setState(() => _nearbyLoading = false);
    }
  }

  void _openJourney(JourneySummary j) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (c) => JourneyDetailScreen(journey: j)));

  @override
  Widget build(BuildContext context) => SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _refreshAll,
          child: ListenableBuilder(
            listenable: Listenable.merge([JourneyStore.instance, widget.recorder, AppSettings.instance]),
            builder: (context, _) {
              final store = JourneyStore.instance;
              final items = <Widget>[
                _header(context),
                const SizedBox(height: AppSpace.lg),
                _locationCard(context),
                const SizedBox(height: AppSpace.lg),
                _heroCard(context),
                const SizedBox(height: AppSpace.lg),
                Row(children: [
                  Expanded(
                    child: StatTile(
                      icon: Icons.route_outlined,
                      color: AppColors.primary,
                      value: '${store.totalJourneys}',
                      label: 'Journeys',
                      onTap: () => _openHistory(),
                    ),
                  ),
                  const SizedBox(width: AppSpace.md),
                  Expanded(
                    child: StatTile(
                      icon: Icons.straighten,
                      color: AppColors.secondary,
                      value: distanceParts(store.totalDistanceM).$1,
                      unit: distanceParts(store.totalDistanceM).$2,
                      label: 'Distance',
                    ),
                  ),
                  const SizedBox(width: AppSpace.md),
                  Expanded(
                    child: StatTile(
                      icon: Icons.vibration,
                      color: AppColors.rose,
                      value: '${store.totalBumps}',
                      label: 'Bumps',
                    ),
                  ),
                ]),
                const SizedBox(height: AppSpace.lg),
                _overviewCard(context),
                const SectionHeader(title: 'Explore'),
                IntrinsicHeight(
                  child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Expanded(
                      child: FeatureCard(
                        icon: Icons.map_outlined,
                        title: 'Road Map',
                        subtitle: 'See road quality around you',
                        gradient: AppColors.primaryGradient,
                        onTap: () => widget.onNavigate(AppTab.map),
                      ),
                    ),
                    const SizedBox(width: AppSpace.md),
                    Expanded(
                      child: FeatureCard(
                        icon: Icons.alt_route,
                        title: 'Compare Routes',
                        subtitle: 'Find the smoothest way',
                        gradient: AppColors.roseGradient,
                        onTap: () => widget.onNavigate(AppTab.routes),
                      ),
                    ),
                  ]),
                ),
                SectionHeader(
                  title: 'Recent journeys',
                  action: store.journeys.isEmpty ? null : 'See all',
                  onAction: _openHistory,
                ),
                if (!store.loaded)
                  const LoadingView(message: 'Loading journeys…')
                else if (store.journeys.isEmpty)
                  const AppCard(
                    child: EmptyState(
                      icon: Icons.route_outlined,
                      title: 'No journeys yet',
                      message: 'Your recorded journeys will appear here.',
                    ),
                  )
                else
                  for (final j in store.journeys.take(3))
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpace.md),
                      child: JourneyCard(journey: j, onTap: () => _openJourney(j)),
                    ),
                const SizedBox(height: AppSpace.lg),
              ];
              return ListView.builder(
                padding: const EdgeInsets.fromLTRB(AppSpace.page, AppSpace.md, AppSpace.page, AppSpace.lg),
                physics: const AlwaysScrollableScrollPhysics(),
                itemCount: items.length,
                itemBuilder: (context, i) => FadeSlideIn(delay: FadeSlideIn.stagger(i), child: items[i]),
              );
            },
          ),
        ),
      );

  void _openHistory() =>
      Navigator.of(context).push(MaterialPageRoute(builder: (c) => const HistoryScreen()));

  Widget _header(BuildContext context) {
    final name = AppSettings.instance.displayName;
    return Row(children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(greeting(DateTime.now()), style: context.text.bodyMedium?.copyWith(color: context.palette.textSecondary)),
          const SizedBox(height: 2),
          Text(name.isEmpty ? 'Welcome back' : 'Hi, $name',
              maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.headlineSmall),
        ]),
      ),
      Semantics(
        button: true,
        label: 'Profile',
        child: GestureDetector(
          onTap: () => widget.onNavigate(AppTab.profile),
          child: Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              gradient: AppColors.primaryGradient,
              shape: BoxShape.circle,
              boxShadow: AppShadows.glow(AppColors.primary),
            ),
            alignment: Alignment.center,
            child: name.isEmpty
                ? const Icon(Icons.person_rounded, color: Colors.white)
                : Text(name.characters.first.toUpperCase(),
                    style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700)),
          ),
        ),
      ),
    ]);
  }

  Widget _locationCard(BuildContext context) {
    final (String title, Widget? action) = switch (_locState) {
      _LocState.loading => ('Locating…', null),
      _LocState.ok => (
          _areaName ?? '${_here!.latitude.toStringAsFixed(4)}, ${_here!.longitude.toStringAsFixed(4)}',
          IconButton(tooltip: 'Refresh location', icon: const Icon(Icons.refresh_rounded), onPressed: _refreshAll)
        ),
      _LocState.needsPermission => (
          'Location not allowed',
          TextButton(onPressed: () => _loadLocation(ask: true).then((_) => _loadNearby()), child: const Text('Allow'))
        ),
      _LocState.off => (
          'Location is turned off',
          TextButton(onPressed: () => _loadLocation(ask: true).then((_) => _loadNearby()), child: const Text('Turn on'))
        ),
      _LocState.unknown => (
          'Location not found yet',
          IconButton(tooltip: 'Try again', icon: const Icon(Icons.refresh_rounded), onPressed: _refreshAll)
        ),
    };
    return AppCard(
      padding: const EdgeInsets.fromLTRB(AppSpace.md, AppSpace.md, AppSpace.sm, AppSpace.md),
      child: Row(children: [
        IconBadge(icon: Icons.near_me_rounded, color: context.colors.primary, size: 44),
        const SizedBox(width: AppSpace.md),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Current location', style: context.text.labelMedium),
            const SizedBox(height: 2),
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleMedium),
          ]),
        ),
        if (_locState == _LocState.loading)
          const Padding(
            padding: EdgeInsets.all(14),
            child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4)),
          )
        else if (action != null)
          action,
      ]),
    );
  }

  Widget _heroCard(BuildContext context) {
    final r = widget.recorder;
    final recording = r.recording;
    return Container(
      decoration: BoxDecoration(
        gradient: AppColors.primaryGradient,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        boxShadow: AppShadows.glow(AppColors.primary),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(children: [
        Positioned(
          right: -30,
          top: -30,
          child: Container(
            width: 140,
            height: 140,
            decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: 0.08)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(AppSpace.lg + 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              if (recording) ...[
                PulsingDot(color: r.paused ? AppColors.warning : const Color(0xFFFF8A8A), size: 8, animate: !r.paused),
                const SizedBox(width: 6),
              ],
              Text(recording ? (r.paused ? 'Journey paused' : 'Journey in progress') : 'Ready for a drive?',
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
            ]),
            const SizedBox(height: 4),
            Text(
              recording
                  ? '${formatClock(r.elapsed)} · ${formatDistance(r.distanceM)} · ${plural(r.smallBumps + r.strongImpacts, 'bump')}'
                  : 'Start a journey to measure the road under you.',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.88), fontSize: 14),
            ),
            const SizedBox(height: AppSpace.lg),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: AppColors.primary,
                  minimumSize: const Size.fromHeight(56),
                ),
                onPressed: () async {
                  if (recording) {
                    widget.onNavigate(AppTab.record);
                  } else if (await startJourneyFlow(context, r)) {
                    widget.onNavigate(AppTab.record);
                  }
                },
                icon: Icon(recording ? Icons.open_in_full_rounded : Icons.play_arrow_rounded, size: 26),
                label: Text(recording ? 'Open recorder' : 'Start Journey'),
              ),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _overviewCard(BuildContext context) {
    Widget body;
    if (_nearbyLoading && _nearby == null) {
      body = const LoadingView(message: 'Checking roads near you…');
    } else if (_nearbyError != null && _nearby == null) {
      body = ErrorState(message: _nearbyError!, onRetry: _loadNearby);
    } else {
      final cells = _nearby ?? const <RoadCell>[];
      final counts = {
        for (final k in ['good', 'fair', 'poor', 'insufficient']) k: cells.where((c) => (hasRating(c.condition) ? c.condition : 'insufficient') == k).length,
      };
      final total = cells.length;
      body = total == 0
          ? Text('No road data within 5 km yet. Record and upload journeys to rate these roads.',
              style: context.text.bodySmall)
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(
                  height: 12,
                  child: Row(children: [
                    for (final k in ['good', 'fair', 'poor', 'insufficient'])
                      if (counts[k]! > 0) Expanded(flex: counts[k]!, child: Container(color: conditionColor(k))),
                  ]),
                ),
              ),
              const SizedBox(height: AppSpace.md),
              Wrap(spacing: AppSpace.lg, runSpacing: AppSpace.sm, children: [
                for (final k in ['good', 'fair', 'poor', 'insufficient'])
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(width: 10, height: 10, decoration: BoxDecoration(color: conditionColor(k), shape: BoxShape.circle)),
                    const SizedBox(width: 6),
                    Text('${conditionLabel(k)} ${counts[k]}', style: context.text.labelLarge),
                  ]),
              ]),
            ]);
    }
    return AppCard(
      onTap: () => widget.onNavigate(AppTab.map),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_here == null ? 'Roads around Pune' : 'Roads near you', style: context.text.titleMedium),
              Text(
                _nearby == null
                    ? 'Road condition overview'
                    : '${plural(_nearby!.length, 'road segment')} within ~5 km${_here == null ? ' of the city centre' : ''}',
                style: context.text.bodySmall,
              ),
            ]),
          ),
          Icon(Icons.chevron_right, color: context.palette.textSecondary),
        ]),
        const SizedBox(height: AppSpace.md),
        body,
      ]),
    );
  }
}
