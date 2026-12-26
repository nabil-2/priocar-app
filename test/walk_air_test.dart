import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/hamburg_wfs.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/walk_air.dart';

void main() {
  const p = LatLng(53.55, 10);
  const path = StreetPath(
    [LatLng(53.55, 9.98), LatLng(53.55, 10.02)],
    2500,
    1800,
    0,
    0,
  );
  WalkMonitor site(
    String value, {
    String date = '2026-07-12',
    String clock = '12:00:00',
  }) => WalkMonitor(
    CityFeature(
      'id',
      {'LQI': value, 'datum': date, 'messzeit': clock, 'NO2': '2'},
      const {'geom': p},
    ),
    path,
  );
  test('projects to segment and uses Hamburg summer time', () {
    final s = site('3');
    expect(s.meters, lessThan(1));
    expect(s.time, DateTime.utc(2026, 7, 12, 10));
    expect(s.label(DateTime.utc(2026, 7, 12, 11)), contains('LQI 3'));
    expect(s.kind, contains('unbekannt'));
  });
  test('no fill from component index, invalid local time or stale report', () {
    for (final g in ['-1', '6', '', '0']) {
      expect(site(g).grade, isNull);
    }
    expect(site('2', date: '2026-02-31').time, isNull);
    expect(site('1', date: '2026-10-25', clock: '02:00:00').time, isNull);
    expect(
      site('3').label(DateTime.utc(2026, 7, 12, 13)),
      contains('veraltet'),
    );
    expect(site('2').label(DateTime.utc(2026, 7, 12, 9)), contains('unklar'));
  });
}
