import 'dart:math' as math;

/// Use exactly the history that was available before each validation day.
/// All times in seconds. No coordinates or absolute trip times needed.
typedef JourneyError = ({
  int id,
  int day,
  int slot,
  int elapsed,
  double baseline,
});
typedef CalibrationCheck = ({int hits, int total, double width});
typedef ReliableTime = ({
  double mean,
  double? upper,
  int count,
  int? hits,
  bool traffic,
});
typedef ReliabilityPlan = ({
  ReliableTime current,
  DateTime? latest,
  ReliableTime? later,
  CalibrationCheck validation,
});

class _Window {
  _Window(List<JourneyError> days) {
    final prior = <double>[];
    var hits = 0, checks = 0;
    var span = 0.0;
    for (final d in days) {
      final bound = limit(prior);
      if (bound != null && d.baseline + bound > 0) {
        checks++;
        final upper = d.baseline + bound;
        if (d.elapsed <= upper) hits++;
        // Central band for reporting spread only. The decision uses the
        // one-sided upper bound and never requires a lower endpoint.
        span += bound - prior[prior.length - _rank(prior.length)];
      }
      prior.add(d.elapsed - d.baseline);
      prior.sort();
    }
    validation = (
      hits: hits,
      total: checks,
      width: checks == 0 ? 0.0 : span / checks,
    );
    errors = prior;
    upper = limit(prior);
    average = prior.isEmpty ? 0 : prior.reduce((a, b) => a + b) / prior.length;
  }
  late final List<double> errors;
  late final CalibrationCheck validation;
  late final double average;
  late final double? upper;
  static int _rank(int n) => ((n + 1) * 9 + 9) ~/ 10;
  static double? limit(List<double> errors) {
    final rank = _rank(errors.length);
    return rank > errors.length ? null : errors[rank - 1];
  }

  ReliableTime estimate(double base, double? live, int? budget) {
    final predicted = base + average;
    // A current slowdown may raise the estimate. Never count that delay
    // twice or use today's traffic as a forecast for later departures.
    final floor = live ?? 0.0;
    final point = math.max(floor, predicted > 0 ? predicted : base);
    final limit = upper == null ? null : base + upper!;
    return (
      mean: point,
      upper: limit == null || limit <= 0 ? null : math.max(limit, floor),
      traffic: live != null,
      count: errors.length,
      hits: budget == null || errors.length < 9
          ? null
          : errors
                .where(
                  (error) =>
                      base + error > 0 &&
                      math.max(floor, base + error) <= budget,
                )
                .length,
    );
  }
}

/// One completed trip per local day and matching two-hour slot. A
/// weekday and a weekend are different slots. Exclude today entirely.
class RouteReliability {
  RouteReliability(Iterable<JourneyError> history, int today) {
    final slots = <int, Map<int, JourneyError>>{};
    for (final row in history) {
      if (row.day >= today ||
          today - row.day > 180 ||
          !row.baseline.isFinite ||
          row.baseline <= 0 ||
          row.elapsed <= 0 ||
          row.slot < 0 ||
          row.slot >= 24) {
        continue;
      }
      final days = slots[row.slot] ??= {};
      final existing = days[row.day];
      if (existing == null || row.id < existing.id) days[row.day] = row;
    }
    for (final entry in slots.entries) {
      final days = entry.value.values.toList()
        ..sort((a, b) => a.day.compareTo(b.day));
      _windows[entry.key] = _Window(days);
    }
  }
  final _windows = <int, _Window>{};
  final _empty = _Window([]);
  static int slot(DateTime local) =>
      (local.weekday >= 6 ? 12 : 0) + local.hour ~/ 2;

  ReliabilityPlan? plan({
    required double? baseline,
    required DateTime now,
    DateTime? deadline,
    Duration extra = Duration.zero,
    double? traffic,
  }) {
    if (baseline == null ||
        !baseline.isFinite ||
        baseline <= 0 ||
        extra.isNegative) {
      return null;
    }
    final live = traffic != null && traffic.isFinite && traffic > 0
        ? traffic
        : null;
    final window = _windows[slot(now)] ?? _empty;
    final end = deadline?.subtract(extra);
    final current = window.estimate(
      baseline,
      live,
      end?.difference(now).inSeconds,
    );
    DateTime? latest;
    ReliableTime? later;
    if (_windows.isNotEmpty &&
        end != null &&
        end.isAfter(now) &&
        end.difference(now) <= const Duration(days: 32)) {
      // Search backwards over all windows. Do not binary-search across a
      // switch in the traffic distribution, including at a DST transition.
      const step = Duration(minutes: 5);
      final first = DateTime.fromMillisecondsSinceEpoch(
        now.millisecondsSinceEpoch ~/
            Duration.millisecondsPerMinute *
            Duration.millisecondsPerMinute,
        isUtc: now.isUtc,
      );
      var at = first.add(
        step * (end.difference(first).inMilliseconds ~/ step.inMilliseconds),
      );
      while (at.isAfter(now)) {
        final next = _windows[slot(at)], bound = next?.upper;
        final available = end.difference(at).inSeconds;
        if (bound != null &&
            baseline + bound > 0 &&
            baseline + bound <= available) {
          latest = at;
          later = next!.estimate(baseline, null, available);
          break;
        }
        at = at.subtract(step);
      }
      if (latest == null &&
          current.upper != null &&
          current.upper! <= end.difference(now).inSeconds) {
        latest = now;
        later = current;
      }
    }
    return (
      current: current,
      latest: latest,
      later: later,
      validation: window.validation,
    );
  }
}

({int index, double cost})? reliableAlternative(List<ReliabilityPlan?> plans) {
  if (plans.length < 2 || plans.any((p) => p?.current.upper == null)) {
    return null;
  }
  final rows = plans.cast<ReliabilityPlan>();
  final fastest = rows.map((p) => p.current.mean).reduce(math.min);
  var best = 0;
  for (var i = 1; i < rows.length; i++) {
    final a = rows[i].current, b = rows[best].current;
    if (a.upper! < b.upper! || a.upper == b.upper && a.mean < b.mean) best = i;
  }
  return (index: best, cost: rows[best].current.mean - fastest);
}
