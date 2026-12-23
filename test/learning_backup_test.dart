import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/reports.dart';

import 'report_learning_test.dart' show cycle, day, lane, observe;

const _database = MethodChannel('priocar/learning');
const _files = MethodChannel('priocar/learning-files');
const _key = 'junctionLearning.v1';

List<Object?> _row(int date, {double error = 4, String junction = '1'}) => [
  junction,
  'A',
  '1',
  '2',
  4,
  0,
  1,
  date,
  error,
  null,
  70,
];

String _file(List<Object?> rows) =>
    jsonEncode({'format': 'priocar.learning', 'version': 1, 'rows': rows});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final storage = <String, String>{};
  final calls = <String>[];
  String? written;
  FutureOr<String?> incoming;
  bool? writeResult;
  PlatformException? fileError;
  Future<bool> Function()? save;

  setUp(() {
    storage.clear();
    calls.clear();
    incoming = written = null;
    writeResult = true;
    fileError = null;
    save = null;
    messenger.setMockMethodCallHandler(_files, (call) async {
      calls.add(call.method);
      if (fileError case final error?) throw error;
      if (call.method == 'read') return incoming;
      expect(call.method, 'write');
      written = call.arguments as String;
      return writeResult;
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(_files, null);
    messenger.setMockMethodCallHandler(_database, null);
  });

  Future<TripReports> open({bool native = false}) async {
    final reports = TripReports(
      clock: () => day(40),
      learningDatabase: native ? _database : null,
      read: (key) async => storage[key],
      write: (key, value) async {
        if (key == _key && save != null && !await save!()) return false;
        storage[key] = value;
        return true;
      },
    );
    addTearDown(reports.dispose);
    await reports.ready;
    expect(reports.learning.loaded, isTrue);
    return reports;
  }

  test(
    'retry rebuilds the learning index after a committed merge failed to reload',
    () async {
      final old = _row(19800);
      var merged = false, fail = true;
      messenger.setMockMethodCallHandler(_database, (call) async {
        switch (call.method) {
          case 'open':
            return true;
          case 'merge':
            if (merged) return 0;
            merged = true;
            return 1;
          case 'page':
            if (!merged || call.arguments != 0) return [];
            if (fail) throw PlatformException(code: 'learning');
            return [
              [42, ...old],
            ];
          default:
            throw StateError('Unexpected database write');
        }
      });
      final learning = (await open(native: true)).learning;
      incoming = _file([old]);
      await expectLater(
        learning.importBackup(),
        throwsA(isA<PlatformException>()),
      );
      expect(learning.junctions, isEmpty);
      fail = false;
      expect(await learning.importBackup(), 0);
      expect(learning.junctions.single.measured, 1);
    },
  );

  test(
    'new installs learn by default, both choices survive restarts',
    () async {
      final first = await open();
      expect(first.learning.enabled, isTrue);
      first.learning.setEnabled(false);
      await first.settled;
      final second = await open();
      expect(second.learning.enabled, isFalse);
      second.learning.setEnabled(true);
      await second.settled;
      expect((await open()).learning.enabled, isTrue);
    },
  );

  test(
    'export reads every SQLite page by ID while paused and omits internal state',
    () async {
      // All observations share one bucket. The in-memory estimator only keeps
      // 18 of them, and deleted rows leave gaps in the persistent IDs.
      final rows = [for (var i = 0; i < 513; i++) _row(18000 + i)];
      final cursors = <int>[];
      messenger.setMockMethodCallHandler(_database, (call) async {
        if (call.method == 'open') {
          expect(call.arguments, {'enabled': true, 'rows': []});
          return false;
        }
        expect(call.method, 'page');
        cursors.add(call.arguments as int);
        return switch (call.arguments) {
          0 => [
            for (var i = 0; i < 512; i++) [i + 15, ...rows[i]],
          ],
          526 => [
            [900, ...rows.last],
          ],
          900 => [],
          _ => throw StateError('Unexpected cursor'),
        };
      });
      final learning = (await open(native: true)).learning;
      expect(learning.enabled, isFalse);
      expect(learning.junctions.single.measured, 513);
      cursors.clear();
      expect(await learning.exportBackup(), 513);
      expect(cursors, [0, 526, 900]);
      expect(calls, ['write']);
      expect(jsonDecode(written!), jsonDecode(_file(rows)));
      expect(learning.enabled, isFalse);
    },
  );

  test(
    'actual encounters round-trip with the same validated forecast',
    () async {
      final source = await open();
      for (var i = 0; i < 22; i++) {
        observe(source, i, 4);
      }
      // Export must wait for pending writes. A second device has no prefs.
      expect(await source.learning.exportBackup(), 22);
      storage.clear();
      final restored = await open();
      incoming = written;
      expect(await restored.learning.importBackup(), 22);
      expect(restored.learning.junctions.single.visits, 22);
      expect(await restored.learning.importBackup(), 0);
      final now = day(30);
      expect(
        restored.correction(lane, cycle(now), now),
        const Duration(seconds: 4),
      );
      expect((await open()).learning.junctions.single.visits, 22);
    },
  );

  test(
    'merge retains local values, first file duplicates, earlier days and distinct movements',
    () async {
      final current = _row(20000);
      storage[_key] = jsonEncode({
        'enabled': false,
        'rows': [current],
      });
      final learning = (await open()).learning;
      final older = _row(19990, error: 3);
      final newer = _row(20001, error: 5);
      final other = _row(20000, junction: '2');
      incoming = _file([
        newer,
        _row(20000, error: 99),
        older,
        _row(19990, error: 88),
        other,
      ]);
      expect(await learning.importBackup(), 3);
      expect(await learning.importBackup(), 0);
      expect(learning.enabled, isFalse);
      final restored = (await open()).learning;
      expect(restored.enabled, isFalse);
      expect(restored.junctions.map((j) => j.visits), [3, 1]);
      expect(await restored.exportBackup(), 4);
      final rows = (jsonDecode(written!)['rows'] as List).cast<List>();
      expect(rows.where((r) => r.first == '1'), [older, current, newer]);
      expect(rows.singleWhere((r) => r.first == '2'), other);
    },
  );

  test(
    'SQLite merge reloads the committed history only when new rows were added',
    () async {
      final current = _row(20000), old = _row(19800);
      final backup = [_row(20000, error: 99), old];
      final methods = <String>[];
      var merged = false;
      messenger.setMockMethodCallHandler(_database, (call) async {
        methods.add(call.method);
        switch (call.method) {
          case 'open':
            return false;
          case 'merge':
            expect(call.arguments, backup);
            if (merged) return 0;
            merged = true;
            return 1;
          case 'page':
            return call.arguments == 0
                ? [
                    if (merged) [42, ...old],
                    [73, ...current],
                  ]
                : [];
          default:
            throw StateError('Unexpected database write');
        }
      });
      final learning = (await open(native: true)).learning;
      methods.clear();
      incoming = _file(backup);
      expect(await learning.importBackup(), 1);
      expect(learning.junctions.single.measured, 2);
      expect(await learning.importBackup(), 0);
      expect(methods, ['merge', 'page', 'page', 'merge']);
      expect(learning.enabled, isFalse);
      expect(await learning.exportBackup(), 2);
      expect(jsonDecode(written!), jsonDecode(_file([old, current])));
    },
  );

  test(
    'cancelled pickers release the lock without writing or starting a second picker',
    () async {
      final learning = (await open()).learning;
      final picker = Completer<String?>();
      incoming = picker.future;
      final pending = learning.importBackup();
      expect(learning.backupBusy, isTrue);
      await expectLater(learning.exportBackup(), throwsStateError);
      await expectLater(learning.importBackup(), throwsStateError);
      picker.complete(null);
      expect(await pending, isNull);
      expect(learning.backupBusy, isFalse);
      writeResult = null;
      expect(await learning.exportBackup(), isNull);
      expect(learning.backupBusy, isFalse);
      expect(calls, ['read', 'write']);
      expect(storage, isEmpty);
    },
  );

  test(
    'bad files reject every row, including a valid first row, without touching saved data',
    () async {
      final saved = jsonEncode({
        'enabled': true,
        'rows': [_row(20000)],
      });
      storage[_key] = saved;
      final learning = (await open()).learning;
      final valid = _row(19000);
      for (final broken in [
        '{',
        '{}',
        _file([]).replaceFirst('priocar.learning', 'other'),
        _file([]).replaceFirst('"version":1', '"version":2'),
        for (final bad in [
          null,
          ['incomplete'],
          _row(-1),
          _row(99999),
          _row(19990, error: 301),
          _row(19990, junction: 'a\x00b'),
          _row(19990)..[4] = 24,
          _row(19990)..[9] = 7,
          _row(19990)..[10] = 0,
          ['1', 'A', '1', '2', 4, 2, 0, 19900, -1, null, null],
        ])
          _file([valid, bad]),
      ]) {
        incoming = broken;
        await expectLater(learning.importBackup(), throwsFormatException);
        expect(learning.backupBusy, isFalse);
        expect(learning.junctions.single.measured, 1);
        expect(storage[_key], saved);
      }
      fileError = PlatformException(code: 'invalid_utf8');
      await expectLater(learning.importBackup(), throwsFormatException);
      expect(storage[_key], saved);
      fileError = null;
      incoming = _file([]);
      expect(await learning.importBackup(), 0);
      expect(storage[_key], saved);
    },
  );

  test(
    'failed persistence leaves prior measurements available and allows retry',
    () async {
      final saved = jsonEncode({
        'enabled': false,
        'rows': [_row(20000)],
      });
      storage[_key] = saved;
      final learning = (await open()).learning;
      incoming = _file([_row(19000)]);
      save = () async => false;
      await expectLater(learning.importBackup(), throwsStateError);
      expect(learning.backupBusy, isFalse);
      expect(learning.junctions.single.visits, 1);
      expect(storage[_key], saved);
      save = null;
      expect(await learning.importBackup(), 1);
      expect(learning.junctions.single.visits, 2);
    },
  );

  test(
    'a measurement arriving during commit survives the index rebuild',
    () async {
      final reports = await open();
      final committing = Completer<void>();
      final proceed = Completer<bool>();
      save = () {
        committing.complete();
        return proceed.future;
      };
      incoming = _file([_row(18000)]);
      final pending = reports.learning.importBackup();
      await committing.future;
      observe(reports, 3, 4);
      save = null;
      proceed.complete(true);
      expect(await pending, 1);
      await reports.settled;
      expect(reports.learning.junctions.single.measured, 2);
      expect((await open()).learning.junctions.single.measured, 2);
    },
  );
}
