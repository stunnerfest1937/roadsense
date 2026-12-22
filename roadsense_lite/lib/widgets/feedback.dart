import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/road_quality.dart';
import '../core/theme.dart';
import 'animations.dart';
import 'buttons.dart';
import 'cards.dart';

/// Road condition as a pill. "Not enough data" is outlined and grey, so it can
/// never be mistaken for a (red, filled) "Poor" road.
class ConditionBadge extends StatelessWidget {
  final String? condition;
  final bool large;
  const ConditionBadge(this.condition, {super.key, this.large = false});

  @override
  Widget build(BuildContext context) {
    final color = conditionColor(condition);
    final rated = hasRating(condition);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: large ? 12 : 9, vertical: large ? 6 : 4),
      decoration: BoxDecoration(
        color: rated ? color.withValues(alpha: context.isDark ? 0.22 : 0.12) : Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        border: rated ? null : Border.all(color: color.withValues(alpha: 0.6)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(conditionIcon(condition), size: large ? 16 : 13, color: rated ? color : context.palette.textSecondary),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            conditionLabel(condition),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: rated ? _darker(color, context) : context.palette.textSecondary,
              fontSize: large ? 13.5 : 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ]),
    );
  }

  // text on a tinted background needs a deeper shade to stay readable
  static Color _darker(Color c, BuildContext context) =>
      context.isDark ? c : Color.lerp(c, Colors.black, 0.28)!;
}

/// Small status pill with an optional pulsing dot (recording state, sync state).
class StatusPill extends StatelessWidget {
  final String label;
  final Color color;
  final IconData? icon;
  final bool pulsing;
  const StatusPill({super.key, required this.label, required this.color, this.icon, this.pulsing = false});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(8, 4, 12, 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: context.isDark ? 0.22 : 0.12),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null)
            Padding(padding: const EdgeInsets.only(left: 2, right: 4), child: Icon(icon, size: 14, color: color))
          else
            PulsingDot(color: color, size: 7, animate: pulsing),
          Flexible(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    color: context.isDark ? color : Color.lerp(color, Colors.black, 0.25),
                    fontSize: 12,
                    fontWeight: FontWeight.w700)),
          ),
        ]),
      );
}

/// Circular 0-100 gauge for road quality.
class ScoreRing extends StatelessWidget {
  final int? score;
  final Color color;
  final double size;
  const ScoreRing({super.key, required this.score, required this.color, this.size = 64});

  @override
  Widget build(BuildContext context) => Semantics(
        label: score == null ? 'Quality score not available' : 'Quality score $score of 100',
        child: SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: _RingPainter((score ?? 0) / 100, color, context.palette.field),
            child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(score == null ? '–' : '$score',
                    style: TextStyle(
                        fontSize: size * 0.3,
                        fontWeight: FontWeight.w800,
                        color: context.palette.textPrimary,
                        height: 1)),
                if (size >= 56)
                  Text('/100', style: TextStyle(fontSize: size * 0.14, color: context.palette.textSecondary)),
              ]),
            ),
          ),
        ),
      );
}

class _RingPainter extends CustomPainter {
  final double value;
  final Color color, track;
  _RingPainter(this.value, this.color, this.track);

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.1;
    final rect = Offset.zero & size;
    final r = rect.deflate(stroke / 2);
    canvas.drawArc(r, 0, 2 * math.pi, false,
        Paint()
          ..color = track
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke);
    if (value > 0) {
      canvas.drawArc(r, -math.pi / 2, 2 * math.pi * value.clamp(0, 1), false,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = stroke);
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.value != value || old.color != color || old.track != track;
}

/// Thin labelled progress bar (data confidence).
class LevelBar extends StatelessWidget {
  final double value; // 0..1
  final Color color;
  const LevelBar({super.key, required this.value, required this.color});

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: LinearProgressIndicator(
          value: value.clamp(0, 1),
          minHeight: 8,
          color: color,
          backgroundColor: context.palette.field,
        ),
      );
}

class LoadingView extends StatelessWidget {
  final String message;
  const LoadingView({super.key, this.message = 'Loading…'});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(AppSpace.xl),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3)),
          const SizedBox(height: AppSpace.md),
          Text(message, textAlign: TextAlign.center, style: context.text.bodySmall),
        ]),
      );
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg, vertical: AppSpace.xl),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: context.colors.primary.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 34, color: context.colors.primary),
          ),
          const SizedBox(height: AppSpace.lg),
          Text(title, textAlign: TextAlign.center, style: context.text.titleMedium),
          const SizedBox(height: AppSpace.xs),
          Text(message, textAlign: TextAlign.center, style: context.text.bodySmall),
          if (actionLabel != null) ...[
            const SizedBox(height: AppSpace.lg),
            GradientButton(label: actionLabel!, onPressed: onAction, expand: false, height: 48),
          ],
        ]),
      );
}

class ErrorState extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;
  final bool compact;
  const ErrorState({super.key, required this.message, this.onRetry, this.compact = false});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(AppSpace.md),
        decoration: BoxDecoration(
          color: AppColors.danger.withValues(alpha: context.isDark ? 0.18 : 0.08),
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Row(children: [
          const Icon(Icons.cloud_off_outlined, color: AppColors.danger),
          const SizedBox(width: AppSpace.md),
          Expanded(child: Text(message, style: context.text.bodySmall?.copyWith(color: context.palette.textPrimary))),
          if (onRetry != null) TextButton(onPressed: onRetry, child: const Text('Retry')),
        ]),
      );
}

/// Rounded modal sheet with drag handle.
Future<T?> showAppSheet<T>(BuildContext context, WidgetBuilder builder) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (c) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.85),
        child: builder(c),
      ),
    );

/// Yes/no confirmation. Returns true only when confirmed.
Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Confirm',
  String cancelLabel = 'Cancel',
  bool destructive = false,
  IconData icon = Icons.help_outline,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      // the dialog stretches its icon to full width; Center keeps the badge square
      icon: Center(child: IconBadge(icon: icon, color: destructive ? AppColors.danger : c.colors.primary, size: 52)),
      title: Text(title, textAlign: TextAlign.center),
      content: Text(message, textAlign: TextAlign.center),
      actionsAlignment: MainAxisAlignment.center,
      actionsPadding: const EdgeInsets.fromLTRB(AppSpace.lg, 0, AppSpace.lg, AppSpace.lg),
      actions: [
        Row(children: [
          Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(cancelLabel))),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: FilledButton(
              style: destructive ? FilledButton.styleFrom(backgroundColor: AppColors.danger) : null,
              onPressed: () => Navigator.pop(c, true),
              child: Text(confirmLabel),
            ),
          ),
        ]),
      ],
    ),
  );
  return ok == true;
}

void showAppSnack(BuildContext context, String message, {IconData? icon, bool error = false}) {
  final m = ScaffoldMessenger.of(context);
  m.hideCurrentSnackBar();
  m.showSnackBar(SnackBar(
    content: Row(children: [
      Icon(icon ?? (error ? Icons.error_outline : Icons.check_circle_outline),
          color: error ? const Color(0xFFFCA5A5) : const Color(0xFFA5F3C2), size: 20),
      const SizedBox(width: AppSpace.md),
      Expanded(child: Text(message)),
    ]),
  ));
}
