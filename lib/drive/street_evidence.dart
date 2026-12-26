import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart' show LatLng, DistanceHaversine;

import 'lanes.dart';

typedef RoadCheck = Future<bool?> Function(Float64List);
Future<bool?> readStreetEvidence(Float64List fix) => const MethodChannel(
  'priocar/street_evidence',
).invokeMethod<bool>('check', fix);

/// A second plausible parallel inbound with a different signal is a veto
/// even if route geometry alone could select one of the two movements.
bool parallelSignals(
  List<Lane> lanes,
  LatLng point,
  double? heading,
  double accuracy,
) {
  if (lanes.isEmpty || heading == null) return false;
  const unit = 111195.0;
  final scale = unit * math.cos(point.latitudeInRad);
  final east = math.sin(heading * math.pi / 180),
      north = math.cos(heading * math.pi / 180);
  final near = <({Lane lane, double offset, double x, double y})>[];
  for (final lane in lanes) {
    if ((lane.stop.latitude - point.latitude).abs() > .003) continue;
    final x = (lane.stop.longitude - point.longitude) * scale;
    final y = (lane.stop.latitude - point.latitude) * unit;
    final dx = (lane.stop.longitude - lane.approach.longitude) * scale;
    final dy = (lane.stop.latitude - lane.approach.latitude) * unit;
    final len = math.sqrt(dx * dx + dy * dy);
    if (len < 5 || dx * east + dy * north < len * .91) continue;
    final along = (x * dx + y * dy) / len;
    if (along < 0 || along > math.min(250, len + 8)) continue;
    final offset = (x * dy - y * dx) / len;
    if (offset.abs() > math.min(20, accuracy * 1.6 + 2)) continue;
    near.add((lane: lane, offset: offset, x: dx / len, y: dy / len));
    if (near.length > 64) return true;
  }
  near.sort((a, b) => a.offset.abs().compareTo(b.offset.abs()));
  if (near.length < 2) return false;
  final best = near.first;
  // Convert Android's 68% radial precision into cross-track variance.
  final variance = 1 + accuracy * accuracy / (-2 * math.log(.32));
  for (final other in near.skip(1)) {
    if (best.lane.junction == other.lane.junction &&
            best.lane.group == other.lane.group ||
        (best.offset - other.offset).abs() < 4 ||
        best.x * other.x + best.y * other.y < .985) {
      continue;
    }
    final logOdds =
        (other.offset * other.offset - best.offset * best.offset) /
        (2 * variance);
    if (logOdds < math.log(4)) return true;
  }
  return false;
}

/// Evidence may suppress guidance, never replace the measured position.
/// Duplicate or late callbacks do not supply a second independent fix.
class StreetEvidence {
  StreetEvidence({RoadCheck query = readStreetEvidence}) : _query = query;
  final RoadCheck _query;
  static const _distance = DistanceHaversine(roundResult: false);
  DateTime? _time;
  Object? _pending;
  Timer? _timer;
  Completer<bool?>? _answer;

  void _cancelWait() {
    _timer?.cancel();
    _timer = null;
    final answer = _answer;
    _answer = null;
    if (answer != null && !answer.isCompleted) answer.complete(null);
  }

  Future<void> _probe(Float64List row, Completer<bool?> answer) async {
    final token = _pending = Object();
    bool? verdict;
    try {
      verdict = await _query(row);
    } catch (_) {
      // The application can run without a map.
    } finally {
      if (_pending == token) _pending = null;
      if (!answer.isCompleted) answer.complete(verdict);
    }
  }

  LatLng? _point;
  int _revision = 0, _good = 0;
  bool _clear = true, _doubt = false;
  bool get clear => _clear;
  void reset() {
    _pending = null;
    _cancelWait();
    _time = null;
    _point = null;
    _clear = true;
    _doubt = false;
    _revision++;
    _good = 0;
  }

  void gap() {
    _cancelWait();
    _revision++;
    _doubt = true;
    _clear = false;
    _good = 0;
  }

  Future<void> fix({
    required LatLng point,
    required DateTime at,
    required double accuracy,
    required double speed,
    required double? heading,
    required LatLng? planned,
    required List<Lane> lanes,
    required void Function() changed,
  }) async {
    final old = _time, last = _point;
    if (old != null && !at.isAfter(old)) return;
    final step = old == null ? null : at.difference(old);
    _time = at;
    _point = point;
    final sequence = ++_revision;
    _cancelWait();
    final jump =
        last != null &&
        step != null &&
        (_distance(last, point) >
            math.max(7, accuracy) + step.inMilliseconds * (speed + 4) / 1000);
    if (step != null && step.inMilliseconds > 2200 || jump) {
      _doubt = true;
      _good = 0;
    }
    if (!accuracy.isFinite ||
        accuracy <= 0 ||
        accuracy > 18 ||
        planned != null &&
            _distance(planned, point) > math.min(12, math.max(6, accuracy)) ||
        parallelSignals(lanes, point, heading, accuracy)) {
      gap();
      return;
    }
    _clear = !_doubt;
    bool? verdict;
    // Never queue a chain of probes behind a stalled map. Later GPS
    // measurements still get the same local tests without a live renderer.
    if (_pending == null) {
      final answer = _answer = Completer<bool?>();
      const deadline = Duration(milliseconds: 450);
      final request = Stopwatch()..start();
      _timer = Timer(deadline, () {
        if (!answer.isCompleted) answer.complete(null);
      });
      unawaited(
        _probe(
          Float64List.fromList([
            point.latitude,
            point.longitude,
            accuracy,
            speed,
            heading ?? -1,
            if (planned != null) ...[planned.latitude, planned.longitude],
          ]),
          answer,
        ),
      );
      verdict = await answer.future;
      if (_answer == answer) _cancelWait();
      if (request.elapsed > deadline) verdict = null;
    }
    if (sequence != _revision) return;
    final previous = _clear;
    if (verdict == false) {
      gap();
    } else if (_doubt) {
      _good++;
      if (_good >= 2) {
        _clear = true;
        _doubt = false;
        _good = 0;
      }
    }
    if (_clear != previous) changed();
  }
}
