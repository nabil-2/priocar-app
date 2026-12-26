import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/rail_connection.dart';
import 'package:priobike/drive/regional_rides.dart';

void main() {
  const a = (id: 'a', name: 'Park', point: LatLng(53.5, 10));
  const b = (id: 'b', name: 'Park', point: LatLng(53.55, 10));
  const c = (id: 'c', name: 'Mitte', point: LatLng(53.53, 10));
  final t = DateTime.utc(2026, 1, 1, 21);
  final request = (
    from: a,
    to: b,
    via: c,
    changeMinutes: 6,
    start: t,
    until: t.add(const Duration(hours: 4)),
    stepFree: true,
  );
  RegionalLeg leg(
    String id,
    String from,
    String to,
    int d,
    int end, {
    bool cancelled = false,
    bool skipped = false,
    bool accessible = true,
  }) => RegionalLeg(
    id,
    from,
    to,
    RailConnection(
      label: id,
      depart: t.add(Duration(minutes: d)),
      arrive: t.add(Duration(minutes: end)),
      changes: 0,
      cancelled: cancelled,
      skipped: skipped,
      accessible: accessible,
    ),
  );
  test('the marker and destination have separate catchments', () {
    expect(nearbyStops([c, b, a], a.point, 250), [a]);
    expect(nearbyStops([c, b, a], b.point, 5000), [b, c]);
  });
  test('missed connection takes next feasible onward service', () {
    final legs = [
      leg('1', 'a', 'c', 2, 14),
      leg('1', 'c', 'b', 22, 24),
      leg('2', 'c', 'b', 19, 26),
      leg('3', 'c', 'b', 20, 29, cancelled: true),
      leg('4', 'c', 'b', 23, 30, skipped: true),
      leg('5', 'c', 'b', 24, 33, accessible: false),
      leg('6', 'c', 'b', 26, 44),
      leg('7', 'c', 'b', 27, 39),
      leg('8', 'b', 'a', 119, 143),
      leg('9', 'b', 'a', 226, 242),
    ];
    final out = railDirection(legs, request).single;
    expect(out.changes, 1);
    expect(out.label, endsWith('mit 7'));
    expect(railDirection(legs, request, reverse: true).single.label, '8');
  });
  test('do not transfer between different stops with the same name', () {
    expect(
      railDirection([
        leg('A', 'a', 'c', 2, 14),
        leg('B', 'a', 'b', 21, 36),
      ], request).single.changes,
      0,
    );
  });
}
