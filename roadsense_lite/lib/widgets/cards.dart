import 'package:flutter/material.dart';

import '../core/theme.dart';
import 'animations.dart';

/// Rounded white surface with a soft shadow: the base of every card.
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  final Gradient? gradient;
  final double radius;
  final BoxBorder? border;
  final bool shadow;

  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpace.lg),
    this.onTap,
    this.color,
    this.gradient,
    this.radius = AppRadius.lg,
    this.border,
    this.shadow = true,
  });

  @override
  Widget build(BuildContext context) {
    final card = Container(
      decoration: BoxDecoration(
        color: gradient == null ? (color ?? context.palette.card) : null,
        gradient: gradient,
        borderRadius: BorderRadius.circular(radius),
        border: border,
        boxShadow: shadow ? AppShadows.card(context) : null,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(radius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
    return onTap == null ? card : PressableScale(child: card);
  }
}

/// Icon on a soft tinted circle.
class IconBadge extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;
  final bool solid;
  const IconBadge({super.key, required this.icon, required this.color, this.size = 44, this.solid = false});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: solid ? color : color.withValues(alpha: context.isDark ? 0.22 : 0.12),
          borderRadius: BorderRadius.circular(size * 0.34),
        ),
        child: Icon(icon, color: solid ? Colors.white : color, size: size * 0.5),
      );
}

/// Dashboard number tile: icon, big value, label.
class StatTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String value;
  final String label;
  final String? unit;
  final VoidCallback? onTap;

  const StatTile({
    super.key,
    required this.icon,
    required this.color,
    required this.value,
    required this.label,
    this.unit,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) => AppCard(
        onTap: onTap,
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          IconBadge(icon: icon, color: color, size: 38),
          const SizedBox(height: AppSpace.md),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text.rich(TextSpan(children: [
              TextSpan(text: value, style: context.text.headlineSmall),
              if (unit != null)
                TextSpan(text: ' $unit', style: context.text.labelLarge?.copyWith(color: context.palette.textSecondary)),
            ])),
          ),
          const SizedBox(height: 2),
          // shrink a little rather than cut off ("Strong impacts" in a 3-column row)
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(label, maxLines: 1, style: context.text.labelMedium),
          ),
        ]),
      );
}

/// Title row above a group of cards, with an optional action ("See all").
class SectionHeader extends StatelessWidget {
  final String title;
  final String? action;
  final VoidCallback? onAction;
  const SectionHeader({super.key, required this.title, this.action, this.onAction});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: AppSpace.lg, bottom: AppSpace.sm),
        child: Row(children: [
          Expanded(child: Text(title, style: context.text.titleMedium)),
          if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
        ]),
      );
}

/// Colourful shortcut card (like the category cards in the reference design).
class FeatureCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Gradient gradient;
  final VoidCallback onTap;

  const FeatureCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.gradient,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final glow = gradient is LinearGradient ? (gradient as LinearGradient).colors.last : AppColors.primary;
    return PressableScale(
      child: Container(
        decoration: BoxDecoration(
          gradient: gradient,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          boxShadow: AppShadows.glow(glow),
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(AppSpace.lg),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(icon, color: Colors.white, size: 22),
                ),
                const SizedBox(height: AppSpace.lg),
                Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 12.5)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Label/value line with an icon, for detail sheets.
class InfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color? color;
  final Widget? trailing;
  const InfoRow({super.key, required this.icon, required this.label, required this.value, this.color, this.trailing});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(children: [
          IconBadge(icon: icon, color: color ?? context.colors.primary, size: 36),
          const SizedBox(width: AppSpace.md),
          Expanded(child: Text(label, style: context.text.bodyMedium?.copyWith(color: context.palette.textSecondary))),
          const SizedBox(width: AppSpace.sm),
          Flexible(
            child: trailing ??
                Text(value,
                    textAlign: TextAlign.right,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.titleSmall),
          ),
        ]),
      );
}

/// Vertical dotted line with origin / destination dots
/// ("Current location → Destination" pattern from the reference).
class EndpointConnector extends StatelessWidget {
  final double height;
  const EndpointConnector({super.key, this.height = 36});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 16,
        child: Column(children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: context.colors.primary, width: 3),
            ),
          ),
          SizedBox(
            height: height,
            child: CustomPaint(painter: _DotsPainter(context.palette.textSecondary.withValues(alpha: 0.5))),
          ),
          const Icon(Icons.location_on, size: 16, color: AppColors.warning),
        ]),
      );
}

class _DotsPainter extends CustomPainter {
  final Color color;
  _DotsPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (var y = 5.0; y < size.height - 2; y += 6) {
      canvas.drawCircle(Offset(size.width / 2, y), 1.4, paint);
    }
  }

  @override
  bool shouldRepaint(_DotsPainter old) => old.color != color;
}
