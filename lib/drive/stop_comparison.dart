import 'dart:math' as math;

import 'forecast.dart';
import 'lanes.dart';
import 'route.dart';
import 'signals.dart';

/// Compare only observed approaches. Gaps in the local catalog aren't
/// evidence for an uninterrupted road. A route may have no catalog at all.
class StopEstimate {
  const StopEstimate(this.seen, this.known, this.expected, this.covered);
  final int seen, known;
  final double expected;
  final bool covered;
  double get fraction => known == 0 ? 0 : seen / known;

  static bool comparable(List<StopEstimate> choices) {
    if (choices.length < 2 ||
        choices.any((c) => !c.covered || c.seen < 2 || c.fraction < .75)) {
      return false;
    }
    final share = choices.map((c) => c.fraction);
    return share.reduce(math.max) - share.reduce(math.min) <= .15;
  }
}

/// Residual probability of stopping from recent complete cycles. Require
/// three regular cycles; don't project a single phase across the whole trip.
double? observedStopShare(History sample, DateTime now) {
  if (sample.events.isEmpty || !sample.fresh(now)) return null;
  final events = sample.events;
  final starts = [
    for (int i = 0; i < events.length; i++)
      if (events[i].phase == Phase.green) i,
  ];
  if (starts.length < 4) return null;
  // The incomplete cycle must still follow the same plan. In particular,
  // a switch to flashing or dark invalidates the historical stop ratio.
  const phases = [Phase.green, Phase.amber, Phase.red, Phase.prepare];
  for (int i = starts.last; i < events.length; i++) {
    final index = i - starts.last;
    if (index >= phases.length || events[i].phase != phases[index]) return null;
  }
  final values = <double>[];
  for (int n = starts.length - 4; n < starts.length - 1; n++) {
    final start = starts[n], end = starts[n + 1];
    if (end - start != 4 ||
        events[start + 1].phase != Phase.amber ||
        events[start + 2].phase != Phase.red ||
        events[start + 3].phase != Phase.prepare) {
      return null;
    }
    final cycle = events[end].when
        .difference(events[start].when)
        .inMilliseconds;
    final green = events[start + 1].when
        .difference(events[start].when)
        .inMilliseconds;
    if (cycle < 30000 ||
        cycle > 180000 ||
        green < 6000 ||
        cycle - green < 5000) {
      return null;
    }
    values.add(1 - green / cycle);
  }
  if (values.reduce(math.max) - values.reduce(math.min) > .15) return null;
  return values.reduce((a, b) => a + b) / values.length;
}

typedef StopHistory = double? Function(Lane, DateTime);

StopEstimate estimateStops(
  DriveRoute route,
  List<RouteLight> lights,
  DateTime now,
  StopHistory learned,
  Map<int, History> samples,
) {
  var expected = 0.0, previous = 0.0;
  bool covered = lights.isNotEmpty && route.totalMeters <= 60000;
  var count = 0;
  for (final light in lights) {
    if (light.meters - previous > 1200) covered = false;
    previous = light.meters;
    final lane = light.lane;
    final offset = route.secondsAt(light.meters);
    if (lane == null || offset == null) continue;
    final when = now.add(Duration(milliseconds: (offset * 1000).round()));
    final sample = samples[lane.stream];
    double? probability;
    if (sample != null && sample.fresh(now) && offset <= 600) {
      // A departure snapshot is useful only at the nearest signal. Allow for
      // uncertain start time before trusting a prediction of making green.
      if (light == lights.first && offset < 45) {
        final fit = forecast(sample, now);
        final window = fit?.window;
        const margin = Duration(seconds: 5);
        if (fit?.uncertain == false &&
            window != null &&
            when.subtract(margin).isAfter(window.begin) &&
            when.add(margin).isBefore(window.end)) {
          probability = 0;
        } else if (sample.last.phase == Phase.red &&
            fit?.uncertain == false &&
            fit!.transition?.isAfter(when.add(margin)) == true) {
          probability = 1;
        }
      }
    }
    probability ??= learned(lane, when);
    if (probability == null && sample != null && offset <= 600) {
      probability = observedStopShare(sample, now);
    }
    if (probability != null && probability >= 0 && probability <= 1) {
      count++;
      expected += probability;
    }
  }
  if (route.totalMeters - previous > 1200) covered = false;
  return StopEstimate(count, lights.length, expected, covered);
}

/// Round-robin, deduplicated and bounded across alternatives. Never poll all
/// traffic lights in a city. A failed lookup leaves that movement unknown.
Future<Map<int, History>> sampleForComparison(
  List<List<RouteLight>> alternatives,
  Future<History> Function(int) fetch,
  bool Function() active,
) async {
  final streams = <(String, String), Set<int>>{};
  final selected = <int>[];
  final indices = List.filled(alternatives.length, 0);
  bool more = true;
  while (more && selected.length < 8) {
    more = false;
    for (int i = 0; i < alternatives.length && selected.length < 8; i++) {
      if (indices[i] >= alternatives[i].length) continue;
      more = true;
      final lane = alternatives[i][indices[i]++].lane;
      if (lane == null) continue;
      final key = (lane.junction, lane.group);
      if (!streams.containsKey(key)) selected.add(lane.stream);
      (streams[key] ??= <int>{}).add(lane.stream);
    }
  }
  // The request limit applies to distinct signal groups. Later alternatives
  // may use another stream for a group we already selected.
  for (int i = 0; i < alternatives.length; i++) {
    for (final light in alternatives[i].skip(indices[i])) {
      final lane = light.lane;
      if (lane != null) streams[(lane.junction, lane.group)]?.add(lane.stream);
    }
  }
  int index = 0;
  final results = <int, History>{};
  Future<void> worker() async {
    while (active() && index < selected.length) {
      final stream = selected[index++];
      try {
        final data = await fetch(stream);
        if (!active()) return;
        for (final id in streams.values.firstWhere((s) => s.contains(stream))) {
          results[id] = data;
        }
      } catch (_) {
        // Routing remains useful without any signal response.
      }
    }
  }

  await Future.wait([worker(), worker()]);
  return results;
}
