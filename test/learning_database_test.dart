import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/reports.dart';
import 'package:priobike/drive/lanes.dart';
import 'package:priobike/drive/signals.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'report_learning_test.dart' show cycle, day, lane, observe;

const _channel = MethodChannel('priocar/learning');
const _key = 'junctionLearning.v1';

Future<TripReports> _open() async {
  final reports = TripReports(
    learningDatabase: _channel,
    clock: () => day(260),
  );
  addTearDown(reports.dispose);
  await reports.ready;
  return reports;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> calls;
  late Object? Function(MethodCall) respond;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    calls = [];
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      return respond(call);
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  test('an out-of-range cycle cannot block later SQLite writes', () async {
    respond = (call) {
      if (call.method == 'open') return true;
      if (call.method == 'page') return [];
      if (call.method == 'append') {
        final row = (call.arguments as List).single as List;
        final cycle = row.last as int?;
        if (cycle != null && (cycle <= 0 || cycle > 300)) {
          throw PlatformException(code: 'learning');
        }
      }
      return null;
    };
    final reports = await _open();
    final t = day(1);
    final events = [
      for (final seconds in [800, 400, 0])
        SignalEvent(t.subtract(Duration(seconds: seconds)), Phase.green),
    ];
    for (final seconds in [0, 10]) {
      final now = t.add(Duration(seconds: seconds));
      reports.observe(
        now,
        accuracy: 3,
        kmh: 20,
        approach: Approach(lane, 50),
        history: History([
          ...events,
          if (seconds > 0) SignalEvent(now, Phase.amber),
        ], now),
      );
    }
    reports.learning.clear();
    await reports.settled;
    expect(reports.learning.failed, isFalse);
    expect(calls.last.method, 'clear');
  });

  test(
    'migrates v1, pages by row ID and persists toggles and both clears',
    () async {
      // Split a validated correction between SQL pages. Deleted rows can leave
      // gaps, so a page's length is deliberately different from its final ID.
      final rows = <List<Object?>>[
        for (int i = 2; i <= 506; i++)
          ['$i', 'A', '1', '2', 4, 0, 1, 20000, 4.0, null, 70],
        for (int i = 0; i < 8; i++)
          ['1', 'A', '1', '2', 4, 0, 1, 20000 + i, 4.0, i < 4 ? null : 3.0, 70],
      ];
      final source = {'enabled': true, 'rows': rows};
      SharedPreferences.setMockInitialValues({
        _key: jsonEncode(source),
        'other': 'keep',
      });
      final prefs = await SharedPreferences.getInstance();
      final pendingDuringReads = <bool>[];
      respond = (call) {
        if (call.method == 'open') return true;
        if (call.method != 'page') return null;
        pendingDuringReads.add(prefs.containsKey(_key));
        return switch (call.arguments) {
          0 => [
            for (int i = 0; i < 512; i++) [i + 10, ...rows[i]],
          ],
          521 => [
            [600, ...rows.last],
          ],
          600 => [],
          _ => throw PlatformException(code: 'bad-cursor'),
        };
      };
      final reports = await _open();
      final learning = reports.learning;
      expect(calls.first.method, 'open');
      expect(calls.first.arguments, source);
      expect(calls.skip(1).map((c) => c.arguments), [0, 521, 600]);
      expect(pendingDuringReads, [true, true, true]);
      expect(prefs.containsKey(_key), isFalse);
      expect(prefs.getString('other'), 'keep');
      expect(learning.failed, isFalse);
      expect(learning.loaded, isTrue);
      expect(learning.enabled, isTrue);
      expect(learning.junctions, hasLength(506));
      expect(learning.junctions.first.visits, 8);
      final t = day(260);
      expect(reports.correction(lane, cycle(t), t), const Duration(seconds: 4));

      calls.clear();
      learning.setEnabled(false);
      expect(reports.correction(lane, cycle(t), t), isNull);
      learning.clear('1');
      expect(learning.junctions, hasLength(505));
      learning.setEnabled(true);
      expect(reports.correction(lane, cycle(t), t), isNull);
      learning.clear();
      await reports.settled;
      expect(learning.junctions, isEmpty);
      expect(learning.enabled, isTrue);
      expect(calls.map((c) => (c.method, c.arguments)), [
        ('enabled', false),
        ('clear', '1'),
        ('enabled', true),
        ('clear', null),
      ]);

      calls.clear();
      respond = (call) => call.method == 'open' ? true : [];
      final again = await _open();
      expect(calls.first.arguments, {'enabled': true, 'rows': []});
      expect(again.learning.enabled, isTrue);
      expect(again.learning.junctions, isEmpty);
    },
  );

  test(
    'failed load leaves v1 intact and blocks writes until a clean reopen',
    () async {
      const row = ['1', 'A', '1', '2', 4, 0, 1, 20000, 4.0, null, 70];
      final source = jsonEncode({
        'enabled': true,
        'rows': [row],
      });
      SharedPreferences.setMockInitialValues({_key: source});
      final prefs = await SharedPreferences.getInstance();
      var interrupted = true;
      respond = (call) {
        if (call.method == 'open') return true;
        if (call.arguments == 0) {
          return [
            [14, ...row],
          ];
        }
        if (interrupted) throw PlatformException(code: 'learning');
        return [];
      };
      final first = await _open();
      expect(first.learning.failed, isTrue);
      expect(first.learning.loaded, isFalse);
      expect(first.learning.enabled, isFalse);
      expect(first.learning.junctions, isEmpty);
      first.learning.setEnabled(true);
      first.learning.clear('1');
      first.learning.clear();
      await first.settled;
      expect(calls.map((c) => c.method), ['open', 'page', 'page']);
      expect(prefs.getString(_key), source);

      interrupted = false;
      final second = await _open();
      expect(calls[3].arguments, jsonDecode(source));
      expect(second.learning.failed, isFalse);
      expect(second.learning.junctions.single.measured, 1);
      expect(prefs.containsKey(_key), isFalse);
    },
  );

  test('a failed append retries before a later deletion', () async {
    var attempts = 0;
    respond = (call) {
      if (call.method == 'open') return true;
      if (call.method == 'page') return [];
      if (call.method == 'append' && ++attempts == 1) {
        throw PlatformException(code: 'learning');
      }
      return null;
    };
    final reports = await _open();
    calls.clear();
    observe(reports, 0, 4);
    await reports.settled;
    expect(reports.learning.failed, isTrue);
    reports.learning.clear('1');
    await reports.settled;
    expect(calls.map((c) => c.method), ['append', 'append', 'clear']);
    expect(calls[1].arguments, calls.first.arguments);
    final row = (calls.first.arguments as List).single as List;
    expect(row.take(7), ['1', 'A', '1', '2', 4, 0, 1]);
    expect(row.skip(8), [4.0, null, 70]);
    expect(calls.last.arguments, '1');
    expect(reports.learning.failed, isFalse);
    expect(reports.learning.junctions, isEmpty);
  });
}
