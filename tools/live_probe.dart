/// Read one public Hamburg traffic-light stream, without location or routing.
library;

import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:priobike/drive/forecast.dart';
import 'package:priobike/drive/phone_estimate.dart';
import 'package:priobike/drive/signals.dart';

Future<void> main(List<String> args) async {
  final id = args.isEmpty ? 2421 : int.tryParse(args.first);
  if (args.length > 1 || id == null || id < 1) {
    stderr.writeln(
      'Usage: dart run tools/live_probe.dart [positive-stream-id]',
    );
    exitCode = 64;
    return;
  }
  final client = http.Client();
  try {
    final history = await hamburgHistory(client, id);
    final checked = history.checked.toUtc();
    final last = history.last;
    final age = checked.difference(last.when).inMilliseconds / 1000;
    final window = history.estimate(checked);
    stdout.writeln(
      'Hamburg stream $id | ${history.events.length} observations | ${checked.toIso8601String()}',
    );
    stdout.writeln(
      'Last reported phase: ${last.phase.name} at ${last.when.toIso8601String()} '
      '(${age.toStringAsFixed(1)} s old, ${history.fresh(checked) ? "fresh" : "stale"})',
    );
    stdout.writeln(
      window == null
          ? 'No strict three-cycle window.'
          : 'Estimated green window from past observations: '
                '${window.begin.toIso8601String()} to ${window.end.toIso8601String()}',
    );
    final fit = forecast(history, checked);
    final transition = fit?.transition;
    if (transition != null) {
      stdout.writeln(
        'Estimated ${last.phase == Phase.red ? "green" : "amber"} '
        'at ${transition.toIso8601String()} '
        '(${fit!.uncertain ? "uncertain" : "stable"})',
      );
    }
    if (id == 2421) {
      final phone = estimateForPhone(
        history: history,
        now: checked,
        meters: 70,
        accuracy: 3,
        kmh: 30,
        cap: 30,
        freshFix: true,
        band: window?.band(checked, meters: 70, accuracy: 6, kmh: 30, cap: 30),
        unavailable: 'Daten zu alt',
      );
      stdout.writeln(
        'Simulated 70 m at 30 km/h | '
        '${phone.uncertain ? "Unsicher · " : ""}'
        '${phone.speedText ?? phone.referenceText} | ${phone.detail}',
      );
    }
  } on TypeError {
    stderr.writeln(
      'Hamburg stream $id returned unexpected observation fields.',
    );
    exitCode = 1;
  } on Exception catch (error) {
    stderr.writeln('Hamburg stream $id unavailable: $error');
    exitCode = 1;
  } finally {
    client.close();
  }
}
