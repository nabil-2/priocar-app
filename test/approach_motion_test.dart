import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/approach_motion.dart';
import 'package:priobike/drive/auto_panel.dart';
import 'package:priobike/drive/lanes.dart';
import 'package:priobike/drive/phone_estimate.dart';
import 'package:priobike/drive/signals.dart';

final _lanes = LaneCatalog.fromJson({
  'lanes': [
    for (final id in [1, 2])
      [
        42,
        'junction',
        '$id',
        'in',
        'out',
        'group',
        10,
        53,
        10,
        52.9999,
        10,
        53.0001,
        10,
        53.0002,
      ],
  ],
}).lanes;
final _now = DateTime.utc(2026, 12, 21, 12);
DateTime _at(num seconds) =>
    _now.add(Duration(milliseconds: (seconds * 1000).round()));

// Green lasts 40 s, then 3 s amber, 46 s red, and 1 s red-amber.
History _cycle(int elapsed) {
  final events = <SignalEvent>[];
  for (int i = 3; i >= 0; i--) {
    final t = -elapsed - i * 90;
    events.add(SignalEvent(_at(t), Phase.green));
    if (t + 40 <= 0) events.add(SignalEvent(_at(t + 40), Phase.amber));
    if (t + 43 <= 0) events.add(SignalEvent(_at(t + 43), Phase.red));
    if (t + 89 <= 0) events.add(SignalEvent(_at(t + 89), Phase.prepare));
  }
  return History(events, _at(-5));
}

class _Trip {
  final motion = ApproachMotion();
  final History? history;
  final double? extraWait;
  _Trip([this.history, this.extraWait]);

  ApproachState fix(
    num t,
    double meters,
    double speed, {
    int lane = 0,
    bool hasSpeed = true,
    double accuracy = 3,
  }) {
    final a = Approach(_lanes[lane], meters);
    motion.update(
      approach: a,
      fix: _at(t),
      now: _at(t),
      kmh: speed,
      accuracy: accuracy,
      hasSpeed: hasSpeed,
      speedAccuracy: .2,
      history: history,
      extraWait: extraWait,
    );
    return motion.read(
      approach: a,
      now: _at(t),
      history: history,
      extraWait: extraWait,
    );
  }

  ApproachState steady() {
    for (int i = -4; i < 0; i++) {
      fix(i, 100 - i * 30 / 3.6, 30);
    }
    return fix(0, 100, 30);
  }

  ApproachState queue() {
    fix(0, 90, 0);
    fix(1, 90, 0);
    fix(2, 89, 9);
    fix(3, 86, 9);
    fix(4, 85, 0);
    expect(fix(5, 85, 0).queued, isFalse);
    fix(6, 84, 9);
    fix(7, 81, 9);
    fix(8, 80, 0);
    return fix(9, 80, 0);
  }
}

Map<String, Object> _panel(History h, ApproachState state) => autoPanel(
  h,
  _now,
  meters: state.meters,
  accuracy: 3,
  kmh: 30,
  cap: 30,
  freshFix: true,
  motion: state,
);

void main() {
  test('a learned queue changes red waiting time, never the light itself', () {
    final red = _cycle(70);
    final normal = _Trip(red).steady();
    final queued = _Trip(red, 5).steady();
    expect(queued.arrival?.seconds, normal.arrival?.seconds);
    expect(queued.arrival?.waitSeconds, 13);
    expect(_panel(red, queued)['seconds'], _panel(red, normal)['seconds']);
    expect(_panel(red, queued)['kmh'], _panel(red, normal)['kmh']);
    expect(
      _Trip(_cycle(85), 8).steady().arrival?.status,
      ArrivalStatus.borderline,
    );
    expect(_Trip(_cycle(20), 8).steady().arrival?.status, ArrivalStatus.fits);
    expect(_Trip(red, -5).steady().arrival?.waitSeconds, 8);
  });
  test('steady driving can be confirmed up to 100 km/h', () {
    for (final speed in [71.0, 87.0, 100.0, 101.0]) {
      final trip = _Trip(_cycle(20));
      for (var t = -4; t < 0; t++) {
        trip.fix(t, 100 - t * speed / 3.6, speed);
        trip.motion.checkSpeed(speed);
      }
      final observed = trip.fix(0, 100, speed);
      expect(observed.steady, speed <= 100);
      expect(observed.arrival != null, speed <= 100);
    }
  });

  test(
    'vehicle speed replaces missing GPS speed accuracy but never advances a fix',
    () {
      final motion = ApproachMotion();
      final history = _cycle(70);
      final approach = Approach(_lanes.first, 100);
      ApproachState read() =>
          motion.read(approach: approach, now: _now, history: history);
      for (var i = -4; i <= 0; i++) {
        motion.update(
          approach: Approach(_lanes.first, 100 - i * 30 / 3.6),
          fix: _at(i),
          now: _at(i),
          kmh: 30,
          accuracy: 3,
          hasSpeed: true,
          speedAccuracy: double.nan,
          vehicleSpeed: true,
          history: history,
        );
      }
      expect(read().arrival?.status, ArrivalStatus.stop);
      motion.checkSpeed(0);
      expect(read().arrival, isNull);
      expect(read().steady, isFalse);
      expect(read().stoppedSince, isNull);
      expect(read().fix, _now);
      motion.checkSpeed(null);
      expect(read().fix, isNull);
    },
  );

  test('two actual advances and stops replace speeds on phone and car', () {
    final trip = _Trip();
    final state = trip.queue();
    expect(state.queued, isTrue);
    expect(state.steady, isFalse);
    expect(state.arrival, isNull);
    final red = _cycle(70);
    expect(_panel(red, state), {'signal': 'red', 'queueMetres': 80});
    final phone = estimateForPhone(
      history: red,
      now: _now,
      meters: 80,
      accuracy: 3,
      kmh: 2,
      cap: 30,
      freshFix: true,
      band: const SpeedBand(12, 18),
      unavailable: '',
      motion: state,
    );
    expect(phone.speedText, isNull);
    expect(phone.referenceText, '2 km/h');
    expect(phone.detail, contains('Stockender Verkehr'));
    for (int i = 0; i < 6; i++) {
      expect(trip.fix(10 + i, 77 - 5.0 * i, 18).queued, isTrue);
    }
    final moving = trip.fix(16, 47, 18);
    expect(moving.queued, isFalse);
    expect(moving.steady, isTrue);
  });

  test(
    'drift, repeated timestamps and isolated speed spikes cannot create a queue',
    () {
      final trip = _Trip();
      for (int i = 0; i < 5; i++) {
        final t = i * 4;
        trip.fix(t, 90, 0);
        trip.fix(t + 1, 90, 0);
        trip.fix(t + 2, 86, 8);
        trip.fix(t + 2, 85, 8);
        expect(trip.fix(t + 3, 84, 0).queued, isFalse);
      }
      expect(trip.fix(20, 83, 0).queued, isFalse);
    },
  );

  test(
    'lane changes even on the same stream and unreliable fixes discard the queue',
    () {
      final trip = _Trip();
      trip.queue();
      expect(trip.fix(10, 80, 0, lane: 1).queued, isFalse);
      trip.queue();
      expect(trip.fix(12, 80, 0).queued, isFalse);
      trip.queue();
      expect(trip.fix(10, 80, 0, hasSpeed: false).stoppedSince, isNull);
      trip.queue();
      expect(trip.fix(10, 80, 0, accuracy: 13).queued, isFalse);
    },
  );

  test(
    'actual speed arrival uses buffered window, not red countdown or speed bound',
    () {
      final red = _cycle(70);
      final state = _Trip(red).steady();
      final prediction = state.arrival!;
      expect(prediction.seconds, 12);
      expect(prediction.earliest, closeTo(11.28, .001));
      expect(prediction.latest, closeTo(12.72, .001));
      expect(prediction.status, ArrivalStatus.stop);
      expect(prediction.waitSeconds, 8);
      expect(_panel(red, state)['arrival'], 'stop');
      final near = _cycle(82); // green starts in 8 s, with +4 s guard
      expect(_Trip(near).steady().arrival?.status, ArrivalStatus.borderline);
      final fits = _cycle(85);
      expect(_Trip(fits).steady().arrival?.status, ArrivalStatus.fits);
      final green = _cycle(30);
      final late = _Trip(green).steady();
      final panel = _panel(green, late);
      expect(panel['seconds'], 13); // includes amber starting in 10 s
      expect(panel['arrival'], 'stop');
      expect(late.arrival?.waitSeconds, isNull);
      expect(_Trip(_cycle(20)).steady().arrival?.status, ArrivalStatus.fits);
    },
  );

  test(
    'neutral on lost timing, unreliable data, stopping and speed change',
    () {
      final h = _cycle(20);
      final trip = _Trip(h);
      expect(trip.steady().arrival, isNotNull);
      final a = Approach(_lanes.first, 100);
      expect(
        trip.motion.read(approach: a, now: _now, history: null).arrival,
        isNull,
      );
      expect(
        trip.motion.read(approach: a, now: _now, history: _cycle(85)).arrival,
        isNull,
      );
      expect(
        trip.motion.read(approach: a, now: _at(2.3), history: h).steady,
        isFalse,
      );
      expect(trip.fix(.5, 96, 23).arrival, isNull);
      expect(trip.fix(1, 94, 0).arrival, isNull);
      expect(_Trip().steady().arrival, isNull);
    },
  );
}
