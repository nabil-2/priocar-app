/// Replay a bounded API snapshot in receipt order, never in truth order.
/// Output doubles are seconds UTC. Empty fields denote missing forecasts.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:priobike/drive/forecast.dart';
import 'package:priobike/drive/signals.dart';
import 'package:priobike/drive/timing_model.dart';

class _Transition {
  final DateTime onset, received;
  final Phase phase;
  final Map<String, dynamic> data;
  _Transition(this.data)
    : onset = DateTime.parse(data['phenomenonTime']),
      received = DateTime.parse(data['resultTime']),
      phase = Phase.parse(data['result']);
}

DateTime? _truth(List<_Transition> events, int i) {
  final start = events[i];
  final red = start.phase == Phase.red;
  if (++i >= events.length) return null;
  final next = events[i];
  if (!next.onset.isAfter(start.onset)) return null;
  if (red && next.phase == Phase.prepare) {
    if (++i >= events.length) return null;
    final gap = events[i].onset.difference(next.onset).inMilliseconds;
    if (gap < 1000 || gap > 3000) return null;
  }
  final target = events[i];
  final duration = target.onset.difference(start.onset).inMilliseconds;
  if (target.phase != (red ? Phase.green : Phase.amber) ||
      duration < (red ? 3000 : 5000) ||
      duration > (red ? 123000 : 300000)) {
    return null;
  }
  return target.onset;
}

String _epoch(DateTime? t) =>
    t == null ? '' : (t.microsecondsSinceEpoch / 1e6).toString();

Future<void> main(List<String> args) async {
  final root = Directory(args.first);
  final predictions = File('${root.path}/predictions.csv.part').openWrite();
  final features = args.contains('--features')
      ? File('${root.path}/features.csv.part').openWrite()
      : null;
  predictions.writeln(
    'stream,phase,onset,received,base,corrected,target,begin,end,baseBegin,baseEnd',
  );
  final files =
      Directory('${root.path}/raw')
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.json'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  int forecasted = 0, verified = 0, adjusted = 0;
  double before = 0, after = 0;
  for (final file in files) {
    final stream = int.parse(file.uri.pathSegments.last.split('.').first);
    final input = jsonDecode(file.readAsStringSync())['value'] as List;
    final rows = [for (final r in input.reversed) _Transition(r)];
    if (rows.any((e) => !e.onset.isUtc || !e.received.isUtc)) {
      throw const FormatException('Missing UTC offset');
    }
    for (var i = 0; i < rows.length; i++) {
      final item = rows[i];
      if (item.phase != Phase.red && item.phase != Phase.green) continue;
      final target = _truth(rows, i);
      if (target == null) continue;
      final now = item.received.isAfter(item.onset)
          ? item.received
          : item.onset;
      final red = item.phase == Phase.red;
      Forecast? base, fit;
      List<double>? x;
      try {
        final history = History.fromPoll({
          'value': [
            for (int k = i; k >= math.max(0, i - 23); k--) rows[k].data,
          ],
        }, now);
        base = forecast(history, now);
        fit = base;
        if (base?.transition != null) {
          x = timingFeatures(history, base!);
          final seconds = hamburgSeconds(x);
          if (seconds > 0) {
            final correction = Duration(
              milliseconds: ((red ? 1 : -1) * seconds * 1000).round(),
            );
            if (base.transition!.add(correction).isAfter(now)) {
              fit = forecast(history, now, correction: correction);
            }
          }
        }
      } on FormatException {
        // The app also rejects an inconsistent snapshot.
      }
      final raw = base?.transition, applied = fit?.transition;
      predictions.writeln(
        [
          stream,
          red ? 1 : 3,
          _epoch(item.onset),
          _epoch(now),
          _epoch(raw),
          _epoch(applied),
          _epoch(target),
          _epoch(fit?.window?.begin),
          _epoch(fit?.window?.end),
          _epoch(base?.window?.begin),
          _epoch(base?.window?.end),
        ].join(','),
      );
      if (!target.isAfter(now)) continue;
      verified++;
      if (raw == null || applied == null) continue;
      forecasted++;
      final error = target.difference(raw).inMicroseconds / 1e6;
      if (raw != applied) {
        adjusted++;
        before += error.abs();
        after += target.difference(applied).inMicroseconds.abs() / 1e6;
      }
      features?.writeln(
        [
          stream,
          _epoch(now),
          _epoch(target),
          red ? error : -error,
          ...x!,
          raw.difference(now).inMicroseconds / 1e6,
        ].join(','),
      );
    }
    await predictions.flush();
    await features?.flush();
  }
  await predictions.close();
  await features?.close();
  for (final name in ['predictions', if (features != null) 'features']) {
    File('${root.path}/$name.csv.part').renameSync('${root.path}/$name.csv');
  }
  final summary = {
    'streams': files.length,
    'verified': verified,
    'forecasted': forecasted,
    'adjusted': adjusted,
    'beforeSum': before,
    'afterSum': after,
  };
  File('${root.path}/timing.json').writeAsStringSync(jsonEncode(summary));
  stdout.writeln(summary);
}
