import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/forecast.dart';
import 'package:priobike/drive/lanes.dart';
import 'package:priobike/drive/reports.dart';
import 'package:priobike/drive/signals.dart';

void main() {
  // Hamburg LSBG Traffic Lights Data, 23 Dec 2026. Phase offsets relative to
  // the last report in each window. See docs/hamburg-study.md for attribution.
  final lanes = LaneCatalog.fromJson(
    jsonDecode(File('assets/drive/hamburg.json').readAsStringSync()),
  );
  for (final example in [
    (
      id: 11538,
      epoch: 1798005491,
      raw: 75,
      corrected: 78,
      actual: 78,
      first: Phase.prepare,
      offsets: [
        -463,
        -462,
        -453,
        -450,
        -374,
        -373,
        -359,
        -357,
        -284,
        -283,
        -270,
        -267,
        -193,
        -192,
        -183,
        -180,
        -103,
        -102,
        -89,
        -86,
        -13,
        -11,
        -3,
        0,
      ],
    ),
    (
      id: 10416,
      epoch: 1798003885,
      raw: 43,
      corrected: 42,
      actual: 43,
      first: Phase.amber,
      offsets: [
        -502,
        -499,
        -451,
        -450,
        -407,
        -404,
        -361,
        -360,
        -317,
        -314,
        -277,
        -276,
        -232,
        -229,
        -192,
        -191,
        -137,
        -134,
        -91,
        -90,
        -48,
        -45,
        -1,
        0,
      ],
    ),
  ]) {
    test(
      'Hamburg ${example.id} starts immediately without fictitious visits',
      () async {
        final onset = DateTime.fromMillisecondsSinceEpoch(
          example.epoch * 1000,
          isUtc: true,
        );
        DateTime at(int seconds) => onset.add(Duration(seconds: seconds));
        const order = [Phase.red, Phase.prepare, Phase.green, Phase.amber];
        final t = at(2);
        final h = History([
          for (int i = 0; i < example.offsets.length; i++)
            SignalEvent(
              at(example.offsets[i]),
              order[(order.indexOf(example.first) + i) % 4],
            ),
        ], t);
        final lane = lanes.lanes.firstWhere((l) => l.stream == example.id);
        final reports = TripReports.memory(clock: () => t);
        await reports.ready;
        final base = forecast(h, t)!;
        expect(base.transition, at(example.raw));
        final correction = reports.correction(lane, h, t);
        final fit = forecast(h, t, correction: correction)!;
        expect(fit.transition, at(example.corrected));
        expect(fit.uncertain, true);
        // Include a known miss to guard against fitting the example to the truth.
        expect(
          fit.transition!.difference(at(example.actual)).inSeconds,
          example.id == 11538 ? 0 : -1,
        );
        expect(reports.correction(lane, h, at(12)), isNull);
        expect(reports.learning.junctions, isEmpty);
        reports.learning.setEnabled(false);
        expect(reports.correction(lane, h, t), isNull);
        expect(
          reports.queueEstimate(Approach(lane, 30), t, kmh: 0, stopped: true),
          isNull,
        );
        await reports.settled;
        reports.dispose();
      },
    );
  }
}
