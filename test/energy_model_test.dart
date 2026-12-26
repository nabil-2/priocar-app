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
  test('level road, kinetic energy, auxiliaries and final braking balance', () {
    final trip = energyTour(_car(auxiliaryKw: 1.2), [_north], []);
    const kinetic = .5 * 1600 * 20 * 20;
    const road = (1600 * 9.81 * .011 + .5 * 1.225 * .65 * 20 * 20) * 1000;
    expect(trip.traction, closeTo((kinetic + road) / 3600000 / .88, 1e-8));
    expect(trip.recovered, closeTo(.65 * kinetic / 3600000, 1e-8));
    expect(trip.auxiliary, closeTo(1.2 * 50 / 3600, 1e-8));
    expect(trip.idle, 0);
    expect(
      trip.used,
      closeTo(trip.traction + trip.auxiliary - trip.recovered, 1e-8),
    );
    expect(trip.minimum, closeTo(trip.remaining - trip.recovered, 1e-8));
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
    expect(stopped.recovered, closeTo(2 * rolling.recovered, 1e-8));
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
    expect(braking.recovered, closeTo(.65 * 50 * 25 / 3600, 1e-8));
    const pass = EnergyStep(
      meters: 10000,
      seconds: 600,
      bearingDeg: 0,
      riseMeters: -1000,
    );
    final descent = energyTour(_car(available: 1, capacity: 2), [pass], []);
    expect(descent.remaining, inInclusiveRange(1.9, 2));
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
