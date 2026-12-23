import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/road_quality.dart';
import '../core/theme.dart';
import '../services/road_api.dart';
import 'cards.dart';
import 'feedback.dart';

/// Details of one road segment (grid cell), shown when it is tapped on the map.
class RoadInfoSheet extends StatelessWidget {
  final RoadCell cell;
  const RoadInfoSheet({super.key, required this.cell});

  static const _minJourneys = 2; // backend MIN_PASSES

  @override
  Widget build(BuildContext context) {
    final c = cell;
    final color = conditionColor(c.condition);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, AppSpace.xl),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          ScoreRing(score: c.quality, color: color, size: 72),
          const SizedBox(width: AppSpace.lg),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Road segment', style: context.text.labelMedium),
              const SizedBox(height: 2),
              Text(c.rated ? '${conditionLabel(c.condition)} road' : 'Not rated yet', style: context.text.titleLarge),
              const SizedBox(height: 6),
              ConditionBadge(c.condition),
            ]),
          ),
        ]),
        const SizedBox(height: AppSpace.lg),
        if (!c.rated)
          Container(
            padding: const EdgeInsets.all(AppSpace.md),
            decoration: BoxDecoration(
              color: context.palette.field,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: AppColors.noData.withValues(alpha: 0.5)),
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.info_outline, size: 20, color: AppColors.noData),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: Text(
                  'Only ${plural(c.journeys, 'journey')} recorded here. A road needs '
                  '$_minJourneys separate journeys before it gets a rating. '
                  'This does not mean the road is poor.',
                  style: context.text.bodySmall?.copyWith(color: context.palette.textPrimary),
                ),
              ),
            ]),
          ),
        const SizedBox(height: AppSpace.sm),
        InfoRow(
          icon: Icons.speed,
          label: 'Quality score',
          value: c.quality == null ? 'Not available' : '${c.quality} / 100',
          color: color,
        ),
        InfoRow(icon: Icons.route_outlined, label: 'Journeys recorded', value: '${c.journeys}'),
        InfoRow(
          icon: Icons.vibration,
          label: 'Detected bumps',
          value: c.bumps == 0 ? 'None' : '${c.smallBumps} small · ${c.strongImpacts} strong',
          color: AppColors.warning,
        ),
        InfoRow(
          icon: Icons.update,
          label: 'Last updated',
          value: c.lastUpdated == null ? 'Unknown' : timeAgo(c.lastUpdated!),
          color: AppColors.secondary,
        ),
        InfoRow(
          icon: Icons.verified_user_outlined,
          label: 'Data confidence',
          value: '',
          color: AppColors.success,
          trailing: SizedBox(
            width: 120,
            child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text('${confidenceLabel(c.confidence)} · ${(c.confidence * 100).round()}%', style: context.text.titleSmall),
              const SizedBox(height: 4),
              LevelBar(value: c.confidence, color: context.colors.primary),
            ]),
          ),
        ),
        const SizedBox(height: AppSpace.sm),
        Text(
          'Confidence grows with every journey, up to 5. Location '
          '${c.lat.toStringAsFixed(5)}, ${c.lon.toStringAsFixed(5)} (about 28 m square).',
          style: context.text.bodySmall,
        ),
      ]),
    );
  }
}
