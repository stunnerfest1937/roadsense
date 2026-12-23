import 'package:flutter/material.dart';

import '../core/theme.dart';
import 'animations.dart';

/// The main call-to-action: a pill with the purple gradient.
class GradientButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool loading;
  final Gradient gradient;
  final double height;
  final bool expand;

  const GradientButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.gradient = AppColors.primaryGradient,
    this.height = 56,
    this.expand = true,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !loading;
    final colors = gradient is LinearGradient ? (gradient as LinearGradient).colors : [AppColors.primary];
    final content = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (loading)
          const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
          )
        else if (icon != null)
          Icon(icon, color: Colors.white, size: 22),
        if (loading || icon != null) const SizedBox(width: 10),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700, letterSpacing: 0.2),
          ),
        ),
      ],
    );
    return Semantics(
      button: true,
      enabled: enabled,
      child: PressableScale(
        enabled: enabled,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 200),
          opacity: enabled || loading ? 1 : 0.45,
          child: Container(
            height: height,
            decoration: BoxDecoration(
              gradient: gradient,
              borderRadius: BorderRadius.circular(height / 2),
              boxShadow: enabled ? AppShadows.glow(colors.first) : null,
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(height / 2),
                onTap: enabled ? onPressed : null,
                child: Padding(padding: const EdgeInsets.symmetric(horizontal: AppSpace.xl), child: content),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Round floating button (white with shadow, or filled purple) as in map UIs.
class CircleIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final String tooltip;
  final double size;
  final bool filled;
  final Color? color;

  const CircleIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    required this.tooltip,
    this.size = 48,
    this.filled = false,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final bg = filled ? (color ?? context.colors.primary) : context.palette.card;
    final fg = filled ? Colors.white : (color ?? context.palette.textPrimary);
    return Tooltip(
      message: tooltip,
      child: PressableScale(
        enabled: onPressed != null,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: bg,
            shape: BoxShape.circle,
            boxShadow: filled ? AppShadows.glow(bg) : AppShadows.soft(context),
          ),
          child: Material(
            color: Colors.transparent,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onPressed,
              child: Icon(icon, color: onPressed == null ? fg.withValues(alpha: 0.4) : fg, size: size * 0.46),
            ),
          ),
        ),
      ),
    );
  }
}

/// Large round control with a caption underneath (record screen).
class RoundActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final Gradient gradient;
  final double size;

  const RoundActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.gradient = AppColors.primaryGradient,
    this.size = 84,
  });

  @override
  Widget build(BuildContext context) {
    final first = gradient is LinearGradient ? (gradient as LinearGradient).colors.first : AppColors.primary;
    return Semantics(
      button: true,
      label: label,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        PressableScale(
          enabled: onPressed != null,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(gradient: gradient, shape: BoxShape.circle, boxShadow: AppShadows.glow(first)),
            child: Material(
              color: Colors.transparent,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onPressed,
                child: Icon(icon, color: Colors.white, size: size * 0.42),
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpace.sm),
        ExcludeSemantics(child: Text(label, style: context.text.labelLarge)),
      ]),
    );
  }
}
