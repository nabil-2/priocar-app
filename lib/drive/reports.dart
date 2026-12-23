import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart' show LatLng, DistanceHaversine;
import 'package:shared_preferences/shared_preferences.dart';

import 'auto_panel.dart';
import 'forecast.dart';
import 'initial_learning.dart';
import 'lanes.dart';
import 'queue_delay.dart';
import 'route.dart';
import 'signals.dart';
import 'timing_learning.dart';

part 'report_signals.dart';
part 'report_learning.dart';
part 'learning_backup.dart';

enum TrafficLoad {
  light('Wenig'),
  normal('Normal'),
  heavy('Dicht');

  const TrafficLoad(this.label);
  final String label;
}

typedef Comparison = ({int count, int median, int low, int high});
typedef _Journey = ({
  String route,
  int day,
  int slot,
  bool live,
  int traffic,
  int elapsed,
  double? baseline,
});

int _slot(DateTime when) {
  final local = when.toLocal();
  return (local.weekday >= 6 ? 12 : 0) + local.hour ~/ 2;
}

int _day(DateTime when) {
  final local = when.toLocal();
  return DateTime.utc(
        local.year,
        local.month,
        local.day,
      ).millisecondsSinceEpoch ~/
      Duration.millisecondsPerDay;
}

// The database keeps a coarse route identifier, never the geometry. Include
// intermediate bends so different routes to one destination stay separate.
final _routeIds = Expando<String>();
String _routeId(DriveRoute route) => _routeIds[route] ??= (() {
  int hash = 0xcbf29ce484222325;
  (int, int)? previous;
  for (final p in route.points) {
    final cell = ((p.latitude * 1000).round(), (p.longitude * 1000).round());
    if (cell == previous) continue;
    previous = cell;
    hash = (hash ^ cell.$1) * 0x100000001b3;
    hash = (hash ^ cell.$2) * 0x100000001b3;
  }
  return hash.toUnsigned(63).toRadixString(16);
})();

bool _validDuration(double? seconds) =>
    seconds != null && seconds.isFinite && seconds > 0 && seconds <= 86400;

class TripReport {
  TripReport._(
    this.started,
    this.live,
    this.route,
    this.baseline,
    this.google,
    this.traffic,
    this.compare,
    this.manual,
    this.free,
  );

  final DateTime started;
  final bool live, free;
  bool compare;
  final DriveRoute? route;
  final double? baseline;
  double? google;
  bool manual;
  TrafficLoad? traffic;
  DateTime? departure, ended;
  bool arrived = false,
      detour = false,
      interrupted = false,
      changedMode = false;
  bool extraStop = false;
  Comparison? comparison;
  DateTime? _lastFix, _standing, _near;
  final checks = <SignalCheck>[];
  int greenHits = 0, outsideGreen = 0, unknownArrival = 0;
  bool get complete => ended != null;
  bool get comparable =>
      arrived &&
      !detour &&
      !extraStop &&
      !interrupted &&
      departure != null &&
      elapsed > 0 &&
      elapsed <= 86400;
  int get elapsed => departure == null || ended == null
      ? 0
      : math.max(0, ended!.difference(departure!).inSeconds);

  /// Use continuous good fixes near the route end, not a single "arrive"
  /// maneuver (which may be shown many kilometres before the destination).
  bool _fix(
    DateTime now,
    double kmh,
    double accuracy,
    bool liveNow,
    RouteProgress? progress,
    LatLng? here,
    Approach? approach,
  ) {
    if (_lastFix != null) {
      final gap = now.difference(_lastFix!);
      if (gap.isNegative || gap > const Duration(seconds: 30)) {
        interrupted = true;
      }
      if (gap.isNegative || gap > const Duration(seconds: 3)) {
        _near = _standing = null;
      }
    }
    _lastFix = now;
    if (kmh >= 4) departure ??= now;
    if (live != liveNow) changedMode = true;
    if (progress?.offRoute == true) detour = true;
    final near =
        departure != null &&
        route != null &&
        (approach == null || approach.meters > 30) &&
        progress != null &&
        !progress.offRoute &&
        progress.meters >= 0 &&
        progress.meters <= 15 &&
        here != null &&
        here.latitude.abs() <= 90 &&
        here.longitude.abs() <= 180 &&
        accuracy <= 12 &&
        const DistanceHaversine(roundResult: false)(here, route!.points.last) <=
            20 &&
        kmh < 2;
    if (!near) _near = null;
    if (near) {
      _near ??= now;
      if (now.difference(_near!).inSeconds >= 6) return true;
    }
    if (departure == null || kmh >= 2 || near || approach != null) {
      _standing = null;
    } else {
      _standing ??= now;
      if (now.difference(_standing!).inMinutes >= 4) extraStop = true;
    }
    return false;
  }
}

/// One in-memory trip and one finished report. Only opted-in aggregate
/// comparisons are retained across launches. Never persist a Google duration.
class TripReports extends ChangeNotifier {
  TripReports({
    this.followUp,
    Future<String?> Function(String)? read,
    Future<bool> Function(String, String)? write,
    DateTime Function()? clock,
    MethodChannel? learningDatabase,
  }) : _read = read ?? _fromPrefs,
       _write = write ?? _toPrefs,
       _clock = clock ?? DateTime.now {
    learning = SignalLearning._(
      this,
      learningDatabase ??
          (read == null && write == null && Platform.isAndroid
              ? const MethodChannel('priocar/learning')
              : null),
    );
    ready = Future.wait([_load(), learning._load()]).then((_) {});
    _queue = ready;
  }

  TripReports.memory({
    Future<History> Function(int)? followUp,
    DateTime Function()? clock,
  }) : this(
         followUp: followUp,
         clock: clock,
         read: (_) async => null,
         write: (_, _) async => true,
       );

  final Future<History> Function(int)? followUp;
  late final SignalLearning learning;
  final DateTime Function() _clock;
  final Future<String?> Function(String) _read;
  final Future<bool> Function(String, String) _write;
  late final Future<void> ready;
  late Future<void> _queue;
  Future<void> get settled => _queue;
  static const _key = 'tripComparisons.v1';
  static Future<String?> _fromPrefs(String key) async =>
      (await SharedPreferences.getInstance()).getString(key);
  static Future<bool> _toPrefs(String key, String value) async =>
      (await SharedPreferences.getInstance()).setString(key, value);

  final _journeys = <_Journey>[];
  bool _disposed = false, _enabled = false, _failed = false;
  bool _toggled = false, _cleared = false;
  bool get comparisons => _enabled;
  bool get failed => _failed;
  int get comparisonCount => _journeys.length;
  TripReport? current, last;
  _SignalNotes? _notes;
  TrafficLoad? _traffic;
  double? _manual;
  TrafficLoad? get traffic => current != null ? current!.traffic : _traffic;
  double? get manualSeconds => current == null
      ? _manual
      : current!.manual
      ? current!.google
      : null;

  Future<void> _load() async {
    try {
      final text = await _read(_key);
      if (text == null) return;
      final data = jsonDecode(text);
      if (data case {'enabled': bool enabled, 'rows': List rows}) {
        final today = _day(_clock());
        for (final row in rows.reversed.take(240).toList().reversed) {
          if (_cleared) break;
          if (row case [
            String route,
            int day,
            int slot,
            bool live,
            int traffic,
            int elapsed,
            final baseline,
          ]) {
            if (route.length > 16 ||
                day > today ||
                day < today - 180 ||
                slot < 0 ||
                slot > 23 ||
                traffic < 0 ||
                traffic >= TrafficLoad.values.length ||
                elapsed <= 0 ||
                elapsed > 86400) {
              continue;
            }
            _journeys.add((
              route: route,
              day: day,
              slot: slot,
              live: live,
              traffic: traffic,
              elapsed: elapsed,
              baseline: baseline is num && _validDuration(baseline.toDouble())
                  ? baseline.toDouble()
                  : null,
            ));
          }
        }
        if (!_toggled) _enabled = enabled;
        if (_journeys.length != rows.length) _save();
      } else {
        _failed = true;
      }
    } catch (_) {
      _failed = true;
    } finally {
      _notify();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _save() {
    _queue = _queue.then((_) async {
      try {
        _failed = !await _write(
          _key,
          jsonEncode({
            'enabled': _enabled,
            'rows': [
              for (final j in _journeys)
                [
                  j.route,
                  j.day,
                  j.slot,
                  j.live,
                  j.traffic,
                  j.elapsed,
                  j.baseline,
                ],
            ],
          }),
        );
      } catch (_) {
        _failed = true;
      }
      _notify();
    });
  }

  void setComparisons(bool value) {
    _toggled = true;
    _enabled = value;
    final trip = current;
    if (trip != null && trip.departure == null) {
      trip.compare = value;
    } else if (!value) {
      trip?.changedMode = true;
    }
    _save();
    _notify();
  }

  void clearComparisons() {
    _cleared = true;
    _journeys.clear();
    current?.changedMode = true;
    last?.comparison = null;
    _save();
    _notify();
  }

  void setTraffic(TrafficLoad? value) {
    if (current?.departure != null) return;
    if (current == null) {
      _traffic = value;
    } else {
      current!.traffic = value;
    }
    _notify();
  }

  void setManual(double? seconds) {
    expireIdle();
    if (current?.departure != null ||
        seconds != null && !_validDuration(seconds)) {
      return;
    }
    final trip = current;
    if (trip == null) {
      _manual = seconds;
    } else if (trip.manual || trip.google == null) {
      trip.google = seconds;
      trip.manual = seconds != null;
    }
    _notify();
  }

  void googleBaseline(double seconds) {
    final trip = current;
    if (trip == null ||
        trip.google != null ||
        !_validDuration(seconds) ||
        trip.detour ||
        trip.interrupted) {
      return;
    }
    trip.google = seconds;
    _notify();
  }

  Iterable<_Journey> _matches(DriveRoute route, DateTime when) {
    final key = _routeId(route);
    final slot = _slot(when), day = _day(when);
    return _journeys.where(
      (j) =>
          j.route == key &&
          j.slot == slot &&
          j.day <= day &&
          j.day >= day - 180,
    );
  }

  ({double low, double high})? etaRange(DriveRoute route, DateTime when) {
    if (!_enabled) return null;
    final ratios = [
      for (final j in _matches(route, when))
        if (j.baseline != null) j.elapsed / j.baseline!,
    ].where((r) => r >= .25 && r <= 4).toList()..sort();
    if (ratios.length < 5) return null;
    return (
      low: ratios[(.1 * (ratios.length - 1)).floor()],
      high: ratios[(.9 * (ratios.length - 1)).ceil()],
    );
  }

  void _compare(TripReport trip) {
    if (!trip.comparable ||
        !_enabled ||
        !trip.compare ||
        trip.changedMode ||
        trip.route == null ||
        trip.traffic == null) {
      return;
    }
    final time = trip.departure!;
    final traffic = trip.traffic!.index;
    final prior =
        _matches(trip.route!, time)
            .where((j) => !j.live && j.traffic == traffic)
            .map((j) => j.elapsed)
            .toList()
          ..sort();
    final n = prior.length;
    if (trip.live && n >= 3) {
      trip.comparison = (
        count: n,
        median: ((prior[(n - 1) ~/ 2] + prior[n ~/ 2]) / 2).round(),
        low: prior[n ~/ 4],
        high: prior[(3 * n) ~/ 4],
      );
    }
    final day = _day(time);
    _journeys.removeWhere((j) => j.day < day - 180);
    _journeys.add((
      route: _routeId(trip.route!),
      day: day,
      slot: _slot(time),
      live: trip.live,
      traffic: traffic,
      elapsed: trip.elapsed,
      baseline: trip.baseline,
    ));
    if (_journeys.length > 240) _journeys.removeAt(0);
    _save();
  }

  void start(
    DateTime now, {
    DriveRoute? route,
    bool live = true,
    bool demo = false,
    double? googleSeconds,
    double? baselineSeconds,
    bool reroute = false,
    bool free = false,
  }) {
    if (_disposed || demo) return;
    expireIdle(at: now);
    if (current != null) {
      if (reroute) {
        interrupt();
        current!.detour = true;
        _notify();
        return;
      }
      finish(now);
    }
    final duration = baselineSeconds ?? route?.seconds;
    current = TripReport._(
      now,
      live,
      route,
      _validDuration(duration) ? duration : null,
      _manual ?? (_validDuration(googleSeconds) ? googleSeconds : null),
      _traffic,
      _enabled,
      _manual != null,
      free,
    );
    _manual = null;
    _traffic = null;
    _notes = _SignalNotes(this, current!);
    _notify();
  }

  void observe(
    DateTime now, {
    DateTime? fix,
    Approach? approach,
    History? history,
    double kmh = 0,
    double accuracy = 0,
    bool live = true,
    bool demo = false,
    bool fresh = true,
    RouteProgress? progress,
    LatLng? here,
    bool phone = true,
    bool auto = false,
    bool stopGo = false,
    int cap = 30,
    DateTime? arrival,
    DateTime? phoneChange,
  }) {
    if (_disposed) return;
    expireIdle(at: now);
    if (demo ||
        !fresh ||
        !accuracy.isFinite ||
        accuracy <= 0 ||
        accuracy > 18 ||
        !kmh.isFinite ||
        kmh < 0) {
      interrupt();
      return;
    }
    if (current == null && kmh >= 4 && progress == null) {
      start(now, live: live, free: true);
    }
    final trip = current;
    if (trip == null) return;
    final moving = trip.departure != null;
    // Signal refreshes can reuse a GPS fix for up to 2.2 seconds. They
    // still confirm transitions below, but cannot extend a stationary fix.
    final measured = fix ?? now;
    final arrived = trip._fix(
      measured.isBefore(trip.started) ? trip.started : measured,
      kmh,
      accuracy,
      live,
      progress,
      here,
      approach,
    );
    if (!moving && trip.departure != null) _notify();
    if (!live ||
        progress?.offRoute == true ||
        approach?.usesIndicator == true) {
      _notes?.interrupt();
    } else if (trip.departure != null) {
      _notes?.observe(
        now,
        measured,
        approach,
        history,
        kmh,
        accuracy,
        cap,
        phone,
        auto,
        stopGo ? null : arrival,
        phoneChange,
      );
    }
    if (arrived) finish(trip._near!, arrived: true);
  }

  /// Don't carry a free drive across an overnight break or block entering
  /// the manual departure time for tomorrow's journey.
  void expireIdle({DateTime? at}) {
    final trip = current;
    if (trip == null || !trip.free) return;
    final previous = trip._lastFix ?? trip.started;
    if ((at ?? _clock()).difference(previous) >= const Duration(minutes: 15)) {
      finish(previous);
    }
  }

  void interrupt() {
    _notes?.interrupt();
    current?._near = null;
    current?._standing = null;
  }

  void finish(DateTime now, {bool arrived = false}) {
    final trip = current;
    if (trip == null) return;
    current = null;
    _notes?.interrupt();
    _notes = null;
    final lastFix = trip._lastFix;
    if (lastFix != null &&
        now.difference(lastFix) > const Duration(seconds: 30)) {
      trip.interrupted = true;
    }
    trip.ended = now;
    trip.arrived = arrived;
    if (trip.departure != null) {
      last = trip;
      _compare(trip);
    }
    _notify();
  }

  void clearReport() {
    last = null;
    _notify();
  }

  Duration? correction(Lane lane, History? h, DateTime now) {
    final p = learning._probe(lane, h, now);
    final ms = p?.adjustment;
    return ms == null ? null : Duration(milliseconds: ms);
  }

  bool unstable(Lane lane, History? h, DateTime now) =>
      learning._probe(lane, h, now)?.unstable ?? false;
  double? stopProbability(Lane lane, DateTime when) =>
      learning._stops(lane, when)?.probability;
  double? usualWait(Lane lane, DateTime when) =>
      learning._stops(lane, when)?.wait;

  QueueDelay? queueEstimate(
    Approach approach,
    DateTime when, {
    required double kmh,
    required bool stopped,
  }) {
    if (!learning.enabled || approach.usesIndicator) return null;
    final lane = approach.lane;
    final key = (move: _movement(lane, when), kind: _Kind.distance, lead: 0);
    final samples = learning._rows[key] ?? const <_Sample>[];
    if (!stopped && samples.isEmpty) return null;
    final today = _day(when);
    return queueDelay(
      stops: [
        for (final s in samples)
          if (s.day <= today) (day: s.day, meters: s.value, restart: s.trial),
      ],
      prior: queuePrior(lane, when),
      meters: approach.meters,
      kmh: kmh,
      stopped: stopped,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    interrupt();
    learning.dispose();
    super.dispose();
  }
}
