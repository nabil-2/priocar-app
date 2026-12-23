import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/signal_monitor.dart';
import 'package:priobike/drive/signals.dart';

// Each request can finish independently of the push subscription, including
// after its lane has gone away. Timers and event times share one fake clock.
class _Feed {
  _Feed(this.tester);
  final WidgetTester tester;
  final loads = <int>[];
  final pending = <Completer<History>>[];
  final subscriptions = <int>[];
  final sockets = <StreamController<Map<String, dynamic>>>[];
  final changes = <History?>[];
  int ticks = 0;
  bool loseFix = false;

  late final SignalMonitor monitor = SignalMonitor(
    clock: () => now,
    load: (stream) {
      loads.add(stream);
      pending.add(Completer<History>());
      return pending.last.future;
    },
    subscribe: (stream) {
      subscriptions.add(stream);
      sockets.add(StreamController<Map<String, dynamic>>.broadcast(sync: true));
      return sockets.last.stream;
    },
    onChange: changes.add,
    onTick: () {
      ticks++;
      if (loseFix) monitor.reset();
    },
  );

  DateTime get now => tester.binding.clock.now().toUtc();
  DateTime ago(int ms) => now.subtract(Duration(milliseconds: ms));
  Future<void> advance([int ms = 0]) => tester.pump(Duration(milliseconds: ms));

  History red({int age = 12000}) =>
      History([SignalEvent(ago(age), Phase.red)], now);

  Map<String, dynamic> row(int code, {int age = 0, int lag = 0}) => {
    'phenomenonTime': ago(age).toIso8601String(),
    'resultTime': ago(age - lag).toIso8601String(),
    'result': code,
  };

  Future<void> resolve(History result) {
    pending.last.complete(result);
    return advance();
  }

  Future<void> failRequest() {
    pending.last.completeError(TimeoutException('Signal feed unavailable'));
    return advance();
  }
}

void _test(String name, Future<void> Function(_Feed) run) {
  testWidgets(name, (tester) async {
    final feed = _Feed(tester);
    try {
      await run(feed);
    } finally {
      feed.monitor.dispose();
      for (final socket in feed.sockets) {
        unawaited(socket.close());
      }
    }
  });
}

void main() {
  _test('conflicting push after a snapshot also needs a fresh poll', (f) async {
    f.monitor.watch(2421);
    final green = History([SignalEvent(f.now, Phase.green)], f.now);
    await f.resolve(green);
    await f.advance(500);
    final push = f.sockets.single;
    push.add(f.row(3, age: 500));
    expect(f.changes, [green]);
    push.add(f.row(1, age: 500));
    expect(f.changes, [green, null]);
    await f.resolve(green); // request made before the disagreement
    expect(f.changes, [green, null]);
    await f.advance(500);
    final confirmed = f.red(age: 1000);
    await f.resolve(confirmed);
    expect(f.changes, [green, null, confirmed]);
  });

  _test('fallback polls every 500 ms without overlapping loads', (f) async {
    f.monitor.watch(2421);
    expect(f.loads, [2421]);
    await f.resolve(f.red());
    await f.advance(499);
    f.monitor.watch(2421);
    expect(f.loads, hasLength(1));
    await f.advance(1);
    expect(f.loads, [2421, 2421]);
    await f.advance(1500);
    expect(f.ticks, 4);
    expect(f.loads, hasLength(2));
    expect(f.subscriptions, [2421]);
    await f.resolve(f.red());
    await f.advance(500);
    expect(f.loads, hasLength(3));
  });

  _test('push and SUBACK keep the 500 ms HTTP cadence', (f) async {
    f.monitor.watch(2421);
    final push = f.sockets.single;
    push.add({});
    expect(f.changes, isEmpty);
    final first = f.red();
    await f.resolve(first);
    await f.advance(250);
    push.add({});
    expect(f.changes.single, same(first));
    push.add(f.row(3));
    final green = f.changes.last!;
    expect(green.events.map((e) => e.phase), [Phase.red, Phase.green]);
    expect(green.checked, f.now);
    await f.advance(249);
    expect(f.loads, hasLength(1));
    await f.advance(1);
    expect(f.ticks, 1);
    expect(f.loads, hasLength(2));
    final confirmed = History(green.events, f.now);
    await f.resolve(confirmed);
    expect(f.changes.last, same(confirmed));
    await f.advance(499);
    expect(f.loads, hasLength(2));
    await f.advance(1);
    expect(f.loads, hasLength(3));
    await f.advance(1000);
    expect(f.ticks, 4);
    expect(f.loads, hasLength(3));
  });

  _test('disconnect keeps REST and retries after 5 s then 10 s', (f) async {
    f.monitor.watch(2421);
    f.sockets.single.add({});
    await f.resolve(f.red());
    unawaited(f.sockets.single.close());
    await f.advance(500);
    expect(f.loads, hasLength(2));
    await f.advance(4499);
    expect(f.subscriptions, hasLength(1));
    await f.advance(1);
    expect(f.subscriptions, hasLength(2));
    f.sockets.last.addError(StateError('Broker lost'));
    await f.advance();
    await f.advance(9999);
    expect(f.subscriptions, hasLength(2));
    await f.advance(1);
    expect(f.subscriptions, hasLength(3));
    f.sockets.last.add(f.row(3));
    expect(f.changes.last!.last.phase, Phase.green);
    unawaited(f.sockets.last.close());
    await f.advance(5000);
    expect(f.subscriptions, [2421, 2421, 2421, 2421]);
  });

  _test('REST backs off to 8 s and resets after success', (f) async {
    f.monitor.watch(2421);
    f.sockets.single.add({});
    for (final ms in [1000, 2000, 4000, 8000, 8000]) {
      final count = f.loads.length;
      await f.failRequest();
      expect(f.changes.last, isNull);
      await f.advance(ms - 1);
      expect(f.loads, hasLength(count));
      await f.advance(1);
      expect(f.loads, hasLength(count + 1));
    }
    await f.resolve(f.red());
    final count = f.loads.length;
    await f.advance(500);
    expect(f.loads, hasLength(count + 1));
    await f.failRequest();
    await f.advance(1000);
    expect(f.loads, hasLength(count + 2));
  });

  _test('late REST replies and errors preserve a newer push', (f) async {
    f.monitor.watch(2421);
    final older = f.red();
    final push = f.sockets.single;
    push.add(f.row(3));
    final green = f.changes.single;
    await f.advance(400);
    await f.resolve(older);
    expect(f.changes.single, same(green));
    await f.advance(1600);
    push.add(f.row(2));
    final amber = f.changes.last!;
    expect(amber.last.phase, Phase.amber);
    await f.failRequest();
    expect(f.changes, [green, amber]);
  });

  _test(
    'a fresh change can repair a failed snapshot without losing prior cycles',
    (f) async {
      f.monitor.watch(2421);
      final red = f.red();
      await f.resolve(red);
      await f.advance(500);
      await f.failRequest();
      expect(f.changes.last, isNull);
      f.sockets.single.add(f.row(3));
      final events = f.changes.last!.events;
      expect(events.length, 2);
      expect(events.first, same(red.last));
      expect(events.last.phase, Phase.green);
    },
  );

  _test('conflicting phases at the same instant need a fresh poll', (f) async {
    f.monitor.watch(2421);
    final push = f.sockets.single;
    final initial = f.row(3);
    push.add(initial);
    final green = f.changes.single!;
    expect(green.last.phase, Phase.green);
    await f.advance(250);
    await f.resolve(f.red(age: 250));
    expect(f.changes, [green, null]);
    push.add(initial);
    expect(f.changes, [green, null]);
    await f.advance(250);
    expect(f.loads, hasLength(2));
    final recovered = f.red(age: 100);
    await f.resolve(recovered);
    expect(f.changes, [green, null, recovered]);
  });

  _test('invalid, late or duplicate pushes cannot refresh a phase', (f) async {
    f.monitor.watch(2421);
    final first = f.red();
    await f.resolve(first);
    final push = f.sockets.single;
    for (final row in [
      f.row(3, age: 8001),
      f.row(4, age: 5000),
      f.row(3, age: -1),
      f.row(3, age: 7000, lag: 9000),
      f.row(3, lag: 2001),
      f.row(3)..['resultTime'] = 'invalid',
      f.row(3)..remove('phenomenonTime'),
    ]) {
      push.add(row);
    }
    expect(f.changes.single, same(first));
    final latest = f.row(3);
    push.add(latest);
    final green = f.changes.last!;
    await f.advance(500);
    push.add(latest);
    push.add(f.row(1, age: 500)); // same instant, conflicting phase
    push.add(f.row(2, age: 750));
    expect(f.changes, [first, green]);
    expect(green.checked, f.ago(500));
  });

  _test('push history is bounded and restarts after a stale gap', (f) async {
    f.monitor.watch(2421);
    final previous = History([
      for (var i = 24; i > 0; i--) SignalEvent(f.ago(i * 1000), Phase.red),
    ], f.now);
    await f.resolve(previous);
    final push = f.sockets.single;
    push.add(f.row(3));
    final green = f.changes.last!;
    expect(green.events, hasLength(24));
    expect(green.events.first, same(previous.events[1]));
    await f.advance(9000);
    expect(green.fresh(f.now), isFalse);
    push.add(f.row(1));
    expect(f.changes.last!.events.single.phase, Phase.red);
  });

  _test('a stale response cannot revive an expired pushed phase', (f) async {
    f.monitor.watch(2421);
    f.sockets.single.add(f.row(3));
    await f.advance(9000);
    await f.resolve(f.red());
    expect(f.changes, hasLength(2));
    expect(f.changes.last, isNull);
  });

  _test('lane change, reset and dispose isolate in-flight results', (f) async {
    f.monitor.watch(0);
    expect(f.loads, isEmpty);
    f.monitor.watch(2421);
    f.monitor.watch(2422);
    expect(f.sockets.first.hasListener, isFalse);
    f.monitor.reset();
    f.monitor.watch(2421);
    expect(f.subscriptions, [2421, 2422, 2421]);
    f.pending.first.complete(f.red());
    f.pending[1].completeError(StateError('Old lane'));
    f.sockets.first.add(f.row(3));
    await f.advance();
    expect(f.changes, isEmpty);
    f.monitor.dispose();
    expect(f.sockets.every((s) => !s.hasListener), isTrue);
    await f.resolve(f.red());
    f.monitor.watch(2423);
    await f.advance(10000);
    expect(f.loads, [2421, 2422, 2421]);
    expect(f.ticks, 0);
    expect(f.changes, isEmpty);
  });

  _test('an expired fix during onTick cancels the very next poll', (f) async {
    f.monitor.watch(2421);
    await f.resolve(f.red());
    f.loseFix = true;
    await f.advance(10000);
    expect(f.loads, [2421]);
    expect(f.ticks, 1);
    expect(f.sockets.single.hasListener, isFalse);
  });
}
