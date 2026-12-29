import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../services/app_settings.dart';
import '../services/journey_store.dart';
import '../services/local_db.dart';
import '../services/road_api.dart';
import '../services/uploader.dart';
import '../widgets/buttons.dart';
import '../widgets/cards.dart';
import '../widgets/feedback.dart';
import '../widgets/journey_card.dart';
import '../widgets/map_parts.dart';

/// One journey: its path and bumps on a map, statistics, and what the server
/// found after upload.
class JourneyDetailScreen extends StatefulWidget {
  final JourneySummary journey;
  const JourneyDetailScreen({super.key, required this.journey});

  @override
  State<JourneyDetailScreen> createState() => _JourneyDetailScreenState();
}

class _JourneyDetailScreenState extends State<JourneyDetailScreen> {
  List<LatLng>? _track;
  List<(LatLng, bool)> _bumps = []; // (where, strong)
  ServerJourney? _server;
  String? _serverError;
  bool _serverLoading = false;
  bool _uploading = false;

  JourneySummary get j =>
      JourneyStore.instance.journeys.firstWhere((x) => x.id == widget.journey.id, orElse: () => widget.journey);

  @override
  void initState() {
    super.initState();
    _loadLocal();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadServer());
  }

  Future<void> _loadLocal() async {
    final db = LocalDb.instance;
    final rows = await db.journeyTrack(widget.journey.id);
    final events = await db.bumpEvents(widget.journey.id);
    // keep the map light: at most ~800 points
    final step = (rows.length / 800).ceil().clamp(1, 1 << 30);
    final track = <LatLng>[
      for (var i = 0; i < rows.length; i += step)
        LatLng((rows[i]['lat'] as num).toDouble(), (rows[i]['lon'] as num).toDouble()),
      if (rows.isNotEmpty) LatLng((rows.last['lat'] as num).toDouble(), (rows.last['lon'] as num).toDouble()),
    ];
    if (!mounted) return;
    setState(() {
      _track = track;
      _bumps = [
        for (final e in events)
          (LatLng((e['lat'] as num).toDouble(), (e['lon'] as num).toDouble()), e['label'] == 'strong_impact'),
      ];
    });
  }

  Future<void> _loadServer() async {
    if (j.sync != SyncState.uploaded) return;
    setState(() {
      _serverLoading = true;
      _serverError = null;
    });
    try {
      final s = await RoadApi().journey(widget.journey.id);
      if (mounted) setState(() => _server = s);
    } catch (e) {
      if (mounted) setState(() => _serverError = '$e');
    } finally {
      if (mounted) setState(() => _serverLoading = false);
    }
  }

  Future<void> _upload() async {
    setState(() => _uploading = true);
    final msg = await Uploader.uploadAll();
    if (!mounted) return;
    setState(() => _uploading = false);
    showAppSnack(context, msg, error: !msg.startsWith('Uploaded') && !msg.startsWith('Nothing'));
    _loadServer();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return ListenableBuilder(
      listenable: JourneyStore.instance,
      builder: (context, _) {
        final j = this.j;
        return Scaffold(
          body: CustomScrollView(slivers: [
            SliverToBoxAdapter(
              child: SizedBox(
                height: 300 + top,
                child: Stack(children: [
                  Positioned.fill(child: _map(context)),
                  Positioned(
                    left: AppSpace.lg,
                    top: top + AppSpace.md,
                    child: CircleIconButton(
                      icon: Icons.arrow_back_rounded,
                      tooltip: 'Back',
                      onPressed: () => Navigator.pop(context),
                    ),
                  ),
                  const Positioned(right: 8, bottom: 26, child: MapAttribution()),
                  // rounded "sheet" edge over the map
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: -1,
                    child: Container(
                      height: 20,
                      decoration: BoxDecoration(
                        color: context.palette.background,
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
                      ),
                    ),
                  ),
                ]),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, AppSpace.xl),
              sliver: SliverList.list(children: [
                Row(children: [
                  Expanded(child: Text(formatDayTime(j.started), style: context.text.headlineSmall)),
                  SyncPill(j.sync),
                ]),
                const SizedBox(height: AppSpace.md),
                AppCard(
                  child: Row(children: [
                    const EndpointConnector(height: 22),
                    const SizedBox(width: AppSpace.md),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('From', style: context.text.labelMedium),
                        Text(_name(j.startName), style: context.text.titleSmall),
                        const SizedBox(height: AppSpace.sm),
                        Text('To', style: context.text.labelMedium),
                        Text(_name(j.endName), style: context.text.titleSmall),
                      ]),
                    ),
                    Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text(formatTime(j.started), style: context.text.labelLarge),
                      const SizedBox(height: 26),
                      Text(j.ended == null ? '–' : formatTime(j.ended!), style: context.text.labelLarge),
                    ]),
                  ]),
                ),
                const SizedBox(height: AppSpace.md),
                _statsGrid(context, j),
                const SizedBox(height: AppSpace.md),
                _serverCard(context, j),
                const SizedBox(height: AppSpace.md),
                AppCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    InfoRow(icon: Icons.tag, label: 'Journey ID', value: j.shortId, color: AppColors.noData),
                    InfoRow(icon: Icons.data_usage, label: 'Readings stored', value: '${j.readings}', color: AppColors.noData),
                    const SizedBox(height: AppSpace.sm),
                    OutlinedButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: '${AppSettings.instance.baseUrl}/export/${j.id}.csv'));
                        showAppSnack(context, 'CSV export link copied', icon: Icons.link);
                      },
                      icon: const Icon(Icons.link_rounded),
                      label: const Text('Copy CSV export link'),
                    ),
                  ]),
                ),
                const SizedBox(height: AppSpace.sm),
                Text(
                  'Bump counts here are detected on the phone while recording. The road map uses '
                  'the server\'s analysis, which can differ slightly.',
                  style: context.text.bodySmall,
                ),
              ]),
            ),
          ]),
        );
      },
    );
  }

  static String _name(String? n) => n == null ? 'Looking up…' : (n.isEmpty ? 'Unknown area' : n);

  Widget _map(BuildContext context) {
    final t = _track;
    if (t == null) return Container(color: context.palette.field, child: const Center(child: CircularProgressIndicator()));
    if (t.length < 2) {
      return Container(
        color: context.palette.field,
        alignment: Alignment.center,
        child: const EmptyState(icon: Icons.gps_off, title: 'No path recorded', message: 'GPS had no fix during this journey.'),
      );
    }
    return FlutterMap(
      options: MapOptions(
        initialCameraFit: CameraFit.coordinates(
            coordinates: t, padding: EdgeInsets.fromLTRB(40, MediaQuery.paddingOf(context).top + 70, 40, 50)),
        interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
      ),
      children: [
        appTileLayer(context),
        PolylineLayer(polylines: [
          Polyline(
            points: t,
            strokeWidth: 5,
            gradientColors: const [AppColors.primary, AppColors.accent],
            borderStrokeWidth: 2,
            borderColor: Colors.white,
          ),
        ]),
        MarkerLayer(markers: [
          for (final (p, strong) in _bumps) dotMarker(p, strong ? AppColors.danger : AppColors.warning, size: strong ? 16 : 13),
          dotMarker(t.first, AppColors.primary, size: 18),
          pinMarker(t.last, AppColors.rose),
        ]),
      ],
    );
  }

  Widget _statsGrid(BuildContext context, JourneySummary j) {
    final tiles = [
      StatTile(icon: Icons.straighten, color: AppColors.primary, value: formatDistance(j.distanceM), label: 'Distance'),
      StatTile(icon: Icons.schedule, color: AppColors.secondary, value: formatDuration(j.duration), label: 'Duration'),
      StatTile(icon: Icons.speed, color: AppColors.accent, value: j.avgKmh.toStringAsFixed(0), unit: 'km/h', label: 'Average speed'),
      StatTile(icon: Icons.vibration, color: AppColors.warning, value: '${j.smallBumps}', label: 'Small bumps'),
      StatTile(icon: Icons.warning_amber_rounded, color: AppColors.danger, value: '${j.strongImpacts}', label: 'Strong impacts'),
      StatTile(icon: Icons.route_outlined, color: AppColors.rose, value: '${_track?.length ?? 0}', label: 'GPS points'),
    ];
    return LayoutBuilder(builder: (context, box) {
      final cols = box.maxWidth < 330 ? 2 : 3;
      final w = (box.maxWidth - AppSpace.md * (cols - 1)) / cols;
      return Wrap(spacing: AppSpace.md, runSpacing: AppSpace.md, children: [
        for (final t in tiles) SizedBox(width: w, child: t),
      ]);
    });
  }

  Future<void> _deleteFromServer() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete from server?'),
        content: const Text('This removes the journey\'s readings and bumps from the server and from the road '
            'scores. It stays on this phone.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await RoadApi().deleteJourney(widget.journey.id);
      if (!mounted) return;
      setState(() => _server = null);
      showAppSnack(context, 'Journey deleted from the server');
    } catch (e) {
      if (mounted) showAppSnack(context, '$e', error: true);
    }
  }

  Widget _serverCard(BuildContext context, JourneySummary j) {
    final Widget body;
    if (j.sync == SyncState.pending) {
      body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('This journey is only on your phone. Upload it to add its bumps to the road map.',
            style: context.text.bodySmall),
        const SizedBox(height: AppSpace.md),
        GradientButton(label: 'Upload now', icon: Icons.cloud_upload_outlined, height: 50, loading: _uploading, onPressed: _upload),
      ]);
    } else if (j.sync != SyncState.uploaded) {
      body = Text(
          switch (j.sync) {
            SyncState.unfinished => 'This journey was not stopped properly (the app was closed while recording).',
            SyncState.tooShort => 'Too short to upload. The first and last 30 seconds of a trip are never sent, '
                'so a trip must be longer than a minute.',
            _ => 'No readings were stored: GPS never had a fix.',
          },
          style: context.text.bodySmall);
    } else if (_serverLoading) {
      body = const LoadingView(message: 'Asking the server…');
    } else if (_serverError != null) {
      body = ErrorState(message: _serverError!, onRetry: _loadServer, compact: true);
    } else if (_server == null) {
      body = Text('The server has no record of this journey (it may have been reset).', style: context.text.bodySmall);
    } else {
      final s = _server!;
      body = Column(children: [
        InfoRow(icon: Icons.vibration, label: 'Small bumps', value: '${s.smallBumps}', color: AppColors.warning),
        InfoRow(icon: Icons.warning_amber_rounded, label: 'Strong impacts', value: '${s.strongImpacts}', color: AppColors.danger),
        InfoRow(icon: Icons.grid_on_rounded, label: 'Road segments covered', value: '${s.cells}'),
        if (j.uploadedAt != null)
          InfoRow(icon: Icons.cloud_done_outlined, label: 'Uploaded', value: timeAgo(j.uploadedAt!), color: AppColors.success),
        const SizedBox(height: AppSpace.sm),
        OutlinedButton.icon(
          onPressed: _deleteFromServer,
          icon: const Icon(Icons.delete_outline_rounded),
          label: const Text('Delete from server'),
        ),
      ]);
    }
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Server analysis', style: context.text.titleMedium),
        const SizedBox(height: AppSpace.sm),
        body,
      ]),
    );
  }
}
