import 'dart:math' as math;

/// Signed seconds (observed minus predicted). A trial is frozen before
/// receiving the actual switch and is never refitted on its own outcome.
typedef TimingDay = ({int day, double value, double? trial, int? cycle});
typedef TimingDecision = ({double? trial, bool apply, bool unstable});

double timingWeight(TimingDay sample, int newest) =>
    math.pow(.5, (newest - sample.day) / 30).toDouble();

double timingMedian(List<TimingDay> samples) {
  final ranked = [...samples]..sort((a, b) => a.value.compareTo(b.value));
  double weight(TimingDay row) => timingWeight(row, samples.last.day);
  var half = ranked.fold<double>(0, (total, row) => total + weight(row)) / 2;
  for (final row in ranked) {
    half -= weight(row);
    if (half <= 0) return row.value;
  }
  return ranked.last.value;
}

/// Samples must belong to this movement, lead, time slot and signal plan.
/// A single observation can propose a *shadow* trial. New predictions can
/// only change after subsequent, independent days have tested it.
TimingDecision personalTiming(List<TimingDay> samples, {required bool red}) {
  const none = (trial: null, apply: false, unstable: false);
  if (samples.isEmpty) return none;
  final sign = red ? 1 : -1;
  final median = timingMedian(samples);
  var tested = 0, wins = 0;
  var outliers = 0.0, total = 0.0, checked = 0.0, gain = 0.0;
  for (final s in samples) {
    final weight = timingWeight(s, samples.last.day);
    total += weight;
    if ((s.value - median).abs() > 4) outliers += weight;
    final trial = s.trial;
    if (trial == null || trial * sign <= 0 || trial.abs() > 6) continue;
    final benefit = s.value.abs() - (s.value - trial).abs();
    if (benefit > 0) wins++;
    gain += weight * benefit;
    tested++;
    checked += weight;
  }
  if (samples.length >= 3 && outliers * 3 >= total) {
    return (trial: null, apply: false, unstable: true);
  }
  if (median * sign < 1) return none;
  final n = samples.length;
  final scale = n < 8 ? math.min(1.0, n / 8) : 1.0;
  final limit = n < 4 ? 1.0 : (n < 8 ? 2.0 : 6.0);
  final trial = (median * scale).clamp(-limit, limit);
  final last = samples.last;
  final lastGood =
      last.value.abs() > (last.value - trial).abs() &&
      (last.trial == null ||
          last.value.abs() >= (last.value - last.trial!).abs());
  final consistent = samples.every(
    (s) => s.value * sign >= 1 && (s.value - median).abs() <= .5,
  );
  final early = n >= 3 && n < 8 && consistent && tested >= 2 && tested == wins;
  final established = n >= 8 && tested >= 4 && wins * 2 > tested;
  return (
    trial: trial,
    apply: (early || established) && lastGood && gain > checked * .25,
    unstable: false,
  );
}

/// Return one offset in milliseconds. Never add two adjustments together.
/// Early personal evidence may refine the model by reducing its magnitude.
/// An unsupported new correction stays in shadow until enough days accrue.
int? selectTiming(TimingDecision decision, List<TimingDay> samples, int? seed) {
  if (decision.unstable) return null;
  final candidate = decision.trial;
  if (decision.apply && candidate != null && samples.length >= 8) {
    return (candidate * 1000).round();
  }
  if (seed == null || seed == 0 || seed.abs() > 3000) return null;
  if (samples.isEmpty) return seed;
  final last = samples.last.value;
  if ((last - seed / 1000).abs() > last.abs()) return null;
  if (decision.apply &&
      candidate != null &&
      candidate.sign == seed.sign &&
      candidate.abs() * 1000 < seed.abs()) {
    return ((seed + candidate * 1000) * .5).round();
  }
  return seed;
}
