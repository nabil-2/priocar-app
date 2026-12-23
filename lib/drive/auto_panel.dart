import 'dart:math' as math;

import 'approach_motion.dart';
import 'forecast.dart';
import 'signals.dart';

/// Snapshot for Android Auto. A missing field must clear its previous value.
/// `signal` is the observed phase. For green, seconds counts down to red
/// (including amber), while the minimum speed must reach the line on green.
/// For red, seconds and the maximum speed refer to the next start of green.
/// Both speeds are theoretical constant averages, never acceleration targets.
Map<String, Object> autoPanel(
  History? current,
  DateTime now, {
  required double? meters,
  required double accuracy,
  required double kmh,
  required int cap,
  required bool freshFix,
  ApproachState motion = const ApproachState(),
  Duration? correction,
  bool unstable = false,
}) {
  final panel = <String, Object>{};
  if (!freshFix ||
      meters == null ||
      !meters.isFinite ||
      meters < 0.5 ||
      meters > 250 ||
      !accuracy.isFinite ||
      accuracy <= 0 ||
      accuracy > 18 ||
      !kmh.isFinite ||
      kmh < 0) {
    return panel;
  }
  if (motion.queued) panel['queueMetres'] = meters.round();
  if (current == null || current.events.isEmpty || !current.fresh(now)) {
    return panel;
  }

  final phase = current.last.phase;
  if (phase != Phase.green &&
      phase != Phase.red &&
      phase != Phase.amber &&
      phase != Phase.prepare) {
    return panel;
  }
  panel['signal'] = phase.name;
  if (phase != Phase.red && phase != Phase.green) return panel;
  if (!motion.queued && motion.arrival != null && kmh <= cap) {
    panel['arrival'] = motion.arrival!.status.name;
  }
  // Validate the observed cycles at phase onset. The actual freshness check
  // above still uses now. The phone's five-second arrival buffer shouldn't
  // end a countdown while the signal is still expected to be green.
  final onset = current.last.when;
  final strict = History(current.events, onset).estimate(onset) != null;
  final red = phase == Phase.red;
  final timing = strict
      ? _timing(current.events, red)
      : recoveredTiming(current);
  if (timing == null) return panel;
  // A delayed observation must not carry a phase past its earliest expected
  // end. Only a new observation can provide the next signal colour.
  if (!now.isBefore(timing.cutoff)) {
    return {if (motion.queued) 'queueMetres': meters.round()};
  }
  if (motion.queued) return panel;

  // A learned amber correction shortens the crossing deadline. The
  // separate countdown to red still targets the observed red transition.
  final adjustment =
      correction != null &&
          correction.isNegative != red &&
          correction.abs() <= const Duration(seconds: 6)
      ? correction
      : Duration.zero;
  final change = red ? timing.change.add(adjustment) : timing.change;
  final greenEnd = red ? timing.greenEnd : timing.greenEnd.add(adjustment);
  if (!now.isBefore(greenEnd)) return <String, Object>{};
  final remaining = change.difference(now).inMicroseconds;
  if (remaining <= 0) return panel;
  const second = Duration.microsecondsPerSecond;
  // Never count extra time until red or promise green a fraction early.
  final seconds = red
      ? (remaining + second - 1) ~/ second
      : remaining ~/ second;
  // Match PanelFrame.read. A speed without a visible timer is ambiguous.
  if (seconds < 1 || seconds > 160) return panel;
  panel['seconds'] = seconds;
  if (!strict || unstable || adjustment != Duration.zero) {
    panel['uncertain'] = true;
  }

  final error = accuracy + 3; // Same stop-line allowance as Drive.speed.
  if (meters <= error ||
      error > 20 ||
      cap < 1 ||
      cap > maxEstimateKmh ||
      kmh > cap) {
    return panel;
  }

  final untilEnd = greenEnd.difference(now).inMicroseconds;
  if (untilEnd <= 0 || (!red && untilEnd < 6 * second)) return panel;
  // Metres × 3.6 × 1e6 / microseconds. Use the farthest possible stop for
  // the green deadline and the nearest possible stop for the red wait.
  // Strictly round up: an exact tie with the start of amber is too late.
  final minimum = ((meters + error) * 3600000 / untilEnd).floor() + 1;
  final limit = red
      ? ((meters - error) * 3600000 / remaining).floor()
      : minimum;
  if (limit < minimum || limit > cap || (!red && limit > kmh)) {
    return panel;
  }
  panel['bound'] = red ? 'max' : 'min';
  panel['kmh'] = limit;
  return panel;
}

/// History.estimate has verified three complete green/amber/red/prepare
/// cycles preceding the most recent green. Keep actual subsecond timings.
PhaseTiming? _timing(List<SignalEvent> events, bool red) {
  final anchor = events.length - (red ? 3 : 1);
  int offset(int from, int to) =>
      events[to].when.difference(events[from].when).inMicroseconds;
  final periods = <int>[], greens = <int>[], reds = <int>[];
  for (var i = anchor - 12; i < anchor; i += 4) {
    periods.add(offset(i, i + 4));
    greens.add(offset(i, i + 1));
    reds.add(offset(i, i + 2));
  }
  if (red) greens.add(offset(anchor, anchor + 1));
  final firstEnd = greens.reduce(math.min);
  final firstRed = reds.reduce(math.min);
  final earliest = periods.reduce(math.min);
  final latest = periods.reduce(math.max);
  const spread = 4 * Duration.microsecondsPerSecond;
  if (latest - earliest > spread ||
      greens.reduce(math.max) - firstEnd > spread ||
      (!red && reds.reduce(math.max) - firstRed > spread)) {
    return null;
  }

  DateTime at(int micros) =>
      events[anchor].when.add(Duration(microseconds: micros));
  return (
    change: at(red ? latest : firstRed),
    cutoff: at(red ? earliest : firstEnd),
    greenEnd: at((red ? earliest : 0) + firstEnd),
  );
}
