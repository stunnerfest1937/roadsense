import 'package:flutter/material.dart';

import '../config.dart';
import '../core/theme.dart';
import '../widgets/cards.dart';
import '../widgets/logo.dart';

class _InfoScaffold extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _InfoScaffold({required this.title, required this.children});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, AppSpace.xl),
          children: children,
        ),
      );
}

class _Section extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;
  const _Section(this.icon, this.title, this.body);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpace.md),
        child: AppCard(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            IconBadge(icon: icon, color: context.colors.primary, size: 40),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: context.text.titleSmall),
                const SizedBox(height: 4),
                Text(body, style: context.text.bodyMedium?.copyWith(color: context.palette.textSecondary)),
              ]),
            ),
          ]),
        ),
      );
}

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) => _InfoScaffold(title: 'About', children: [
        const SizedBox(height: AppSpace.md),
        Center(
          child: Container(
            padding: const EdgeInsets.all(AppSpace.lg),
            decoration: const BoxDecoration(gradient: AppColors.splashGradient, shape: BoxShape.circle),
            child: const AppLogo(size: 72),
          ),
        ),
        const SizedBox(height: AppSpace.md),
        Center(child: Text('RoadSense Lite', style: context.text.headlineSmall)),
        Center(child: Text('Version $kAppVersion', style: context.text.bodySmall)),
        const SizedBox(height: AppSpace.xl),
        const _Section(Icons.directions_car_outlined, 'What it does',
            'RoadSense Lite turns a phone into a road-quality sensor. While you drive, the motion sensors and GPS '
                'record bumps; uploaded journeys from many drivers combine into a road-condition map and a '
                'route comparison that considers road quality, not only distance and time.'),
        const _Section(Icons.school_outlined, 'Project',
            'Crowdsourced road condition monitoring: EDI Project, Department of Information Technology, '
                'Vishwakarma Institute of Technology, Pune.'),
        const _Section(Icons.layers_outlined, 'Data sources & acknowledgements',
            'Map data and map tiles © OpenStreetMap contributors. Place search: Photon (komoot) and '
                'Nominatim. Routing: OSRM. Built with Flutter and FastAPI.'),
      ]);
}

class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context) => const _InfoScaffold(title: 'Privacy policy', children: [
        SizedBox(height: AppSpace.sm),
        _Section(Icons.sensors, 'What is recorded',
            'While a journey is recording: accelerometer readings (about 50 per second), GPS position, speed and '
                'GPS accuracy, and any bump labels you tap. Nothing is recorded when you are not recording.'),
        _Section(Icons.person_off_outlined, 'No account, no identity',
            'Each journey gets a random ID that is not linked to you, your phone or other journeys. Your display '
                'name stays on this phone and is never uploaded.'),
        _Section(Icons.home_outlined, 'Home and work stay private',
            'The first and last 30 seconds of every journey are never uploaded, so where you start and stop is '
                'not shared. Journey place names are looked up only after you upload, at area level (e.g. "Baner") '
                'and from the trimmed part of the trip.'),
        _Section(Icons.cloud_outlined, 'Where data goes',
            'Journeys are stored on this phone first and uploaded only when you press Upload, to the RoadSense '
                'server set in Profile. Place searches go through that server to OpenStreetMap services; routing '
                'requests go to the OSRM demo server; map images are loaded from the OpenStreetMap tile server.'),
        _Section(Icons.delete_outline, 'Removing data',
            'Uninstalling the app deletes all data on the phone. Uploaded, anonymous road data stays on the '
                'project server; ask the project team to remove it.'),
      ]);
}

class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key});

  static const _faq = [
    ('Record says "Finding GPS…" for a long time',
        'GPS needs a view of the sky. Go outdoors or near a window. Readings are stored only once GPS is found; '
            'after 20 seconds the app reminds you.'),
    ('Recording stops when the screen is locked',
        'Profile → Battery must say "Unrestricted". On Xiaomi, Vivo, Oppo, Realme and OnePlus phones also allow '
            '"Autostart" for RoadSense Lite.'),
    ('A road is grey on the map',
        'Grey means "not enough data": fewer than 2 separate journeys have passed there. It does not mean the road '
            'is bad. Record and upload more trips to rate it.'),
    ('Routes all say "Not enough data"',
        'Road quality only exists where journeys were uploaded. Shortest and fastest still work; Smoothest appears '
            'once a route has road data.'),
    ('Upload fails / "Cannot reach the RoadSense server"',
        'The phone and the server must be on the same Wi-Fi, and the server must run with --host 0.0.0.0. Check '
            'the address in Profile → Server and press Test.'),
    ('How are bumps sorted into small and strong?',
        'Automatically. In the first ~20 s of driving the app learns how much your vehicle normally shakes '
            '(a scooter shakes far more than a car). A shock 2.5× bigger than normal is a small bump, 6× bigger '
            'is a strong impact. So the same rule works on a bike, an auto or a car, in a holder or a pocket.'),
    ('Bump numbers differ between the phone and the map',
        'The phone sorts bumps live while you drive. After upload the server analyses the journey again '
            'without its first and last 30 s (privacy), so the numbers can differ slightly. The map always '
            'shows the server\'s result.'),
    ('No places found when searching',
        'Check the spelling or add the city, e.g. "Baner, Pune". Press the keyboard search key for a wider search.'),
  ];

  @override
  Widget build(BuildContext context) => _InfoScaffold(title: 'Help & support', children: [
        const SizedBox(height: AppSpace.sm),
        AppCard(
          padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
          child: Column(children: [
            for (var i = 0; i < _faq.length; i++) ...[
              if (i > 0) const Divider(height: 1),
              Theme(
                data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  title: Text(_faq[i].$1, style: context.text.titleSmall),
                  childrenPadding: const EdgeInsets.fromLTRB(AppSpace.lg, 0, AppSpace.lg, AppSpace.lg),
                  expandedAlignment: Alignment.centerLeft,
                  children: [
                    Text(_faq[i].$2, style: context.text.bodyMedium?.copyWith(color: context.palette.textSecondary)),
                  ],
                ),
              ),
            ],
          ]),
        ),
        const SizedBox(height: AppSpace.lg),
        const _Section(Icons.bug_report_outlined, 'Reporting a problem',
            'Tell the project team which screen you were on, what you did, and the message shown. For upload or '
                'map problems, the server window\'s log usually shows the cause.'),
      ]);
}
