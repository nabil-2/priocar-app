/// Daily panel: one commute per synthetic commuter per weekday. Filter by
/// the time available to the driver before revealing the next outcome.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:priobike/drive/timing_learning.dart';

void main(List<String> args) {
  final input = File('${args.first}/features.csv');
  final random = math.Random(33);
  final encounters = <int, Map<int, List<List<double>>>>{};
  for (final line in input.readAsLinesSync()) {
    final row = line.split(',').map(double.parse).toList();
    final t = DateTime.fromMillisecondsSinceEpoch(
      (row[1] * 1000).floor(),
      isUtc: true,
    );
    if (t.year != 2026 ||
        t.month != 12 ||
        t.weekday > 5 ||
        t.hour != 5 ||
        t.minute < 30 ||
        t.minute >= 55) {
      continue;
    }
    ((encounters[row[0].toInt()] ??= {})[t.day] ??= []).add(row);
  }
  final results = <int, List<double>>{};
  final sources = <int>{};
  for (final entry in encounters.entries) {
    final days = entry.value.keys.toList()..sort();
    for (var driver = 0; driver < 160; driver++) {
      final daily = <(bool, int), List<TimingDay>>{};
      for (final day in days) {
        final rows = entry.value[day]!;
        final r = rows[random.nextInt(rows.length)];
        final red = r[4] == 1;
        final lead = r.last;
        final k = (red, lead <= 10 ? 0 : (lead <= 30 ? 1 : 2));
        final samples = daily[k] ??= [];
        final cycle = r[15] > 0 && r[16] <= 4 ? r[15].round() : null;
        if (cycle != null &&
            samples.any(
              (s) => s.cycle != null && (s.cycle! - cycle).abs() > 6,
            )) {
          samples.clear();
        }
        final verdict = personalTiming(samples, red: red);
        final actual = red ? r[3] : -r[3];
        if (verdict.apply) {
          final change = verdict.trial!;
          sources.add(entry.key);
          (results[samples.length] ??= []).add(
            actual.abs() - (actual - change).abs(),
          );
        }
        samples.add((
          day: day,
          value: actual,
          trial: verdict.trial,
          cycle: cycle,
        ));
      }
    }
  }
  final result = {
    'streams': encounters.length,
    'changedStreams': sources.length,
    for (final e in results.entries)
      e.key.toString(): {
        'adjusted': e.value.length,
        'meanGain': e.value.reduce((a, b) => a + b) / e.value.length,
        'wins': e.value.where((v) => v > 0).length,
      },
  };
  stdout.writeln(result);
  File('${args.first}/sparse.json').writeAsStringSync(jsonEncode(result));
}
