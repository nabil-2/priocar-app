import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

import 'parking_time.dart';

/// One confirmed visit is one joint observation. Never add separate
/// quantiles for search, internal movement and the public walking leg.
class DoorSample {
  const DoorSample(
    this.facility,
    this.day,
    this.period,
    this.walkBand,
    this.search,
    this.exit,
    this.walk,
  );
  final String facility;
  final int day, period, walkBand, search, exit, walk;
  int get total => search + exit + walk;
  List<Object> get values => [
    facility,
    day,
    period,
    walkBand,
    search,
    exit,
    walk,
  ];
  bool get valid =>
      facility.isNotEmpty &&
      facility.length <= 100 &&
      day >= 1 &&
      day <= 7 &&
      period >= 0 &&
      period < 4 &&
      walkBand >= 0 &&
      walkBand <= 100 &&
      [search, exit, walk].every((v) => v >= 0 && v <= 240);
  static DoorSample? parse(Object? row) {
    if (row case [String f, int d, int p, int b, int s, int e, int w]) {
      final point = DoorSample(f, d, p, b, s, e, w);
      if (point.valid) return point;
    }
    return null;
  }
}

typedef DoorWindow = ({int low, int typical, int high, int local, int related});
DoorWindow doorWindow({
  required List<DoorSample> samples,
  required String facility,
  required DateTime arrival,
  required int walkBand,
  required int walkMinutes,
  required int searchMinutes,
  required int exitMinutes,
  required int extraSearch,
  required int extraExit,
  required int extraWalk,
}) {
  final wall = berlinWall(arrival);
  final base = searchMinutes + exitMinutes + walkMinutes;
  final slow = base + extraSearch + extraExit + extraWalk;
  // Shrink the same-day sample toward the same facility and comparable
  // walking lengths before combining it with the driver's chosen estimates.
  final comparable = samples
      .where((v) => v.valid && v.walkBand == walkBand)
      .toList();
  final same = comparable.where((v) => v.facility == facility).toList();
  final close = same
      .where((v) => v.day == wall.weekday && v.period == wall.hour ~/ 6)
      .toList();
  final weighted = <(int, double)>[(base, 3.0), (slow, 1.0)];
  for (final point in comparable) {
    final weight = close.contains(point)
        ? 1.0
        : same.contains(point)
        ? .4
        : .1;
    weighted.add((point.total, weight));
  }
  weighted.sort((a, b) => a.$1.compareTo(b.$1));
  final weight = weighted.fold(0.0, (a, p) => a + p.$2);
  int quantile(double fraction) {
    var sum = 0.0;
    for (final p in weighted) {
      sum += p.$2;
      if (sum >= weight * fraction) return p.$1;
    }
    return weighted.last.$1;
  }

  final typical = quantile(.5);
  return (
    low: math.min(base, quantile(.1)),
    typical: typical,
    high: math.max(slow, quantile(.9)),
    local: close.length,
    related: comparable.length,
  );
}

class DoorJournal {
  static const key = 'drive.door.confirmed.v1';
  static Future<List<DoorSample>> load() async {
    final raw = (await SharedPreferences.getInstance()).getString(key);
    if (raw == null || raw.length > 150000) return [];
    try {
      final rows = jsonDecode(raw);
      if (rows is List) {
        return rows
            .take(160)
            .map(DoorSample.parse)
            .whereType<DoorSample>()
            .toList();
      }
    } on FormatException {
      return [];
    }
    return [];
  }

  static Future<bool> append(DoorSample sample) async {
    if (!sample.valid) return false;
    final rows = await load();
    return (await SharedPreferences.getInstance()).setString(
      key,
      jsonEncode([sample.values, ...rows.take(159).map((s) => s.values)]),
    );
  }

  static Future<bool> clear() async =>
      (await SharedPreferences.getInstance()).remove(key);
}
