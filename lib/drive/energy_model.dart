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
    this.stop = false,
    this.stopSeconds = 0,
  });

  final double meters, seconds, bearingDeg, stopSeconds;
  final double? riseMeters;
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
// - Battery to wheels 88%. Braking at 2 m/s², 65% recovery up to 50 kW
//   mechanical. Acceptance tapers linearly from 85% SOC to zero when full.
// - Temperature factor ramps from 0 to 1 at −10…15 °C and 1 to 0 at 40…50 °C.
//   No recovery credit without a battery temperature.
// - Petrol 8.8 kWh/l and 25% drive efficiency, diesel 9.8 kWh/l and 30%.
//   Tank to electrical auxiliaries 20%. Dwell with engine running defaults
//   to 0.7 l/h beyond auxiliaries. A stopped engine can specify zero.
const _gravity = 9.81, _rolling = .011, _density = 1.225, _dragArea = .65;
const _joulesPerKwh = 3600000;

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

  void account(
    double wheelKwh,
    double seconds, {
    bool transient = false,
    bool dwell = false,
  }) {
    // Transients are already part of driving time. Only count accessories
    // during the supplied driving and dwell intervals, once per interval.
    final draw = transient ? 0.0 : auxiliaries * seconds / 3600;
    final idling = dwell && !car.electric
        ? car.idleLitresPerHour * seconds / 3600
        : 0.0;
    final demand = math.max(0.0, wheelKwh) / drive;
    traction += demand;
    auxiliary += draw;
    idle += idling;
    // Re-evaluate acceptance during long descents, including when a single
    // route segment spans the entire climb down from a pass.
    final slices = wheelKwh < 0 && limitKw > 0
        ? (seconds / 10).ceil().clamp(1, 8640)
        : 1;
    for (var i = 0; i < slices; i++) {
      final room = math.max(0.0, car.capacity - remaining);
      final taper = (room / (.15 * car.capacity)).clamp(0.0, 1.0);
      final braking = math.min(
        math.max(0.0, -wheelKwh),
        limitKw * taper * seconds / 3600,
      );
      final credit = math.min(room, .65 * braking / slices);
      recovered += credit;
      remaining += credit - (demand + draw + idling) / slices;
      minimum = math.min(minimum, remaining);
    }
  }

  void leg(List<EnergyStep> steps) {
    var speed = 0.0;
    void changeSpeed(double next) {
      if (next == speed) return;
      final kinetic = .5 * car.massKg * (next * next - speed * speed);
      account(
        kinetic / _joulesPerKwh,
        (speed - next).abs() / 2,
        transient: true,
      );
      speed = next;
    }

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
      if (!(v >= .25 && v <= 75)) {
        throw ArgumentError('Abschnittsgeschwindigkeit unplausibel.');
      }
      changeSpeed(v);
      final wind = windSpeedMps == null || windFromDeg == null
          ? 0.0
          : windSpeedMps *
                math.cos((step.bearingDeg - windFromDeg) * math.pi / 180);
      final u = v + wind;
      final rolling = car.massKg * _gravity * _rolling * step.meters;
      final drag = .5 * _density * _dragArea * u * u.abs() * length;
      final climb = car.massKg * _gravity * rise;
      account(
        (climb + resistanceScale * (rolling + drag)) / _joulesPerKwh,
        step.seconds,
      );
      if (step.stop || step.stopSeconds > 0) changeSpeed(0);
      if (step.stopSeconds > 0) account(0, step.stopSeconds, dwell: true);
    }
    changeSpeed(0);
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
