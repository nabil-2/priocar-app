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

enum _Kind { green, amber, stop }

typedef _Bucket = ({_Movement move, _Kind kind, int lead});
typedef _Sample = ({int day, double value, double? trial, int? cycle});
typedef _Probe = ({
  _Bucket key,
  int day,
  int? cycle,
  DateTime made,
  DateTime? raw,
  double? trial,
  bool unstable,
  bool apply,
  int revision,
});

/// Evidence for the candidate is always out of sample. Each "trial" is
/// frozen with the information available before its target transition.
class _Evidence {
  _Evidence(List<_Sample> samples, _Kind kind) {
    var total = 0.0;
    for (final s in samples) {
      final proposed = s.trial;
      if (proposed == null) continue;
      final corrected = s.value - proposed;
      tested++;
      final weight = _weight(s, samples.last.day);
      total += weight;
      before += weight * s.value.abs();
      after += weight * corrected.abs();
      bool premature(double error) =>
          kind == _Kind.green ? error > 0 : error < 0;
      if (premature(s.value)) dangerousBefore++;
      if (premature(corrected)) dangerousAfter++;
    }
    if (tested > 0) {
      if (total > 0) {
        before /= total;
        after /= total;
      }
    }
  }
  int tested = 0, dangerousBefore = 0, dangerousAfter = 0;
  double before = 0, after = 0;
  bool get improves =>
      tested >= 4 && after + .25 < before && dangerousAfter <= dangerousBefore;
}

// Anchor weights to the newest sample, not the current date. Time away
// from a junction alone must not erase the correction or underflow a sum.
double _weight(_Sample sample, int newest) =>
    math.pow(.5, (newest - sample.day) / 30).toDouble();

double _weightedMedian(List<_Sample> samples) {
  final ranked = [...samples]..sort((a, b) => a.value.compareTo(b.value));
  double weight(_Sample row) => _weight(row, samples.last.day);
  var half = ranked.fold<double>(0, (total, row) => total + weight(row)) / 2;
  for (final row in ranked) {
    half -= weight(row);
    if (half <= 0) return row.value;
  }
  return ranked.last.value;
}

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
      restarts = 0;
  double _original = 0, _candidate = 0, _restart = 0;
  double? get before => tested == 0 ? null : _original / tested;
  double? get after => tested == 0 ? null : _candidate / tested;
  double? get restart => restarts == 0 ? null : _restart / restarts;
  void _add(_Bucket key, _Sample s) {
    _days.add((key.move, s.day));
    if (key.kind == _Kind.stop) {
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
    if (key.kind != _Kind.stop && key.lead >= 0 && rows.length >= 6) {
      final previous = _weightedMedian(rows.sublist(0, rows.length - 2));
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
    final raw = forecast(h, now)?.transition;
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
    double? trial;
    bool unstable = false, apply = false;
    if (raw != null && samples.length >= 4 && !_differentPlan(samples, cycle)) {
      final median = _weightedMedian(samples);
      var outliers = 0.0, total = 0.0;
      for (final s in samples) {
        final w = _weight(s, samples.last.day);
        total += w;
        if ((s.value - median).abs() > 4) outliers += w;
      }
      unstable = outliers * 3 >= total;
      // Only delay predicted green and only advance predicted amber. Never
      // widen a green interval or postpone the deadline for crossing a line.
      if (!unstable && (kind == _Kind.green ? median >= 1 : median <= -1)) {
        trial = (median * math.min(1.0, samples.length / 8)).clamp(-6.0, 6.0);
        final valid = _Evidence(samples, kind);
        final last = samples.last;
        final worse =
            last.trial != null &&
            (last.value - last.trial!).abs() > last.value.abs();
        apply = valid.improves && !worse;
      }
    }
    return (
      key: key,
      day: day,
      cycle: cycle,
      made: now,
      raw: raw,
      trial: trial,
      unstable: unstable,
      apply: apply,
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

  void _position(DateTime now, Approach? a, History? h, double kmh) {
    if (!_on ||
        a == null ||
        a.meters <= 0 ||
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
      return;
    }
    final key = _movement(a.lane, now);
    final old = _visit;
    if (old == null ||
        old.move != key ||
        now.difference(old.last) > const Duration(seconds: 3) ||
        now.isBefore(old.last)) {
      _visit = a.meters >= 35 ? _StopVisit(key, now) : null;
    }
    final visit = _visit;
    if (visit == null) return;
    visit.observe(now, h, kmh);
    if (h.last.phase != Phase.green ||
        a.meters > 12 ||
        kmh < 4 ||
        now.difference(visit.start).inSeconds < 3) {
      return;
    }
    _visit = null;
    if (visit.wait > 300 || visit.stopped != null) return;
    _record(
      (move: key, kind: _Kind.stop, lead: 0),
      (day: _day(now), value: visit.wait, trial: visit.restart, cycle: null),
    );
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
      final w = _weight(s, samples.last.day);
      total += w;
      if (s.value > 0) stops += w;
      wait += w * s.value;
    }
    return (probability: stops / total, wait: wait / total);
  }
}

class _StopVisit {
  _StopVisit(this.move, this.start) : last = start;
  final _Movement move;
  final DateTime start;
  DateTime last;
  DateTime? stopped, red;
  double wait = 0;
  double? restart;

  void observe(DateTime now, History h, double kmh) {
    last = now;
    if (kmh < 2) stopped ??= now;
    if (stopped == null) return;
    if (h.last.phase == Phase.red) red = h.last.when;
    if (kmh < 4) return;
    final duration = now.difference(stopped!);
    if (duration.inSeconds >= 2) {
      wait += duration.inMilliseconds / 1000;
      if (red != null &&
          h.last.phase == Phase.green &&
          h.last.when.isAfter(red!) &&
          !h.last.when.isBefore(stopped!)) {
        restart = now.difference(h.last.when).inMilliseconds / 1000;
      }
    }
    red = stopped = null;
  }
}
