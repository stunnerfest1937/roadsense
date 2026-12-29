import 'package:flutter_test/flutter_test.dart';
import 'package:roadsense_lite/services/journey_store.dart';

JourneySummary trip(int seconds, {required int pending, int readings = 1000}) => JourneySummary.fromRow({
      'id': '0123456789abcdef',
      'started': 1700000000000,
      'ended': 1700000000000 + seconds * 1000,
      'n': readings,
      'pending': pending,
    });

void main() {
  test('a saved journey is pending until it is uploaded', () {
    expect(trip(300, pending: 1000).sync, SyncState.pending);
    expect(trip(300, pending: 0).sync, SyncState.uploaded);
  });

  test('a trip the privacy trim removes completely is never called uploaded', () {
    expect(trip(60, pending: 1000).sync, SyncState.tooShort);
    expect(trip(60, pending: 0).sync, SyncState.tooShort); // marked by an older version
    expect(trip(61, pending: 1000).sync, SyncState.pending);
  });

  test('no GPS fix: empty, whatever the length', () {
    expect(trip(10, pending: 0, readings: 0).sync, SyncState.empty);
  });
}
