import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/lanes.dart';
import 'package:priobike/drive/street_evidence.dart';

const center = LatLng(53.5, 10);
List<Lane> approaches({bool same = false, bool reversed = false}) =>
    LaneCatalog.fromJson({
      'names': {'a': 'A'},
      'lanes': [
        for (final n in [-1, 1])
          [
            n + 2,
            'a',
            'c$n',
            'in$n',
            'out$n',
            same ? 'g' : 'g$n',
            10 + n * .00006,
            53.5004,
            10 + n * .00006,
            n > 0 && reversed ? 53.501 : 53.4999,
            10 + n * .00006,
            53.5005,
            10 + n * .00006,
            53.5006,
          ],
      ],
    }).lanes;
void main() {
  test(
    'different signals on parallel roads veto a confident routing guess',
    () {
      expect(parallelSignals(approaches(), center, 0, 6), isTrue);
      expect(parallelSignals(approaches(same: true), center, 0, 6), isFalse);
      expect(
        parallelSignals(approaches(reversed: true), center, 0, 6),
        isFalse,
      );
      expect(
        parallelSignals(approaches(), const LatLng(53.5, 10.00006), 0, 3),
        isFalse,
      );
    },
  );
  test(
    'no confidence from duplicate measurements, gaps or stationary jumps',
    () async {
      bool? answer = false;
      final evidence = StreetEvidence(query: (_) async => answer);
      final initial = DateTime.utc(2026, 1, 1);
      Future<void> fix(int ms, {LatLng p = center, LatLng? planned}) =>
          evidence.fix(
            point: p,
            at: initial.add(Duration(milliseconds: ms)),
            accuracy: 5,
            speed: 0,
            heading: null,
            planned: planned,
            lanes: const [],
            changed: () {},
          );
      await fix(0);
      expect(evidence.clear, isFalse);
      answer = true;
      await fix(300);
      await fix(300);
      expect(evidence.clear, isFalse);
      await fix(600);
      expect(evidence.clear, isTrue);
      await fix(4500);
      expect(evidence.clear, isFalse);
      await fix(4800);
      expect(evidence.clear, isTrue);
      await fix(5100, p: const LatLng(53.5002, 10));
      expect(evidence.clear, isFalse);
      await fix(5400, planned: const LatLng(53.501, 10));
      expect(evidence.clear, isFalse);
    },
  );
  test(
    'no rendered map keeps reliable route data, including after a gap',
    () async {
      final evidence = StreetEvidence(query: (_) async => null);
      Future<void> fix(int second) => evidence.fix(
        point: center,
        at: DateTime.utc(2026, 1, 1, 0, 0, second),
        accuracy: 11,
        speed: 5,
        heading: 0,
        planned: center,
        lanes: const [],
        changed: () {},
      );
      await fix(1);
      expect(evidence.clear, isTrue);
      await fix(5);
      expect(evidence.clear, isFalse);
      await fix(6);
      expect(evidence.clear, isTrue);
    },
  );
  test(
    'a stalled renderer cannot block two later reliable route fixes',
    () async {
      final pending = Completer<bool?>();
      final evidence = StreetEvidence(query: (_) => pending.future)..gap();
      Future<void> fix(int ms) => evidence.fix(
        point: center,
        at: DateTime.utc(2026, 1, 1, 0, 0, 0, ms),
        accuracy: 5,
        speed: 5,
        heading: 0,
        planned: center,
        lanes: const [],
        changed: () {},
      );
      final first = fix(0);
      await fix(500);
      await fix(1000);
      expect(evidence.clear, isTrue);
      pending.complete(false);
      await first;
      expect(evidence.clear, isTrue);
    },
  );
  testWidgets('a silent map lets two slow reliable fixes recover after a gap', (
    tester,
  ) async {
    final pending = Completer<bool?>();
    final evidence = StreetEvidence(query: (_) => pending.future)..gap();
    var updates = 0;
    for (final second in [0, 2]) {
      final current = evidence.fix(
        point: center,
        at: DateTime.utc(2026, 1, 1, 0, 0, second),
        accuracy: 5,
        speed: 5,
        heading: 0,
        planned: center,
        lanes: const [],
        changed: () => updates++,
      );
      await tester.pump(const Duration(milliseconds: 451));
      await current;
      expect(evidence.clear, second == 2);
    }
    pending.complete(false);
    await tester.pump();
    expect(updates, 1);
    expect(evidence.clear, isTrue);
  });

  test(
    'late answer cannot release a conflicting later signal or survive GPS loss',
    () async {
      final pending = Completer<bool?>();
      final evidence = StreetEvidence(query: (_) => pending.future);
      final early = evidence.fix(
        point: center,
        at: DateTime.utc(2026),
        accuracy: 5,
        speed: 8,
        heading: 0,
        planned: center,
        lanes: const [],
        changed: () {},
      );
      await evidence.fix(
        point: center,
        at: DateTime.utc(2026, 1, 1, 0, 0, 1),
        accuracy: 5,
        speed: 8,
        heading: 0,
        planned: center,
        lanes: approaches(),
        changed: () {},
      );
      pending.complete(true);
      await early;
      expect(evidence.clear, isFalse);
      evidence.gap();
      expect(evidence.clear, isFalse);
    },
  );
}
