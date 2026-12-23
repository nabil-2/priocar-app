import 'dart:math' as math;

import 'approach_motion.dart';
import 'forecast.dart';
import 'signals.dart';

// Do not display a green onset before the forecast opens the window.
int _untilGreen(Duration wait) =>
    (wait.inMicroseconds / Duration.microsecondsPerSecond).ceil();

enum ReferenceReason { comparison, queue, staleFix }

/// Separate a speed based on signal timing from the approach reference.
/// A missing forecast must never leave the old speed or colour on screen.
class PhoneEstimate {
  const PhoneEstimate(
    this.detail, {
    this.kmh,
    this.nextCycle = false,
    this.average = false,
    this.distanceSensitive = false,
    this.uncertain = false,
    this.referenceReason = ReferenceReason.comparison,
    this.lightCount = 1,
    this.referenceKmh,
    this.countdownSeconds,
    this.arrival,
    this.transition,
  });

  final SpeedBand? kmh;
  final bool nextCycle;
  final bool average;
  final bool distanceSensitive;
  String? get speedText =>
      kmh == null ? null : "${average ? 'Ø ' : ''}≈ ${kmh!.label} km/h";
  final int lightCount;
  final ReferenceReason referenceReason;
  String? get referenceText =>
      referenceKmh == null ? null : '$referenceKmh km/h';
  final int? referenceKmh;

  /// Seconds to the displayed green opening or closing. When [nextCycle]
  /// is set, count down to the next green even during a green phase.
  /// A travel time to the line alone does not establish a countdown.
  final int? countdownSeconds;
  final LineArrival? arrival;

  /// Target of a visible point estimate. A buffered arrival window is not
  /// a prediction of the instant when the signal will change.
  final DateTime? transition;
  final bool uncertain;
  final String detail;
}

PhoneEstimate estimateForPhone({
  required History? history,
  required DateTime now,
  required double meters,
  required double accuracy,
  required double? kmh,
  required int cap,
  required bool freshFix,
  required SpeedBand? band,
  required String unavailable,
  ApproachState motion = const ApproachState(),
  int lightCount = 1,
  Duration? correction,
  bool unstable = false,
}) {
  if (!meters.isFinite ||
      meters <= 0 ||
      meters > 250 ||
      kmh != null && (!kmh.isFinite || kmh < 0) ||
      cap < 1 ||
      cap > maxEstimateKmh) {
    return const PhoneEstimate('Genauer, aktueller Standort fehlt');
  }
  if (kmh == null) {
    // Phase timing remains useful when the receiver has a position but
    // neither speed source can support a reference pace or arrival band.
    final timing = history != null && freshFix && accuracy > 0 && accuracy <= 18
        ? forecast(history, now, correction: correction)
        : null;
    final change = timing?.transition?.difference(now);
    return PhoneEstimate(
      'Tempo nicht verfügbar',
      transition: timing?.transition,
      countdownSeconds: change == null
          ? null
          : math.max(
              1,
              history!.last.phase == Phase.red
                  ? _untilGreen(change)
                  : change.inSeconds,
            ),
      uncertain: unstable || timing?.uncertain == true,
    );
  }
  final measured = kmh.round();
  if (!freshFix || !accuracy.isFinite || accuracy <= 0 || accuracy > 18) {
    return PhoneEstimate(
      'Letztes Tempo · GPS zu alt oder ungenau',
      referenceReason: ReferenceReason.staleFix,
      referenceKmh: measured,
    );
  }
  final ceiling = math.min(cap, kmh.floor());
  if (motion.queued) {
    return PhoneEstimate(
      'Stockender Verkehr · Vergleichstempo',
      referenceReason: ReferenceReason.queue,
      referenceKmh: measured,
    );
  }
  final arrival = kmh <= cap && history?.fresh(now) == true
      ? motion.arrival
      : null;
  PhoneEstimate reference(String reason) {
    // When the signal can't be timed the only defensible calculation is
    // distance / speed. Do not pass off that comparison as a green target.
    final v = ceiling > 0 ? ceiling : 0;
    final seconds = v == 0 ? 0 : (meters * 3.6 / v).ceil();
    return PhoneEstimate(
      v == 0
          ? 'Stillstand · $reason'
          : 'Vergleich · ca. $seconds s bis zur Linie · $reason',
      referenceKmh: v,
      arrival: arrival,
    );
  }

  if (history == null || history.events.isEmpty || !history.fresh(now)) {
    return reference(unavailable);
  }

  final phase = history.last.phase;
  final red = phase == Phase.red;
  if (!red && phase != Phase.green) {
    return reference(switch (phase) {
      Phase.amber || Phase.prepare => 'Signal wechselt',
      _ => 'Kein reguläres Signal',
    });
  }
  final strict = history.estimate(now);
  if (strict != null && band != null && correction == null && !unstable) {
    final end = strict.end.difference(now).inSeconds;
    final countdown = red ? _untilGreen(strict.begin.difference(now)) : end;
    return PhoneEstimate(
      lightCount > 1
          ? 'Grüne Welle · $lightCount Ampeln'
          : red
          ? 'Grün geschätzt in $countdown–$end s'
          : 'Geschätztes Grünfenster noch $end s',
      countdownSeconds: countdown,
      kmh: band,
      lightCount: lightCount,
      arrival: arrival,
    );
  }
  final fit = forecast(history, now, correction: correction);
  if (fit == null) return reference('Kein klares Schaltmuster');
  if (ceiling <= 0) return reference('Keine Fahrt');
  if (kmh > cap + 1) return reference('Obergrenze $cap km/h');
  if (meters <= accuracy + 3) return reference('An der Haltelinie');
  final window = fit.window;
  final rough = window?.band(
    now,
    meters: meters,
    accuracy: accuracy + 3,
    kmh: kmh,
    cap: cap,
  );
  final change = fit.transition?.difference(now);
  final seconds = change == null
      ? null
      : math.max(1, red ? _untilGreen(change) : change.inSeconds);
  final timing = seconds == null
      ? 'Schaltzeiten schwanken'
      : red
      ? 'Grün in ca. $seconds s'
      : 'Noch ca. $seconds s Grün';
  if (rough != null) {
    return PhoneEstimate(
      timing,
      kmh: rough,
      uncertain: true,
      arrival: arrival,
      transition: fit.transition,
      countdownSeconds: seconds,
    );
  }

  final error = accuracy + 3;
  final travel = (meters + error) * 3.6 / ceiling;
  final length = fit.greenLength;
  if (!red && length != null) {
    final remaining = history.last.when.add(length).difference(now);
    if (remaining.inSeconds >= 6 &&
        travel + 2 < remaining.inMilliseconds / 1000) {
      return PhoneEstimate(
        '$timing · bei gleichem Tempo',
        transition: fit.transition,
        countdownSeconds: seconds,
        arrival: arrival,
        kmh: SpeedBand(ceiling, ceiling),
        uncertain: true,
      );
    }
  }

  // With a short approach and a long wait there may be no cruising band.
  // Show the trip average including a possible stop. At very low averages
  // a difference of 1 km/h can change arrival by an entire green phase.
  // Check both distance endpoints. Prefer whole km/h unless the trip
  // average is low enough that rounding eats into the time margin.
  final start = fit.arrivalStart;
  final end = fit.arrivalEnd;
  if (start == null || end == null) return reference('Kein klares Grünfenster');
  final from = start.difference(now).inMicroseconds / 1e6;
  final until = end.difference(now).inMicroseconds / 1e6;
  num? average;
  double bestMargin = double.negativeInfinity;
  void consider(num v) {
    final arrival = meters * 3.6 / v;
    if (arrival < from + 2 || arrival >= until - 2) return;
    final margin = math.min(
      (meters - error) * 3.6 / v - from,
      until - (meters + error) * 3.6 / v,
    );
    if (margin > bestMargin) {
      bestMargin = margin;
      average = v;
    }
  }

  for (int v = 1; v <= ceiling; v++) {
    consider(v);
  }
  if (bestMargin < 2) {
    for (int tenths = 1; tenths < math.min(ceiling, 15) * 10; tenths++) {
      if (tenths % 10 != 0) consider(tenths / 10);
    }
  }
  final selected = average;
  if (selected == null) return reference('Kein passender Durchschnitt');
  // If GPS uncertainty can consume the margin, display only a worked
  // example for this exact distance. Never forward a trip average to Auto.
  final sensitive = bestMargin < 2;
  final distance = sensitive ? 'Nur bei ${meters.round()} m · ' : '';
  final wait = fit.nextGreen?.difference(now);
  final label = red ? 'Grün' : 'Nächstes Grün';
  final nextSeconds = wait == null ? null : math.max(1, _untilGreen(wait));
  final when = nextSeconds == null ? 'schwankt' : 'in ca. $nextSeconds s';
  return PhoneEstimate(
    '$distance$label $when · Ø inkl. Halt',
    arrival: arrival,
    average: true,
    transition: red ? fit.nextGreen : null,
    countdownSeconds: nextSeconds,
    distanceSensitive: sensitive,
    kmh: SpeedBand(selected, selected),
    nextCycle: !red,
    uncertain: true,
  );
}
