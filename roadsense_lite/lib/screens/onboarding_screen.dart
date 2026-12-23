import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../services/app_settings.dart';
import '../services/location_helper.dart';
import '../services/recorder.dart';
import '../widgets/buttons.dart';
import 'home_shell.dart';

class OnboardingPage {
  final IconData icon;
  final List<IconData> orbit; // small icons floating around the main one
  final String title;
  final String body;
  final Gradient gradient;
  const OnboardingPage(this.icon, this.orbit, this.title, this.body, this.gradient);
}

const onboardingPages = [
  OnboardingPage(
    Icons.vibration,
    [Icons.sensors, Icons.speed, Icons.warning_amber_rounded],
    'Smart Road Bump Detection',
    "Your phone's motion sensors feel every pothole and speed breaker while you drive. "
        'Bumps are found and sorted into small bumps and strong impacts automatically.',
    AppColors.primaryGradient,
  ),
  OnboardingPage(
    Icons.gps_fixed,
    [Icons.route, Icons.lock_outline, Icons.timer_outlined],
    'GPS-Based Journey Tracking',
    'Every bump is tied to its exact place, even with the screen locked. '
        'For privacy, the first and last 30 seconds of a trip are never uploaded.',
    LinearGradient(colors: [AppColors.secondary, AppColors.accent]),
  ),
  OnboardingPage(
    Icons.map_outlined,
    [Icons.check_circle_outline, Icons.info_outline, Icons.layers_outlined],
    'Road Quality Mapping',
    'Journeys from many drivers combine into one map: green roads are smooth, '
        'amber are fair and red are rough.',
    LinearGradient(colors: [Color(0xFF6D5DF0), AppColors.success]),
  ),
  OnboardingPage(
    Icons.alt_route,
    [Icons.straighten, Icons.waves, Icons.star_outline_rounded],
    'Intelligent Route Comparison',
    'Compare routes by distance, travel time and road quality, '
        'and choose the smoothest way to your destination.',
    AppColors.roseGradient,
  ),
];

/// First-launch introduction. Shown once; can be replayed from Profile.
class OnboardingScreen extends StatefulWidget {
  final Recorder? recorder;

  /// When given (replay from Profile, tests), called instead of opening home.
  final VoidCallback? onDone;
  const OnboardingScreen({super.key, this.recorder, this.onDone});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _pager = PageController();
  int _page = 0;
  bool _finishing = false;

  bool get _last => _page == onboardingPages.length - 1;

  Future<void> _finish() async {
    if (_finishing) return;
    setState(() => _finishing = true);
    if (widget.onDone != null) {
      widget.onDone!();
      return;
    }
    await AppSettings.instance.setOnboardingDone(true);
    await ensureLocationReady(); // ask for location once, with context; fine if declined
    if (!mounted) return;
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (context) => HomeShell(recorder: widget.recorder ?? Recorder()),
    ));
  }

  void _next() => _last
      ? _finish()
      : _pager.nextPage(duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic);

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Column(children: [
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, AppSpace.sm, AppSpace.sm, 0),
                child: AnimatedOpacity(
                  opacity: _last ? 0 : 1,
                  duration: const Duration(milliseconds: 200),
                  child: TextButton(onPressed: _last ? null : _finish, child: const Text('Skip')),
                ),
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _pager,
                itemCount: onboardingPages.length,
                onPageChanged: (i) => setState(() => _page = i),
                itemBuilder: (context, i) => _PageBody(page: onboardingPages[i]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, AppSpace.xl),
              child: Column(children: [
                Semantics(
                  label: 'Page ${_page + 1} of ${onboardingPages.length}',
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    for (var i = 0; i < onboardingPages.length; i++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        width: i == _page ? 24 : 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: i == _page ? context.colors.primary : context.palette.border,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                  ]),
                ),
                const SizedBox(height: AppSpace.xl),
                GradientButton(
                  label: _last ? 'Get Started' : 'Next',
                  icon: _last ? Icons.rocket_launch_outlined : null,
                  loading: _finishing,
                  onPressed: _next,
                ),
              ]),
            ),
          ]),
        ),
      );
}

class _PageBody extends StatelessWidget {
  final OnboardingPage page;
  const _PageBody({required this.page});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) {
          final art = (box.maxHeight * 0.5).clamp(160.0, 280.0);
          return SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: AppSpace.page),
            child: Column(children: [
              SizedBox(height: art, child: _Illustration(page: page, size: art)),
              const SizedBox(height: AppSpace.xl),
              Text(page.title, textAlign: TextAlign.center, style: context.text.headlineSmall),
              const SizedBox(height: AppSpace.md),
              Text(page.body,
                  textAlign: TextAlign.center,
                  style: context.text.bodyLarge?.copyWith(color: context.palette.textSecondary)),
            ]),
          );
        },
      );
}

/// Icon "illustration": soft rings, a gradient disc and orbiting icons.
class _Illustration extends StatelessWidget {
  final OnboardingPage page;
  final double size;
  const _Illustration({required this.page, required this.size});

  @override
  Widget build(BuildContext context) {
    final p = context.colors.primary;
    final disc = size * 0.42;
    Widget orbit(IconData icon, Alignment at) => Align(
          alignment: at,
          child: Container(
            width: size * 0.2,
            height: size * 0.2,
            decoration: BoxDecoration(
              color: context.palette.card,
              borderRadius: BorderRadius.circular(size * 0.06),
              boxShadow: AppShadows.card(context),
            ),
            child: Icon(icon, color: p, size: size * 0.1),
          ),
        );
    return ExcludeSemantics(
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(alignment: Alignment.center, children: [
          Container(
            width: size * 0.95,
            height: size * 0.95,
            decoration: BoxDecoration(shape: BoxShape.circle, color: p.withValues(alpha: 0.06)),
          ),
          Container(
            width: size * 0.7,
            height: size * 0.7,
            decoration: BoxDecoration(shape: BoxShape.circle, color: p.withValues(alpha: 0.09)),
          ),
          Container(
            width: disc,
            height: disc,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: page.gradient,
              boxShadow: AppShadows.glow(p),
            ),
            child: Icon(page.icon, color: Colors.white, size: disc * 0.46),
          ),
          orbit(page.orbit[0], const Alignment(-0.85, -0.55)),
          orbit(page.orbit[1], const Alignment(0.88, -0.2)),
          orbit(page.orbit[2], const Alignment(-0.45, 0.88)),
        ]),
      ),
    );
  }
}
