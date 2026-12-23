import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'theme.dart';

/// Road-condition vocabulary shared by the map, routes, history and home.
/// The backend classifies a road cell / route as good, fair, poor or
/// insufficient (not enough journeys yet). "Insufficient" is never "poor".

Color conditionColor(String? condition) => switch (condition) {
      'good' => AppColors.success,
      'fair' => AppColors.warning,
      'poor' => AppColors.danger,
      _ => AppColors.noData,
    };

String conditionLabel(String? condition) => switch (condition) {
      'good' => 'Good',
      'fair' => 'Fair',
      'poor' => 'Poor',
      _ => 'Not enough data',
    };

IconData conditionIcon(String? condition) => switch (condition) {
      'good' => Icons.verified_outlined,
      'fair' => Icons.info_outline,
      'poor' => Icons.warning_amber_rounded,
      _ => Icons.help_outline,
    };

bool hasRating(String? condition) => condition == 'good' || condition == 'fair' || condition == 'poor';

/// 0-100 quality score from the backend's bad_rate (bumps per cell per journey,
/// strong impacts counted triple). It follows the backend's own thresholds:
/// bad_rate 0 -> 100, 0.5 (good/fair line) -> 83, 1.5 (fair/poor line) -> 50, >= 3 -> 0.
int? qualityScore(num? badRate) {
  if (badRate == null) return null;
  final r = math.min(math.max(badRate.toDouble(), 0), 3);
  return (100 * (1 - r / 3)).round();
}

/// Backend confidence is passes / 5, capped at 1.
String confidenceLabel(num? confidence) {
  final c = (confidence ?? 0).toDouble();
  if (c >= 0.8) return 'High';
  if (c >= 0.4) return 'Medium';
  return 'Low';
}
