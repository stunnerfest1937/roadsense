import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:roadsense_lite/core/theme.dart';
import 'package:roadsense_lite/screens/onboarding_screen.dart';
import 'package:roadsense_lite/services/journey_store.dart';
import 'package:roadsense_lite/services/road_api.dart';
import 'package:roadsense_lite/services/route_api.dart';
import 'package:roadsense_lite/widgets/cards.dart';
import 'package:roadsense_lite/widgets/journey_card.dart';
import 'package:roadsense_lite/widgets/road_info_sheet.dart';
import 'package:roadsense_lite/widgets/route_card.dart';

/// Renders components on a small phone (320 x 568 dp) with large text (130%)
/// in light and dark theme. Any overflow fails the test.
Future<void> pumpSmall(WidgetTester tester, Widget child, {bool dark = false}) async {
  tester.view.physicalSize = const Size(320 * 2, 568 * 2);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: dark ? AppTheme.dark() : AppTheme.light(),
    home: MediaQuery(
      data: const MediaQueryData(size: Size(320, 568), textScaler: TextScaler.linear(1.3)),
      child: Scaffold(body: SingleChildScrollView(padding: const EdgeInsets.all(20), child: child)),
    ),
  ));
  await tester.pumpAndSettle();
}

JourneySummary journey({String? start = 'Vishwakarma Institute of Technology Kondhwa Campus', String? end = 'Hinjawadi Phase 3'}) =>
    JourneySummary(
      id: '0123456789abcdef',
      started: DateTime(2026, 12, 22, 9, 30),
      ended: DateTime(2026, 12, 22, 10, 42),
      duration: const Duration(minutes: 72),
      distanceM: 24512,
      smallBumps: 128,
      strongImpacts: 17,
      startName: start,
      endName: end,
      readings: 210000,
      pending: 0,
      uploadedAt: DateTime(2026, 12, 22, 11),
      statsDone: true,
    );

void main() {
  for (final dark in [false, true]) {
    final mode = dark ? 'dark' : 'light';

    testWidgets('journey card fits ($mode)', (tester) async {
      await pumpSmall(tester, Column(children: [
        JourneyCard(journey: journey(), onTap: () {}),
        JourneyCard(journey: journey(start: null, end: '')),
      ]), dark: dark);
      expect(tester.takeException(), isNull);
      expect(find.text('Uploaded'), findsNWidgets(2));
      expect(find.text('Unknown area'), findsOneWidget);
    });

    testWidgets('road info sheet: rated and not-enough-data ($mode)', (tester) async {
      RoadCell cell(String cond, int passes, double? rate) => RoadCell(
            id: 'c', lat: 18.5, lon: 73.8, condition: cond, badRate: rate, confidence: passes / 5,
            journeys: passes, smallBumps: 3, strongImpacts: 1, lastUpdated: DateTime(2026, 12, 20));
      await pumpSmall(tester, Column(children: [
        RoadInfoSheet(cell: cell('fair', 3, 1.0)),
        RoadInfoSheet(cell: cell('insufficient', 1, null)),
      ]), dark: dark);
      expect(tester.takeException(), isNull);
      expect(find.textContaining('does not mean the road is poor'), findsOneWidget);
      expect(find.text('67 / 100'), findsOneWidget);
    });

    testWidgets('route card with all tags fits ($mode)', (tester) async {
      final r = RouteOption(const [LatLng(18.5, 73.8), LatLng(18.6, 73.9)], 153.6, 129,
          summary: 'Mumbai-Pune Expressway, Western Express Highway',
          score: {'condition': 'good', 'bad_rate': 0.2, 'coverage_label': 'medium', 'strong_impacts': 4, 'small_bumps': 31});
      const cmp = RouteComparison(shortest: 0, fastest: 0, smoothest: 0, recommended: 0, reason: 'x');
      await pumpSmall(tester,
          RouteCard(route: r, index: 0, comparison: cmp, selected: true, onSelect: () {}, onViewMap: () {}),
          dark: dark);
      expect(tester.takeException(), isNull);
      expect(find.text('Recommended'), findsOneWidget);
    });

    testWidgets('dashboard stat tiles in a row fit ($mode)', (tester) async {
      await pumpSmall(tester, const Row(children: [
        Expanded(child: StatTile(icon: Icons.route, color: AppColors.primary, value: '1284', label: 'Journeys')),
        SizedBox(width: 12),
        Expanded(child: StatTile(icon: Icons.straighten, color: AppColors.secondary, value: '12345', unit: 'km', label: 'Distance')),
        SizedBox(width: 12),
        Expanded(child: StatTile(icon: Icons.vibration, color: AppColors.rose, value: '99999', label: 'Bumps')),
      ]), dark: dark);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('onboarding: 4 pages, Next and Get Started', (tester) async {
    tester.view.physicalSize = const Size(320 * 2, 568 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    var done = false;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: OnboardingScreen(onDone: () => done = true),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Smart Road Bump Detection'), findsOneWidget);
    for (final title in ['GPS-Based Journey Tracking', 'Road Quality Mapping', 'Intelligent Route Comparison']) {
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
    }
    expect(find.text('Next'), findsNothing);
    await tester.tap(find.text('Get Started'));
    await tester.pump();
    expect(done, isTrue);
    expect(tester.takeException(), isNull);
  });
}
