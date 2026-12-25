import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/route_coast.dart';

void main() {
  final start = DateTime.utc(2026, 12, 22, 10);
  const origin = LatLng(53.5, 10), end = LatLng(53.503, 10);
  const goal = Place('Hafen', end);
  test(
    'route and parking survive time and restart until explicitly cleared',
    () async {
      String? state;
      var time = start;
      Future<PlaceLibrary> load() async {
        final library = PlaceLibrary(
          clock: () => time,
          read: () async => state,
          write: (json) async {
            state = json;
            return true;
          },
        );
        await library.ready;
        return library;
      }

      final first = await load();
      await first.parkAt(origin);
      await first.unfinished(goal);
      final second = await load();
      expect(second.unfinishedDestination?.point, end);
      expect(second.lastParking?.point, origin);
      expect(second.recent, isEmpty);
      time = start.add(const Duration(hours: 24));
      final today = await load();
      expect(today.unfinishedDestination?.point, end);
      expect(today.lastParking?.point, origin);
      time = start.add(const Duration(days: 365));
      await today.save(goal);
      final later = await load();
      expect(later.lastParking?.point, origin);
      expect(later.unfinishedDestination?.point, end);
      await later.clearHistory();
      expect(jsonDecode(state!)['parking'], isNull);
      expect(jsonDecode(state!)['unfinished'], isNull);
      expect(later.saved.single.place.point, end);
      expect(later.unfinishedDestination, isNull);
      expect(later.lastParking, isNull);
      await later.setHistoryEnabled(false);
      await later.unfinished(goal);
      await later.parkAt(origin);
      expect((await load()).lastParking, isNull);
      expect((await load()).unfinishedDestination, isNull);
    },
  );
  test(
    'forgetting an address also removes an interrupted trip to its entrance',
    () async {
      final library = PlaceLibrary.memory();
      await library.record(goal);
      await library.unfinished(goal);
      await library.forget(goal);
      expect(library.unfinishedDestination, isNull);
      await library.unfinished(goal);
      await library.parkAt(origin);
      await library.setHistoryEnabled(false);
      await library.setHistoryEnabled(true);
      expect(library.unfinishedDestination, isNull);
      expect(library.lastParking, isNull);
    },
  );
  test(
    'malformed memory cannot inject a destination or corrupt bookmarks',
    () async {
      final library = PlaceLibrary(
        read: () async => jsonEncode({
          'enabled': true,
          'items': [],
          'unfinished': {
            'name': 'Invalid',
            'lat': 91,
            'lon': 10,
            'at': start.toIso8601String(),
          },
          'parking': {
            'name': 'Spot',
            'lat': 53,
            'lon': 10,
            'at': start.add(const Duration(days: 2)).toIso8601String(),
          },
        }),
        clock: () => start,
        write: (_) async => true,
      );
      await library.ready;
      expect(library.unfinishedDestination, isNull);
      expect(library.lastParking, isNull);
      expect(library.failed, isFalse);
    },
  );

  DateTime at(int ms) => start.add(Duration(milliseconds: ms));
  RouteCoast arm({
    double turn = 250,
    double direction = 0,
    double gps = 10,
    double accuracy = 5,
  }) => RouteCoast()
    ..anchor(
      fix: start,
      now: start,
      point: origin,
      heading: direction,
      accuracy: accuracy,
      speed: 10,
      measuredSpeed: gps,
      progress: RouteProgress(
        remaining: const [origin, end],
        offRoute: false,
        meters: 330,
        instruction: '',
        turnMeters: turn,
        street: '',
      ),
    );
  void stream(RouteCoast c, {double yaw = 0, int last = 3000}) {
    for (var ms = 200; ms <= last; ms += 200) {
      c.add(at(ms), speed: 10, yaw: yaw);
    }
  }

  test(
    'short continuous paired samples advance the marker with hard time limits',
    () {
      final coast = arm();
      stream(coast, last: 2200);
      expect(coast.read(at(2200)), isNull);
      coast.add(at(2400), speed: 10, yaw: 0);
      expect(coast.read(at(2400))!.point.latitude, closeTo(53.500216, .000003));
      expect(coast.read(at(2400))!.kmh, 36);
      expect(coast.read(at(2900)), isNull);
      coast.add(at(3000), speed: 10, yaw: 0);
      expect(coast.read(at(3000)), isNull);
      final next = arm();
      stream(next, last: 7000);
      expect(next.read(at(7000)), isNull);
    },
  );
  test(
    'uncertainty, yaw, mismatched speed or an upcoming decision stop extrapolation',
    () {
      for (final coast in [
        arm(turn: 50),
        arm(direction: 45),
        arm(gps: 4),
        arm(accuracy: 12),
      ]) {
        stream(coast);
        expect(coast.read(at(3000)), isNull);
      }
      for (final yaw in [6.0, -7.0, double.nan, 180.0]) {
        final coast = arm();
        stream(coast, yaw: yaw);
        expect(coast.read(at(3000)), isNull);
      }
    },
  );
}
