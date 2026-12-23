import 'dart:async';
import 'dart:math' as math;

import 'lanes.dart';
import 'signals.dart';

typedef Wave = ({SpeedBand band, int count});

/// Start with the exact next-line band. Only tighten it. Missing measurements
/// or a different movement at an intervening junction end the sequence.
Wave? commonBand({
  required DateTime now,
  required SpeedBand? first,
  required double accuracy,
  required double kmh,
  required int cap,
  required List<RouteLight> following,
  required Map<int, History> histories,
  bool Function(Lane lane, History sample)? exclude,
}) {
  if (first == null ||
      !first.low.isFinite ||
      !first.high.isFinite ||
      first.low < 15 ||
      first.low > first.high ||
      first.high > kmh ||
      first.high > cap ||
      !accuracy.isFinite ||
      accuracy <= 0) {
    return null;
  }
  num low = first.low, high = first.high;
  int count = 1;
  for (final light in following.take(2)) {
    final lane = light.lane;
    final sample = lane == null ? null : histories[lane.stream];
    if (lane == null ||
        sample == null ||
        !sample.fresh(now) ||
        exclude?.call(lane, sample) == true) {
      break;
    }
    final window = sample.estimate(now);
    final band = window?.band(
      now,
      meters: light.meters,
      accuracy: accuracy + 3,
      kmh: kmh,
      cap: cap,
    );
    if (band == null) break;
    final a = math.max(low, band.low), b = math.min(high, band.high);
    if (a > b || (light.meters + accuracy + 3) * 3.6 / a > 60) break;
    low = a;
    high = b;
    count++;
  }
  return count == 1 ? null : (band: SpeedBand(low, high), count: count);
}

/// Phone-only lookahead. Refresh one bounded set of streams at a time.
/// Late responses cannot reattach to a different trip or route.
class WaveMonitor {
  WaveMonitor(this._read, this._changed, {this.subscribe, this.clock});
  final Stream<Map<String, dynamic>> Function(int)? subscribe;
  final DateTime Function()? clock;
  final _live = <int, StreamSubscription<Map<String, dynamic>>>{};
  final Future<History> Function(int) _read;
  final void Function() _changed;
  final _samples = <int, History>{};
  final _checked = <int, DateTime>{};
  final _busy = <int>{};
  final _failed = <int>{};
  List<RouteLight> _following = const [];
  int _revision = 0;
  Object? _route;
  int? _first;

  void reset() {
    _revision++;
    _route = null;
    _first = null;
    _following = const [];
    _samples.clear();
    for (final subscription in _live.values) {
      unawaited(subscription.cancel());
    }
    _live.clear();
    // Preserve the short request throttle through GPS jitter. A completed
    // request still releases its busy marker even after a route change.
  }

  void update(
    DateTime now,
    Object route,
    Approach first,
    List<RouteLight> lights,
  ) {
    final lane = first.lane;
    if (!identical(route, _route) || _first != lane.stream) {
      reset();
      _route = route;
      _first = lane.stream;
    }
    final head = lights.firstOrNull;
    final bound = head?.lane;
    if (head == null ||
        bound == null ||
        bound.junction != lane.junction ||
        bound.group != lane.group ||
        (head.meters - first.meters).abs() > 12) {
      reset();
      return;
    }
    final next = <RouteLight>[];
    final seen = {(lane.junction, lane.group)};
    for (final candidate in lights.skip(1).take(2)) {
      final other = candidate.lane;
      if (other == null ||
          !seen.add((other.junction, other.group)) ||
          candidate.meters - (next.lastOrNull?.meters ?? first.meters) < 25) {
        break;
      }
      next.add(candidate);
    }
    _following = next;
    final ids = next.map((s) => s.lane!.stream).toSet();
    _samples.removeWhere((stream, _) => !ids.contains(stream));
    for (final stream in _live.keys.toList()) {
      if (!ids.contains(stream)) unawaited(_live.remove(stream)?.cancel());
    }
    _checked.removeWhere(
      (_, at) => now.isBefore(at) || now.difference(at).inSeconds >= 12,
    );
    _failed.removeWhere((stream) => !_checked.containsKey(stream));
    for (final stream in ids) {
      // A route refresh or brief loss of steady speed discards samples,
      // but is not a service error. Reacquire after a short jitter guard.
      final interval = _failed.contains(stream)
          ? 12
          : _samples.containsKey(stream)
          ? 4
          : 1;
      final check = _checked[stream];
      if (_busy.contains(stream) ||
          (check != null &&
              !now.isBefore(check) &&
              now.difference(check).inSeconds < interval)) {
        continue;
      }
      _checked[stream] = now;
      _busy.add(stream);
      // Only subscribe when this exact lane also warrants a snapshot.
      // Reuse its throttle for reconnects and GPS/route jitter.
      if (!_live.containsKey(stream)) _watch(stream, _revision);
      unawaited(_poll(stream, _revision));
    }
  }

  void _watch(int stream, int token) {
    final connect = subscribe;
    if (connect == null) return;
    void ended() {
      if (_revision == token) _live.remove(stream);
    }

    try {
      _live[stream] = connect(stream).listen(
        (row) {
          if (token != _revision || !_live.containsKey(stream)) return;
          final changed = History.withChange(
            _samples[stream],
            row,
            clock?.call() ?? DateTime.now().toUtc(),
          );
          if (changed == null) return;
          _failed.remove(stream);
          _samples[stream] = changed;
          _changed();
        },
        onDone: ended,
        onError: (Object _) => ended(),
        cancelOnError: true,
      );
    } catch (_) {
      // REST remains available if the subscription cannot be started.
    }
  }

  Future<void> _poll(int stream, int token) async {
    final previous = _samples[stream];
    History? value;
    try {
      value = await _read(stream);
    } catch (_) {
      // A failure only removes the lookahead, never the main signal.
    }
    _busy.remove(stream);
    if (token != _revision) return;
    if (!_following.any((s) => s.lane?.stream == stream)) return;
    final current = _samples[stream];
    if (value == null) {
      if (!identical(previous, current)) return;
      _failed.add(stream);
      _samples.remove(stream);
    } else if (current != null &&
        value.last.when == current.last.when &&
        value.last.phase != current.last.phase) {
      _samples.remove(stream);
    } else if (current != null && value.last.when.isBefore(current.last.when)) {
      return;
    } else {
      _failed.remove(stream);
      _samples[stream] = value;
    }
    _changed();
  }

  Wave? band(
    DateTime now,
    SpeedBand? first,
    double accuracy,
    double kmh,
    int cap, {
    bool Function(Lane, History)? exclude,
  }) => commonBand(
    now: now,
    first: first,
    accuracy: accuracy,
    kmh: kmh,
    cap: cap,
    following: _following,
    histories: _samples,
    exclude: exclude,
  );
}
