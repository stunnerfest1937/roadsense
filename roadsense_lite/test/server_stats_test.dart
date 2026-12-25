import 'package:flutter_test/flutter_test.dart';
import 'package:roadsense_lite/services/road_api.dart';

void main() {
  test('ServerStats reads the /stats response', () {
    final s = ServerStats.fromJson({
      'journeys': 3,
      'readings': 1200,
      'events': 9,
      'strong_impacts': 2,
      'small_bumps': 7,
      'cells_seen': 40,
      'cells_rated': 12,
      'last_upload': 1700000000000,
    });
    expect(s.journeys, 3);
    expect(s.bumps, 9);
    expect(s.cellsRated, 12);
    expect(s.lastUpload, DateTime.fromMillisecondsSinceEpoch(1700000000000));
  });

  test('ServerStats copes with an empty server', () {
    final s = ServerStats.fromJson({'last_upload': null});
    expect(s.journeys, 0);
    expect(s.bumps, 0);
    expect(s.lastUpload, isNull);
  });
}
