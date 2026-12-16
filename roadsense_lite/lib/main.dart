import 'package:flutter/material.dart';

import 'local_db.dart';
import 'map_screen.dart';
import 'recorder.dart';
import 'route_screen.dart';
import 'uploader.dart';

void main() => runApp(const RoadSenseApp());

class RoadSenseApp extends StatelessWidget {
  const RoadSenseApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'RoadSense Lite',
        theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
        home: const Shell(),
      );
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = 0;
  final recorder = Recorder(); // shared so recording survives tab switches

  @override
  Widget build(BuildContext context) {
    final pages = [
      RecordPage(recorder: recorder),
      const MapPage(),
      const RoutePage(),
    ];
    return Scaffold(
      body: IndexedStack(index: _tab, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.fiber_manual_record), label: 'Record'),
          NavigationDestination(icon: Icon(Icons.map), label: 'Road map'),
          NavigationDestination(icon: Icon(Icons.alt_route), label: 'Routes'),
        ],
      ),
    );
  }
}

class RecordPage extends StatefulWidget {
  final Recorder recorder;
  const RecordPage({super.key, required this.recorder});
  @override
  State<RecordPage> createState() => _RecordPageState();
}

class _RecordPageState extends State<RecordPage> {
  List<Map<String, Object?>> _journeys = [];
  Recorder get r => widget.recorder;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final j = await LocalDb.instance.journeys();
    if (mounted) setState(() => _journeys = j);
  }

  void _snack(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _consentThenStart() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Before you record'),
        content: const Text(
            'RoadSense Lite records motion and GPS location while you drive and '
            'uploads anonymous road-condition data. The first and last 30 seconds '
            'of each trip are never uploaded. Mount the phone firmly and do not '
            'use it while driving.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('I agree')),
        ],
      ),
    );
    if (ok != true) return;
    final err = await r.start();
    if (err != null) _snack(err);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListenableBuilder(
        listenable: r,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('RoadSense Lite', style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 4),
            Text('Status: ${r.status}'),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('x ${r.x.toStringAsFixed(2)}   y ${r.y.toStringAsFixed(2)}   z ${r.z.toStringAsFixed(2)}  (m/s²)'),
                  Text('Speed ${(r.speed * 3.6).toStringAsFixed(0)} km/h   GPS ±${r.gpsAcc.toStringAsFixed(0)} m'),
                  Text('Samples this journey: ${r.samples}'),
                ]),
              ),
            ),
            const SizedBox(height: 12),
            if (!r.recording)
              FilledButton.icon(
                onPressed: _consentThenStart,
                icon: const Icon(Icons.play_arrow),
                label: const Text('Start journey'),
              )
            else ...[
              FilledButton.tonalIcon(
                onPressed: () async {
                  await r.stop();
                  _refresh();
                },
                icon: const Icon(Icons.stop),
                label: const Text('Stop journey'),
              ),
              const SizedBox(height: 8),
              const Text('Passenger only: tap right after a bump to label it'),
              Row(children: [
                Expanded(child: OutlinedButton(onPressed: () => r.mark('small_bump'), child: const Text('Small bump'))),
                const SizedBox(width: 8),
                Expanded(child: OutlinedButton(onPressed: () => r.mark('strong_impact'), child: const Text('Strong impact'))),
              ]),
            ],
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: r.recording
                  ? null
                  : () async {
                      _snack('Uploading…');
                      try {
                        _snack(await Uploader.uploadAll());
                      } catch (e) {
                        _snack('Upload failed: $e');
                      }
                      _refresh();
                    },
              icon: const Icon(Icons.cloud_upload),
              label: const Text('Upload journeys'),
            ),
            const Divider(height: 32),
            Row(children: [
              Text('Journeys', style: Theme.of(context).textTheme.titleMedium),
              const Spacer(),
              IconButton(onPressed: _refresh, icon: const Icon(Icons.refresh)),
            ]),
            for (final j in _journeys)
              ListTile(
                dense: true,
                title: Text(DateTime.fromMillisecondsSinceEpoch(j['started'] as int)
                    .toString()
                    .substring(0, 16)),
                subtitle: Text('${j['n']} readings, ${j['pending']} not uploaded'
                    '${j['ended'] == null ? '  (unfinished)' : ''}'),
                trailing: Text((j['id'] as String).substring(0, 8)),
              ),
          ],
        ),
      ),
    );
  }
}
