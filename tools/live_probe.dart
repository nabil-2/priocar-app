/// Read one public Hamburg traffic-light stream, without location or routing.
library;

import 'dart:io';

import 'package:http/http.dart' as http;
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
          ? 'No reliable green window from this sample.'
          : 'Estimated green window from past observations: '
                '${window.begin.toIso8601String()} to ${window.end.toIso8601String()}',
    );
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
