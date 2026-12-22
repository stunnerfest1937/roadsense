import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';
import '../services/app_settings.dart';
import '../services/journey_store.dart';
import '../services/recorder.dart';
import '../widgets/logo.dart';
import 'home_shell.dart';
import 'onboarding_screen.dart';

/// Purple gradient splash: logo, name, progress line, skyline. Loads the
/// journey list meanwhile, then fades to onboarding (first launch) or home.
class SplashScreen extends StatefulWidget {
  final Recorder recorder;
  const SplashScreen({super.key, required this.recorder});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final minimum = _c.forward();
    await Future.wait([
      minimum,
      JourneyStore.instance.refresh(lookUpNames: true).timeout(const Duration(seconds: 3), onTimeout: () {}),
    ]);
    if (!mounted) return;
    final next = AppSettings.instance.onboardingDone
        ? HomeShell(recorder: widget.recorder)
        : OnboardingScreen(recorder: widget.recorder);
    Navigator.of(context).pushReplacement(PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 500),
      pageBuilder: (context, a, b) => next,
      transitionsBuilder: (context, a, b, child) => FadeTransition(opacity: a, child: child),
    ));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final logoIn = CurvedAnimation(parent: _c, curve: const Interval(0, 0.45, curve: Curves.easeOutBack));
    final textIn = CurvedAnimation(parent: _c, curve: const Interval(0.2, 0.6, curve: Curves.easeOut));
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        body: Container(
          decoration: const BoxDecoration(gradient: AppColors.splashGradient),
          child: Stack(children: [
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 150,
              child: CustomPaint(painter: SkylinePainter(Colors.white.withValues(alpha: 0.08))),
            ),
            Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                ScaleTransition(scale: logoIn, child: const AppLogo(size: 104)),
                const SizedBox(height: AppSpace.xl),
                FadeTransition(
                  opacity: textIn,
                  child: Column(children: [
                    const Text('RoadSense Lite',
                        style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -0.3)),
                    const SizedBox(height: 6),
                    Text('Know the road before you ride',
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 15)),
                  ]),
                ),
                const SizedBox(height: 40),
                SizedBox(
                  width: 160,
                  child: AnimatedBuilder(
                    animation: _c,
                    builder: (context, _) => ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: Curves.easeInOut.transform(_c.value),
                        minHeight: 4,
                        color: Colors.white,
                        backgroundColor: Colors.white.withValues(alpha: 0.25),
                      ),
                    ),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
