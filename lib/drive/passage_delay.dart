import 'dart:math' as math;

typedef Closure = ({DateTime start, DateTime end});

/// Half-open periods, including distinct re-openings however short.
List<Closure> mergeClosures(Iterable<Closure> windows) {
  final sorted = windows.where((w) => w.start.isBefore(w.end)).toList()
    ..sort((a, b) => a.start.compareTo(b.start));
  final result = <Closure>[];
  for (final w in sorted) {
    if (result.isEmpty || result.last.end.isBefore(w.start)) {
      result.add(w);
    } else if (w.end.isAfter(result.last.end)) {
      result.last = (start: result.last.start, end: w.end);
    }
  }
  return result;
}

/// One FIFO queue. Before arrival keep net accumulation, afterwards
/// serve only vehicles already ahead. Units are vehicles per second.
double? passageWait(
  Iterable<Closure> periods,
  DateTime arrival, {
  required double inflow,
  required double discharge,
}) {
  if (!inflow.isFinite || inflow < 0 || !discharge.isFinite || discharge <= 0) {
    return null;
  }
  final windows = mergeClosures(periods);
  double seconds(DateTime a, DateTime b) =>
      b.difference(a).inMilliseconds / 1000;
  var q = 0.0, now = arrival;
  if (windows.isNotEmpty && windows.first.start.isBefore(arrival)) {
    now = windows.first.start;
  }
  for (final w in windows) {
    if (now.isBefore(arrival)) {
      final until = w.start.isBefore(arrival) ? w.start : arrival;
      q = math.max(0, q + (inflow - discharge) * seconds(now, until));
      now = until;
    }
    if (now.isBefore(w.start)) {
      final free = seconds(now, w.start);
      if (q / discharge < free) return seconds(arrival, now) + q / discharge;
      q = math.max(0, q - free * discharge);
    }
    if (w.start.isBefore(arrival)) {
      q += inflow * seconds(w.start, w.end.isBefore(arrival) ? w.end : arrival);
    }
    now = w.end;
  }
  if (now.isBefore(arrival)) {
    q = math.max(0, q + (inflow - discharge) * seconds(now, arrival));
    now = arrival;
  }
  return seconds(arrival, now) + q / discharge;
}

typedef PassageEstimate = ({double mean, double p90});

/// Equal-weight sensitivity scenarios, not calibrated field probabilities.
/// Train timing moves together on this short shared corridor.
PassageEstimate? scenarioDelay(
  Iterable<DateTime> trains,
  DateTime arrival, {
  Duration alreadyStopped = Duration.zero,
  bool queued = false,
}) {
  if (trains.isEmpty || alreadyStopped.isNegative) return null;
  final waits = <double>[];
  for (final delay in [-60, 0, 60]) {
    for (final eta in [-30, 0, 30]) {
      for (final lead in [35, 60]) {
        final windows = trains.map(
          (at) => (
            start: at.add(Duration(seconds: delay - lead)),
            end: at.add(Duration(seconds: delay + 25)),
          ),
        );
        final wait = passageWait(
          windows,
          arrival.add(Duration(seconds: eta)),
          inflow: queued ? .32 : .12,
          discharge: .5,
        )!;
        final observed = alreadyStopped.inMilliseconds / 1000;
        if (observed == 0 || wait > observed) waits.add(wait - observed);
      }
    }
  }
  if (waits.isEmpty) return null;
  waits.sort();
  return (
    mean: waits.reduce((a, b) => a + b) / waits.length,
    p90: waits[(waits.length * .9).ceil() - 1],
  );
}
