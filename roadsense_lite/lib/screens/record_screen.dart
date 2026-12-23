import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../config.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../services/app_settings.dart';
import '../services/journey_store.dart';
import '../services/recorder.dart';
import '../services/uploader.dart';
import '../widgets/buttons.dart';
import '../widgets/cards.dart';
import '../widgets/feedback.dart';
import '../widgets/map_parts.dart';
import 'journey_actions.dart';

/// Journey recording: live location and path, timer, metrics, controls.
class RecordScreen extends StatefulWidget {
  final Recorder recorder;
  const RecordScreen({super.key, required this.recorder});

  @override
  State<RecordScreen> createState() => _RecordScreenState();
}

class _RecordScreenState extends State<RecordScreen> {
  final _map = MapController();
  bool _mapReady = false;
  LatLng? _idlePosition; // last known position while not recording
  bool _uploading = false;

  Recorder get r => widget.recorder;

  @override
  void initState() {
    super.initState();
    r.addListener(_follow);
    _loadIdlePosition();
  }

  @override
  void dispose() {
    r.removeListener(_follow);
    super.dispose();
  }

  Future<void> _loadIdlePosition() async {
    try {
      final perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return;
      final p = await Geolocator.getLastKnownPosition();
      if (p != null && mounted) {
        setState(() => _idlePosition = LatLng(p.latitude, p.longitude));
        if (_mapReady) _map.move(_idlePosition!, 16);
      }
    } catch (_) {}
  }

  void _follow() {
    final p = r.lastFix;
    if (p != null && _mapReady && mounted) _map.move(LatLng(p.latitude, p.longitude), _map.camera.zoom);
  }

  Future<void> _upload() async {
    setState(() => _uploading = true);
    final msg = await Uploader.uploadAll();
    if (!mounted) return;
    setState(() => _uploading = false);
    showAppSnack(context, msg, error: !msg.startsWith('Uploaded') && !msg.startsWith('Nothing'));
  }

  Future<void> _mark(String label, String text) async {
    HapticFeedback.mediumImpact();
    await r.mark(label);
    if (mounted) showAppSnack(context, 'Labelled: $text', icon: Icons.label_outline);
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable: Listenable.merge([r, AppSettings.instance]),
          builder: (context, _) => ListView(
            padding: const EdgeInsets.fromLTRB(AppSpace.page, AppSpace.md, AppSpace.page, AppSpace.xl),
            children: [
              Row(children: [
                Expanded(child: Text('Record journey', style: context.text.headlineSmall)),
                _phasePill(),
              ]),
              const SizedBox(height: AppSpace.lg),
              _liveMap(context),
              const SizedBox(height: AppSpace.lg),
              _timer(context),
              const SizedBox(height: AppSpace.lg),
              _metrics(context),
              if (r.phase == RecordingPhase.recording && r.calibrating) ...[
                const SizedBox(height: AppSpace.md),
                _calibratingNote(context),
              ],
              if (r.phase == RecordingPhase.noGpsYet) ...[
                const SizedBox(height: AppSpace.md),
                const ErrorState(message: 'Still no GPS fix. Go outdoors or near a window. Readings start once GPS is found.'),
              ],
              if (r.gpsError != null) ...[
                const SizedBox(height: AppSpace.md),
                ErrorState(message: 'GPS problem: ${r.gpsError}'),
              ],
              const SizedBox(height: AppSpace.xl),
              _controls(context),
              const SizedBox(height: AppSpace.xl),
              if (!r.recording)
                _syncCard(context)
              else if (AppSettings.instance.trainingMode)
                _labelCard(context),
              if (!r.recording) ...[
                const SizedBox(height: AppSpace.md),
                _tipCard(context),
              ],
            ],
          ),
        ),
      );

  Widget _phasePill() => switch (r.phase) {
        RecordingPhase.idle => const StatusPill(label: 'Ready', color: AppColors.noData, icon: Icons.radio_button_unchecked),
        RecordingPhase.waitingForGps => const StatusPill(label: 'Finding GPS…', color: AppColors.warning, pulsing: true),
        RecordingPhase.noGpsYet => const StatusPill(label: 'No GPS yet', color: AppColors.warning, icon: Icons.gps_off),
        RecordingPhase.recording => const StatusPill(label: 'Recording', color: AppColors.danger, pulsing: true),
        RecordingPhase.paused => const StatusPill(label: 'Paused', color: AppColors.warning, icon: Icons.pause),
      };

  Widget _liveMap(BuildContext context) {
    final fix = r.lastFix;
    final me = fix == null ? _idlePosition : LatLng(fix.latitude, fix.longitude);
    return Container(
      height: 210,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(AppRadius.lg), boxShadow: AppShadows.card(context)),
      clipBehavior: Clip.antiAlias,
      child: Stack(children: [
        FlutterMap(
          mapController: _map,
          options: MapOptions(
            initialCenter: me ?? const LatLng(kDefaultLat, kDefaultLon),
            initialZoom: me == null ? 12 : 16,
            interactionOptions: const InteractionOptions(
              flags: InteractiveFlag.pinchZoom | InteractiveFlag.doubleTapZoom,
            ),
            onMapReady: () => _mapReady = true,
          ),
          children: [
            appTileLayer(context),
            if (r.track.length > 1)
              PolylineLayer(polylines: [
                Polyline(points: List.of(r.track), strokeWidth: 5, color: context.colors.primary),
              ]),
            if (me != null) ...userLocationLayers(context, me, fix?.accuracy),
          ],
        ),
        const Positioned(left: 8, bottom: 6, child: MapAttribution()),
        if (me == null)
          Positioned.fill(
            child: Container(
              color: context.palette.card.withValues(alpha: 0.7),
              alignment: Alignment.center,
              child: Text(r.recording ? 'Waiting for GPS…' : 'Your live route appears here',
                  style: context.text.titleSmall),
            ),
          ),
        if (fix != null)
          Positioned(
            right: 10,
            top: 10,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: context.palette.card,
                borderRadius: BorderRadius.circular(20),
                boxShadow: AppShadows.soft(context),
              ),
              child: Text('${fix.latitude.toStringAsFixed(5)}, ${fix.longitude.toStringAsFixed(5)}',
                  style: context.text.labelMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
            ),
          ),
      ]),
    );
  }

  Widget _timer(BuildContext context) => Column(children: [
        Text(
          formatClock(r.elapsed),
          style: context.text.displaySmall?.copyWith(
            fontWeight: FontWeight.w800,
            fontFeatures: const [FontFeature.tabularFigures()],
            color: r.paused ? context.palette.textSecondary : context.palette.textPrimary,
          ),
        ),
        Text(
          r.paused
              ? 'Paused, not recording'
              : (!r.recording && r.elapsed > Duration.zero ? 'Last journey' : 'Journey duration'),
          style: context.text.labelMedium,
        ),
      ]);

  Widget _metrics(BuildContext context) {
    final (dist, unit) = distanceParts(r.distanceM);
    final tiles = [
      // speed and accuracy are live values: blank between journeys
      _Metric(Icons.speed, AppColors.primary, r.recording ? (r.speed * 3.6).toStringAsFixed(0) : '–', 'km/h', 'Speed'),
      _Metric(Icons.straighten, AppColors.secondary, dist, unit, 'Distance'),
      _Metric(Icons.gps_fixed, AppColors.accent, r.recording && r.hasFix ? '±${r.gpsAcc.toStringAsFixed(0)}' : '–', 'm', 'GPS accuracy'),
      _Metric(Icons.data_usage, AppColors.noData, _compact(r.samples), null, 'Readings'),
      _Metric(Icons.vibration, AppColors.warning, '${r.smallBumps}', null, 'Small bumps'),
      _Metric(Icons.warning_amber_rounded, AppColors.danger, '${r.strongImpacts}', null, 'Strong impacts'),
    ];
    return LayoutBuilder(builder: (context, box) {
      final cols = box.maxWidth < 330 ? 2 : 3;
      final w = (box.maxWidth - AppSpace.md * (cols - 1)) / cols;
      return Wrap(spacing: AppSpace.md, runSpacing: AppSpace.md, children: [
        for (final m in tiles)
          SizedBox(
            width: w,
            child: StatTile(icon: m.icon, color: m.color, value: m.value, unit: m.unit, label: m.label),
          ),
      ]);
    });
  }

  static String _compact(int n) => n < 10000 ? '$n' : '${(n / 1000).toStringAsFixed(n < 100000 ? 1 : 0)}k';

  Widget _controls(BuildContext context) {
    if (!r.recording) {
      return Center(
        child: RoundActionButton(
          icon: Icons.play_arrow_rounded,
          label: 'Start journey',
          size: 92,
          onPressed: () => startJourneyFlow(context, r),
        ),
      );
    }
    return Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, crossAxisAlignment: CrossAxisAlignment.end, children: [
      RoundActionButton(
        icon: r.paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
        label: r.paused ? 'Resume' : 'Pause',
        size: 68,
        gradient: const LinearGradient(colors: [AppColors.secondary, AppColors.accent]),
        onPressed: () => r.paused ? r.resume() : r.pause(),
      ),
      RoundActionButton(
        icon: Icons.stop_rounded,
        label: 'Stop',
        size: 92,
        gradient: AppColors.dangerGradient,
        onPressed: () => stopJourneyFlow(context, r),
      ),
    ]);
  }

  /// Bumps are sorted relative to the vehicle's normal shake, which the
  /// detector learns in the first ~20 s of driving.
  Widget _calibratingNote(BuildContext context) => AppCard(
        color: context.colors.primary.withValues(alpha: 0.08),
        shadow: false,
        child: Row(children: [
          SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2.4, color: context.colors.primary),
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Text(
              "Learning this vehicle's normal shake (first ~20 s of driving). "
              'Bumps are then sorted into small and strong automatically.',
              style: context.text.bodySmall,
            ),
          ),
        ]),
      );

  Widget _labelCard(BuildContext context) => AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const IconBadge(icon: Icons.label_outline, color: AppColors.primary, size: 36),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Training mode: label bumps', style: context.text.titleSmall),
                Text('A passenger taps right after a bump. Only for training a model; '
                    'bumps are sorted automatically anyway.', style: context.text.bodySmall),
              ]),
            ),
          ]),
          const SizedBox(height: AppSpace.md),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: r.paused ? null : () => _mark('small_bump', 'small bump'),
                icon: const Icon(Icons.vibration, color: AppColors.warning),
                label: const Text('Small bump'),
              ),
            ),
            const SizedBox(width: AppSpace.sm),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: r.paused ? null : () => _mark('strong_impact', 'strong impact'),
                icon: const Icon(Icons.warning_amber_rounded, color: AppColors.danger),
                label: const Text('Strong impact'),
              ),
            ),
          ]),
        ]),
      );

  Widget _syncCard(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([JourneyStore.instance, AppSettings.instance]),
        builder: (context, _) {
          final store = JourneyStore.instance;
          final pending = store.pendingJourneys;
          final last = AppSettings.instance.lastUploadAt;
          return AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                IconBadge(
                  icon: pending == 0 ? Icons.cloud_done_outlined : Icons.cloud_upload_outlined,
                  color: pending == 0 ? AppColors.success : AppColors.warning,
                  size: 40,
                ),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(pending == 0 ? 'Everything uploaded' : '${plural(pending, 'journey')} not uploaded',
                        style: context.text.titleSmall),
                    Text(last == null ? 'Never uploaded' : 'Last upload ${timeAgo(last)}', style: context.text.bodySmall),
                  ]),
                ),
              ]),
              const SizedBox(height: AppSpace.md),
              GradientButton(
                label: 'Upload journeys',
                icon: Icons.cloud_upload_outlined,
                height: 50,
                loading: _uploading,
                onPressed: _upload,
              ),
            ]),
          );
        },
      );

  Widget _tipCard(BuildContext context) => AppCard(
        color: context.colors.primary.withValues(alpha: 0.08),
        shadow: false,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.tips_and_updates_outlined, color: context.colors.primary),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Text(
              'Mount the phone firmly in a holder. Recording continues with the screen locked; '
              'keep battery saver off for this app (Profile → Battery).',
              style: context.text.bodySmall?.copyWith(color: context.palette.textPrimary),
            ),
          ),
        ]),
      );
}

class _Metric {
  final IconData icon;
  final Color color;
  final String value;
  final String? unit;
  final String label;
  const _Metric(this.icon, this.color, this.value, this.unit, this.label);
}
