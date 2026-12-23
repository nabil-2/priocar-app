/// Prospective check. Flush predictions before making any follow-up request.
library;

import 'dart:convert';
import 'dart:io';
import 'package:priobike/drive/forecast.dart';
import 'package:priobike/drive/signals.dart';
import 'package:priobike/drive/timing_model.dart';

Future<void> main(List<String> args) async {
  final dir = Directory(args.first)..createSync(recursive: true);
  final source =
      (jsonDecode(
                File('${args.first}/../now/capture.json').readAsStringSync(),
              )['received']
              as Map)
          .keys
          .take(240)
          .toList();
  final client = HttpClient()
    ..userAgent = 'PrioCar-HamburgStudy/1.0'
    ..connectionTimeout = const Duration(seconds: 10);
  final out = File('${dir.path}/forward.jsonl');
  if (out.existsSync()) throw StateError('Choose a new folder for each run.');
  final pending =
      <
        int,
        ({DateTime issued, DateTime old, DateTime changed, SignalEvent start})
      >{};
  var wins = 0, worse = 0, n = 0, adjusted = 0, late = 0;
  double a = 0, b = 0;
  try {
    for (final follow in [false, true]) {
      if (follow) {
        stdout.writeln(
          'Frozen ${pending.length} forecasts at ${DateTime.now().toUtc()}',
        );
        await Future<void>.delayed(const Duration(seconds: 160));
      }
      final ids = follow ? pending.keys.toList() : source;
      for (var i = 0; i < ids.length; i += 8) {
        final id = ids.skip(i).take(8).join(',');
        final uri = Uri.parse(
          'https://tld.iot.hamburg.de/v1.1/Datastreams?\$filter=@iot.id%20in%20($id)&\$select=@iot.id&\$expand=Observations(\$top=24;\$orderby=resultTime%20desc;\$select=phenomenonTime,resultTime,result)',
        );
        final res = await (await client.getUrl(uri)).close();
        if (res.statusCode != 200) {
          throw HttpException('HTTP ${res.statusCode}');
        }
        final data = jsonDecode(await res.transform(utf8.decoder).join());
        for (final row in data['value']) {
          final key = row['@iot.id'] as int;
          final events = row['Observations'] as List;
          if (events.isEmpty) continue;
          if (!follow) {
            final now = DateTime.now().toUtc();
            try {
              final h = History.fromPoll({'value': events}, now);
              final base = forecast(h, now);
              if (base == null || base.transition == null) continue;
              final step =
                  hamburgSeconds(timingFeatures(h, base)) *
                  (h.last.phase == Phase.red ? 1 : -1);
              final next = forecast(
                h,
                now,
                correction: Duration(seconds: step.round()),
              )?.transition;
              if (next == null) continue;
              final issued = DateTime.now().toUtc();
              pending[key] = (
                issued: issued,
                old: base.transition!,
                changed: next,
                start: h.last,
              );
              out.writeAsStringSync(
                '${jsonEncode([key, issued.toIso8601String(), h.last.when.toIso8601String(), h.last.phase.name, base.transition!.toIso8601String(), next.toIso8601String()])}\n',
                mode: FileMode.append,
                flush: true,
              );
            } on FormatException {
              continue;
            }
          } else {
            final p = pending[key]!;
            final ordered = events.reversed.toList();
            var j = ordered.indexWhere(
              (r) =>
                  DateTime.parse(r['phenomenonTime']) == p.start.when &&
                  Phase.parse(r['result']) == p.start.phase,
            );
            if (j < 0 || ++j >= ordered.length) continue;
            final red = p.start.phase == Phase.red;
            if (red && ordered[j]['result'] == 4) j++;
            if (j >= ordered.length || ordered[j]['result'] != (red ? 3 : 2)) {
              continue;
            }
            final t = DateTime.parse(ordered[j]['phenomenonTime']);
            if (!t.isAfter(p.issued)) {
              late++;
              continue;
            }
            final before = t.difference(p.old).inMilliseconds.abs() / 1000;
            final after = t.difference(p.changed).inMilliseconds.abs() / 1000;
            a += before;
            b += after;
            n++;
            if (p.old != p.changed) adjusted++;
            if (after < before) wins++;
            if (after > before) worse++;
            File('${dir.path}/targets.jsonl').writeAsStringSync(
              '${jsonEncode([key, t.toIso8601String(), before, after])}\n',
              mode: FileMode.append,
            );
          }
        }
        await Future<void>.delayed(const Duration(milliseconds: 600));
      }
    }
  } finally {
    client.close(force: true);
  }
  stdout.writeln(
    'tested $n of ${pending.length}, late $late, adjusted $adjusted, wins $wins worse $worse MAE ${a / n} -> ${b / n}',
  );
}
