import 'package:flutter/material.dart';

import '../core/road_quality.dart';
import '../core/theme.dart';
import '../services/route_api.dart';
import 'cards.dart';
import 'feedback.dart';

String formatMinutes(double minutes) {
  final m = minutes.round();
  return m < 60 ? '$m min' : '${m ~/ 60} h ${m % 60} min';
}

/// One alternative route with its distance, time and road quality.
class RouteCard extends StatelessWidget {
  final RouteOption route;
  final int index;
  final RouteComparison comparison;
  final bool selected;
  final VoidCallback onSelect;
  final VoidCallback? onViewMap; // null: no "View on map" button

  const RouteCard({
    super.key,
    required this.route,
    required this.index,
    required this.comparison,
    required this.selected,
    required this.onSelect,
    this.onViewMap,
  });

  @override
  Widget build(BuildContext context) {
    final r = route;
    final color = conditionColor(r.condition);
    final tags = <Widget>[
      if (index == comparison.recommended)
        const StatusPill(label: 'Recommended', color: AppColors.primary, icon: Icons.star_rounded),
      if (index == comparison.smoothest)
        const StatusPill(label: 'Smoothest', color: AppColors.success, icon: Icons.waves),
      if (index == comparison.shortest)
        const StatusPill(label: 'Shortest', color: AppColors.secondary, icon: Icons.straighten),
      if (index == comparison.fastest)
        const StatusPill(label: 'Fastest', color: AppColors.warning, icon: Icons.bolt),
    ];
    final name = r.summary.isEmpty ? 'Route ${index + 1}' : 'via ${r.summary}';
    return AppCard(
      onTap: onSelect,
      border: Border.all(
        color: selected ? context.colors.primary : Colors.transparent,
        width: 2,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (r.summary.isNotEmpty) Text('Route ${index + 1}', style: context.text.labelMedium),
              Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.titleMedium),
            ]),
          ),
          if (selected) Icon(Icons.check_circle, color: context.colors.primary),
        ]),
        if (tags.isNotEmpty) ...[
          const SizedBox(height: AppSpace.sm),
          Wrap(spacing: 6, runSpacing: 6, children: tags),
        ],
        const SizedBox(height: AppSpace.md),
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          ScoreRing(score: r.quality, color: color, size: 56),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text.rich(
                TextSpan(children: [
                  TextSpan(text: formatMinutes(r.minutes), style: context.text.titleLarge),
                  TextSpan(
                      text: '  ·  ${r.km.toStringAsFixed(1)} km',
                      style: context.text.titleSmall?.copyWith(color: context.palette.textSecondary)),
                ]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                ConditionBadge(r.score == null ? null : r.condition),
                Text(_detail(r), style: context.text.bodySmall),
              ]),
            ]),
          ),
        ]),
        if (onViewMap != null) ...[
          const SizedBox(height: AppSpace.sm),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: onViewMap,
              icon: const Icon(Icons.map_outlined, size: 18),
              label: const Text('View on map'),
            ),
          ),
        ],
      ]),
    );
  }

  static String _detail(RouteOption r) {
    if (r.score == null) return 'Road data unavailable (server not reachable)';
    if (!r.hasRoadData) return 'Coverage ${r.coverageLabel}';
    return '${r.bumps} bumps (${r.strongImpacts} strong) · coverage ${r.coverageLabel}';
  }
}
