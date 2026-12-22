import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../services/recorder.dart';
import '../widgets/animations.dart';
import 'home_screen.dart';
import 'profile_screen.dart';
import 'record_screen.dart';
import 'road_map_screen.dart';
import 'route_screen.dart';

/// Tab indexes, used by screens that send the user to another tab.
class AppTab {
  AppTab._();
  static const home = 0, record = 1, map = 2, routes = 3, profile = 4;
}

/// Bottom navigation: Home, Record, Road Map, Routes, Profile.
/// Tabs keep their state (IndexedStack) and are built on first visit only,
/// so the map does not load (or ask for anything) before it is opened.
class HomeShell extends StatefulWidget {
  final Recorder recorder;
  const HomeShell({super.key, required this.recorder});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with SingleTickerProviderStateMixin {
  int _tab = AppTab.home;
  final Set<int> _visited = {AppTab.home};
  late final AnimationController _fade =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 220), value: 1);

  void go(int i) {
    if (i == _tab) return;
    setState(() {
      _tab = i;
      _visited.add(i);
    });
    _fade.forward(from: 0);
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  Widget _page(int i) {
    if (!_visited.contains(i)) return const SizedBox.shrink();
    final r = widget.recorder;
    return switch (i) {
      AppTab.home => HomeScreen(recorder: r, onNavigate: go),
      AppTab.record => RecordScreen(recorder: r),
      AppTab.map => RoadMapScreen(recorder: r),
      AppTab.routes => const RouteScreen(),
      AppTab.profile => ProfileScreen(onNavigate: go),
      _ => const SizedBox.shrink(),
    };
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: (context.isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
            .copyWith(systemNavigationBarColor: context.palette.card),
        child: PopScope(
          canPop: _tab == AppTab.home,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) go(AppTab.home); // back from another tab returns to Home
          },
          child: Scaffold(
            body: FadeTransition(
              opacity: CurvedAnimation(parent: _fade, curve: Curves.easeOut),
              child: IndexedStack(index: _tab, children: [for (var i = 0; i < 5; i++) _page(i)]),
            ),
            bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
              ListenableBuilder(
                listenable: widget.recorder,
                builder: (context, _) => AnimatedSize(
                  duration: const Duration(milliseconds: 250),
                  child: widget.recorder.recording && _tab != AppTab.record
                      ? _RecordingBanner(recorder: widget.recorder, onOpen: () => go(AppTab.record))
                      : const SizedBox(width: double.infinity),
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(boxShadow: [
                  BoxShadow(color: context.palette.shadow, blurRadius: 20, offset: const Offset(0, -4)),
                ]),
                child: ListenableBuilder(
                  listenable: widget.recorder,
                  builder: (context, _) => NavigationBar(
                    selectedIndex: _tab,
                    onDestinationSelected: go,
                    destinations: [
                      const NavigationDestination(
                          icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'Home'),
                      NavigationDestination(
                        icon: Badge(
                          isLabelVisible: widget.recorder.recording,
                          backgroundColor: AppColors.danger,
                          smallSize: 9,
                          child: const Icon(Icons.radio_button_checked_outlined),
                        ),
                        selectedIcon: const Icon(Icons.radio_button_checked),
                        label: 'Record',
                      ),
                      const NavigationDestination(
                          icon: Icon(Icons.map_outlined), selectedIcon: Icon(Icons.map_rounded), label: 'Road Map'),
                      const NavigationDestination(
                          icon: Icon(Icons.alt_route_outlined), selectedIcon: Icon(Icons.alt_route), label: 'Routes'),
                      const NavigationDestination(
                          icon: Icon(Icons.person_outline_rounded),
                          selectedIcon: Icon(Icons.person_rounded),
                          label: 'Profile'),
                    ],
                  ),
                ),
              ),
            ]),
          ),
        ),
      );
}

/// Persistent "recording" strip above the navigation bar on other tabs.
class _RecordingBanner extends StatelessWidget {
  final Recorder recorder;
  final VoidCallback onOpen;
  const _RecordingBanner({required this.recorder, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final paused = recorder.paused;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onOpen,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.page, vertical: 10),
          decoration: const BoxDecoration(gradient: AppColors.primaryGradient),
          child: Row(children: [
            PulsingDot(color: paused ? AppColors.warning : const Color(0xFFFF8A8A), size: 8, animate: !paused),
            const SizedBox(width: AppSpace.sm),
            Expanded(
              child: Text(
                '${paused ? 'Paused' : 'Recording'} · ${formatClock(recorder.elapsed)} · ${formatDistance(recorder.distanceM)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
              ),
            ),
            const Text('Open', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            const Icon(Icons.chevron_right, color: Colors.white),
          ]),
        ),
      ),
    );
  }
}
