import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/approach_motion.dart';
import 'package:priobike/drive/green_chime.dart';
import 'package:priobike/drive/lanes.dart';
import 'package:priobike/drive/signals.dart';

final _lanes = LaneCatalog.fromJson({
  'lanes': [
    for (final stream in [42, 43])
      [
        stream,
        'junction',
        'link',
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
SignalEvent _event(num t, Phase phase) => SignalEvent(_at(t), phase);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('priocar/device');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  late GreenChime chime;

  setUp(() {
    chime = GreenChime();
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  void update(
    num t,
    List<SignalEvent>? events, {
    bool enabled = true,
    bool queued = false,
    num? stop = -10,
    num? fix,
    int? lane = 0,
    double meters = 18,
    num? checked,
  }) {
    chime.update(
      enabled: enabled,
      motion: ApproachState(
        lane: lane == null ? null : _lanes[lane],
        stoppedSince: stop == null ? null : _at(stop),
        fix: _at(fix ?? t),
        meters: meters,
        queued: queued,
      ),
      history: events == null ? null : History(events, _at(checked ?? t)),
      now: _at(t),
    );
  }

  final red = [_event(-20, Phase.red)];
  final prepare = [...red, _event(-2, Phase.prepare)];
  final green = [...prepare, _event(-1, Phase.green)];

  test(
    'one reminder for red, prepare, green across simultaneous refreshes',
    () {
      update(-5, red);
      update(-2, prepare);
      update(0, green);
      update(0, green);
      update(1, green);
      expect(calls.single.method, 'greenChime');
      expect(calls.single.arguments, _at(.5).millisecondsSinceEpoch);
      // Waiting through another cycle does not constitute a new stop.
      final second = [_event(40, Phase.red)];
      update(50, second);
      update(53, [...second, _event(52, Phase.green)]);
      expect(calls, hasLength(1));
      final third = [_event(84, Phase.red)];
      update(88, third, stop: 85);
      update(91, [...third, _event(90, Phase.green)], stop: 85);
      expect(calls, hasLength(2));
    },
  );

  test(
    'waits for a post-switch stationary fix, without replaying old green',
    () {
      update(-4, red);
      update(0, green, fix: -1.3);
      expect(calls, isEmpty);
      update(.4, green, checked: 0);
      expect(calls, hasLength(1));
      chime = GreenChime();
      update(-4, red);
      update(0, green, fix: -1.3);
      update(.4, green, stop: null);
      expect(calls, hasLength(1));
    },
  );

  test(
    'fresh request time cannot make an old or disconnected switch current',
    () {
      update(0, green); // first sample
      update(-4, red);
      update(2, green); // event is already three seconds old
      update(-4, red);
      update(0, [_event(-12, Phase.red), _event(-1, Phase.green)]);
      update(-4, red);
      update(0, [...red, _event(-5, Phase.prepare), _event(-1, Phase.green)]);
      update(-7, red);
      update(0, green);
      update(-4, red);
      update(-2, null);
      update(0, green);
      update(-4, red);
      update(0, [...red, _event(-6, Phase.green)]);
      expect(calls, isEmpty);
    },
  );

  test(
    'no timer, movement, queue, stale fix, lane switch or opt-out can ring',
    () {
      update(-4, red);
      update(0, red); // even a new poll still reports red
      update(-4, red, enabled: false);
      update(0, green);
      update(-4, red);
      update(0, green, enabled: false);
      update(-4, red);
      update(0, green, queued: true);
      update(-4, red);
      update(0, green, stop: null);
      update(-4, red);
      update(0, green, lane: null);
      update(-4, red);
      update(0, green, lane: 1);
      update(-4, red);
      update(0, green, meters: 80);
      update(-4, red);
      update(0, green, fix: -2);
      update(-4, red, stop: -5);
      update(0, green, stop: -5);
      update(-4, red);
      update(0, green, stop: -3);
      expect(calls, isEmpty);
    },
  );

  test('native sound errors are consumed once and never retried', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      throw PlatformException(code: 'unavailable');
    });
    update(-4, red);
    update(0, [...red, _event(-.5, Phase.green)]);
    await Future<void>.delayed(Duration.zero);
    update(.5, [...red, _event(-.5, Phase.green)]);
    expect(calls, hasLength(1));
  });
}
