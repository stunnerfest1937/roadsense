import 'package:flutter_test/flutter_test.dart';
import 'package:roadsense_lite/core/format.dart';
import 'package:roadsense_lite/core/road_quality.dart';
import 'package:roadsense_lite/services/app_settings.dart';

void main() {
  test('quality score follows the backend thresholds', () {
    expect(qualityScore(0), 100);
    expect(qualityScore(0.5), 83); // good / fair line
    expect(qualityScore(1.5), 50); // fair / poor line
    expect(qualityScore(9), 0);
    expect(qualityScore(null), isNull);
  });

  test('"insufficient" is never presented as poor', () {
    expect(hasRating('insufficient'), isFalse);
    expect(conditionLabel('insufficient'), 'Not enough data');
    expect(conditionColor('insufficient'), isNot(conditionColor('poor')));
  });

  test('distance and duration formatting', () {
    expect(formatDistance(850), '850 m');
    expect(formatDistance(3240), '3.2 km');
    expect(formatDistance(24400), '24 km');
    expect(formatDuration(const Duration(seconds: 45)), '45 s');
    expect(formatDuration(const Duration(minutes: 65)), '1 h 05 min');
    expect(formatClock(const Duration(minutes: 5, seconds: 7)), '05:07');
    expect(formatClock(const Duration(hours: 1, minutes: 5, seconds: 7)), '1:05:07');
  });

  test('relative dates', () {
    final now = DateTime(2026, 12, 22, 21, 0);
    expect(formatDayTime(DateTime(2026, 12, 22, 8, 5), now: now), 'Today, 08:05');
    expect(formatDayTime(DateTime(2026, 12, 21, 8, 5), now: now), 'Yesterday, 08:05');
    expect(timeAgo(now.subtract(const Duration(minutes: 5)), now: now), '5 min ago');
  });

  test('server address normalisation', () {
    expect(AppSettings.normalizeUrl('192.168.1.36:8000/'), 'http://192.168.1.36:8000');
    expect(AppSettings.normalizeUrl(' https://x.onrender.com '), 'https://x.onrender.com');
  });
}
