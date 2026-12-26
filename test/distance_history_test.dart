import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/reports.dart';

void main() {
  test(
    'only derived totals survive restart, can be deleted from the same history',
    () async {
      final db = <String, String>{};
      Future<TripReports> open() async {
        final r = TripReports(
          read: (k) async => db[k],
          write: (k, v) async {
            db[k] = v;
            return true;
          },
        );
        await r.ready;
        return r;
      }

      final start = DateTime.utc(2026, 1, 1);
      final r = await open();
      r.setComparisons(true);
      for (int i = 0; i <= 60; i += 5) {
        final at = start.add(Duration(seconds: i));
        r.observe(at, kmh: 36, accuracy: 4);
        r.current!.motion.audit.reading(at, 76543 + i * .01, stepMeters: 10);
      }
      r.finish(start.add(const Duration(seconds: 60)));
      await r.settled;
      expect(r.last!.motion.audit.span, 60000);
      expect(db.values.join(), isNot(contains('76543')));
      r.dispose();
      final restored = await open();
      final item = (await restored.history()).single;
      expect(item.motion.audit.integrated, 600);
      expect(item.motion.audit.odometer, closeTo(600, .001));
      restored.remove(item);
      await restored.settled;
      expect((await restored.history()), isEmpty);
      restored.dispose();
    },
  );
}
