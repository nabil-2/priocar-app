import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/parking_facility.dart';
import 'package:priobike/drive/parking_time.dart';
import 'package:priobike/drive/hamburg_wfs.dart';
import 'package:priobike/drive/route.dart';

const center = LatLng(53.55, 10);
ParkFacility site(Map<String, String> data) => ParkFacility(
  CityFeature('demo', {'name': 'Parken', ...data}, {'punkt': center}),
  center,
);

void main() {
  test('P+R rejects a calendar rollover instead of reviving old counts', () {
    ParkFacility garage(String time) => ParkFacility(
      CityFeature(
        'demo',
        {'aktualitaet_belegungsdaten': time},
        {'punkt': center},
      ),
      center,
      parkRide: true,
    );
    expect(garage('2026-02-31 12:14:04').observed, isNull);
    expect(garage('2026-02-28 24:10:08').observed, isNull);
    expect(
      garage('2026-02-28 12:14:04').observed,
      DateTime.utc(2026, 2, 28, 11, 14, 4),
    );
  });

  test('GML reads actual members and axis order even with a zero header', () {
    const text =
        '<w:FeatureCollection xmlns:w="urn:w" xmlns:g="urn:g" numberReturned="0"><w:member><parkhaeuser g:id="test"><name>A &amp; B</name><punkt><g:Point><g:pos>53.55 10</g:pos></g:Point></punkt></parkhaeuser></w:member></w:FeatureCollection>';
    final f = decodeFeatures(CityLayer.garages, text).single;
    expect(f.location, center);
    expect(f['name'], 'A & B');
    for (final input in [
      '<!DOCTYPE x>$text',
      text.replaceFirst('53.55 10', '10 53.55'),
      '<broken',
    ]) {
      expect(
        () => decodeFeatures(CityLayer.garages, input),
        throwsA(isA<RouteException>()),
      );
    }
  });
  test(
    'started periods respect cents and cap, ambiguous cases stay unknown',
    () {
      final at = DateTime.utc(2026, 12, 16, 8);
      const hourly = 'Pro Stunde: 2,40 € Tagesmaximum: 8,00 €';
      const half = 'Pro halbe Stunde: 1,70 € Tagesmaximum: 8,00 €';
      for (final time in [59, 60, 61]) {
        expect(garageCost(hourly, at, time), time <= 60 ? 240 : 480);
      }
      for (final time in [29, 30, 31]) {
        expect(garageCost(half, at, time), time <= 30 ? 170 : 340);
      }
      expect(garageCost(half, at, 180), 800);
      expect(garageCost('ab 2 €', at, 60), isNull);
      expect(
        garageCost(hourly, DateTime.utc(2026, 12, 16, 22, 30), 60),
        isNull,
      );
      expect(garageCost(hourly, DateTime.utc(2026, 12, 25, 8), 60), isNull);
      expect(const ParkingRate(30, 40, minimum: 100).price(15), 100);
    },
  );
  test('Berlin summer time, time gaps and repeated clock hours', () {
    expect(berlinWall(DateTime.utc(2026, 3, 29, 1)).hour, 3);
    expect(berlinInstant(DateTime.utc(2026, 3, 29, 2, 30)), isNull);
    expect(berlinInstant(DateTime.utc(2026, 10, 25, 2, 30)), isNull);
    expect(garageTime('31.02.2026, 14:30'), isNull);
    expect(
      garageOpen('Mo-Sa 8-20 Uhr', DateTime.utc(2026, 12, 16, 18, 59)),
      isTrue,
    );
    expect(
      garageOpen('Mo-Sa 8-20 Uhr', DateTime.utc(2026, 12, 16, 19)),
      isFalse,
    );
    expect(garageOpen('nach Absprache', DateTime.utc(2026, 12, 16)), isNull);
  });
  test(
    'closure, contradictory free places and missing heights do not qualify',
    () {
      final now = DateTime.utc(2026, 12, 16, 10);
      const data = {
        'received': '16.12.2026, 10:58',
        'frei': '10',
        'gesamt': '20',
        'status': 'frei',
      };
      final g = site(data);
      expect(g.free(now), 10);
      expect(g.free(now.add(const Duration(minutes: 14))), isNull);
      expect(g.height, isNull);
      expect(
        site({...data, 'einfahrtshoehe_in_meter': '1.90'}).tooHigh(1.91),
        isTrue,
      );
      for (final edits in [
        {'status': 'gesperrt'},
        {'frei': '21'},
        {'situation': 'besetzt'},
        {'frei': '0'},
        {'received': '16.12.2026, 11:10'},
      ]) {
        expect(site({...data, ...edits}).free(now), isNull);
      }
    },
  );
}
