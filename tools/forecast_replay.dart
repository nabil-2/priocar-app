/// Replay SensorThings observation captures without contacting the server.
/// Usage: dart run tools/forecast_replay.dart capture.json [more.json ...]
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:priobike/drive/forecast.dart';
import 'package:priobike/drive/phone_estimate.dart';
import 'package:priobike/drive/signals.dart';

class _Row {
  _Row(this.data)
    : received = _timestamp(data['resultTime']),
      changed = _timestamp(data['phenomenonTime']),
      phase = Phase.parse(data['result']);

  final Map<String, dynamic> data;
  final DateTime received, changed;
  final Phase phase;

  static DateTime _timestamp(Object? value) {
    final t = value is String ? DateTime.tryParse(value) : null;
    if (t == null || !t.isUtc) {
      throw FormatException('Expected timestamp with time zone, got $value');
    }
    return t;
  }

  DateTime get available => received.isAfter(changed) ? received : changed;
  (DateTime, DateTime, Object?) get key => (received, changed, data['result']);

  static int byReceipt(_Row a, _Row b) {
    final order = a.received.compareTo(b.received);
    return order != 0 ? order : a.changed.compareTo(b.changed);
  }
}

// Only join captures of the same stream when they share an observation.
// A gap between downloads may contain unobserved signal changes.
Iterable<List<_Row>> _segments(List<List<_Row>> files) sync* {
  files.sort((a, b) => _Row.byReceipt(a.first, b.first));
  var series = <_Row>[];
  final keys = <(DateTime, DateTime, Object?)>{};
  for (final capture in files) {
    if (series.isNotEmpty && !capture.any((row) => keys.contains(row.key))) {
      yield series..sort(_Row.byReceipt);
      series = [];
      keys.clear();
    }
    for (final row in capture) {
      if (keys.add(row.key)) series.add(row);
    }
  }
  if (series.isNotEmpty) yield series..sort(_Row.byReceipt);
}

typedef _Inputs = ({History? old, History? next});

// A live poll returns the most recent 24 events, newest first. At the start
// of a segment the replay uses as many as are already available.
_Inputs _read(List<_Row> rows, int i, DateTime now) {
  final recent = rows.sublist(math.max(0, i - 23), i + 1).reversed;
  final payload = {
    'value': [for (final row in recent) row.data],
  };
  History? read(History Function(Map<String, dynamic>, DateTime) parse) {
    try {
      return parse(payload, now);
    } on FormatException {
      return null;
    }
  }

  return (old: read(History.parse), next: read(History.fromPoll));
}

typedef _Prediction = ({DateTime? old, Forecast? next, _Inputs inputs});

_Prediction _predict(_Inputs inputs, DateTime now) {
  final win = inputs.old?.estimate(now);
  final old = inputs.old?.last.phase == Phase.red
      ? win?.begin.subtract(const Duration(seconds: 4))
      : win?.end.add(const Duration(seconds: 5));
  final next = inputs.next;
  return (
    old: old,
    next: next == null ? null : forecast(next, now),
    inputs: inputs,
  );
}

int? _target(List<_Row> rows, int i) {
  final start = rows[i];
  final red = start.phase == Phase.red;
  if (++i >= rows.length) return null;
  final a = rows[i];
  if (!a.changed.isAfter(start.changed)) return null;
  if (red && a.phase == Phase.prepare) {
    if (++i >= rows.length || !rows[i].changed.isAfter(a.changed)) return null;
    if (rows[i].changed.difference(a.changed) > const Duration(seconds: 3)) {
      return null;
    }
  }
  final end = rows[i];
  if (end.phase != (red ? Phase.green : Phase.amber) ||
      end.changed.difference(start.changed) > const Duration(seconds: 180)) {
    return null;
  }
  return i;
}

String _percent(int n, int total) =>
    total == 0 ? '-' : '${(100 * n / total).toStringAsFixed(1)}%';

class _Errors {
  final errors = <double>[];
  int within4 = 0;
  double total = 0;

  void add(DateTime prediction, DateTime truth) {
    final error =
        prediction.difference(truth).inMicroseconds.abs() /
        Duration.microsecondsPerSecond;
    total += error;
    if (error <= 4) within4++;
    errors.add(error);
  }

  void report(String label, int eligible, int parsed) {
    final n = errors.length;
    errors.sort();
    final mae = n == 0 ? '-' : (total / n).toStringAsFixed(2);
    final p90 = n == 0 ? '-' : errors[(n * .9).ceil() - 1].toStringAsFixed(1);
    stdout.writeln(
      '${label.padRight(12)}${n.toString().padLeft(7)}'
      '${_percent(n, eligible).padLeft(9)}${_percent(n, parsed).padLeft(9)}'
      '${mae.padLeft(8)}${p90.padLeft(8)}'
      '${within4.toString().padLeft(9)}${_percent(within4, n).padLeft(9)}',
    );
  }
}

class _Scores {
  int excluded = 0,
      eligible = 0,
      late = 0,
      oldParsed = 0,
      newParsed = 0,
      bothParsed = 0;
  final old = _Errors(),
      next = _Errors(),
      strict = _Errors(),
      rough = _Errors();
  final pairedOld = _Errors(), pairedNew = _Errors();

  void score(_Prediction p, DateTime now, DateTime? truth) {
    if (truth == null) {
      excluded++;
      return;
    }
    eligible++;
    if (!truth.isAfter(now)) {
      late++;
      return;
    }
    if (p.inputs.old != null) oldParsed++;
    if (p.inputs.next != null) newParsed++;
    if (p.inputs.old != null && p.inputs.next != null) bothParsed++;
    final before = p.old, after = p.next?.transition;
    if (before != null) old.add(before, truth);
    if (after != null) {
      next.add(after, truth);
      (p.next!.uncertain ? rough : strict).add(after, truth);
      if (before != null) {
        pairedOld.add(before, truth);
        pairedNew.add(after, truth);
      }
    }
  }

  void report(String label) {
    stdout.writeln(
      '\n$label | $eligible eligible | $oldParsed old / $newParsed new parsed in time | $late too late'
      ' | $excluded excluded (incomplete, invalid or >180 s)',
    );
    stdout.writeln(
      'Model             n    % all % parsed   MAE s   P90 s     <=4s   % <=4s',
    );
    old.report('Baseline', eligible, oldParsed);
    next.report('New', eligible, newParsed);
    strict.report('New strict', eligible, newParsed);
    rough.report('New rough', eligible, newParsed);
    pairedOld.report('Paired old', eligible, bothParsed);
    pairedNew.report('Paired new', eligible, bothParsed);
  }
}

// One phone request per eligible phase. Accuracy includes the additional
// 3 m used by Drive.speed. Only observed transitions define the hit interval.
const _meters = int.fromEnvironment('METERS', defaultValue: 70) * 1.0;
const _speed = int.fromEnvironment('KMH', defaultValue: 30);
const _age = int.fromEnvironment('AGE', defaultValue: 5);
const _accuracy = 3.0, _margin = _accuracy + 3;

SpeedBand? _band(History? h, DateTime now) => h
    ?.estimate(now)
    ?.band(
      now,
      meters: _meters,
      accuracy: _margin,
      kmh: _speed.toDouble(),
      cap: _speed,
    );

GreenWindow? _upcoming(List<_Row> rows, int red) {
  final green = _target(rows, red);
  if (green == null) return null;
  final amber = _target(rows, green);
  if (amber == null) return null;
  return GreenWindow(rows[green].changed, rows[amber].changed);
}

class _Hits {
  int shown = 0, hits = 0, robust = 0;

  void add(DateTime now, SpeedBand band, GreenWindow observed) {
    shown++;
    // Constant speed gives earliest arrival at the highest endpoint,
    // latest arrival at the lowest. Amber onset is outside [green, amber).
    final start = observed.begin.difference(now).inMicroseconds / 1e6;
    final end = observed.end.difference(now).inMicroseconds / 1e6;
    bool inside(double error) =>
        (_meters - error) * 3.6 / band.high >= start &&
        (_meters + error) * 3.6 / band.low < end;
    if (inside(0)) hits++;
    if (inside(_margin)) robust++;
  }

  void report(String label, int eligible) {
    stdout.writeln(
      '${label.padRight(16)}${shown.toString().padLeft(7)}'
      '${_percent(shown, eligible).padLeft(9)}${hits.toString().padLeft(8)}'
      '${_percent(hits, shown).padLeft(9)}${_percent(robust, shown).padLeft(11)}',
    );
  }
}

class _SpeedScores {
  int eligible = 0, references = 0;
  final old = _Hits(), next = _Hits(), strict = _Hits(), rough = _Hits();
  final current = _Hits(), following = _Hits();
  final sensitive = _Hits(), buffered = _Hits();

  void score(
    DateTime now,
    SpeedBand? band,
    PhoneEstimate phone,
    GreenWindow observed,
    GreenWindow upcoming,
  ) {
    eligible++;
    if (band != null) old.add(now, band, observed);
    if (phone.speedText == null || phone.referenceText != null) {
      references++;
      return;
    }
    final target = phone.nextCycle ? upcoming : observed;
    final speed = phone.kmh!;
    next.add(now, speed, target);
    (phone.distanceSensitive ? sensitive : buffered).add(now, speed, target);
    (phone.uncertain ? rough : strict).add(now, speed, target);
    if (phone.nextCycle) {
      following.add(now, speed, target);
    } else if (observed.begin.isBefore(now)) {
      current.add(now, speed, target);
    }
  }

  void report(String label) {
    stdout.writeln(
      '\n$label | $eligible eligible | $references new reference or no speed',
    );
    stdout.writeln(
      'Model             Shown    % all    Hits    Hit %   ±6 m hit',
    );
    old.report('Baseline', eligible);
    next.report('New', eligible);
    strict.report('New strict', eligible);
    rough.report('New rough', eligible);
    buffered.report('Buffered', eligible);
    sensitive.report('Exact dist only', eligible);
    if (current.shown + following.shown > 0) {
      current.report('Green: current', eligible);
      following.report('Green: next', eligible);
    }
  }
}

void _speedTest(List<_Row> rows, int i, _SpeedScores phase, _SpeedScores all) {
  final row = rows[i];
  final test = row.changed.add(const Duration(seconds: _age));
  final now = row.received.isAfter(test) ? row.received : test;
  // Reject ambiguous phases (including red-amber) and newer arrivals.
  // Hence the original row is still the newest available at this poll.
  if (i + 1 >= rows.length ||
      !rows[i + 1].changed.isAfter(now) ||
      !rows[i + 1].received.isAfter(now)) {
    return;
  }
  final inputs = _read(rows, i, now);
  final baseline = _band(inputs.old, now);
  final phone = estimateForPhone(
    history: inputs.next,
    now: now,
    meters: _meters,
    accuracy: _accuracy,
    kmh: _speed.toDouble(),
    cap: _speed,
    freshFix: true,
    band: _band(inputs.next, now),
    unavailable: 'No signal',
  );

  // Use one comparison set regardless of the phone's choice of cycle.
  // On green both possible targets must have a complete observed window.
  GreenWindow? current;
  int red = i;
  if (row.phase == Phase.green) {
    final amber = _target(rows, i);
    if (amber == null) return;
    current = GreenWindow(row.changed, rows[amber].changed);
    red = amber + 1;
    if (red >= rows.length || rows[red].phase != Phase.red) return;
    final length = rows[red].changed.difference(current.end);
    if (length < const Duration(seconds: 1) ||
        length > const Duration(seconds: 6)) {
      return;
    }
  }
  final upcoming = _upcoming(rows, red);
  if (upcoming == null) return;
  phase.score(now, baseline, phone, current ?? upcoming, upcoming);
  all.score(now, baseline, phone, current ?? upcoming, upcoming);
}

void main(List<String> args) {
  if (_meters < 1 || _meters > 250 || _speed < 1 || _speed > 70 || _age < 0) {
    throw ArgumentError('Expected METERS 1–250, KMH 1–70 and AGE >= 0');
  }
  if (args.isEmpty) {
    stderr.writeln('Usage: dart run tools/forecast_replay.dart FILE.json ...');
    exitCode = 64;
    return;
  }
  final streams = <String, List<List<_Row>>>{};
  var observations = 0;
  for (final path in args) {
    try {
      final file = File(path);
      final root = jsonDecode(file.readAsStringSync());
      if (root is! Map || root['value'] is! List) {
        throw const FormatException('Missing observations');
      }
      final id =
          RegExp(
            r'Datastreams\((\d+)\)',
          ).firstMatch(root['@iot.nextLink'].toString())?.group(1) ??
          RegExp(
            r'^(\d+)(?:\.day)?\.json$',
          ).firstMatch(file.uri.pathSegments.last)?.group(1) ??
          file.absolute.path;
      final rows = <_Row>[];
      for (final item in root['value'] as List) {
        if (item is! Map<String, dynamic>) {
          throw const FormatException('Invalid observation');
        }
        rows.add(_Row(item));
      }
      if (rows.isEmpty) continue;
      rows.sort(_Row.byReceipt);
      observations += rows.length;
      (streams[id] ??= []).add(rows);
    } on Exception catch (e) {
      stderr.writeln('$path: $e');
      exitCode = 1;
      return;
    }
  }
  final red = _Scores(), green = _Scores(), all = _Scores();
  final fromRed = _SpeedScores(),
      fromGreen = _SpeedScores(),
      speeds = _SpeedScores();
  var unique = 0, segments = 0;
  for (final files in streams.values) {
    for (final rows in _segments(files)) {
      segments++;
      unique += rows.length;
      for (int i = 0; i < rows.length; i++) {
        final row = rows[i];
        if (row.phase != Phase.green && row.phase != Phase.red) continue;
        final now = row.available;
        final p = _predict(_read(rows, i, now), now);
        final target = _target(rows, i);
        final actual = target == null ? null : rows[target].changed;
        (row.phase == Phase.red ? red : green).score(p, now, actual);
        all.score(p, now, actual);
        _speedTest(
          rows,
          i,
          row.phase == Phase.red ? fromRed : fromGreen,
          speeds,
        );
      }
    }
  }
  stdout.writeln(
    '${args.length} files | ${streams.length} streams | $segments segments | '
    '$unique unique observations | ${observations - unique} duplicates',
  );
  stdout.writeln(
    'Point forecasts at phase receipt. Paired rows use the same transitions. '
    'Errors measure time to green or amber, in seconds.',
  );
  red.report('Red -> green');
  green.report('Green -> amber');
  all.report('Overall');
  stdout.writeln(
    '\nPhone speed test at phase age $_age s or receipt, whichever is later. '
    'Current speed and cap $_speed km/h. Hits require both band endpoints inside '
    'observed green at $_meters m. Final column also requires the full ±$_margin m interval.',
  );
  fromRed.report('From red');
  fromGreen.report('From green');
  speeds.report('Overall speeds');
}
