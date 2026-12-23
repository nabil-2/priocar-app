import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/lanes.dart';
import 'package:priobike/drive/signals.dart';
import 'package:priobike/drive/stop_comparison.dart';

import 'report_learning_test.dart' show cycle;

void main() {
  final now = DateTime.utc(2026, 1, 2, 8);

  test('a change to flashing, dark or unknown invalidates regular cycles', () {
    final recent = cycle(now);
    expect(observedStopShare(recent, now), isNotNull);
    for (final phase in [Phase.flashing, Phase.dark, Phase.unknown]) {
      final inactive = History([
        ...recent.events,
        SignalEvent(now, phase),
      ], now);
      expect(observedStopShare(inactive, now), isNull);
    }
  });

  test(
    'all routes reuse a sampled group even after the eight-fetch limit',
    () async {
      final lanes = LaneCatalog.fromJson({
        'lanes': [
          for (int id = 1; id <= 10; id++)
            [
              id,
              id == 10 ? '1' : '$id',
              '$id',
              'in',
              'out',
              'A',
              10,
              53,
              10,
              53,
              10,
              53,
              10,
              53,
            ],
        ],
      }).lanes;
      final fetched = <int>[];
      final results = await sampleForComparison(
        [
          for (final group in [lanes.take(5), lanes.skip(5)])
            [
              for (final lane in group)
                (meters: lane.stream * 50.0, lane: lane),
            ],
        ],
        (id) async {
          fetched.add(id);
          return cycle(now);
        },
        () => true,
      );
      expect(fetched, [1, 6, 2, 7, 3, 8, 4, 9]);
      expect(results[10], same(results[1]));
      expect(results[5], isNull);
    },
  );
}
