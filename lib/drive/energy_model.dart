import 'dart:math' as math;

/// One continuous portion of a routed journey. Durations exclude dwell.
/// Supply signed rise only from a smoothed road profile, using bridge decks.
/// A stop is at the end of the portion. Positive dwell implies a stop.
class EnergyStep {
  const EnergyStep({
    required this.meters,
    required this.seconds,
    required this.bearingDeg,
    this.riseMeters,
    this.courses = const [],
    this.stop = false,
    this.stopSeconds = 0,
  });

  final double meters, seconds, bearingDeg, stopSeconds;
  final double? riseMeters;

  /// Oriented lengths on the actual road within this elevation interval.
  final List<({double meters, double bearingDeg})> courses;
  final bool stop;
}

/// Total moving mass including payload. Available and usable capacity are
/// both in kWh for battery vehicles and litres for combustion engines.
class EnergyVehicle {
  const EnergyVehicle({
    required this.electric,
    required this.massKg,
    required this.available,
    required this.capacity,
    required this.auxiliaryKw,
    this.diesel = false,
    this.batteryC,
    this.idleLitresPerHour = .7,
  });

  final bool electric, diesel;
  final double massKg, available, capacity, auxiliaryKw, idleLitresPerHour;
  final double? batteryC;
}

/// All energy fields use the same units as [EnergyVehicle.available].
/// A negative minimum is a shortfall even if later descents recover energy.
typedef EnergyEstimate = ({
  double used,
  double outwardUsed,
  double remaining,
  double minimum,
  double traction,
  double recovered,
  double idle,
  double auxiliary,
  bool missingHeights,
  bool missingWind,
});

// Scenario assumptions for passenger cars, not measured vehicle data.
// - g 9.81 m/s², air density 1.225 kg/m³, Cd·A 0.65 m², rolling factor 0.011.
// - Battery to wheels 88%. Nominal ramps at 2 m/s², 65% recovery up to 50 kW
//   mechanical. Acceptance tapers linearly from 85% SOC to zero when full.
// - Temperature factor ramps from 0 to 1 at −10…15 °C and 1 to 0 at 40…50 °C.
//   No recovery credit without a battery temperature.
// - Petrol 8.8 kWh/l and 25% drive efficiency, diesel 9.8 kWh/l and 30%.
//   Tank to electrical auxiliaries 20%. Dwell with engine running defaults
//   to 0.7 l/h beyond auxiliaries. A stopped engine can specify zero.
const _gravity = 9.81, _rolling = .011, _density = 1.225, _dragArea = .65;

double _regenKw(double? batteryC) {
  if (batteryC == null) return 0;
  final cold = ((batteryC + 10) / 25).clamp(0.0, 1.0);
  final hot = ((50 - batteryC) / 10).clamp(0.0, 1.0);
  return 50.0 * math.min(cold, hot);
}

/// Run a single scenario continuously through both legs. Use the same wind
/// (meteorological direction from true north) and resistance factor throughout.
/// Missing wind or elevation isolates a calm/level reference in the result.
/// Pass an empty return leg for a one-way journey.
EnergyEstimate energyTour(
  EnergyVehicle car,
  List<EnergyStep> outward,
  List<EnergyStep> home, {
  double? windSpeedMps,
  double? windFromDeg,
  double resistanceScale = 1,
}) {
  bool within(double v, double max) => v >= 0 && v <= max;
  if (outward.isEmpty ||
      !within(car.massKg, 100000) ||
      car.massKg == 0 ||
      !within(car.capacity, 10000) ||
      car.capacity == 0 ||
      !within(car.available, car.capacity) ||
      !within(car.auxiliaryKw, 100) ||
      !within(car.idleLitresPerHour, 50) ||
      car.batteryC?.isFinite == false ||
      !within(resistanceScale, 10) ||
      resistanceScale == 0 ||
      windSpeedMps != null && !within(windSpeedMps, 100) ||
      windFromDeg != null && !within(windFromDeg, 360)) {
    throw ArgumentError('Fahrzeug, Tour oder Szenario ungültig.');
  }
  final missingWind = windSpeedMps == null || windFromDeg == null;
  final fuelKwh = car.diesel ? 9.8 : 8.8;
  final drive = car.electric ? .88 : fuelKwh * (car.diesel ? .30 : .25);
  final auxiliaries = car.auxiliaryKw / (car.electric ? 1 : fuelKwh * .20);
  final limitKw = car.electric ? _regenKw(car.batteryC) : 0.0;
  var remaining = car.available, minimum = remaining;
  var traction = 0.0, recovered = 0.0, idle = 0.0, auxiliary = 0.0;
  var missingHeights = false;

  // Fixed brake power over a time interval. Solve the room-to-full ODE
  // exactly on each side of the SOC taper. The auxiliary load runs in
  // parallel and can move a full battery back into the acceptance range.
  double returned(double brake, double hours) {
    if (brake <= 0 || limitKw <= 0 || hours == 0) return 0;
    final room = math.max(0.0, car.capacity - remaining);
    final peak = .65 * math.min(brake, limitKw);
    final k = .65 * limitKw / (.15 * car.capacity);
    final transition = peak / k;
    final rate = auxiliaries - peak;
    final equilibrium = auxiliaries / k;
    double taper(double start, double t) =>
        equilibrium + (start - equilibrium) * math.exp(-k * t);
    double end;
    if (room >= transition) {
      end = room + rate * hours;
      if (end < transition) {
        end = taper(transition, hours - (transition - room) / rate);
      }
    } else if (rate > 0) {
      final cross =
          math.log((equilibrium - room) / (equilibrium - transition)) / k;
      end = hours > cross
          ? transition + rate * (hours - cross)
          : taper(room, hours);
    } else {
      end = taper(room, hours);
    }
    return (room + auxiliaries * hours - end).clamp(0.0, peak * hours);
  }

  void account(double wheelKw, double seconds, {bool dwell = false}) {
    final hours = seconds / 3600;
    final draw = auxiliaries * hours;
    final idling = dwell && !car.electric ? car.idleLitresPerHour * hours : 0.0;
    final demand = math.max(0.0, wheelKw) * hours / drive;
    final credit = returned(-wheelKw, hours);
    traction += demand;
    auxiliary += draw;
    idle += idling;
    recovered += credit;
    remaining += credit - demand - draw - idling;
    minimum = math.min(minimum, remaining);
  }

  void leg(List<EnergyStep> steps) {
    final lengths = <double>[];
    for (final step in steps) {
      final rise = step.riseMeters ?? 0.0;
      if (step.riseMeters == null) missingHeights = true;
      if (!within(step.meters, 40000000) ||
          step.meters == 0 ||
          !within(step.seconds, 86400) ||
          step.seconds == 0 ||
          !within(step.stopSeconds, 31.0 * 86400) ||
          !within(step.bearingDeg, 360) ||
          !within(rise.abs(), step.meters * .4)) {
        throw ArgumentError('Ungültiger Streckenabschnitt.');
      }
      final length = math.sqrt(step.meters * step.meters + rise * rise);
      final v = length / step.seconds;
      if (!(v >= .25 && v < 75)) {
        throw ArgumentError('Abschnittsgeschwindigkeit unplausibel.');
      }
      lengths.add(length);
    }

    // Route timing is frequently available only once per leg. Terrain
    // sampling must never create braking and acceleration at arbitrary
    // 300 m boundaries. Combine adjoining equal-speed intervals until a
    // true stop or speed change, retaining their individual road forces.
    final runs =
        <
          ({int start, int end, double seconds, double length, double average})
        >[];
    for (var start = 0; start < steps.length;) {
      // Subtracting two cumulative times rounded to tenths of a second
      // can move a boundary interval by 0.1 s. Cap that tolerance at 2.5%
      // for short samples. A single horizontal speed must fit ALL intervals,
      // otherwise a sequence of small changes could hide a real slowdown.
      var low = 0.0, high = double.infinity;
      var end = start;
      var seconds = 0.0, length = 0.0;
      while (end < steps.length) {
        final s = steps[end];
        final tolerance = math.min(.1, s.seconds * .025);
        low = math.max(low, s.meters / (s.seconds + tolerance));
        high = math.min(high, s.meters / (s.seconds - tolerance));
        if (low > high + 1e-9) break;
        seconds += s.seconds;
        length += lengths[end++];
        if (s.stop || s.stopSeconds > 0) break;
      }
      runs.add((
        start: start,
        end: end,
        seconds: seconds,
        length: length,
        average: length / seconds,
      ));
      start = end;
    }
    var entry = 0.0;
    for (final (index, run) in runs.indexed) {
      final average = run.average, t = run.seconds;
      final last = steps[run.end - 1];
      final exit = last.stop || last.stopSeconds > 0 || index + 1 == runs.length
          ? 0.0
          : math.min(average, runs[index + 1].average);
      // Acceleration and braking share the road interval with the cruise.
      // Choose the lower root of L = vt - ((v-u)^2+(v-w)^2)/(2a).
      // A reported duration too short for 2 m/s² needs steeper ramps.
      final left = average - entry, right = average - exit;
      final q = left * left + right * right;
      final b = 2 * t - left - right;
      final possible = b >= math.sqrt(2 * q);
      final extra = q == 0
          ? 0.0
          : math.min(
              75.0 - average,
              possible
                  ? q / (b + math.sqrt(math.max(0, b * b - 2 * q)))
                  : math.sqrt(.5 * q),
            );
      final peak = average + extra;
      final up = peak - entry, down = peak - exit;
      final a = extra == 0 ? 2.0 : (up * up + down * down) / (2 * extra * t);
      final accelEnd = .5 * (entry + peak) * up / a;
      final brakeStart = math.max(
        accelEnd,
        run.length - .5 * (exit + peak) * down / a,
      );
      final aero = resistanceScale * .5 * _density * _dragArea;
      var position = 0.0;
      var fixed = 0.0, wind = 0.0;

      double power(double v, double acceleration) {
        final u = v + wind;
        return (fixed + aero * u * u.abs() + car.massKg * acceleration) *
            v /
            1000;
      }

      // Composite two-node Gauss quadrature is exact for the cubic power
      // between changes in relative-wind sign. Clip *each* sample before
      // storing energy and update SOC in chronological order.
      void ramp(double from, double to) {
        if (from == to) return;
        final delta = to - from;
        final n = math.max(1, (delta.abs() * 4).ceil());
        final dv = delta / n;
        final dt = dv.abs() / (2 * a);
        final acceleration = delta.sign * a;
        const offset = .2886751345948129; // 1 / (2 * sqrt(3))
        for (var j = 0; j < n; j++) {
          final middle = from + (j + .5) * dv;
          account(power(middle - offset * dv, acceleration), dt);
          account(power(middle + offset * dv, acceleration), dt);
        }
      }

      // Integrate in distance order. v²(s) is linear on either ramp.
      // Winding roads retain the actual wind on the uphill, downhill
      // and braking parts, even when both endpoints almost coincide.
      void advance(double end, double bearing) {
        wind = windSpeedMps == null || windFromDeg == null
            ? 0.0
            : windSpeedMps * math.cos((bearing - windFromDeg) * math.pi / 180);
        if (position < accelEnd) {
          final until = math.min(end, accelEnd);
          ramp(
            math.sqrt(entry * entry + 2 * a * position),
            until == accelEnd ? peak : math.sqrt(entry * entry + 2 * a * until),
          );
          position = until;
        }
        if (position < end && position < brakeStart) {
          final until = math.min(end, brakeStart);
          account(power(peak, 0), (until - position) / peak);
          position = until;
        }
        if (position < end) {
          double v(double s) =>
              math.sqrt(exit * exit + 2 * a * math.max(0, run.length - s));
          ramp(position == brakeStart ? peak : v(position), v(end));
          position = end;
        }
      }

      var stepEnd = 0.0;
      for (var i = run.start; i < run.end; i++) {
        final step = steps[i];
        final length = lengths[i];
        final climb = step.riseMeters ?? 0.0;
        fixed =
            car.massKg *
            _gravity *
            (climb + resistanceScale * _rolling * step.meters) /
            length;
        final begin = stepEnd;
        stepEnd += length;
        if (missingWind || windSpeedMps == 0 || step.courses.isEmpty) {
          advance(stepEnd, step.bearingDeg);
        } else {
          var total = 0.0;
          for (final (j, part) in step.courses.indexed) {
            if (!(part.meters > 0 &&
                part.meters.isFinite &&
                within(part.bearingDeg, 360))) {
              throw ArgumentError('Ungültige Fahrtrichtung.');
            }
            total += part.meters;
            final end = j + 1 == step.courses.length
                ? stepEnd
                : math.min(stepEnd, begin + length * total / step.meters);
            advance(end, part.bearingDeg);
          }
          if ((total - step.meters).abs() > .001) {
            throw ArgumentError('Unvollständige Fahrtrichtung.');
          }
        }
      }
      entry = exit;
      if (last.stopSeconds > 0) account(0, last.stopSeconds, dwell: true);
    }
  }

  leg(outward);
  final outwardUsed = car.available - remaining;
  leg(home);
  return (
    used: car.available - remaining,
    outwardUsed: outwardUsed,
    remaining: remaining,
    minimum: minimum,
    traction: traction,
    recovered: recovered,
    idle: idle,
    auxiliary: auxiliary,
    missingHeights: missingHeights,
    missingWind: missingWind,
  );
}
