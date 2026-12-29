import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../services/device_settings.dart';
import '../services/journey_store.dart';
import '../services/recorder.dart';
import '../services/uploader.dart';
import '../widgets/buttons.dart';
import '../widgets/cards.dart';
import '../widgets/feedback.dart';
import 'journey_detail_screen.dart';

/// Consent → permissions → start. Shared by Home and Record. True when started.
Future<bool> startJourneyFlow(BuildContext context, Recorder recorder) async {
  if (recorder.recording) return true;
  final ok = await showConfirmDialog(
    context,
    title: 'Before you record',
    message: 'RoadSense Lite records motion and GPS location while you drive and saves them on '
        'this phone. Journeys are uploaded, anonymously, only when you press Upload, and never the first '
        'and last 30 seconds. Mount the phone firmly and do not use it while driving.',
    confirmLabel: 'I agree',
    icon: Icons.shield_outlined,
  );
  if (!ok || !context.mounted) return false;
  final err = await recorder.start();
  if (!context.mounted) return false;
  if (err != null) {
    showAppSnack(context, err, error: true);
    return false;
  }
  // So the "recording" notification is visible (needed on Android 13+).
  if (await DeviceSettings.notificationsEnabled() == false) {
    await DeviceSettings.requestNotifications();
  }
  return true;
}

/// Confirm → stop → summary sheet. Shared by Record and the recording banner.
Future<void> stopJourneyFlow(BuildContext context, Recorder recorder) async {
  final ok = await showConfirmDialog(
    context,
    title: 'Stop this journey?',
    message: 'Recording ends and the journey is saved on this phone. You can upload it afterwards.',
    confirmLabel: 'Stop & save',
    destructive: true,
    icon: Icons.stop_circle_outlined,
  );
  if (!ok || !context.mounted) return;
  final distance = recorder.distanceM, elapsed = recorder.elapsed;
  final small = recorder.smallBumps, strong = recorder.strongImpacts;
  final id = await recorder.stop();
  if (id == null || !context.mounted) return;
  await showAppSheet<void>(
    context,
    (c) => _SavedSheet(journeyId: id, distance: distance, elapsed: elapsed, small: small, strong: strong),
  );
}

class _SavedSheet extends StatefulWidget {
  final String journeyId;
  final double distance;
  final Duration elapsed;
  final int small, strong;
  const _SavedSheet({
    required this.journeyId,
    required this.distance,
    required this.elapsed,
    required this.small,
    required this.strong,
  });

  @override
  State<_SavedSheet> createState() => _SavedSheetState();
}

class _SavedSheetState extends State<_SavedSheet> {
  bool _uploading = false;

  Future<void> _upload() async {
    setState(() => _uploading = true);
    final msg = await Uploader.uploadAll();
    if (!mounted) return;
    setState(() => _uploading = false);
    showAppSnack(context, msg, error: !msg.startsWith('Uploaded') && !msg.startsWith('Nothing'));
    Navigator.pop(context);
  }

  void _details() {
    final j = JourneyStore.instance.journeys.where((j) => j.id == widget.journeyId);
    Navigator.pop(context);
    if (j.isNotEmpty) {
      Navigator.of(context).push(MaterialPageRoute(builder: (c) => JourneyDetailScreen(journey: j.first)));
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, AppSpace.xl),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const IconBadge(icon: Icons.check_rounded, color: AppColors.success, size: 64),
          const SizedBox(height: AppSpace.md),
          Text('Journey saved', style: context.text.headlineSmall),
          const SizedBox(height: 4),
          Text('Upload it so your bumps appear on the road map.',
              textAlign: TextAlign.center, style: context.text.bodySmall),
          const SizedBox(height: AppSpace.lg),
          Row(children: [
            Expanded(child: StatTile(icon: Icons.straighten, color: AppColors.primary, value: formatDistance(widget.distance), label: 'Distance')),
            const SizedBox(width: AppSpace.sm),
            Expanded(child: StatTile(icon: Icons.schedule, color: AppColors.secondary, value: formatDuration(widget.elapsed), label: 'Duration')),
            const SizedBox(width: AppSpace.sm),
            Expanded(
                child: StatTile(
                    icon: Icons.vibration, color: AppColors.warning, value: '${widget.small + widget.strong}', label: 'Bumps')),
          ]),
          const SizedBox(height: AppSpace.xl),
          GradientButton(label: 'Upload now', icon: Icons.cloud_upload_outlined, loading: _uploading, onPressed: _upload),
          const SizedBox(height: AppSpace.sm),
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: _details, child: const Text('View details'))),
            const SizedBox(width: AppSpace.sm),
            Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))),
          ]),
        ]),
      );
}
