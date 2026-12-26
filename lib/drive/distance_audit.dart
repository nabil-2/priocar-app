import 'dart:math' as math;

typedef _Fix = ({int at, double speed, double total, double? left});
typedef _Reading = ({int at, double meters, double q});
typedef _Aligned = ({_Reading meter, double total, double? left});

/// Only totals from the longest continuous interval survive the trip.
/// Odometer readings and recent time anchors stay in this temporary buffer.
class DistanceAudit {
  final _points = <_Fix>[];
  final _queue = <_Reading>[];
  _Aligned? _first, _recent;
  int span = 0, resets = 0, gaps = 0, reverse = 0;
  double integrated = 0, odometer = 0, quantum = 1000;
  double? mapMeters;
  bool get available => span > 0;
  double get residual => odometer - integrated;
  bool get resolved => available && odometer > quantum && integrated > quantum;
  bool get deviates =>
      resolved && residual.abs() > quantum + math.max(100, integrated * .1);
  void cut({bool gap = false}) {
    if (gap && _points.isNotEmpty) gaps++;
    _queue.clear();
    _points.clear();
    _first = _recent = null;
  }

  void fix(
    DateTime stamp,
    double kmh, {
    double? remaining,
    bool reversing = false,
  }) {
    final at = stamp.millisecondsSinceEpoch;
    if (reversing) {
      reverse++;
      cut();
      return;
    }
    if (!kmh.isFinite || kmh < 0 || kmh > 350) {
      cut(gap: true);
      return;
    }
    final speed = kmh / 3.6;
    final last = _points.lastOrNull;
    if (last != null && at <= last.at) return;
    final left = remaining != null && remaining.isFinite && remaining >= 0
        ? remaining
        : null;
    if (last != null &&
        (at - last.at > 10000 ||
            (last.left == null) != (left == null) ||
            left != null &&
                last.left != null &&
                (left - last.left!).abs() > (at - last.at) * .11 + 50)) {
      cut(gap: true);
    }
    final prev = _points.lastOrNull;
    final total = prev == null
        ? 0.0
        : prev.total + (speed + prev.speed) * (at - prev.at) / 2000;
    _points.add((at: at, speed: speed, total: total, left: left));
    while (_points.length > 96 ||
        _points.length > 2 && at - _points.first.at > 20000) {
      _points.removeAt(0);
    }
    _align();
  }

  void reading(DateTime stamp, double km, {double stepMeters = 1000}) {
    if (!km.isFinite ||
        km < 0 ||
        km > 10000000 ||
        !stepMeters.isFinite ||
        stepMeters < 1 ||
        stepMeters > 1000) {
      return;
    }
    final at = stamp.millisecondsSinceEpoch;
    if (_queue.isNotEmpty && at <= _queue.last.at ||
        _recent != null && at <= _recent!.meter.at) {
      return;
    }
    if (_queue.length >= 64) {
      _queue.removeAt(0);
    }
    _queue.add((at: at, meters: km * 1000, q: stepMeters));
    _align();
  }

  void _align() {
    if (_points.length < 2) return;
    while (_queue.isNotEmpty && _queue.first.at <= _points.last.at) {
      final m = _queue.removeAt(0);
      if (m.at < _points.first.at) continue;
      final index = _points.indexWhere((f) => f.at >= m.at, 1);
      final a = _points[index - 1], b = _points[index];
      final t = (m.at - a.at) / (b.at - a.at);
      final speed = a.speed + t * (b.speed - a.speed);
      final sum = a.total + (m.at - a.at) * (a.speed + speed) / 2000;
      final left = a.left == null || b.left == null
          ? null
          : a.left! + t * (b.left! - a.left!);
      final current = (meter: m, total: sum, left: left);
      final recent = _recent;
      if (recent != null) {
        final delta = m.meters - recent.meter.meters;
        if (delta < 0 ||
            delta >
                math.max(recent.meter.q, m.q) +
                    (m.at - recent.meter.at) * .11) {
          resets++;
          _first = null;
        }
      }
      _recent = current;
      final first = _first ??= current;
      final ms = m.at - first.meter.at;
      if (ms <= span) continue;
      span = ms;
      integrated = sum - first.total;
      odometer = m.meters - first.meter.meters;
      quantum = math.max(first.meter.q, m.q);
      mapMeters = first.left != null && left != null && first.left! >= left
          ? first.left! - left
          : null;
    }
  }

  List<num?> get encoded => [
    span,
    integrated,
    odometer,
    quantum,
    mapMeters,
    gaps,
    resets,
    reverse,
  ];
  static DistanceAudit read(Object? data) {
    final result = DistanceAudit();
    if (data case [
      int ms,
      num speed,
      num odo,
      num q,
      final map,
      int gaps,
      int resets,
      int reverse,
    ]) {
      if (ms < 0 ||
          ms > 86400000 ||
          [
            speed,
            odo,
            q,
            gaps,
            resets,
            reverse,
          ].any((n) => !n.isFinite || n < 0) ||
          q < 1 ||
          q > 1000 ||
          speed > 1e7 ||
          odo > 1e7) {
        return result;
      }
      result
        ..span = ms
        ..integrated = speed.toDouble()
        ..odometer = odo.toDouble()
        ..quantum = q.toDouble()
        ..gaps = gaps
        ..resets = resets
        ..reverse = reverse;
      if (map is num && map.isFinite && map >= 0 && map <= 1e7) {
        result.mapMeters = map.toDouble();
      }
    }
    return result;
  }
}
