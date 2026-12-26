import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/energy_model.dart';

EnergyVehicle _car({
  bool electric = true,
  bool diesel = false,
  double available = 30,
  double capacity = 60,
  double auxiliaryKw = 0,
  double? batteryC = 20,
}) => EnergyVehicle(
  electric: electric,
  diesel: diesel,
  massKg: 1600,
  available: available,
  capacity: capacity,
  auxiliaryKw: auxiliaryKw,
  batteryC: batteryC,
);

const _north = EnergyStep(
  meters: 1000,
  seconds: 50,
  bearingDeg: 0,
  riseMeters: 0,
);
const _south = EnergyStep(
  meters: 1000,
  seconds: 50,
  bearingDeg: 180,
  riseMeters: 0,
);

void main() {
  test(
    'opposite winds are applied in travel order before netting recovery',
    () {
      const cruise = EnergyStep(
        meters: 100,
        seconds: 10,
        bearingDeg: 90,
        riseMeters: 0,
      );
      EnergyEstimate travel(double first) => energyTour(
        _car(),
        [
          cruise,
          EnergyStep(
            meters: 2000,
            seconds: 200,
            bearingDeg: 90,
            riseMeters: 0,
            courses: [
              (meters: 1000.0, bearingDeg: first),
              (meters: 1000.0, bearingDeg: 180.0 - first),
            ],
          ),
          cruise,
        ],
        [],
        windSpeedMps: 35,
        windFromDeg: 0,
      );
      final north = travel(0), south = travel(180);
      expect(north.remaining, closeTo(south.remaining, 1e-6));
      expect(north.recovered, greaterThan(.65 * 72 * 1000 / 3600000));
      expect(north.minimum, lessThan(south.minimum - .005));
    },
  );
  test('subdividing a timed flat leg does not add launches or braking', () {
    for (final total in [449.0, 451.0, 1200.0, 24000.0]) {
      for (final n in [2, 4, 9, 80]) {
        EnergyStep road(int count) => EnergyStep(
          meters: total / count,
          seconds: total / (count * 20),
          bearingDeg: 0,
          riseMeters: 0,
        );
        final vehicle = _car(auxiliaryKw: 1.9);
        final single = energyTour(vehicle, [road(1)], []);
        final many = energyTour(vehicle, List.filled(n, road(n)), []);
        expect(many.traction, closeTo(single.traction, 1e-8));
        expect(many.auxiliary, closeTo(single.auxiliary, 1e-8));
        expect(many.recovered, closeTo(single.recovered, 3e-6));
        expect(many.remaining, closeTo(single.remaining, 3e-6));
      }
    }
  });
  test('router rounding alone does not trigger a new brake and launch', () {
    EnergyEstimate journey(List<double> times) =>
        energyTour(_car(auxiliaryKw: 1.9), [
          for (final t in times)
            EnergyStep(meters: 300, seconds: t, bearingDeg: 0, riseMeters: 0),
        ], []);
    final even = journey([15, 15, 15, 15]);
    for (final rounded in [
      [15.0, 15.1, 14.9, 15.0],
      [14.9, 15.1, 14.9, 15.1],
    ]) {
      final restated = journey(rounded);
      expect(restated.traction, closeTo(even.traction, 1e-8));
      expect(restated.recovered, closeTo(even.recovered, 3e-6));
      expect(restated.minimum, closeTo(even.minimum, 3e-6));
    }
    // Adjacent timing windows overlap, the two outer ones do not.
    final slowing = journey([14.85, 14.95, 15.05, 15.15]);
    expect((slowing.traction - even.traction).abs(), greaterThan(1e-4));
  });

  test('level road, kinetic energy, auxiliaries and final braking balance', () {
    final trip = energyTour(_car(auxiliaryKw: 1.2), [_north], []);
    // Independent midpoint integral with 100,000 samples per ramp.
    // The exact distance constraint yields 27.63932 m/s at cruise.
    expect(trip.traction, closeTo(967839.2106 / 3600000 / .88, 1e-8));
    expect(trip.recovered, closeTo(.65 * 480529.6304 / 3600000, 2e-6));
    expect(trip.auxiliary, closeTo(1.2 * 50 / 3600, 1e-8));
    expect(trip.idle, 0);
    expect(
      trip.used,
      closeTo(trip.traction + trip.auxiliary - trip.recovered, 1e-8),
    );
    expect(
      trip.minimum,
      closeTo(trip.remaining - trip.recovered + 1.2 * 13.8196601 / 3600, 1e-7),
    );
  });

  test('the same northerly wind becomes a tailwind on the return', () {
    final calm = energyTour(_car(), [_north], [_south]);
    final windy = energyTour(
      _car(),
      [_north],
      [_south],
      windSpeedMps: 10,
      windFromDeg: 0,
    );
    expect(windy.missingWind, isFalse);
    expect(windy.outwardUsed, greaterThan(calm.outwardUsed));
    expect(windy.used - windy.outwardUsed, lessThan(calm.outwardUsed));
    expect(windy.used, greaterThan(calm.used));
    final adverse = energyTour(
      _car(),
      [_north],
      [_south],
      resistanceScale: 1.2,
    );
    expect(adverse.used, greaterThan(calm.used));
  });

  test('a stop adds a launch and braking without duplicating dwell time', () {
    const halt = EnergyStep(
      meters: 1000,
      seconds: 50,
      bearingDeg: 0,
      stop: true,
    );
    final car = _car();
    final rolling = energyTour(car, [_north, _north], []);
    final stopped = energyTour(car, [halt, _north], []);
    final returnTrip = energyTour(car, [_north], [_south]);
    expect(stopped.used, greaterThan(rolling.used));
    expect(stopped.used, closeTo(returnTrip.used, 1e-8));
    expect(stopped.recovered, greaterThan(2 * rolling.recovered));
    expect(stopped.recovered, closeTo(returnTrip.recovered, 1e-8));
  });

  test('a downhill return cannot hide an earlier shortfall', () {
    const up = EnergyStep(
      meters: 1000,
      seconds: 100,
      bearingDeg: 0,
      riseMeters: 100,
    );
    const down = EnergyStep(
      meters: 1000,
      seconds: 100,
      bearingDeg: 180,
      riseMeters: -100,
    );
    final trip = energyTour(_car(available: .5), [up], [down]);
    expect(trip.minimum, lessThan(0));
    expect(trip.remaining, greaterThan(0));
    expect(trip.used, lessThan(trip.outwardUsed));
    expect(trip.missingHeights, isFalse);
    expect(energyTour(_car(electric: false), [down], []).recovered, 0);
  });

  test('braking respects temperature, charge, power and capacity limits', () {
    for (final c in <double?>[null, -10, 50]) {
      expect(energyTour(_car(batteryC: c), [_north], []).recovered, 0);
    }
    final warm = energyTour(_car(), [_north], []).recovered;
    expect(
      energyTour(_car(batteryC: 0), [_north], []).recovered,
      lessThan(warm),
    );
    expect(
      energyTour(_car(available: 60), [_north], []).recovered,
      lessThan(warm),
    );
    const fast = EnergyStep(meters: 2000, seconds: 40, bearingDeg: 0);
    final braking = energyTour(_car(), [fast], []);
    // The final low-speed zone no longer supplies the whole 50 kW.
    expect(braking.recovered, closeTo(.65 * 641474.0983 / 3600000, 2e-6));
    expect(braking.recovered, lessThan(.65 * 50 * (40 / 3) / 3600));
    const pass = EnergyStep(
      meters: 10000,
      seconds: 600,
      bearingDeg: 0,
      riseMeters: -1000,
    );
    final descent = energyTour(_car(available: 1, capacity: 2), [pass], []);
    expect(descent.remaining, inInclusiveRange(1.9, 2));
  });

  test('a steep descent and braking share one recovery budget', () {
    const drop = EnergyStep(
      meters: 300,
      seconds: 10,
      bearingDeg: 0,
      riseMeters: -54,
    );
    final estimate = energyTour(_car(), [drop], []);
    expect(estimate.recovered, greaterThan(0));
    expect(estimate.recovered, lessThanOrEqualTo(.65 * 50 * 10 / 3600));
    final cold = energyTour(_car(batteryC: -5), [drop], []);
    expect(cold.recovered, lessThanOrEqualTo(.65 * 10 * 10 / 3600));
    expect(
      estimate.used,
      closeTo(estimate.traction - estimate.recovered, 1e-9),
    );
  });

  test(
    'fuel at idle and electric loads stay separate on petrol and diesel',
    () {
      const dwell = EnergyStep(
        meters: 1000,
        seconds: 50,
        bearingDeg: 0,
        stopSeconds: 120,
      );
      for (final diesel in [true, false]) {
        final car = _car(electric: false, diesel: diesel, auxiliaryKw: 1.2);
        final trip = energyTour(car, [dwell], []);
        final kwh = diesel ? 9.8 : 8.8;
        expect(trip.idle, closeTo(.7 * 120 / 3600, 1e-8));
        expect(trip.auxiliary, closeTo(1.2 * 170 / 3600 / (.2 * kwh), 1e-8));
        expect(
          trip.used,
          closeTo(trip.traction + trip.auxiliary + trip.idle, 1e-8),
        );
      }
    },
  );

  test(
    'missing inputs stay visible and implausible speeds fail the whole tour',
    () {
      const unknown = EnergyStep(meters: 1000, seconds: 50, bearingDeg: 180);
      final trip = energyTour(_car(), [_north], [unknown], windSpeedMps: 4);
      expect(trip.missingHeights, isTrue);
      expect(trip.missingWind, isTrue);
      for (final seconds in [0.0, 1.0, 10000.0, double.nan]) {
        final invalid = EnergyStep(
          meters: 1000,
          seconds: seconds,
          bearingDeg: 0,
        );
        expect(
          () => energyTour(_car(), [_north], [invalid]),
          throwsArgumentError,
        );
      }
      expect(
        () => energyTour(_car(available: 61), [_north], []),
        throwsArgumentError,
      );
    },
  );
}
