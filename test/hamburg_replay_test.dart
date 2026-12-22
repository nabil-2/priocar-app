import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/auto_panel.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/forecast.dart';
import 'package:priobike/drive/lanes.dart';
import 'package:priobike/drive/signals.dart';

// Traffic Lights Data Hamburg, Freie und Hansestadt Hamburg, Landesbetrieb
// Straßen, Brücken und Gewässer. Datenlizenz Deutschland – Namensnennung 2.0
// https://www.govdata.de/dl-de/by-2-0
// https://tld.iot.hamburg.de/v1.1/Datastreams(2421)/Observations
// Controller times converted to seconds relative to the snapshot, oldest first.
final _snapshot = DateTime.utc(2026, 12, 22, 5, 27, 13);
const _changes = <(int, int)>[
  (-738, 1),
  (-702, 4),
  (-700, 3),
  (-561, 2),
  (-558, 1),
  (-521, 4),
  (-520, 3),
  (-471, 2),
  (-468, 1),
  (-431, 4),
  (-430, 3),
  (-381, 2),
  (-378, 1),
  (-342, 4),
  (-341, 3),
  (-200, 2),
  (-197, 1),
  (-161, 3), // No red-amber observation preceded this green.
  (-110, 2),
  (-107, 1),
  (-72, 4),
  (-70, 3),
  (-21, 2),
  (-18, 1),
];

DateTime _at(int seconds) => _snapshot.add(Duration(seconds: seconds));

class _Replay extends Drive {
  @override
  DateTime now = _snapshot;

  void observe(List<(int, int)> changes, {int at = 0}) {
    now = _at(at);
    history = History([
      for (final (offset, code) in changes)
        SignalEvent(_at(offset), Phase.parse(code)),
    ], now);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('priocar/device');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final catalog = LaneCatalog.fromJson({
    'names': {'256': 'Willy-Brandt-Straße/Kleiner Burstah'},
    'lanes': [
      [
        2421,
        '256',
        '5',
        '11',
        '6',
        'K2',
        9.9884062,
        53.5473703,
        9.9881862,
        53.5474036,
        9.9886255,
        53.5473364,
        9.9894429,
        53.547232,
      ],
    ],
  });
  late _Replay d;
  setUp(() {
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    d = _Replay()
      ..demo = true
      ..approach = Approach(catalog.lanes.first, 70)
      ..cap = 30
      ..accuracy = 3
      ..kmh = 30;
  });
  tearDown(() {
    d.dispose();
    messenger.setMockMethodCallHandler(channel, null);
  });

  void expectReferenceOnly() {
    final estimate = d.phoneEstimate;
    expect(estimate.speedText, isNull);
    expect(estimate.referenceText, '30 km/h');
  }

  // Drive suppresses demo data on the real car channel. Exercise the pure
  // Android Auto calculation with a fresh position at the same stop line.
  Map<String, Object> panel() => autoPanel(
    d.history,
    d.now,
    meters: d.approach!.meters,
    accuracy: d.accuracy,
    kmh: d.kmh,
    cap: d.cap,
    freshFix: true,
  );

  test(
    '2421 Android Auto expires the recovered red at the earliest switch',
    () {
      d.observe(_changes);
      expect(panel(), {
        'signal': 'red',
        'seconds': 20,
        'bound': 'max',
        'kmh': 11,
        'uncertain': true,
      });

      // Recent red waits span 36–38 s. Re-poll the unchanged feed to isolate
      // the phase expiry from the shorter data freshness timeout.
      d.observe(_changes, at: 17);
      expect(panel()['seconds'], 3);
      d.now = _at(18);
      expect(d.history!.fresh(d.now), isTrue);
      expect(panel(), isEmpty);
    },
  );

  test(
    '2421 red retains an uncertain phone estimate despite a missing phase',
    () {
      d.observe(_changes);
      expect(d.history!.fresh(d.now), isTrue);
      expect(d.current!.last.phase, Phase.red);
      expect(d.speed, isNull);
      final prediction = forecast(d.current!, d.now)!;
      expect(prediction.uncertain, isTrue);
      final delay = prediction.transition!.difference(d.now);
      expect(delay.inMicroseconds, inInclusiveRange(19000000, 20000000));
      final estimate = d.phoneEstimate;
      expect(estimate.uncertain, isTrue);
      expect(estimate.detail, contains('Grün'));
      final average = estimate.kmh!;
      expect(average.low, average.high);
      expect(estimate.speedText, contains('${average.low} km/h'));

      // The next green was observed at +20 s. Amber followed 49 s later, also the
      // length of the shortest preceding green in this sample.
      final meters = d.approach!.meters;
      final error = d.accuracy + 3;
      for (final distance in [meters - error, meters, meters + error]) {
        final arrival = distance * 3.6 / average.low;
        expect(arrival, inExclusiveRange(20, 20 + 49));
      }
    },
  );

  test('2421 five seconds into the next green still shows uncertainty', () {
    d.observe([..._changes, (19, 4), (20, 3)], at: 25);
    expect(d.current!.last.phase, Phase.green);
    expect(d.speed, isNull);
    final estimate = d.phoneEstimate;
    expect(estimate.uncertain, isTrue);
    final band = estimate.kmh!;
    expect(band.low, greaterThan(0));
    expect(band.high, greaterThan(band.low));
    expect(band.high, lessThanOrEqualTo(d.cap));
    expect(estimate.speedText, contains('${band.label} km/h'));
  });

  test('a missed refresh leaves only the speed reference while red', () {
    d.observe(_changes);
    expect(d.phoneEstimate.speedText, isNotNull);
    d.now = _at(9);
    expect(d.current, isNull);
    expect(panel(), isEmpty);
    expectReferenceOnly();
  });

  test('a fresh poll cannot revive a 100-second-old red observation', () {
    d.observe(_changes, at: 82);
    expect(d.history!.checked, d.now);
    expect(d.current, isNull);
    expectReferenceOnly();
  });

  test('without any observations the phone still shows a speed reference', () {
    expect(d.history, isNull);
    expectReferenceOnly();
  });

  test('a fresh phase alone gives no forecast on either red or green', () {
    d.observe([_changes.last]);
    expect(d.current!.last.phase, Phase.red);
    expectReferenceOnly();
    d.observe([_changes.last, (19, 4), (20, 3)], at: 25);
    expect(d.current!.last.phase, Phase.green);
    expectReferenceOnly();
  });
}
