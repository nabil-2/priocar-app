part of 'reports.dart';

/// Positive errors mean that the real transition came later than predicted.
class SignalCheck {
  const SignalCheck(
    this.name,
    this.target,
    this.lead,
    this.estimate,
    this.actual,
  );
  final String name;
  final Phase target;
  final int lead;
  final DateTime? estimate, actual;
  double? get error => actual == null || estimate == null
      ? null
      : actual!.difference(estimate!).inMicroseconds / 1e6;
}

int _lead(DateTime now, DateTime then) {
  final delay = then.difference(now);
  return delay <= const Duration(seconds: 10)
      ? 0
      : delay <= const Duration(seconds: 30)
      ? 1
      : 2;
}

typedef _Trigger = (String, String, Phase, int);
typedef _ForecastKey = (_Trigger, Phase, int);

class _Prediction {
  _Prediction(this.when, this.shown, this.target);
  final DateTime when;
  final DateTime? shown;
  final Phase target;
}

class _Watch {
  _Watch(this.lane, this.origin);
  final Lane lane;
  final SignalEvent origin;
  final shots = <_ForecastKey, _Prediction>{};
  final probes = <int, _Probe>{};
  _RedPass? nearLine;
  DateTime? arrival, left, nextRead;
  int reads = 0;
}

class _SignalNotes {
  _SignalNotes(this.owner, this.report);
  final TripReports owner;
  final TripReport report;
  final _pending = <_Trigger, _Watch>{};
  final _taken = <_ForecastKey>{};
  final _arrivals = <_Trigger>{};
  final _tested = <(_Trigger, int)>{};
  bool _reading = false;
  int _revision = 0;

  void interrupt() {
    owner.learning._visit = null;
    _revision++;
    for (final w in _pending.values) {
      _missing(w);
    }
    _pending.clear();
  }

  void _missing(_Watch w) {
    for (final p in w.shots.values) {
      report.checks.add(
        SignalCheck(
          w.lane.name,
          p.target,
          p.shown == null ? -1 : _lead(p.when, p.shown!),
          p.shown,
          null,
        ),
      );
    }
    if (w.arrival != null) report.unknownArrival++;
  }

  void observe(
    DateTime now,
    DateTime fix,
    Approach? a,
    History? h,
    double kmh,
    double accuracy,
    int cap,
    bool phone,
    bool auto,
    DateTime? arrival,
    DateTime? phoneChange,
  ) {
    final lane = a?.lane;
    final pass = owner.learning._position(now, fix, a, h, kmh, accuracy);
    // Cars close to the line can leave before Hamburg delivers green.
    // Reuse the pending transition check. Motion alone cannot confirm it.
    if (pass != null && pass.first != null) {
      final trigger = (
        pass.move.junction,
        pass.move.group,
        Phase.red,
        pass.first!.red.microsecondsSinceEpoch,
      );
      _pending[trigger]?.nearLine = pass;
    }
    final usable = h != null && h.fresh(now);
    for (final item in _pending.entries.toList()) {
      final w = item.value;
      if (lane != null &&
          w.lane.junction == lane.junction &&
          w.lane.group == lane.group) {
        w.left = null;
        if (usable) _resolve(item.key, w, h);
      } else {
        w.left ??= now;
        final age = now.difference(w.left!);
        if (age.inSeconds > 35 || age.isNegative) {
          _missing(w);
          _pending.remove(item.key);
        } else if (age.inSeconds >= 4 &&
            owner.followUp != null &&
            !_reading &&
            w.reads < 3 &&
            (w.nextRead == null || !now.isBefore(w.nextRead!))) {
          _reading = true;
          w.reads++;
          w.nextRead = now.add(const Duration(seconds: 12));
          unawaited(_follow(item.key, w, _revision));
        }
      }
    }
    if (!usable ||
        lane == null ||
        (!phone && !auto && !owner.learning.enabled) ||
        !a!.meters.isFinite ||
        a.meters < .5 ||
        a.meters > 250) {
      return;
    }
    final phase = h.last.phase;
    if (phase != Phase.red && phase != Phase.green) return;
    final id = (
      lane.junction,
      lane.group,
      phase,
      h.last.when.microsecondsSinceEpoch,
    );
    final w = _pending.putIfAbsent(id, () => _Watch(lane, h.last));
    // The light can be shared by multiple movements. Attribute each new
    // prediction to the lane matched when it was made.
    final probe = owner.learning._probe(lane, h, now);
    if (probe != null &&
        (probe.raw != null || w.probes.isEmpty) &&
        _tested.add((id, probe.key.lead))) {
      if (probe.raw != null) w.probes.remove(-1);
      w.probes[probe.key.lead] = probe;
    }
    void capture(Phase target, DateTime? change) {
      final time = change != null && change.isAfter(now) ? change : null;
      final lead = time == null ? -1 : _lead(now, time);
      final key = (id, target, lead);
      if (time == null && w.shots.keys.any((k) => k.$2 == target)) return;
      if (!_taken.add(key)) return;
      if (time != null) w.shots.remove((id, target, -1));
      w.shots[key] = _Prediction(now, time, target);
    }

    final autoSeconds = auto
        ? autoPanel(
                h,
                now,
                meters: a.meters,
                accuracy: accuracy,
                kmh: kmh,
                cap: cap,
                freshFix: true,
                correction: owner.correction(lane, h, now),
              )['seconds']
              as int?
        : null;
    final countdown = autoSeconds == null
        ? null
        : now.add(Duration(seconds: autoSeconds));
    if (phone) {
      capture(
        phase == Phase.red ? Phase.green : Phase.amber,
        phoneChange ?? (phase == Phase.red ? countdown : null),
      );
    }
    if (auto && (phase == Phase.green || !phone)) {
      capture(phase == Phase.red ? Phase.green : Phase.red, countdown);
    }
    if (arrival != null && arrival.isAfter(now) && _arrivals.add(id)) {
      w.arrival = arrival;
    }
    if (w.shots.isEmpty && w.arrival == null && w.probes.isEmpty) {
      _pending.remove(id);
    }
    while (_pending.length > 6) {
      _missing(_pending.remove(_pending.keys.first)!);
    }
  }

  Future<void> _follow(_Trigger key, _Watch w, int revision) async {
    try {
      final sample = await owner.followUp!(w.lane.stream);
      if (_revision != revision ||
          _pending[key] != w ||
          w.left == null ||
          sample.checked.isBefore(w.left!) ||
          sample.checked.difference(w.left!).inSeconds > 35 ||
          !sample.fresh(sample.checked)) {
        return;
      }
      _resolve(key, w, sample);
    } catch (_) {
      // A late or unavailable stream leaves the outcome unconfirmed.
    } finally {
      _reading = false;
    }
  }

  // Verify a contiguous chain from the original phase. Never join two
  // separate cycles merely because both end in the desired colour.
  void _resolve(_Trigger key, _Watch w, History h) {
    final events = h.events;
    int i = events.indexWhere(
      (e) =>
          e.when.isAtSameMomentAs(w.origin.when) && e.phase == w.origin.phase,
    );
    if (i < 0 || i + 1 >= events.length) return;
    DateTime? green = w.origin.phase == Phase.green ? w.origin.when : null;
    DateTime? amber, red;
    bool advance(Phase wanted, {int max = 300}) {
      if (i + 1 >= events.length || events[i + 1].phase != wanted) return false;
      final gap = events[i + 1].when.difference(events[i].when);
      if (gap < const Duration(seconds: 1) || gap > Duration(seconds: max)) {
        return false;
      }
      i++;
      return true;
    }

    if (green == null) {
      final prepared = advance(Phase.prepare, max: 120);
      if (!advance(Phase.green, max: prepared ? 3 : 120)) return;
      green = events[i].when;
      final near = w.nearLine;
      if (near != null) {
        owner.learning._confirmPass(near, h, deferred: true);
        w.nearLine = null;
      }
    }
    if (advance(Phase.amber)) {
      amber = events[i].when;
      if (advance(Phase.red, max: 6)) red = events[i].when;
    }
    final switchTime = w.origin.phase == Phase.red ? green : amber;
    if (switchTime != null) {
      for (final probe in w.probes.values) {
        owner.learning._confirm(probe, switchTime);
      }
      w.probes.clear();
    }
    for (final entry in w.shots.entries.toList()) {
      final p = entry.value;
      final actual = switch (p.target) {
        Phase.green => green,
        Phase.amber => amber,
        Phase.red => red,
        _ => null,
      };
      if (actual == null) continue;
      w.shots.remove(entry.key);
      final confirmed = actual.isAfter(p.when) ? actual : null;
      report.checks.add(
        SignalCheck(w.lane.name, p.target, entry.key.$3, p.shown, confirmed),
      );
    }
    final arrival = w.arrival;
    if (arrival != null && (arrival.isBefore(green) || amber != null)) {
      if (!arrival.isBefore(green) && arrival.isBefore(amber!)) {
        report.greenHits++;
      } else {
        report.outsideGreen++;
      }
      w.arrival = null;
    }
    if (w.shots.isEmpty && w.arrival == null && w.probes.isEmpty) {
      _pending.remove(key);
    }
  }
}
