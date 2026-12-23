import 'dart:math' as math;

import 'signals.dart';

/// The point forecast predicts the next green onset (red) or amber onset
/// (green). Only [window] is used for an arrival band. It is intentionally
/// narrower than the point forecast and can be absent.
class Forecast {
  const Forecast({
    required this.transition,
    required this.uncertain,
    required this.window,
    required this.nextGreen,
    required this.greenLength,
    required this.arrivalStart,
    required this.arrivalEnd,
  });

  final DateTime? transition;
  final bool uncertain;
  final GreenWindow? window;
  final DateTime? nextGreen;
  final Duration? greenLength;
  // Common portion of upcoming greens, before time margins.
  final DateTime? arrivalStart, arrivalEnd;
}

double _seconds(DateTime later, DateTime earlier) =>
    later.difference(earlier).inMicroseconds / Duration.microsecondsPerSecond;

Duration _duration(double seconds) =>
    Duration(microseconds: (seconds * Duration.microsecondsPerSecond).round());

double _median(List<double> values) {
  final ordered = [...values]..sort();
  final n = ordered.length;
  return (ordered[(n - 1) ~/ 2] + ordered[n ~/ 2]) / 2;
}

/// Learn from completed transitions, never from a partially elapsed phase.
/// Preserve extremes for guarding the speed band, even if the median rejects
/// them for the point forecast.
class _Sample {
  _Sample(this.values);
  final List<double> values;
  late final double mid = _median(values);
  late final double low = values.reduce(math.min);
  late final double high = values.reduce(math.max);
  late final double deviation = _median([
    for (final v in values) (v - mid).abs(),
  ]);

  static _Sample? of(List<double> values) {
    if (values.length < 2) return null;
    return _Sample(values.sublist(math.max(0, values.length - 5)));
  }

  // Detect repeated A-B-A-B durations before taking a median. A five-sample
  // median otherwise chooses the other half of an alternating signal plan.
  double? get prediction {
    final n = values.length;
    if (n >= 4) {
      final a = values[n - 4], b = values[n - 3];
      final c = values[n - 2], d = values.last;
      if ((a - c).abs() <= 1 &&
          (b - d).abs() <= 1 &&
          (c - d).abs() >= 2 &&
          (c - d).abs() <= 10) {
        return (a + c) / 2;
      }
      // Two matching new intervals after a change of timing plan.
      if ((d - c).abs() <= 1 && (d - a).abs() > 4 && (d - b).abs() > 4) {
        return (c + d) / 2;
      }
    }
    // A highly variable phase can still have a usable overlap for arrival.
    // Avoid a precise countdown in that case.
    final support = values.where((v) => (v - mid).abs() <= 4).length;
    if (support < math.min(n, 3) || (high - low > 12 && support < n - 1)) {
      return null;
    }
    return mid;
  }

  // Prefer a clocked cycle when its period repeats more closely than the
  // red durations. Weight recent changes too, e.g. following a plan change.
  double get spread =>
      deviation +
      (mid - values.last).abs() * .5 +
      (high - low).clamp(0, 20) * .1;
}

class _Phases {
  final greens = <double>[];
  final waits = <double>[];
  final toRed = <double>[];
  final periods = <double>[];
  DateTime? lastGreen;

  _Phases(History h) {
    final events = h.events;
    int start = events.length - 1;
    // Do not mix observations across dark periods, mode changes, a clock
    // discontinuity or a missing stretch. A missing red-amber event is OK
    // for a measured red-to-green interval. Never synthesize its timestamp.
    for (; start > 0; start--) {
      final a = events[start - 1], b = events[start];
      final t = _seconds(b.when, a.when);
      if (t <= 0 || _seconds(h.last.when, a.when) > 900) break;
      final valid = switch ((a.phase, b.phase)) {
        // A long completed green can separate two useful red waits.
        (Phase.green, Phase.amber) => t >= 5 && t <= 300,
        (Phase.amber, Phase.red) => t >= 1 && t <= 6,
        (Phase.red, Phase.prepare) ||
        (Phase.red, Phase.green) => t >= 3 && t <= 120,
        (Phase.prepare, Phase.green) => t >= 1 && t <= 3,
        _ => false,
      };
      if (!valid) break;
    }
    DateTime? red;
    for (int i = start; i < events.length; ++i) {
      final e = events[i];
      if (e.phase == Phase.green) {
        if (lastGreen != null) {
          final t = _seconds(e.when, lastGreen!);
          if (t >= 30 && t <= 180) {
            periods.add(t);
          } else {
            periods.clear();
          }
        }
        if (red != null) waits.add(_seconds(e.when, red));
        lastGreen = e.when;
        red = null;
      } else if (e.phase == Phase.amber && lastGreen != null) {
        greens.add(_seconds(e.when, lastGreen!));
      } else if (e.phase == Phase.red) {
        if (lastGreen != null) toRed.add(_seconds(e.when, lastGreen!));
        red = e.when;
      }
    }
  }
}

/// Use the same uninterrupted, physically plausible cycles for the learning
/// plan as for the forecast. Repeated green reports separated by outages
/// can otherwise generate intervals outside the learning database's range.
int? observedCycle(History h) {
  if (h.events.isEmpty) return null;
  final periods = _Phases(h).periods;
  if (periods.length < 2) return null;
  final recent = periods.reversed.take(3);
  if (recent.reduce(math.max) - recent.reduce(math.min) > 4) return null;
  return periods.last.round();
}

/// Only a validated correction in the conservative direction can change a
/// displayed forecast. Clip the relevant edge of each arrival window without
/// extending an expired phase or synthesizing a signal.
Forecast? forecast(History h, DateTime now, {Duration? correction}) {
  final base = _forecast(h, now);
  if (base == null ||
      correction == null ||
      correction == Duration.zero ||
      base.transition == null ||
      correction.abs() > const Duration(seconds: 6)) {
    return base;
  }
  final red = h.last.phase == Phase.red;
  if (red == correction.isNegative) return base;
  final target = base.transition!.add(correction);
  if (!target.isAfter(now)) return null;
  final window = base.window;
  GreenWindow? narrowed;
  if (window != null) {
    final begin = red ? window.begin.add(correction) : window.begin;
    final end = red ? window.end : window.end.add(correction);
    if (end.isAfter(now) && end.difference(begin).inSeconds >= 3) {
      narrowed = GreenWindow(begin, end);
    }
  }
  final green = base.greenLength;
  return Forecast(
    transition: target,
    uncertain: true,
    window: narrowed,
    nextGreen: red ? base.nextGreen?.add(correction) : base.nextGreen,
    greenLength: !red && green != null ? green + correction : green,
    arrivalStart: red ? base.arrivalStart?.add(correction) : base.arrivalStart,
    arrivalEnd: base.arrivalEnd,
  );
}

Forecast? _forecast(History h, DateTime now) {
  if (h.events.isEmpty || !h.fresh(now)) return null;
  final red = h.last.phase == Phase.red;
  if (!red && h.last.phase != Phase.green) return null;
  final onset = h.last.when;
  final segments = _Phases(h);
  final green = _Sample.of(segments.greens);
  final wait = _Sample.of(segments.waits);
  final period = _Sample.of(segments.periods);
  final anchor = segments.lastGreen;
  final strict = h.estimate(now);

  // Two independent clocks. On actuated junctions the preceding green can
  // be extended by a full cycle while the red duration stays almost fixed.
  // On coordinated junctions the next green can keep its offset even if
  // red begins early or late.
  final elapsed = _seconds(now, onset);
  final offset = anchor == null ? 0.0 : _seconds(onset, anchor);
  final cycle = period?.prediction;
  final cycleWait = cycle == null || anchor == null ? null : cycle - offset;
  final usePeriod =
      cycleWait != null &&
      cycleWait >= 3 &&
      cycleWait <= 120 &&
      (wait?.prediction == null || period!.spread < wait!.spread);
  final source = usePeriod ? period : wait;
  final delay = red
      ? (usePeriod ? cycleWait : wait?.prediction)
      : green?.prediction;
  DateTime at(double t) => onset.add(_duration(t));
  if (delay != null && delay <= elapsed) return null;
  if (green == null && delay == null) return null;

  // Estimate the *next* green from an observed green-to-green period only.
  // Never reuse a previous red wait as the remaining time on a green phase.
  final upcoming = red ? source : period;
  final shift = red && usePeriod ? offset : 0.0;
  final next = red ? delay : cycleWait;
  final first = upcoming == null ? null : upcoming.low - shift;
  final last = upcoming == null ? null : upcoming.high - shift;
  final hasNext =
      first != null &&
      last != null &&
      first > elapsed &&
      last <= 180 &&
      (red || first >= (green?.low ?? 0) + 4);
  final currentStart = red ? last : 0.0;
  final currentFirst = red ? first : 0.0;
  GreenWindow? window = strict;
  if (window == null &&
      green != null &&
      green.values.length >= 3 &&
      (!red || (hasNext && source!.values.length >= 3)) &&
      currentStart != null &&
      currentFirst != null) {
    final begin = at(currentStart + 4);
    final end = at(currentFirst + green.low - 5);
    if (end.difference(begin).inSeconds >= 3 && end.isAfter(now)) {
      window = GreenWindow(begin, end);
    }
  }
  return Forecast(
    transition: delay == null || delay > 150 ? null : at(delay),
    uncertain: strict == null,
    window: window,
    nextGreen: next != null && hasNext ? at(next) : null,
    greenLength: green == null ? null : _duration(green.low),
    arrivalStart: hasNext ? at(last) : null,
    arrivalEnd: hasNext && green != null ? at(first + green.low) : null,
  );
}

typedef PhaseTiming = ({DateTime change, DateTime greenEnd, DateTime cutoff});

/// The car display needs a stable bound for the *shown* phase. A very
/// variable green need not disqualify an independently stable red wait.
PhaseTiming? recoveredTiming(History h) {
  if (h.events.isEmpty ||
      h.last.phase != Phase.green && h.last.phase != Phase.red) {
    return null;
  }
  final phases = _Phases(h);
  final red = h.last.phase == Phase.red;
  final green = _Sample.of(phases.greens);
  final clock = _Sample.of(red ? phases.waits : phases.toRed);
  if (green == null ||
      green.values.length < 3 ||
      green.low < 12 ||
      clock == null ||
      clock.values.length < 4 ||
      clock.high - clock.low > 4 ||
      (!red && green.high - green.low > 4)) {
    return null;
  }
  DateTime at(double t) => h.last.when.add(_duration(t));
  return (
    change: at(red ? clock.high : clock.low),
    cutoff: at(red ? clock.low : green.low),
    greenEnd: at((red ? clock.low : 0) + green.low),
  );
}

/// Predictors use only completed, contiguous phases in the live history.
/// Deltas are expressed towards the conservative edge (later green, earlier
/// amber). Missing features have a separate, out-of-range value.
List<double> timingFeatures(History h, Forecast fit) {
  final past = _Phases(h);
  final onset = h.last.when;
  final red = h.last.phase == Phase.red;
  final seconds = _seconds(fit.transition!, onset);
  final sign = red ? 1 : -1;
  double delta(double v) => ((v - seconds) * sign).clamp(-300.0, 300.0);
  const none = -500.0;
  final phases = red ? past.waits : past.greens;
  final sample = _Sample.of(phases);
  final period = _Sample.of(past.periods);
  final offset = past.lastGreen == null
      ? null
      : _seconds(onset, past.lastGreen!);
  double recent(List<double> a, int n) =>
      a.length < n ? none : delta(a[a.length - n]);
  final green = _Sample.of(past.greens);
  final previous = _Sample.of(red ? past.greens : past.waits);
  return [
    red ? 1 : 0,
    seconds,
    fit.uncertain ? 1 : 0,
    for (var i = 1; i <= 5; i++) recent(phases, i),
    sample == null ? none : delta(sample.mid),
    sample == null ? none : sample.high - sample.low,
    sample?.deviation ?? none,
    period?.mid ?? none,
    period == null ? none : period.high - period.low,
    period?.deviation ?? none,
    if (red && period != null && offset != null)
      delta(period.mid - offset)
    else
      none,
    if (red && period != null && offset != null)
      delta(period.values.last - offset)
    else
      none,
    previous == null ? none : previous.values.last - previous.mid,
    previous == null ? none : previous.high - previous.low,
    if (red && green != null && period != null)
      delta(period.mid - green.mid - 3)
    else
      none,
    if (!red && period != null && previous != null)
      delta(period.mid - previous.values.last - 3)
    else
      none,
  ];
}
