import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/network_gaps.dart';
import 'package:priobike/drive/gap_preview.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'roadwork_fixture.dart';

const center = LatLng(53.551, 10.01);
const box = (south: 53.54, north: 53.56, west: 9.99, east: 10.02);
Corridor area(int km, double score) =>
    (km: km, box: box, count: 5, failures: 3, utility: score);
DateTime time(int s) => workNow.add(Duration(seconds: s));
void main() {
  test(
    'only opt-in, real windows, no flight mode or deliberate refusal, deletion persists',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      var calls = 0;
      Map result = {'eligible': true, 'failure': true};
      final diary = NetworkDiary(
        sample: (enabled) async {
          calls++;
          return result;
        },
      );
      addTearDown(diary.dispose);
      diary.restore(prefs, workNow);
      await diary.observe(center, workNow);
      expect(calls, 0);
      diary.configure(true);
      await diary.observe(center, time(0));
      await diary.observe(center, time(2));
      await diary.observe(center, time(10));
      result = {'eligible': true, 'airplane': true, 'failure': true};
      await diary.observe(center, time(20));
      result = {'eligible': true, 'manual': true, 'failure': true};
      await diary.observe(center, time(30));
      result = {'eligible': true};
      diary.beginRoute()!(false);
      await diary.observe(center, time(40));
      diary.beginRoute()!(true);
      await diary.observe(center, time(50));
      expect(diary.at(center, time(50))!.failures, 2);
      expect(diary.at(center, time(50))!.count, 3);
      expect(disruptionRisk(2, 3), closeTo(3 / 7, .0001));
      final copy = NetworkDiary()..restore(prefs, workNow);
      addTearDown(copy.dispose);
      expect(copy.length, 1);
      expect(copy.at(center, time(86400 * 91)), isNull);
      final late = diary.beginRoute()!;
      diary.configure(false);
      late(false);
      expect(diary.length, 0);
      expect(prefs.containsKey('networkGaps.v1'), isFalse);
    },
  );
  test(
    'no cross-cell attribution and no inference when offline without a request',
    () async {
      final diary = NetworkDiary(sample: (_) async => {'eligible': true})
        ..configure(true);
      addTearDown(diary.dispose);
      await diary.observe(center, workNow);
      final callback = diary.beginRoute()!;
      await diary.observe(const LatLng(53.571, 10.1), time(2));
      callback(false);
      await diary.observe(center, time(10));
      await diary.observe(center, time(20));
      expect(diary.length, 0);
      expect(corridors(workRoute(), diary, workNow).single.count, 0);
    },
  );
  test('exact budget may prefer two smaller items over one', () {
    final chosen = choosePackages([
      (area: area(0, 6), bytes: 10),
      (area: area(4, 4), bytes: 5),
      (area: area(8, 3), bytes: 5),
    ], 10);
    expect(chosen.map((p) => p.area.km), [4, 8]);
  });
  test(
    'use installed data on network loss, never replace expired live data',
    () async {
      var estimates = 0;
      final status = {
        'areas': <Map>[
          {...bounds(box), 'updated': 1, 'state': 'ready'},
        ],
        'free': 100000000,
        'wifi': false,
      };
      Future<Map?> request(String action, Map data) async {
        if (action == 'status') return status;
        expect(action, 'estimate');
        estimates++;
        return {'valid': true, 'tiles': 1000000, 'roads': 2000000};
      }

      final installed = await planPackages(
        [area(0, 2)],
        50000000,
        workNow,
        request,
      );
      expect(installed.ready, 1);
      expect(estimates, 0);
      status['areas'] = <Map>[];
      final missing = await planPackages(
        [area(0, 2)],
        50000000,
        workNow,
        request,
      );
      expect(missing.selected.single.bytes, 6200000);
      expect(missing.wifi, isFalse);
      status['free'] = 33000000;
      final small = await planPackages(
        [area(0, 2)],
        50000000,
        workNow,
        request,
      );
      expect(small.selected, isEmpty);
    },
  );
}
