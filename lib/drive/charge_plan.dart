import 'dart:math' as math;

/// The user supplies the car's power under current battery conditions.
/// A simple illustrative curve tapers linearly after 80% to 25% at full.
/// The same piecewise integral is used for duration and its inverse.
class ChargePlan {
  const ChargePlan({
    required this.capacity,
    required this.initialPercent,
    required this.targetPercent,
    required this.vehicleKw,
    required this.portKw,
    required this.sharedKw,
    required this.pause,
    required this.wait,
    required this.setup,
    this.efficiency = .9,
    this.priceCents,
    this.blockAfter,
    this.blockCents,
  });
  final double capacity,
      initialPercent,
      targetPercent,
      vehicleKw,
      portKw,
      sharedKw,
      efficiency;
  final int pause, wait, setup;
  final int? priceCents, blockAfter, blockCents;

  ChargeResult estimate({
    required int detourSeconds,
    required int walkSeconds,
  }) {
    final powers = [vehicleKw, portKw, sharedKw];
    if (powers.any((v) => !(v > 0 && v <= 1000)) ||
        !(capacity > 0 && capacity <= 500) ||
        !(initialPercent >= 0 &&
            initialPercent < targetPercent &&
            targetPercent <= 100) ||
        !(efficiency > 0 && efficiency <= 1) ||
        [pause, wait, setup].any((m) => m < 0 || m > 1440) ||
        detourSeconds < 0 ||
        walkSeconds < 0 ||
        [priceCents, blockCents, blockAfter].nonNulls.any((c) => c < 0) ||
        (blockCents == null) != (blockAfter == null)) {
      throw const FormatException('Leistung, Ladeziel oder Tarif prüfen.');
    }
    final kW = powers.reduce(math.min);
    // Exact integration for a constant efficiency and linear AC/DC limit.
    final cutoff = 1 - (kW / vehicleKw - .25) / 3.75;
    double minutes(double endPercent) {
      final a = initialPercent / 100, b = endPercent / 100;
      final middle = cutoff.clamp(a, b);
      double factor(double s) => 1 - 3.75 * (s - .8);
      return 60 *
          capacity /
          efficiency *
          ((middle - a) / kW +
              (middle == b
                  ? 0
                  : math.log(factor(middle) / factor(b)) / (3.75 * vehicleKw)));
    }

    final requiredMinutes = minutes(targetPercent);
    if (!requiredMinutes.isFinite || requiredMinutes > 31 * 1440) {
      throw const FormatException(
        'Ladedauer über 31 Tagen. Bitte die Leistung prüfen.',
      );
    }
    // The visit includes wait and setup. Both walks extend the time at
    // the port. They overlap charging and can incur blocking charges.
    final usable = math.max(0, pause - wait - setup);
    final planned = usable + walkSeconds / 60;
    final plugged = math.max(planned, requiredMinutes);
    final totalSeconds = ((plugged + wait + setup) * 60 - 1e-7).ceil();
    var low = initialPercent, high = targetPercent;
    if (requiredMinutes <= usable) {
      low = targetPercent;
    } else if (usable > 0) {
      for (var i = 0; i < 42; i++) {
        final mid = (low + high) / 2;
        if (minutes(mid) <= usable) {
          low = mid;
        } else {
          high = mid;
        }
      }
    }
    final grid = capacity * (targetPercent - initialPercent) / 100 / efficiency;

    final blockMinutes = blockAfter == null
        ? null
        : math.max(0, (plugged - blockAfter! - 1e-8).ceil());
    final initialLimit =
        vehicleKw * (1 - 3.75 * math.max(0.0, initialPercent / 100 - .8));
    return ChargeResult(
      low,
      math.min(kW, initialLimit),
      requiredMinutes,
      grid,
      detourSeconds + totalSeconds - pause * 60,
      totalSeconds,
      plugged,
      priceCents == null ? null : (grid * priceCents!).round(),
      blockMinutes == null ? null : blockMinutes * blockCents!,
    );
  }
}

class ChargeResult {
  const ChargeResult(
    this.afterPause,
    this.peakKw,
    this.minutes,
    this.gridKwh,
    this.extraSeconds,
    this.visitSeconds,
    this.pluggedMinutes,
    this.energyCents,
    this.blockCents,
  );
  final double afterPause, peakKw, minutes, gridKwh;
  final int extraSeconds, visitSeconds;
  final double pluggedMinutes;
  final int? energyCents, blockCents;
}
