import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../services/journey_store.dart';
import '../widgets/animations.dart';
import '../widgets/feedback.dart';
import '../widgets/journey_card.dart';
import 'journey_detail_screen.dart';

enum _Range { all, today, week, month }

/// All journeys on this phone, with date filters and totals.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  _Range _range = _Range.all;

  bool _inRange(JourneySummary j) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return switch (_range) {
      _Range.all => true,
      _Range.today => !j.started.isBefore(today),
      _Range.week => !j.started.isBefore(today.subtract(Duration(days: now.weekday - 1))),
      _Range.month => !j.started.isBefore(DateTime(now.year, now.month)),
    };
  }

  static String _label(_Range r) => switch (r) {
        _Range.all => 'All time',
        _Range.today => 'Today',
        _Range.week => 'This week',
        _Range.month => 'This month',
      };

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Journey history')),
        body: ListenableBuilder(
          listenable: JourneyStore.instance,
          builder: (context, _) {
            final all = JourneyStore.instance.journeys;
            final list = all.where(_inRange).toList();
            final km = list.fold(0.0, (s, j) => s + j.distanceM);
            final bumps = list.fold(0, (s, j) => s + j.bumps);
            final time = list.fold(Duration.zero, (s, j) => s + j.duration);
            return RefreshIndicator(
              onRefresh: () => JourneyStore.instance.refresh(lookUpNames: true),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, AppSpace.xl),
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(children: [
                      for (final r in _Range.values)
                        Padding(
                          padding: const EdgeInsets.only(right: AppSpace.sm),
                          child: ChoiceChip(
                            label: Text(_label(r)),
                            selected: _range == r,
                            onSelected: (_) => setState(() => _range = r),
                          ),
                        ),
                    ]),
                  ),
                  const SizedBox(height: AppSpace.md),
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
                    decoration: BoxDecoration(
                      gradient: AppColors.primaryGradient,
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                    ),
                    child: Row(children: [
                      _total('${list.length}', 'Journeys'),
                      _total(formatDistance(km), 'Distance'),
                      _total(formatDuration(time), 'Time'),
                      _total('$bumps', 'Bumps'),
                    ]),
                  ),
                  const SizedBox(height: AppSpace.lg),
                  if (list.isEmpty)
                    EmptyState(
                      icon: Icons.history_rounded,
                      title: all.isEmpty ? 'No journeys yet' : 'Nothing ${_label(_range).toLowerCase()}',
                      message: all.isEmpty
                          ? 'Start a journey from Home or Record. It will appear here.'
                          : 'Try a longer time range.',
                    )
                  else
                    for (var i = 0; i < list.length; i++)
                      FadeSlideIn(
                        key: ValueKey(list[i].id),
                        delay: FadeSlideIn.stagger(i),
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: AppSpace.md),
                          child: JourneyCard(
                            journey: list[i],
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(builder: (c) => JourneyDetailScreen(journey: list[i])),
                            ),
                          ),
                        ),
                      ),
                ],
              ),
            );
          },
        ),
      );

  Widget _total(String value, String label) => Expanded(
        child: Column(children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700)),
          ),
          Text(label, style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 12)),
        ]),
      );
}
