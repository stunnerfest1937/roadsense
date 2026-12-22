import 'package:flutter/material.dart';

import '../core/theme.dart';

/// RoadSense Lite mark: white rounded tile with a gradient route glyph and a
/// small "bump" accent.
class AppLogo extends StatelessWidget {
  final double size;
  const AppLogo({super.key, this.size = 88});

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'RoadSense Lite logo',
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(size * 0.28),
            boxShadow: [
              BoxShadow(color: Colors.black.withValues(alpha: 0.15), blurRadius: size * 0.3, offset: Offset(0, size * 0.1)),
            ],
          ),
          child: Stack(alignment: Alignment.center, children: [
            ShaderMask(
              shaderCallback: (r) => AppColors.splashGradient.createShader(r),
              child: Icon(Icons.route, size: size * 0.58, color: Colors.white),
            ),
            Positioned(
              right: size * 0.2,
              top: size * 0.2,
              child: Container(
                width: size * 0.14,
                height: size * 0.14,
                decoration: const BoxDecoration(color: AppColors.rose, shape: BoxShape.circle),
              ),
            ),
          ]),
        ),
      );
}

/// Faint city skyline for the bottom of gradient screens (splash, onboarding).
class SkylinePainter extends CustomPainter {
  final Color color;
  SkylinePainter(this.color);

  // (left, width, height) as fractions of the canvas
  static const _buildings = [
    (0.00, 0.08, 0.45), (0.07, 0.06, 0.70), (0.12, 0.09, 0.55), (0.20, 0.05, 0.85),
    (0.24, 0.10, 0.50), (0.33, 0.07, 0.95), (0.39, 0.08, 0.62), (0.46, 0.06, 0.40),
    (0.51, 0.09, 0.78), (0.59, 0.05, 0.58), (0.63, 0.10, 0.90), (0.72, 0.07, 0.48),
    (0.78, 0.08, 0.72), (0.85, 0.06, 0.52), (0.90, 0.10, 0.82),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()..color = color;
    final window = Paint()..color = color.withValues(alpha: (color.a * 1.8).clamp(0.0, 1.0)); // lit windows
    for (final (l, w, h) in _buildings) {
      final rect = Rect.fromLTWH(l * size.width, size.height * (1 - h), w * size.width, size.height * h);
      canvas.drawRect(rect, fill);
      // window rows
      for (var y = rect.top + 8; y < rect.bottom - 6; y += 12) {
        for (var x = rect.left + 5; x < rect.right - 6; x += 9) {
          canvas.drawRect(Rect.fromLTWH(x, y, 4, 5), window);
        }
      }
    }
  }

  @override
  bool shouldRepaint(SkylinePainter old) => old.color != color;
}
