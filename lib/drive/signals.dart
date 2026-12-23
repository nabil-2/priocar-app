import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

/// Highest supported estimate. Keep Android's PanelFrame.read in sync.
const maxEstimateKmh = 100;

enum Phase {
  dark('Aus'),
  red('Rot'),
  amber('Gelb'),
  green('Grün'),
  prepare('Rot-Gelb'),
  flashing('Blinken'),
  unknown('Unbekannt');

  const Phase(this.de);
  final String de;
  static Phase parse(Object? code) => switch (code) {
    0 => dark,
    1 => red,
    2 => amber,
    3 => green,
    4 => prepare,
    5 || 6 => flashing,
    _ => unknown,
  };
}

class SignalEvent {
  const SignalEvent(this.when, this.phase);
  final DateTime when;
  final Phase phase;
}

class SpeedBand {
  const SpeedBand(this.low, this.high);
  final num low;
  final num high;
  String get label =>
      (low == high ? '$low' : '$low–$high').replaceAll('.', ',');
}

class GreenWindow {
  const GreenWindow(this.begin, this.end);
  final DateTime begin;
  final DateTime end;

  // Constant average speed only. Keep both distance error and time jitter
  // inside the observed green. Never suggest a sprint or crawling to a stop.
  SpeedBand? band(
    DateTime now, {
    required double meters,
    required double accuracy,
    required double kmh,
    required int cap,
  }) {
    if (!meters.isFinite ||
        !accuracy.isFinite ||
        !kmh.isFinite ||
        accuracy < 0 ||
        accuracy > 20 ||
        meters < 50 ||
        kmh < 15 ||
        cap < 15 ||
        cap > maxEstimateKmh ||
        kmh > cap + 1) {
      return null;
    }
    final earliest = begin.difference(now).inMicroseconds / 1e6;
    final latest = end.difference(now).inMicroseconds / 1e6;
    if (latest < 6 || earliest > 60) return null;
    final maxSpeed = math.min(cap, kmh.floor());
    final fastest = earliest <= 0
        ? maxSpeed
        : math.min(maxSpeed, ((meters - accuracy) * 3.6 / earliest).floor());
    final slowest = math.max(
      math.max(15, (kmh * .65).ceil()),
      ((meters + accuracy) * 3.6 / latest).ceil(),
    );
    return fastest >= slowest ? SpeedBand(slowest, fastest) : null;
  }
}

class History {
  History(this.events, this.checked);
  final List<SignalEvent> events; // chronological
  final DateTime checked;
  SignalEvent get last => events.last;

  factory History.fromPoll(Map<String, dynamic> payload, DateTime now) =>
      History.parse(payload, now, trimLateTail: true);

  factory History.parse(
    Map<String, dynamic> payload,
    DateTime now, {
    bool trimLateTail = false,
  }) {
    final ordered = <SignalEvent>[];
    final rows = payload['value'];
    if (rows is! List) {
      throw const FormatException('Signal observations missing');
    }
    DateTime? previous;
    for (final entry in rows) {
      if (entry is! Map ||
          entry['phenomenonTime'] is! String ||
          entry['resultTime'] is! String) {
        throw const FormatException('Signal timestamps missing');
      }
      final time = DateTime.parse(entry['phenomenonTime'] as String);
      final received = DateTime.parse(entry['resultTime'] as String);
      if (previous != null && received.isAfter(previous) ||
          !time.isUtc ||
          !received.isUtc ||
          time.isAfter(now) ||
          received.isAfter(now.add(const Duration(seconds: 2))) ||
          ordered.isNotEmpty && !time.isBefore(ordered.last.when)) {
        throw const FormatException('Inconsistent signal times');
      }
      final lag = received.difference(time);
      const maxLag = Duration(seconds: 8);
      // Preserve a contiguous recent sequence if only older polling data
      // arrived late. Never skip a gap to join observations across it.
      if (lag > maxLag && trimLateTail && ordered.length >= 2) break;
      if (lag.abs() > maxLag) {
        throw const FormatException('Inconsistent signal times');
      }
      previous = received;
      ordered.add(SignalEvent(time, Phase.parse(entry['result'])));
    }
    if (ordered.isEmpty) throw const FormatException('Missing signal');
    return History(ordered.reversed.toList(), now);
  }

  bool fresh(DateTime now) =>
      events.isNotEmpty &&
      !now.isBefore(checked) &&
      now.difference(checked).inSeconds < 9 &&
      !last.when.isAfter(now) &&
      now.difference(last.when).inSeconds < 100 &&
      (last.phase != Phase.green || now.difference(last.when).inSeconds < 65) &&
      (last.phase != Phase.amber && last.phase != Phase.prepare ||
          now.difference(last.when).inSeconds < 5);

  GreenWindow? estimate(DateTime now) {
    if (!fresh(now) || last.phase != Phase.green && last.phase != Phase.red) {
      return null;
    }
    final greens = <int>[
      for (int i = 0; i < events.length; i++)
        if (events[i].phase == Phase.green) i,
    ];
    if (greens.length < 4) return null;
    final initial = greens[greens.length - 4];
    const cycle = [Phase.green, Phase.amber, Phase.red, Phase.prepare];
    // Fractional controller times affect both the spread limit and the latest
    // possible green onset. Round only the final value shown to the driver.
    const second = Duration.microsecondsPerSecond;
    int diff(int a, int b) =>
        events[b].when.difference(events[a].when).inMicroseconds;
    for (var i = initial; i < events.length; i++) {
      final phase = events[i].phase;
      if (phase != cycle[(i - initial) % 4]) return null;
      if (i + 1 == events.length) continue;
      final elapsed = diff(i, i + 1);
      if (elapsed < second ||
          phase == Phase.prepare && elapsed > 3 * second ||
          phase == Phase.amber && elapsed > 6 * second ||
          phase == Phase.red && elapsed < 3 * second) {
        return null;
      }
    }
    final periods = <int>[], lengths = <int>[];
    for (var i = initial; i < greens.last; i += 4) {
      periods.add(diff(i, i + 4));
      lengths.add(diff(i, i + 1));
    }
    if (last.phase == Phase.red) {
      lengths.add(diff(greens.last, greens.last + 1));
    }
    final pMin = periods.reduce(math.min), pMax = periods.reduce(math.max);
    final gMin = lengths.reduce(math.min), gMax = lengths.reduce(math.max);
    if (pMin < 30 * second ||
        pMax > 150 * second ||
        pMax - pMin > 4 * second ||
        gMin < 12 * second ||
        gMax - gMin > 4 * second ||
        pMin - gMax < 7 * second) {
      return null;
    }

    final anchor = events[greens.last].when;
    final red = last.phase == Phase.red;
    // Use the intersection of historic intervals with an additional margin
    // on each side. Do not extrapolate further than the very next green.
    final begin = anchor.add(
      Duration(microseconds: (red ? pMax : 0) + 4 * second),
    );
    final end = anchor.add(
      Duration(microseconds: (red ? pMin : 0) + gMin - 5 * second),
    );
    if (red && now.difference(anchor).inMicroseconds >= pMin ||
        !now.isBefore(end) ||
        end.difference(begin).inSeconds < 3) {
      return null;
    }
    return GreenWindow(begin, end);
  }
}

/// Merge the two transports for one stream. A duplicate push cannot refresh
/// a phase. A contradiction between a snapshot and push invalidates the
/// reading in either order until a fresh poll or a strictly newer event.
class SignalSeries {
  History? _history;
  History? get current => _history;
  DateTime? _latest;
  bool _fromPoll = false;

  // Retain the timestamp even when hiding the reading. Otherwise a late
  // response could revive the preceding phase.
  void clear() => _history = null;

  bool push(Map<String, dynamic> row, DateTime now) {
    if (row.isEmpty) return false;
    final History change;
    try {
      change = History.fromPoll({
        'value': [row],
      }, now);
    } on FormatException {
      return false;
    }
    final event = change.last;
    if (!change.fresh(now) ||
        now.difference(event.when) > const Duration(seconds: 8)) {
      return false;
    }
    final previous = _history;
    if (_latest != null && !event.when.isAfter(_latest!)) {
      if (_fromPoll &&
          previous != null &&
          event.when == _latest &&
          event.phase != previous.last.phase) {
        clear();
        return true;
      }
      return false;
    }
    _latest = event.when;
    _fromPoll = false;
    _history = previous == null || !previous.fresh(now)
        ? change
        : History([
            ...previous.events.skip(math.max(0, previous.events.length - 23)),
            event,
          ], now);
    return true;
  }

  /// [before] is the reading when the request was sent. A poll already in
  /// flight at the time of a conflict cannot confirm the disputed instant.
  bool poll(History result, History? before) {
    final event = result.last;
    if (_latest != null && event.when.isBefore(_latest!)) return false;
    if (event.when == _latest) {
      final current = _history;
      if (current == null && before != null) return false;
      if (current != null && event.phase != current.last.phase) {
        clear();
        return true;
      }
    }
    _latest = event.when;
    _fromPoll = true;
    _history = result;
    return true;
  }
}

Future<History> hamburgHistory(http.Client client, int stream) async {
  final uri = Uri.https(
    'tld.iot.hamburg.de',
    '/v1.1/Datastreams($stream)/Observations',
    {
      r'$top': '24',
      r'$orderby': 'resultTime desc',
      r'$select': 'phenomenonTime,resultTime,result',
    },
  );
  final response = await client
      .get(uri, headers: {'User-Agent': 'PrioCar/2.4 (de.nabil.priocar)'})
      .timeout(const Duration(seconds: 5));
  if (response.statusCode != 200) {
    throw const FormatException('Signal feed unavailable');
  }
  final data = jsonDecode(utf8.decode(response.bodyBytes));
  if (data is! Map<String, dynamic>) {
    throw const FormatException('Invalid signal response');
  }
  return History.fromPoll(data, DateTime.now().toUtc());
}
