import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:latlong2/latlong.dart' show LatLng, DistanceHaversine;
import 'package:shared_preferences/shared_preferences.dart';

import 'auto_panel.dart';
import 'forecast.dart';
import 'initial_learning.dart';
import 'lanes.dart';
import 'queue_delay.dart';
import 'stop_causes.dart';
import 'motion_samples.dart';
import 'route.dart';
import 'route_reliability.dart';
import 'signals.dart';
import 'timing_learning.dart';
import 'traffic_match.dart';

part 'report_signals.dart';
part 'report_learning.dart';
part 'learning_backup.dart';
part 'report_metrics.dart';
part 'trip_journal.dart';

enum TrafficLoad {
  light('Wenig'),
  normal('Normal'),
  heavy('Dicht');

  const TrafficLoad(this.label);
  final String label;
}

enum TrafficSource { manual, city, routes, pace, legacy }

typedef Comparison = ({
  int count,
  int median,
  int low,
  int high,
  bool withoutHints,
  bool matchedTraffic,
  bool matchedTime,
});
typedef _Journey = ({
  int id,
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
    this._live,
    this.route,
    this.baseline,
    this.google,
    this.overrideTraffic,
    this.compare,
    this.manual,
    this.free,
  ) : routeKey = route == null ? null : _routeId(route),
      plannedMeters = route?.totalMeters;

  final DateTime started;
  final bool free;
  bool _live;
  bool get live => _live;
  bool compare;
  final DriveRoute? route;
  final double? baseline;
  double? google;
  bool manual;
  String? routeKey;
  String? title;
  double? plannedMeters;
  int? id;
  bool legacy = false, recovered = false;
  int? _slotAtStart, _dayAtStart;
  TrafficLoad? overrideTraffic, _automatic;
  TrafficSource? _source;
  DateTime? _trafficExpiry;
  String? _pendingRecord;
  TrafficLoad? get traffic => overrideTraffic ?? _automatic;
  TrafficSource? get trafficSource =>
      overrideTraffic == null ? _source : TrafficSource.manual;
  TrafficLoad? get automaticTraffic => _automatic;
  int get _matchingTraffic =>
      trafficSource == TrafficSource.pace ? -1 : traffic?.index ?? -1;
  TripMotion motion = TripMotion();
  TripMotion? _atStop, _atRest;
  ForecastStats? _stats;
  ForecastStats get stats => _stats ?? ForecastStats._of(this);
  DateTime? _checkpoint;
  DateTime? departure, ended;
  bool arrived = false,
      detour = false,
      interrupted = false,
      changedMode = false;
  bool extraStop = false;
  bool _beforeRest = false;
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
  bool get sample => comparable && !changedMode && routeKey != null;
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
    StopEvidence evidence,
  ) {
    if (_lastFix != null) {
      final gap = now.difference(_lastFix!);
      if (departure != null &&
          (gap.isNegative || gap > const Duration(seconds: 30))) {
        interrupted = true;
      }
      if (gap.isNegative || gap > const Duration(seconds: 3)) {
        _near = _standing = null;
        _atStop = _atRest = null;
      }
    }
    final duplicate = _lastFix != null && !now.isAfter(_lastFix!);
    if (_lastFix != null && now.isBefore(_lastFix!)) return false;
    _lastFix = now;
    if (departure == null) {
      if (_trafficExpiry != null && !now.isBefore(_trafficExpiry!)) {
        _automatic = null;
        _source = null;
        _trafficExpiry = null;
      }
      if (kmh < 4) return false;
      departure = now;
      _live = liveNow;
      motion._observe(now, kmh, accuracy, evidence);
    } else if (!duplicate) {
      motion._observe(now, kmh, accuracy, evidence);
    }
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
    if (!near) {
      _near = null;
      _atStop = null;
    }
    if (near) {
      _atStop ??= TripMotion._read(motion._encode());
      _near ??= now;
      if (now.difference(_near!).inSeconds >= 6) {
        motion = _atStop!;
        return true;
      }
    }
    if (departure == null || kmh >= 2 || near || approach != null) {
      _standing = null;
      _atRest = null;
    } else {
      _standing ??= now;
      if (free && _atRest == null) {
        _atRest = TripMotion._read(motion._encode());
        _beforeRest = extraStop;
      }
      if (now.difference(_standing!).inMinutes >= 4) extraStop = true;
    }
    return false;
  }
}

/// The latest report retains live-only details. Older reports are loaded on
/// demand from the local journal, independent of signal learning.
class TripReports extends ChangeNotifier {
  TripReports({
    this.followUp,
    Future<String?> Function(String)? read,
    Future<bool> Function(String, String)? write,
    DateTime Function()? clock,
    MethodChannel? learningDatabase,
    MethodChannel? tripDatabase,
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
    _journal = _TripJournal(
      this,
      tripDatabase ??
          (read == null && write == null && Platform.isAndroid
              ? const MethodChannel('priocar/trips')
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
  static Future<String?> _fromPrefs(String key) async =>
      (await SharedPreferences.getInstance()).getString(key);
  static Future<bool> _toPrefs(String key, String value) async =>
      (await SharedPreferences.getInstance()).setString(key, value);

  late final _TripJournal _journal;
  final _journeys = <String, List<_Journey>>{};
  bool _disposed = false, _enabled = true, _failed = false;
  bool _toggled = false, _cleared = false;
  bool _loaded = false;
  int _revision = 0, _generation = 0;
  bool get comparisons => _enabled;
  bool motionEnabled = false;
  void setMotionEnabled(bool value) {
    motionEnabled = value;
    _notify();
  }

  bool get loaded => _loaded;
  bool get failed => _failed;
  int get revision => _revision;
  // A single edit can be reflected in an already paged list without
  // discarding the user's position in years of earlier trips.
  ({int revision, int id, bool removed, String? title})? _lastEdit;
  ({int revision, int id, bool removed, String? title})? get lastEdit =>
      _lastEdit;
  int get tripCount => _journal.count;
  int get comparisonCount =>
      _journeys.values.fold(0, (n, rows) => n + rows.length);
  TripReport? current, last;
  _SignalNotes? _notes;
  double? get manualSeconds => current?.manual == true ? current?.google : null;

  void _index(_Journey j) => (_journeys[j.route] ??= []).add(j);

  Future<void> _load() async {
    try {
      await _journal.open();
      if (!_toggled) {
        _enabled = _journal.enabled;
        if (!_enabled) {
          current?.compare = false;
          last?.compare = false;
        }
      }
    } catch (_) {
      if (!_toggled) _enabled = _journal.opened && _journal.enabled;
      _failed = true;
    } finally {
      if (_cleared) _journeys.clear();
      _loaded = true;
      _revision++;
      _notify();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _defer(Future<void> Function() task, {bool silent = false}) {
    _queue = _queue.then((_) async {
      try {
        await task();
      } catch (_) {
        _failed = true;
        _notify();
        return;
      }
      if (!silent) _notify();
    });
  }

  void setComparisons(bool value) {
    _toggled = true;
    _enabled = value;
    final trip = current;
    if (trip != null && (!value || trip.departure == null)) {
      trip.compare = value;
    }
    _defer(() => _journal.select(value));
    _notify();
  }

  void clearComparisons() {
    _cleared = true;
    _generation++;
    if (current?.departure != null) current!.compare = false;
    last = null;
    _journeys.clear();
    _defer(() async {
      await _journal.clear();
      _lastEdit = null;
      _journeys.clear();
      _revision++;
    });
    _notify();
  }

  void remove(TripReport trip) {
    _defer(() async {
      // The detail page can be opened while the first insert is in flight.
      final id = trip.id;
      if (id == null) {
        if (trip._pendingRecord case final pending?) {
          await _journal.discard(pending);
          trip._pendingRecord = null;
        }
        if (identical(last, trip)) last = null;
        return;
      }
      await _journal.remove(id);
      _journeys[trip.routeKey]?.removeWhere((j) => j.id == id);
      if (last?.id == id) last = null;
      if (last != null) last!.comparison = compareWithPast(last!);
      _lastEdit = (revision: ++_revision, id: id, removed: true, title: null);
    });
  }

  void rename(TripReport trip, String name) {
    final trimmed = name.trim();
    if (trimmed.characters.length > 60) return;
    _defer(() async {
      final id = trip.id;
      if (id == null) return;
      final title = trimmed.isEmpty ? null : trimmed;
      await _journal.rename(trip, title);
      trip.title = title;
      if (last?.id == id) last!.title = title;
      _lastEdit = (revision: ++_revision, id: id, removed: false, title: title);
    });
  }

  Future<List<TripReport>> history({int? before}) async {
    await settled;
    final trips = await _journal.page(before);
    return [
      for (final trip in trips)
        if (trip.id == last?.id) last! else trip,
    ];
  }

  void setTraffic(TrafficLoad? value) {
    final trip = current;
    if (trip == null ||
        trip.route == null ||
        trip.departure != null ||
        trip.detour) {
      return;
    }
    trip.overrideTraffic = value;
    _notify();
  }

  void setManual(double? seconds) {
    final trip = current;
    if (trip == null ||
        trip.route == null ||
        trip.detour ||
        trip.departure != null ||
        seconds != null && !_validDuration(seconds)) {
      return;
    }
    if (trip.manual || trip.google == null) {
      trip.google = seconds;
      trip.manual = seconds != null;
      _notify();
    }
  }

  /// Only use fresh observations matched by TrafficRouting to this exact
  /// driving line. Partial coverage cannot establish free flow elsewhere.
  void departureTraffic(RouteTraffic data) {
    final trip = current;
    if (trip == null ||
        trip.detour ||
        !identical(trip.route, data.route) ||
        data.start > 35 ||
        trip.departure != null &&
            data.at.difference(trip.departure!).inSeconds.abs() > 45) {
      return;
    }
    final ttl = data.at.add(const Duration(minutes: 2));
    final expires = data.expires != null && data.expires!.isBefore(ttl)
        ? data.expires!
        : ttl;
    if (!(trip.departure ?? trip._lastFix ?? trip.started).isBefore(expires)) {
      return;
    }
    final total = data.route.totalMeters;
    if (!total.isFinite || total <= 0) return;
    double covered = 0, slow = 0, jam = 0;
    for (final section in data.sections) {
      final length = (section.end - section.start).clamp(0, total).toDouble();
      covered += length;
      if (section.level > 0) slow += length;
      if (section.level >= 2) jam += length;
    }
    final reference = data.reference;
    final ratio = _validDuration(reference) && _validDuration(data.seconds)
        ? data.seconds / reference!
        : null;
    final load = switch (ratio) {
      _ when jam / total >= .05 || slow / total >= .25 => TrafficLoad.heavy,
      final r? when r >= 1.25 => TrafficLoad.heavy,
      _ when slow > 0 => TrafficLoad.normal,
      final r? when r >= 1.05 => TrafficLoad.normal,
      final r?
          when r < 1.05 && (data.google != null || covered / total >= .7) =>
        TrafficLoad.light,
      _ when covered / total >= .7 => TrafficLoad.light,
      _ => null,
    };
    if (load == null) return;
    trip._automatic = load;
    trip._trafficExpiry = expires;
    trip._source = data.google == null
        ? TrafficSource.city
        : TrafficSource.routes;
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
    final slot = _slot(when), day = _day(when);
    return (_journeys[_routeId(route)] ?? const <_Journey>[]).where(
      (j) => j.slot == slot && j.day <= day,
    );
  }

  RouteReliability reliability(DriveRoute route, DateTime now) {
    final rows = _enabled ? _journeys[_routeId(route)] : null;
    return RouteReliability([
      for (final j in rows ?? const <_Journey>[])
        if (j.baseline case final baseline?)
          (
            id: j.id,
            day: j.day,
            slot: j.slot,
            elapsed: j.elapsed,
            baseline: baseline,
          ),
    ], _day(now));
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

  Comparison? compareWithPast(TripReport trip) {
    if (!trip.sample || !_enabled || !trip.compare) return null;
    final options = [
      for (final j in _journeys[trip.routeKey] ?? const <_Journey>[])
        if ((trip.id == null || j.id < trip.id!) && j.day <= trip.day) j,
    ];
    if (options.isEmpty) return null;
    // Prefer like-for-like conditions. With a sparse history show a clearly
    // qualified reference, including trips with hints if no control exists.
    final sameSlot = options.where((j) => j.slot == trip.slot).toList();
    final period = sameSlot.isEmpty ? options : sameSlot;
    final key = trip._matchingTraffic;
    final similar = period.where((j) => key >= 0 && j.traffic == key).toList();
    final pool = similar.isEmpty ? period : similar;
    final off = pool.where((j) => !j.live).toList();
    final prior = (off.isEmpty ? pool : off).map((j) => j.elapsed).toList()
      ..sort();
    final n = prior.length;
    return (
      count: n,
      median: ((prior[(n - 1) ~/ 2] + prior[n ~/ 2]) / 2).round(),
      low: prior[n ~/ 4],
      high: prior[(3 * n) ~/ 4],
      withoutHints: off.isNotEmpty,
      matchedTime: sameSlot.isNotEmpty,
      matchedTraffic: similar.isNotEmpty,
    );
  }

  /// A checkpoint is replaced in place and never counted as a second trip.
  /// If the engine dies it will appear once as a partial measurement.
  void checkpoint({bool force = false}) {
    final trip = current;
    final time = trip?._lastFix;
    if (trip == null ||
        trip.departure == null ||
        time == null ||
        !trip.compare ||
        !_enabled ||
        time.isBefore(trip.departure!)) {
      return;
    }
    if (trip._checkpoint case final saved?) {
      if (!time.isAfter(saved) ||
          !force && time.difference(saved) < const Duration(seconds: 30)) {
        return;
      }
    }
    trip._checkpoint = time;
    final data = trip._row(checkpoint: time)['report']!;
    final generation = _generation;
    _defer(() async {
      if (generation == _generation &&
          trip.compare &&
          _journal.enabled &&
          identical(current, trip)) {
        await _journal.checkpoint(data);
        trip._pendingRecord = data;
      }
    }, silent: true);
  }

  void _saveTrip(TripReport trip) {
    if (!trip.compare || !_enabled) return;
    final generation = _generation;
    trip.comparison = compareWithPast(trip);
    _defer(() async {
      // The persisted choice may finish loading after the first GPS fix.
      if (generation != _generation || !_journal.enabled) return;
      final id = await _journal.append(trip);
      trip._pendingRecord = null;
      trip.id = id;
      if (generation != _generation) return;
      trip.comparison = compareWithPast(trip);
      if (trip.sample) _index(_sampleFrom(id, trip._summary)!);
      _revision++;
    });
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
      if (reroute && current!.departure != null) {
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
      _validDuration(googleSeconds) ? googleSeconds : null,
      null,
      _enabled,
      false,
      free,
    );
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
    bool congested = false,
    bool downstream = false,
    double? referenceKmh,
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
        kmh < 0 ||
        kmh > 350) {
      interrupt();
      return;
    }
    if (current == null && kmh >= 4 && progress == null) {
      start(now, live: live, free: true);
    }
    final trip = current;
    if (trip == null) return;
    final moving = trip.departure != null;
    final load = trip.automaticTraffic;
    // Signal refreshes can reuse a GPS fix for up to 2.2 seconds. They
    // still confirm transitions below, but cannot extend a stationary fix.
    final measured = fix ?? now;
    // A phase observed after this fix cannot be attributed to it.
    final onRoad = progress?.offRoute != true;
    final matched =
        live &&
        onRoad &&
        approach != null &&
        !approach.usesIndicator &&
        accuracy <= 12 &&
        approach.meters <= 90;
    final phase =
        matched &&
            history != null &&
            history.fresh(now) &&
            !history.last.when.isAfter(measured)
        ? history.last.phase
        : null;
    final arrived = trip._fix(
      measured.isBefore(trip.started) ? trip.started : measured,
      kmh,
      accuracy,
      live,
      progress,
      here,
      approach,
      (
        stream: matched ? approach.lane.stream : null,
        meters: matched ? approach.meters : null,
        phase: phase,
        stopGo: onRoad && stopGo,
        congested: onRoad && congested,
        downstream: matched && downstream,
        referenceKmh: onRoad ? referenceKmh : null,
      ),
    );
    if (!moving && (trip.departure != null || load != trip.automaticTraffic)) {
      _notify();
    }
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
    if (arrived) {
      finish(trip._near!, arrived: true);
    } else if (trip.free &&
        trip._standing != null &&
        trip._atRest != null &&
        measured.difference(trip._standing!) >= const Duration(minutes: 15)) {
      // An always-on head unit can keep delivering good fixes in a car
      // park. End a free drive at the start of the sustained stop, so the
      // next departure gets its own report. Never split a guided route.
      trip.motion = trip._atRest!;
      trip.extraStop = trip._beforeRest;
      finish(trip._standing!);
    } else {
      checkpoint();
    }
  }

  /// Don't carry a free drive across an overnight break without GPS.
  void expireIdle({DateTime? at}) {
    final trip = current;
    if (trip == null || !trip.free) return;
    final previous = trip._lastFix ?? trip.started;
    if ((at ?? _clock()).difference(previous) >= const Duration(minutes: 15)) {
      finish(previous);
    }
  }

  void interrupt() {
    current?.motion.breakSeries();
    _notes?.interrupt();
    current?._near = null;
    current?._atStop = null;
    current?._atRest = null;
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
      final reference = trip.baseline;
      if (trip.traffic == null &&
          reference != null &&
          trip.comparable &&
          trip.routeKey != null &&
          trip.motion.observedMs >= trip.elapsed * 800) {
        final ratio = trip.elapsed / reference;
        trip._automatic = ratio >= 1.25
            ? TrafficLoad.heavy
            : ratio < 1.05
            ? TrafficLoad.light
            : TrafficLoad.normal;
        trip._source = TrafficSource.pace;
      }
      _saveTrip(trip);
    }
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
    checkpoint(force: true);
    _disposed = true;
    interrupt();
    learning.dispose();
    super.dispose();
  }
}
