import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/stop_causes.dart';
import 'package:priobike/drive/signals.dart';
import 'package:priobike/drive/lanes.dart';
import 'package:priobike/drive/reports.dart';

void main() {
  test(
    'real trip observation never allocates duplicate or interrupted fixes twice',
    () {
      final reports = TripReports.memory();
      addTearDown(reports.dispose);
      final approach = Approach(
        LaneCatalog.fromJson({
          'names': {'1': 'Test'},
          'lanes': [
            [
              1,
              '1',
              '1',
              '1',
              '2',
              'A',
              10,
              53.51,
              10,
              53.5,
              10,
              53.52,
              10,
              53.53,
            ],
          ],
        }).lanes.first,
        12,
      );
      final start = DateTime.utc(2026, 1, 1);
      void fix(int sec, double speed, {bool indicator = false}) {
        final time = start.add(Duration(seconds: sec));
        reports.observe(
          time,
          accuracy: 4,
          kmh: speed,
          approach: Approach(approach.lane, 12, usesIndicator: indicator),
          history: History([SignalEvent(start, Phase.red)], time),
        );
      }

      fix(0, 20);
      fix(1, 0);
      fix(3, 0);
      fix(3, 0);
      final motion = reports.current!.motion;
      expect(motion.stoppedMs, 2000);
      expect(motion.causes.total, closeTo(motion.stoppedMs, .001));
      expect(motion.causes[StopCause.red], greaterThan(1000));
      reports.interrupt();
      fix(6, 0, indicator: true);
      fix(8, 0, indicator: true);
      expect(motion.stoppedMs, 4000);
      expect(motion.causes[StopCause.other], greaterThanOrEqualTo(2000));
      expect(motion.causes.total, closeTo(motion.stoppedMs, .001));
    },
  );
  StopEvidence e(
    Phase? p, {
    bool queued = false,
    bool downstream = false,
    int? stream = 1,
  }) => (
    stream: stream,
    meters: 12.0,
    phase: p,
    stopGo: false,
    congested: queued,
    downstream: downstream,
    referenceKmh: 40.0,
  );
  test('red light and queue share a single stopped interval', () {
    final ledger = StopLedger();
    ledger.record(0, 0, e(Phase.red));
    ledger.record(6000, 0, e(Phase.red, queued: true));
    expect(ledger[StopCause.red], greaterThan(ledger[StopCause.queue]));
    expect(ledger[StopCause.queue], greaterThan(0));
    expect(ledger.total, closeTo(6000, 1e-6));
    ledger.record(4000, 10, e(Phase.green));
    expect(ledger.total, closeTo(6000, 1e-6));
    expect(ledger.rollingMs, 3000);
    final copy = StopLedger()..restore(ledger.encode(), 6000, 4000);
    expect(copy.encode(), ledger.encode());
  });
  test('multiple green cycles and slow exit need traffic evidence', () {
    final ledger = StopLedger();
    for (var i = 0; i < 2; i++) {
      ledger.record(2000, 0, e(Phase.red));
      ledger.record(2000, 0, e(Phase.green, queued: true));
      ledger.record(6500, 0, e(Phase.green, queued: true, downstream: true));
    }
    expect(ledger[StopCause.blocked], greaterThan(0));
    expect(ledger.total, closeTo(21000, 1e-6));
    ledger.reset();
    ledger.record(1000, 30, e(Phase.green));
    expect(ledger.total, closeTo(21000, 1e-6));
  });
  test(
    'driveway, lane change, interrupted or missing phase do not manufacture red',
    () {
      final ledger = StopLedger();
      ledger.record(2000, 0, e(Phase.red, stream: null));
      ledger.record(2000, 0, e(Phase.red, stream: 3));
      ledger.record(2000, 0, e(Phase.red, stream: 5));
      ledger.record(2000, 0, e(null));
      ledger.reset();
      ledger.record(2000, 0, e(Phase.red));
      expect(ledger[StopCause.other], 10000);
      expect(ledger[StopCause.red], 0);
      final legacy = StopLedger()..restore(null, 10000, 0);
      expect(legacy.total, 0);
      legacy.restore([1, 1, 1, 1, 1], 10000, 0);
      expect(legacy.total, 0);
    },
  );
}
