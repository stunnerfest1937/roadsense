import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../services/journey_store.dart';
import 'cards.dart';
import 'feedback.dart';

/// A recorded journey: when, from → to, distance, time, bumps, sync state.
class JourneyCard extends StatelessWidget {
  final JourneySummary journey;
  final VoidCallback? onTap;
  const JourneyCard({super.key, required this.journey, this.onTap});

  @override
  Widget build(BuildContext context) {
    final j = journey;
    final from = _place(j.startName, j.finished);
    final to = _place(j.endName, j.finished);
    return AppCard(
      onTap: onTap,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.calendar_today_outlined, size: 15, color: context.palette.textSecondary),
          const SizedBox(width: 6),
          Expanded(
            child: Text(formatDayTime(j.started),
                maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.labelLarge),
          ),
          SyncPill(j.sync),
        ]),
        const SizedBox(height: AppSpace.md),
        Row(children: [
          const EndpointConnector(height: 18),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _endpoint(context, 'From', from),
              const SizedBox(height: 10),
              _endpoint(context, 'To', to),
            ]),
          ),
          if (onTap != null) Icon(Icons.chevron_right, color: context.palette.textSecondary),
        ]),
        const SizedBox(height: AppSpace.md),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          decoration: BoxDecoration(color: context.palette.field, borderRadius: BorderRadius.circular(AppRadius.sm)),
          child: Row(children: [
            _stat(context, Icons.straighten, formatDistance(j.distanceM), 'Distance'),
            _stat(context, Icons.schedule, formatDuration(j.duration), 'Duration'),
            _stat(context, Icons.vibration, '${j.bumps}', 'Bumps'),
          ]),
        ),
      ]),
    );
  }

  static String _place(String? name, bool finished) {
    if (name == null) return finished ? 'Looking up…' : 'Recording…';
    return name.isEmpty ? 'Unknown area' : name;
  }

  Widget _endpoint(BuildContext context, String label, String value) => Row(children: [
        SizedBox(width: 38, child: Text(label, style: context.text.labelMedium)),
        Expanded(
          child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleSmall),
        ),
      ]);

  Widget _stat(BuildContext context, IconData icon, String value, String label) => Expanded(
        child: Semantics(
          label: '$label $value',
          excludeSemantics: true,
          child: Column(children: [
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, size: 15, color: context.colors.primary),
              const SizedBox(width: 4),
              Flexible(
                child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleSmall),
              ),
            ]),
            Text(label, style: context.text.labelSmall),
          ]),
        ),
      );
}

class SyncPill extends StatelessWidget {
  final SyncState state;
  const SyncPill(this.state, {super.key});

  @override
  Widget build(BuildContext context) => switch (state) {
        SyncState.uploaded => const StatusPill(label: 'Uploaded', color: AppColors.success, icon: Icons.cloud_done_outlined),
        SyncState.pending => const StatusPill(label: 'Not uploaded', color: AppColors.warning, icon: Icons.cloud_upload_outlined),
        SyncState.unfinished => const StatusPill(label: 'Unfinished', color: AppColors.noData, icon: Icons.timelapse),
        SyncState.tooShort => const StatusPill(label: 'Too short', color: AppColors.noData, icon: Icons.timer_off_outlined),
        SyncState.empty => const StatusPill(label: 'No GPS data', color: AppColors.noData, icon: Icons.gps_off),
      };
}
