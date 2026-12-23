part of 'reports.dart';

// Local time buckets keep morning, evening and weekend observations apart.
// Ingress and egress distinguish through traffic from a protected turn.
typedef _Movement = ({
  String junction,
  String group,
  String from,
  String to,
  int slot,
});
_Movement _movement(Lane lane, DateTime time) => (
  junction: lane.junction,
  group: lane.group,
  from: lane.ingress,
  to: lane.egress,
  slot: _slot(time),
);

// Append only. The index is persisted in SQLite and JSON. For distance,
// value is metres back from the stop line, trial is the optional time from
// green to rolling at that stop. These cannot be inferred from older rows.
enum _Kind { green, amber, stop, distance }

typedef _Bucket = ({_Movement move, _Kind kind, int lead});
typedef _Sample = TimingDay;
typedef _Probe = ({
  _Bucket key,
  int day,
  int? cycle,
  DateTime made,
  DateTime? raw,
  double? trial,
  bool unstable,
  int? adjustment,
  int revision,
});

int? _cycle(History h) {
  final starts = h.events.reversed
      .where((e) => e.phase == Phase.green)
      .take(4)
      .toList();
  if (starts.length < 3) return null;
  final lengths = [
    for (int i = 1; i < starts.length; i++)
      starts[i - 1].when.difference(starts[i].when).inSeconds,
  ];
  if (lengths.reduce(math.max) - lengths.reduce(math.min) > 4) return null;
  return lengths.first;
}

class JunctionLearning {
  JunctionLearning(this.id);
  final String id;
  final _days = <(_Movement, int)>{};
  int get visits => _days.length;
  int tested = 0,
      measured = 0,
      unavailable = 0,
      passed = 0,
      stops = 0,
      restarts = 0,
      distanceStops = 0;
  double _original = 0, _candidate = 0, _restart = 0, _distance = 0;
  double? get before => tested == 0 ? null : _original / tested;
  double? get after => tested == 0 ? null : _candidate / tested;
  double? get restart => restarts == 0 ? null : _restart / restarts;
  double? get stopMeters =>
      distanceStops == 0 ? null : _distance / distanceStops;
  void _add(_Bucket key, _Sample s) {
    _days.add((key.move, s.day));
    if (key.kind == _Kind.distance) {
      distanceStops++;
      _distance += s.value;
    } else if (key.kind == _Kind.stop) {
      passed++;
      if (s.value > 0) stops++;
      if (s.trial != null) {
        restarts++;
        _restart += s.trial!;
      }
    } else if (key.lead < 0) {
      unavailable++;
    } else {
      measured++;
      if (s.trial != null) {
        tested++;
        _original += s.value.abs();
        _candidate += (s.value - s.trial!).abs();
      }
    }
  }
}

class SignalLearning extends ChangeNotifier {
  SignalLearning._(this._owner, this._database);
  final TripReports _owner;
  final MethodChannel? _database;
  static const _key = 'junctionLearning.v1';

  // Keep the entire history in SQLite. Live calculations only need a short
  // window from the current signal plan, and the UI needs lifetime totals.
  final _rows = <_Bucket, List<_Sample>>{};
  final _totals = <String, JunctionLearning>{};
  // Legacy preferences codec is also used with an injected in-memory store.
  final _legacyRows = <List<Object?>>[];
  final _pending = Queue<(String, Object?)>();
  bool _on = false, _failed = false, _loaded = false;
  bool get enabled => _on;
  bool get failed => _failed;
  bool get loaded => _loaded;
  int _revision = 0;
  _StopVisit? _visit;
  int _today() => _day(_owner._clock());

  List<JunctionLearning> get junctions =>
      _totals.values.toList()..sort((a, b) => b.visits.compareTo(a.visits));

  static (_Bucket, _Sample)? _parseRow(List row, int today) {
    if (row case [
      String junction,
      String group,
      String from,
      String to,
      int slot,
      int kind,
      int lead,
      int day,
      num value,
      final trial,
      final cycle,
    ]) {
      if (day < 0 ||
          day > today ||
          slot < 0 ||
          slot > 23 ||
          kind < 0 ||
          kind >= _Kind.values.length ||
          lead < -1 ||
          lead > 2 ||
          !value.isFinite ||
          value.abs() > 300 ||
          trial != null &&
              (trial is! num || !trial.isFinite || trial.abs() > 300) ||
          cycle != null && (cycle is! int || cycle <= 0 || cycle > 300) ||
          kind == _Kind.distance.index &&
              (lead != 0 ||
                  value < .5 ||
                  value > 250 ||
                  trial is num && (trial < 0 || trial > 60) ||
                  cycle != null) ||
          [
            junction,
            group,
            from,
            to,
          ].any((s) => s.length > 48 || s.contains('\x00'))) {
        return null;
      }
      final move = (
        junction: junction,
        group: group,
        from: from,
        to: to,
        slot: slot,
      );
      return (
        (move: move, kind: _Kind.values[kind], lead: lead),
        (
          day: day,
          value: value.toDouble(),
          trial: (trial as num?)?.toDouble(),
          cycle: cycle as int?,
        ),
      );
    }
    return null;
  }

  void _restore(List row, int today) {
    final sample = _parseRow(row, today);
    if (sample != null) _add(sample.$1, sample.$2);
  }

  bool _backupBusy = false;
  bool get backupBusy => _backupBusy;
  List<(_Bucket, _Sample)>? _duringMerge;

  Future<int?> exportBackup() => _backup(importing: false);
  Future<int?> importBackup() => _backup(importing: true);

  Future<void> _load() async {
    try {
      final text = await _owner._read(_key);
      final data = text == null
          ? {'enabled': true, 'rows': []}
          : jsonDecode(text);
      if (data case {'enabled': bool enabled, 'rows': List rows}) {
        final today = _today();
        final database = _database;
        if (database == null) {
          for (final row in rows.whereType<List>()) {
            _restore(row, today);
          }
          _on = enabled;
        } else {
          // The migration and its marker commit in one transaction. If the
          // process closes before removing v1, a retry cannot reimport it.
          final active = await database.invokeMethod<bool>('open', data);
          if (active == null) throw StateError('Missing learning settings');
          await for (final page in _readPages(database)) {
            for (final row in page) {
              _restore(row, today);
            }
          }
          if (text != null &&
              !await (await SharedPreferences.getInstance()).remove(_key)) {
            throw StateError('Could not remove migrated data');
          }
          _on = active;
        }
        _loaded = true;
      } else {
        _failed = true;
      }
    } catch (_) {
      // Never replace an unreadable history with a partially loaded one.
      _failed = true;
      _rows.clear();
      _legacyRows.clear();
      _totals.clear();
    } finally {
      _notify();
    }
  }

  void _notify() {
    if (!_owner._disposed) notifyListeners();
  }

  void _save(String operation, Object? args) {
    final database = _database;
    if (database != null) _pending.add((operation, args));
    _owner._queue = _owner._queue.then((_) async {
      try {
        if (database == null) {
          _failed = !await _owner._write(
            _key,
            jsonEncode({'enabled': _on, 'rows': _legacyRows}),
          );
        } else {
          // Retry failed writes in order so an older insert cannot undo a
          // later deletion. Inserts are idempotent on movement, kind and day.
          while (_pending.isNotEmpty) {
            final (method, argument) = _pending.first;
            await database.invokeMethod<void>(method, argument);
            _pending.removeFirst();
          }
          _failed = false;
        }
      } catch (_) {
        _failed = true;
      }
      _notify();
    });
  }

  void setEnabled(bool value) {
    if (!_loaded) return;
    _revision++;
    _visit = null;
    _on = value;
    _save('enabled', value);
    _notify();
  }

  void clear([String? junction]) {
    if (!_loaded) return;
    _revision++;
    _visit = null;
    _rows.removeWhere(
      (k, _) => junction == null || k.move.junction == junction,
    );
    _totals.removeWhere((id, _) => junction == null || id == junction);
    _legacyRows.removeWhere((row) => junction == null || row.first == junction);
    _save('clear', junction);
    _notify();
  }

  bool _differentPlan(List<_Sample> samples, int? cycle) {
    if (cycle == null) return false;
    final previous = samples.reversed.map((s) => s.cycle).nonNulls.firstOrNull;
    return previous != null && (previous - cycle).abs() > 6;
  }

  void _record(_Bucket key, _Sample sample) {
    if (!_on || !_loaded || _owner._disposed) return;
    if (_duringMerge case final buffer?) {
      buffer.add((key, sample));
      return;
    }
    final row = _add(key, sample);
    if (row == null) return;
    _save('append', [row]);
    _notify();
  }

  // Rebuild using the same rules as live recording. A detected plan
  // change retires calibration evidence, never the saved observation.
  List<Object?>? _add(_Bucket key, _Sample sample) {
    final rows = _rows[key] ??= [];
    if (rows.isNotEmpty && rows.last.day >= sample.day) return null;
    final move = key.move;
    final row = <Object?>[
      move.junction,
      move.group,
      move.from,
      move.to,
      move.slot,
      key.kind.index,
      key.lead,
      sample.day,
      sample.value,
      sample.trial,
      sample.cycle,
    ];
    if (_database == null) _legacyRows.add(row);
    (_totals[move.junction] ??= JunctionLearning(
      move.junction,
    ))._add(key, sample);
    if (_differentPlan(rows, sample.cycle)) rows.clear();
    rows.add(sample);
    if (rows.length > 18) rows.removeAt(0);
    // Two consecutive large residuals in the same direction suggest a
    // change even when cycle lengths themselves are too variable to compare.
    if ((key.kind == _Kind.green || key.kind == _Kind.amber) &&
        key.lead >= 0 &&
        rows.length >= 6) {
      final previous = timingMedian(rows.sublist(0, rows.length - 2));
      final a = rows[rows.length - 2].value - previous,
          b = sample.value - previous;
      if (a.abs() >= 6 && b.abs() >= 6 && a.sign == b.sign) {
        rows.removeRange(0, rows.length - 2);
      }
    }
    return row;
  }

  _Probe? _probe(Lane lane, History? h, DateTime now) {
    if (!_on ||
        h == null ||
        !h.fresh(now) ||
        h.last.phase != Phase.green && h.last.phase != Phase.red) {
      return null;
    }
    final base = forecast(h, now);
    final raw = base?.transition;
    final kind = h.last.phase == Phase.red ? _Kind.green : _Kind.amber;
    final key = (
      move: _movement(lane, now),
      kind: kind,
      lead: raw == null ? -1 : _lead(now, raw),
    );
    final day = _day(now), cycle = _cycle(h);
    final samples = (_rows[key] ?? const <_Sample>[])
        .where((s) => s.day < day)
        .toList();
    final validPlan = !_differentPlan(samples, cycle);
    final decision = personalTiming(
      validPlan && raw != null ? samples : const [],
      red: kind == _Kind.green,
    );
    // No blending across a plan change. Early personal candidates must
    // also agree with the live pattern before they can affect the display.
    final blocked = !validPlan || decision.unstable || raw == null;
    final initial = blocked ? null : initialTiming(lane, h, base);
    final adjustment = selectTiming(decision, samples, initial?.inMilliseconds);
    return (
      key: key,
      day: day,
      cycle: cycle,
      made: now,
      raw: raw,
      trial: decision.trial,
      unstable: decision.unstable,
      adjustment: adjustment,
      revision: _revision,
    );
  }

  void _confirm(_Probe p, DateTime actual) {
    if (!_on || p.revision != _revision || !actual.isAfter(p.made)) return;
    final error = p.raw == null
        ? 0.0
        : actual.difference(p.raw!).inMicroseconds / 1e6;
    if (error.abs() > 300) return;
    _record(p.key, (day: p.day, value: error, trial: p.trial, cycle: p.cycle));
  }

  _RedPass? _position(
    DateTime now,
    DateTime fix,
    Approach? a,
    History? h,
    double kmh,
    double accuracy,
  ) {
    if (!_on ||
        a == null ||
        a.usesIndicator ||
        now.difference(fix) > const Duration(milliseconds: 2200) ||
        fix.difference(now) > const Duration(seconds: 1) ||
        a.meters < .5 ||
        a.meters > 250 ||
        !a.meters.isFinite ||
        h == null ||
        !h.fresh(now) ||
        !const {
          Phase.green,
          Phase.red,
          Phase.amber,
          Phase.prepare,
        }.contains(h.last.phase)) {
      _visit = null;
      return null;
    }
    final key = _movement(a.lane, fix);
    final old = _visit;
    // Signal updates can reach the trip recorder several times per GPS
    // sample. They cannot extend a stop or confirm a second measurement.
    if (old != null && old.move == key && old.last == fix) return null;
    if (old == null ||
        old.move != key ||
        fix.difference(old.last) > const Duration(seconds: 3) ||
        fix.isBefore(old.last)) {
      _visit = a.meters >= 35 ? _StopVisit(key, fix) : null;
    }
    final visit = _visit;
    if (visit == null) return null;
    visit.observe(fix, h, kmh, a.meters, accuracy);
    if (h.last.when.isAfter(fix) ||
        a.meters > 12 ||
        kmh < 4 ||
        fix.difference(visit.start).inSeconds < 3 ||
        visit.wait > 300 ||
        visit.stopped != null) {
      return null;
    }
    final pass = (
      at: fix,
      move: key,
      wait: visit.wait,
      restart: visit.restart,
      first: visit.firstStop,
      revision: _revision,
    );
    if (h.last.phase != Phase.green) {
      return pass.first?.released == null ? null : pass;
    }
    _visit = null;
    _confirmPass(pass, h);
    return null;
  }

  void _confirmPass(_RedPass pass, History h, {bool deferred = false}) {
    if (!_on || _revision != pass.revision) return;
    final day = _day(pass.at);
    final stop = pass.first?.confirmed(h, pass.at);
    if (deferred && stop == null) return;
    _record(
      (move: pass.move, kind: _Kind.stop, lead: 0),
      (
        day: day,
        value: pass.wait,
        trial: pass.restart ?? stop?.restart,
        cycle: null,
      ),
    );
    if (stop != null) {
      _record(
        (move: pass.move, kind: _Kind.distance, lead: 0),
        (day: day, value: stop.meters, trial: stop.restart, cycle: null),
      );
    }
  }

  ({double probability, double wait})? _stops(Lane lane, DateTime when) {
    if (!_on) return null;
    final day = _day(when);
    final key = (move: _movement(lane, when), kind: _Kind.stop, lead: 0);
    final samples = (_rows[key] ?? const <_Sample>[])
        .where((s) => day >= s.day)
        .toList();
    if (samples.length < 4) return null;
    var stops = 0.0, wait = 0.0, total = 0.0;
    for (final s in samples) {
      final w = timingWeight(s, samples.last.day);
      total += w;
      if (s.value > 0) stops += w;
      wait += w * s.value;
    }
    return (probability: stops / total, wait: wait / total);
  }
}

typedef _RedPass = ({
  DateTime at,
  _Movement move,
  double wait,
  double? restart,
  _RedStop? first,
  int revision,
});

class _StopVisit {
  _StopVisit(this.move, this.start) : last = start;
  final _Movement move;
  final DateTime start;
  DateTime last;
  DateTime? stopped, red;
  double wait = 0;
  double? restart;
  _RedStop? firstStop;
  double? _movingRange;

  void observe(
    DateTime now,
    History h,
    double kmh,
    double meters,
    double accuracy,
  ) {
    last = now;
    if (kmh >= 4 && accuracy <= 12) _movingRange ??= meters;
    if (kmh < 2) stopped ??= now;
    if (stopped == null) return;
    if (h.last.phase == Phase.red && !h.last.when.isAfter(now)) {
      red = h.last.when;
      if (kmh < 2 &&
          accuracy <= 10 &&
          _movingRange != null &&
          _movingRange! - meters >= math.max(4, accuracy)) {
        firstStop ??= _RedStop(red!);
        firstStop!.sample(now, meters);
      }
    }
    if (kmh < 4) return;
    final duration = now.difference(stopped!);
    if (duration.inSeconds >= 2) {
      wait += duration.inMilliseconds / 1000;
      firstStop?.released ??= now;
      if (red != null &&
          h.last.phase == Phase.green &&
          h.last.when.isAfter(red!) &&
          !h.last.when.isAfter(now) &&
          !h.last.when.isBefore(stopped!)) {
        restart = now.difference(h.last.when).inMilliseconds / 1000;
      }
    } else if (firstStop?.released == null) {
      firstStop = null;
    }
    red = stopped = null;
  }
}

// Keep a short sample of the first standstill only. A second halt after
// rolling forward is already inside the queue. Raw fixes never leave memory.
class _RedStop {
  _RedStop(this.red);
  final DateTime red;
  DateTime? released;
  final _points = <(DateTime, double)>[];

  void sample(DateTime fix, double meters) {
    if (released != null || _points.length >= 30) return;
    if (_points.isNotEmpty &&
        fix.difference(_points.last.$1) < const Duration(milliseconds: 200)) {
      return;
    }
    _points.add((fix, meters));
  }

  ({double meters, double? restart})? confirmed(History h, DateTime pass) {
    final rolling = released;
    final events = h.events;
    if (rolling == null || events.length < 2) return null;
    // Validate against the eventual transition timestamps. A delayed
    // green report can otherwise turn a stop *after* green into red data.
    var index = events.lastIndexWhere((e) => !e.when.isAfter(pass));
    if (index < 1 || events[index].phase != Phase.green) return null;
    final green = events[index--].when;
    if (events[index].phase == Phase.prepare) {
      if (green.difference(events[index].when) > const Duration(seconds: 3)) {
        return null;
      }
      index--;
    }
    if (index < 0 ||
        events[index].phase != Phase.red ||
        !events[index].when.isAtSameMomentAs(red) ||
        green.difference(red) > const Duration(seconds: 123)) {
      return null;
    }
    final stable = _points.where((p) => p.$1.isBefore(green)).toList();
    if (stable.length < 3 ||
        stable.last.$1.difference(stable.first.$1) <
            const Duration(seconds: 2)) {
      return null;
    }
    final ranges = stable.map((p) => p.$2).toList()..sort();
    final meters =
        (ranges[(ranges.length - 1) ~/ 2] + ranges[ranges.length ~/ 2]) / 2;
    if (ranges.where((m) => (m - meters).abs() <= 5).length * 4 <
        ranges.length * 3) {
      return null;
    }
    final seconds = rolling.difference(green).inMilliseconds / 1000;
    return (
      meters: meters,
      restart: seconds >= 0 && seconds <= 60 ? seconds : null,
    );
  }
}
