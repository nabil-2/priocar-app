import 'dart:math' as math;

/// Traffic model fitted offline. The intercept is in seconds, perMeter
/// in seconds/metre, brake in seconds per metre/second of approach speed.
typedef QueuePrior = ({double intercept, double perMeter, double brake});

/// A real red-light standstill. A vehicle which rolled before green has a
/// known distance but no observed green-to-start delay at this distance.
typedef QueueStop = ({int day, double meters, double? restart});

/// Extra waiting seconds beyond (seconds to green − time to line).
/// Confidence represents the weight placed on personal observations.
typedef QueueDelay = ({double extra, double confidence});

typedef _Weighted = ({double value, double weight});

({double median, double confidence}) _estimate(List<_Weighted> samples) {
  if (samples.isEmpty) return (median: 0, confidence: 0);
  samples.sort((a, b) => a.value.compareTo(b.value));
  final total = samples.fold<double>(0, (s, x) => s + x.weight);
  var midpoint = total / 2;
  for (final sample in samples) {
    midpoint -= sample.weight;
    if (midpoint <= 0) {
      return (median: sample.value, confidence: total / (total + 3));
    }
  }
  return (median: 0, confidence: 0);
}

/// [stops] contains up to 18 days on this movement at similar local times.
/// A measured position supersedes every estimate of where the queue ends.
/// While moving we have no such measurement, so a first encounter can only
/// contribute a quarter of the bounded delay. Neither case moves the signal.
QueueDelay? queueDelay({
  required List<QueueStop> stops,
  required double meters,
  required double kmh,
  required bool stopped,
  QueuePrior? prior,
}) {
  if (!meters.isFinite ||
      meters <= 0 ||
      meters > 250 ||
      !kmh.isFinite ||
      kmh < 0 ||
      (stopped
          ? kmh >= 2 || meters < 2 || meters > 80
          : kmh < 12 || kmh > 100 || stops.isEmpty)) {
    return null;
  }
  if (prior != null &&
      (!prior.intercept.isFinite ||
          !prior.perMeter.isFinite ||
          !prior.brake.isFinite)) {
    return null;
  }
  double baseline(double d) =>
      prior == null ? 0 : prior.intercept + d * prior.perMeter;
  final ranges = <_Weighted>[], errors = <_Weighted>[];
  if (stops.isNotEmpty) {
    final newest = stops.map((s) => s.day).reduce(math.max);
    for (final s in stops) {
      if (!s.meters.isFinite || s.meters < .5 || s.meters > 250) continue;
      final weight = math.pow(.5, (newest - s.day) / 30).toDouble();
      if (weight <= 0) continue;
      if (!stopped) ranges.add((value: s.meters, weight: weight));
      final r = s.restart;
      if (r != null && r >= 0 && r <= 60) {
        errors.add((
          value: (r - baseline(s.meters)).clamp(-4.0, 4.0),
          weight: weight,
        ));
      }
    }
  }
  final range = _estimate(ranges);
  final distance = stopped ? meters : range.median;
  if (!stopped && (distance <= 0 || distance >= meters)) return null;
  final bias = _estimate(errors);
  final restart = (baseline(distance) + bias.median * bias.confidence).clamp(
    0.0,
    16.0,
  );
  if (stopped) {
    if (prior == null && errors.isEmpty) return null;
    return (extra: restart, confidence: bias.confidence);
  }

  // At speed v, a tail d metres before the line is reached d/v earlier.
  // Braking absorbs part of this time before the vehicle comes to rest.
  final v = kmh / 3.6;
  final seconds = distance / v + restart - (prior?.brake ?? 0) * v;
  return (
    extra: seconds.clamp(0.0, 20.0) * range.confidence,
    confidence: range.confidence,
  );
}
