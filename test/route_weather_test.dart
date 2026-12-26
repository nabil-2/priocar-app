import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/dwd_weather.dart';
import 'package:priobike/drive/odim_radar.dart';
import 'package:priobike/drive/route_rain.dart';
import 'package:priobike/drive/route_weather.dart';
import 'package:priobike/drive/solar_position.dart';
import 'roadwork_fixture.dart';

void main() {
  DateTime t(int seconds) => workNow.add(Duration(seconds: seconds));
  SamplePoint p(int cell, int sec) => (
    offset: cell * 100.0 + 50,
    length: 100.0,
    seconds: 60.0,
    at: t(sec),
    cell: cell,
    covered: false,
  );
  RainGrid f(int sec, Map<int, double> rates) =>
      (run: workNow, end: t(sec), rates: rates);
  test(
    'DWD DE1200 WGS84 projection, missing pixels, freezing rain and hail',
    () {
      expect(radarCell(const LatLng(53.55, 10)), 305 * 1100 + 543);
      expect(radarCell(const LatLng(0, 0)), isNull);
      expect(kindOf(0), Precipitation.dry);
      expect(kindOf(1), isNull);
      expect(kindOf(5), Precipitation.rain);
      expect(kindOf(6), Precipitation.sleet);
      expect(kindOf(7), Precipitation.snow);
      expect(kindOf(8), Precipitation.graupel);
      expect(kindOf(9), Precipitation.hail);
      expect(kindOf(10), Precipitation.heavyHail);
      expect(kindOf(255), isNull);
      final data = ByteData(8)
        ..setUint32(0, 0xffffffff, Endian.little)
        ..setUint32(4, 101, Endian.little);
      expect(rateAt(data, 0), isNull);
      expect(rateAt(data, 1), closeTo(1.2, 1e-8));
      expect(() => OdimGrid(Uint8List(50000)), throwsFormatException);
      expect(
        () => readRain(Uint8List(512), {}, workNow),
        throwsFormatException,
      );
    },
  );
  test('whole-ride perturbations sample a moving front and preserve gaps', () {
    final path = [p(0, 60), p(1, 300)];
    final frames = [
      f(300, {0: 0, 1: .8}),
      f(600, {0: 2, 1: 0}),
    ];
    final exposure = rainExposure(path, frames, workNow);
    expect(exposure.complete, 3);
    expect(exposure.possible, 2);
    expect(exposure.wetMeters, closeTo(200 / 3, 1e-6));
    expect(exposure.first, 150);
    final incomplete = rainExposure(path, frames.take(1).toList(), workNow);
    expect(incomplete.complete, 2);
    expect(incomplete.knownMeters, lessThan(200));
    expect(rainExposure([p(4, 60)], frames, workNow).complete, 0);
  });
  test(
    'pause increases wet time only, tunnel shields, bridge remains exposed',
    () {
      final exposure = rainExposure(
        [p(0, 60)],
        [
          f(300, {0: 2}),
        ],
        workNow,
        pauseAt: 40,
        pause: const Duration(seconds: 120),
      );
      expect(exposure.wetMeters, 100);
      expect(exposure.wetSeconds, 180);
      final path = rainPath(workRoute(), workNow, null, [
        (start: 0.0, end: 200.0, kind: 'tunnel', name: 'A'),
        (start: 250.0, end: 450.0, kind: 'bridge', name: 'B'),
      ]);
      expect(path.first.covered, isTrue);
      expect(
        path.where((p) => p.offset > 250).every((p) => !p.covered),
        isTrue,
      );
    },
  );
  test(
    'station units, wind direction, spatial scope, stale and future reports',
    () {
      const sample =
          'surface observations;Parameter description;cloud_cover_total;mean_wind_speed_during last_10_min_at_10_meters_above_ground;mean_wind_direction_during_last_10 min_at_10_meters_above_ground\n'
          '10147;Unit;%;km/h;Grad\n'
          'header\n'
          '26.12.26;11:00;100;54;90\n'
          '26.12.26;10:00;50;36;360\n';
      final station = weatherStation(sample, workNow)!;
      final field = DwdField(workNow, null, null, station);
      final data = field.at(const LatLng(53.55, 10), workNow);
      expect(data.windFromDeg?.at(workNow), 0);
      expect(data.windSpeedMps?.at(workNow), 10);
      expect(data.cloudFraction?.at(workNow), .5);
      expect(data.windSpeedMps?.at(t(-1)), isNull);
      expect(data.windSpeedMps?.at(t(5400)), isNull);
      expect(field.at(const LatLng(51.5, 10), workNow).windSpeedMps, isNull);
      expect(data.precipitation, isNull);
    },
  );
  test('NOAA sun rises in the east, noon elevation and UTC invariance', () {
    const city = LatLng(53.55, 10);
    final day = DateTime.utc(2026, 6, 21, 11, 20);
    final sun = solarPosition(city, day);
    expect(sun.azimuth, closeTo(180, 2));
    expect(sun.elevation, closeTo(60, 1));
    expect(solarPosition(city, day.toLocal()), sun);
    expect(
      solarPosition(city, DateTime.utc(2026, 3, 20, 6)).azimuth,
      closeTo(96, 5),
    );
    expect(
      solarPosition(city, DateTime.utc(2026, 6, 21)).elevation,
      isNegative,
    );
  });
}
