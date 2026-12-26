import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:shared_preferences/shared_preferences.dart';

import 'route.dart';

const gapChannel = MethodChannel('priocar/offline');
typedef Trials = ({int failures, int count, int day});
typedef GapBox = ({double south, double north, double west, double east});
typedef Corridor = ({
  int km,
  GapBox box,
  double utility,
  int failures,
  int count,
});
typedef PackageChoice = ({Corridor area, int bytes});
typedef Probe = Future<Map?> Function(bool);
int _day(DateTime at) =>
    at.millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
int sector(LatLng p) =>
    ((p.latitude + 90) * 100).floor() * 20000 +
    ((p.longitude + 180) * 50).floor();
double disruptionRisk(int failures, int attempts) =>
    (failures + 1) / (attempts + 4);

/// Coarse local cells only. No path, exact coordinates, destination or
/// fine timestamps. Consecutive tile errors count as one failed window.
class NetworkDiary extends ChangeNotifier {
  NetworkDiary({Probe? sample}) : _sample = sample ?? _native;
  static const _key = 'networkGaps.v1';
  final Probe _sample;
  static Future<Map?> _native(bool enable) =>
      gapChannel.invokeMapMethod('probe', {'enabled': enable});
  SharedPreferences? _prefs;
  final _cells = <int, Trials>{};
  bool _enabled = false, _closed = false, _busy = false;
  bool get enabled => _enabled;
  int get length => _cells.length;
  int _revision = 0;
  int get revision => _revision;
  DateTime? _start;
  int? _cell;
  bool _routeFailure = false, _routeOk = false;
  void restore(SharedPreferences prefs, DateTime now) {
    _prefs = prefs;
    if (_revision != 0) {
      _save();
      return;
    }
    try {
      final data = jsonDecode(prefs.getString(_key) ?? 'null');
      if (data is! List) return;
      _enabled = true;
      final day = _day(now);
      for (final entry in data.take(800)) {
        if (entry case [int id, int f, int n, int date]) {
          if (id >= 0 &&
              id < 360000000 &&
              f >= 0 &&
              n >= f &&
              n > 0 &&
              n <= 1000 &&
              date <= day &&
              date >= day - 90) {
            _cells[id] = (failures: f, count: n, day: date);
          }
        }
      }
      notifyListeners();
    } catch (_) {
      _cells.clear();
      _enabled = false;
    }
  }

  void _save() {
    final prefs = _prefs;
    if (prefs == null) return;
    if (!_enabled) {
      unawaited(prefs.remove(_key));
      return;
    }
    unawaited(
      prefs.setString(
        _key,
        jsonEncode([
          for (final e in _cells.entries)
            [e.key, e.value.failures, e.value.count, e.value.day],
        ]),
      ),
    );
  }

  void configure(bool value) {
    _revision++;
    _enabled = value;
    _cells.clear();
    pause();
    _save();
    notifyListeners();
  }

  void pause() {
    if (_start == null && !_busy) return;
    _start = null;
    _cell = null;
    _routeFailure = _routeOk = false;
    _revision++;
    unawaited(_stop());
  }

  Future<void> _stop() async {
    try {
      await _sample(false);
    } catch (_) {}
  }

  @override
  void dispose() {
    _closed = true;
    pause();
    super.dispose();
  }

  /// Bound each routing attempt to the cell it started in. An old request
  /// cannot teach a different cell or a new opt-in after deletion.
  void Function(bool)? beginRoute() {
    final cell = _cell, rev = _revision;
    if (cell == null || !_enabled || _closed) return null;
    return (ok) {
      if (_closed || _revision != rev || _cell != cell) return;
      if (ok) {
        _routeOk = true;
      } else {
        _routeFailure = true;
      }
    };
  }

  Trials? at(LatLng p, DateTime time) {
    final item = _cells[sector(p)], day = _day(time);
    return item != null && item.day >= day - 90 && item.day <= day
        ? item
        : null;
  }

  Future<void> observe(LatLng p, DateTime time) async {
    if (!_enabled || _closed || _busy) return;
    final start = _start, cell = _cell, next = sector(p);
    final interval = start == null ? null : time.difference(start);
    if (interval != null && !interval.isNegative && interval.inSeconds < 10) {
      if (next != cell) _cell = null;
      return;
    }
    _busy = true;
    final rev = _revision;
    try {
      final values = await _sample(true);
      if (_closed || !_enabled || _revision != rev) return;
      if (values?['eligible'] == true &&
          values?['manual'] != true &&
          values?['airplane'] != true &&
          next == cell &&
          interval != null &&
          interval.inSeconds >= 10 &&
          interval.inSeconds <= 15) {
        final fail = values?['failure'] == true || _routeFailure;
        if (fail || _routeOk || values?['ok'] == true) {
          final day = _day(time);
          _cells.removeWhere((_, v) => v.day < day - 90 || v.day > day);
          final old = _cells.remove(next);
          if (_cells.length >= 800) _cells.remove(_cells.keys.first);
          final scale = (old?.count ?? 0) >= 1000 ? 2 : 1;
          _cells[next] = (
            failures: (old?.failures ?? 0) ~/ scale + (fail ? 1 : 0),
            count: (old?.count ?? 0) ~/ scale + 1,
            day: day,
          );
          _save();
        }
      }
      _start = time;
      _cell = next;
      _routeFailure = _routeOk = false;
    } catch (_) {
      _start = time;
      _cell = null;
    } finally {
      _busy = false;
    }
  }
}

Map<String, double> bounds(GapBox box) => {
  'west': box.west,
  'east': box.east,
  'north': box.north,
  'south': box.south,
};
bool containsBox(Map m, GapBox b) =>
    m['west'] is num &&
    m['east'] is num &&
    m['south'] is num &&
    m['north'] is num &&
    m['west'] <= b.west &&
    m['east'] >= b.east &&
    m['south'] <= b.south &&
    m['north'] >= b.north;

List<Corridor> corridors(DriveRoute route, NetworkDiary diary, DateTime at) {
  final items = <Corridor>[];
  final end = route.totalMeters;
  // Bound work on transcontinental routes, retaining the final approach.
  final starts = <double>{
    for (double m = 0; m < math.min(300000, end); m += 4000) m,
    ((end - .01) / 4000).floor() * 4000.0,
  };
  for (final a in starts) {
    final b = math.min(end, a + 4000);
    final points = [
      for (double m = a; m < b; m += 250) route.positionAt(m),
      route.positionAt(b),
    ];
    Trials? worst;
    for (final p in points) {
      final v = diary.at(p, at);
      if (v == null || v.count < 3 || v.failures < 2) continue;
      if (worst == null ||
          disruptionRisk(v.failures, v.count) >
              disruptionRisk(worst.failures, worst.count)) {
        worst = v;
      }
    }
    final start = a == 0, goal = b == end;
    if (worst == null && !start && !goal) continue;
    final xs = points.map((p) => p.longitude),
        ys = points.map((p) => p.latitude);
    final dx = .005 / math.max(.1, math.cos(points.first.latitudeInRad));
    final box = (
      south: ys.reduce(math.min) - .005,
      north: ys.reduce(math.max) + .005,
      west: xs.reduce(math.min) - dx,
      east: xs.reduce(math.max) + dx,
    );
    if (box.east > 180 ||
        box.west < -180 ||
        box.north > 85 ||
        box.south < -85 ||
        box.east - box.west > 2) {
      continue;
    }
    final count = worst?.count ?? 0, f = worst?.failures ?? 0;
    final cost = goal
        ? 3.0
        : start
        ? 2.0
        : 1.75;
    items.add((
      km: a ~/ 1000,
      box: box,
      count: count,
      failures: f,
      utility: cost * disruptionRisk(f, count),
    ));
  }
  items.sort((a, b) => b.utility.compareTo(a.utility));
  return items.take(8).toList();
}

/// Exact bounded 0/1 selection. Eight possible areas, 256 subsets at most.
/// Include the shared routing graph conservatively in every estimate.
List<PackageChoice> choosePackages(List<PackageChoice> items, int budget) {
  var best = 0.0, least = 0;
  var selection = <PackageChoice>[];
  if (items.length > 8 || budget <= 0) return selection;
  for (var mask = 1; mask < (1 << items.length); mask++) {
    var bytes = 0, utility = 0.0;
    final chosen = <PackageChoice>[];
    for (final (i, p) in items.indexed) {
      if (mask & (1 << i) == 0 || p.bytes <= 0) continue;
      bytes += p.bytes;
      utility += p.area.utility;
      chosen.add(p);
    }
    if (bytes <= budget &&
        (utility > best || utility == best && bytes < least)) {
      best = utility;
      least = bytes;
      selection = chosen;
    }
  }
  return selection;
}
