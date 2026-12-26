import "dart:async";
import 'dart:math' as math;

import 'package:flutter/services.dart';

class Axis3 {
  const Axis3(this.x, this.y, this.z);
  static const zero = Axis3(0, 0, 0);
  final double x, y, z;
  Axis3 operator +(Axis3 v) => Axis3(x + v.x, y + v.y, z + v.z);
  Axis3 operator -(Axis3 v) => Axis3(x - v.x, y - v.y, z - v.z);
  Axis3 operator *(double k) => Axis3(x * k, y * k, z * k);
  double dot(Axis3 v) => x * v.x + y * v.y + z * v.z;
  Axis3 cross(Axis3 v) =>
      Axis3(y * v.z - z * v.y, z * v.x - x * v.z, x * v.y - y * v.x);
  double get norm => math.sqrt(dot(this));
  Axis3 get unit => norm < 1e-8 ? zero : this * (1 / norm);
}

typedef Movement = ({
  double time,
  Axis3 acceleration,
  Axis3 up,
  Axis3 rotation,
});
Movement? readMovement(Object? raw) {
  if (raw is! List<double> ||
      raw.length != 11 ||
      raw.any((v) => !v.isFinite) ||
      raw[0] <= 0 ||
      raw[1] != 0 && raw[1] != 1) {
    return null;
  }
  Axis3 v(int i) => Axis3(raw[i], raw[i + 1], raw[i + 2]);
  final up = v(5);
  if ((up.norm - 1).abs() > .05 || v(8).norm > 10) return null;
  final a = raw[1] == 1 ? v(2) - up.unit * 9.80665 : v(2);
  if (a.norm > 50) return null;
  return (time: raw[0], acceleration: a, up: up.unit, rotation: v(8));
}

/// The native channel delivers monotonic times, not GPS instants.
Stream<Movement> movementSamples() =>
    const EventChannel('priocar/motion_samples')
        .receiveBroadcastStream()
        .map(readMovement)
        .where((v) => v != null)
        .cast<Movement>();

typedef AccelSample = ({double at, Axis3 a});

/// Fit a quadratic in actual elapsed time with time zero at the centre.
/// Return the linear coefficient (the derivative), in m/s³.
Axis3? localJerk(List<AccelSample> window) {
  if (window.length < 5) return null;
  final center = window[window.length ~/ 2].at;
  double s1 = 0, s2 = 0, s3 = 0, s4 = 0;
  var y0 = Axis3.zero, y1 = Axis3.zero, y2 = Axis3.zero;
  double? previous;
  for (final p in window) {
    if (previous != null && (p.at <= previous || p.at - previous > .15)) {
      return null;
    }
    previous = p.at;
    final t = p.at - center;
    s1 += t;
    s2 += t * t;
    s3 += t * t * t;
    s4 += t * t * t * t;
    y0 = y0 + p.a;
    y1 = y1 + p.a * t;
    y2 = y2 + p.a * (t * t);
  }
  final n = window.length;
  final a = s2 - s1 * s1 / n, b = s3 - s1 * s2 / n, c = s4 - s2 * s2 / n;
  final det = a * c - b * b;
  if (det < 1e-12) return null;
  return ((y1 - y0 * (s1 / n)) * c - (y2 - y0 * (s2 / n)) * b) * (1 / det);
}

/// Persist only totals, no raw sensor stream, location or absolute times.
class ComfortTotals {
  double seconds = 0,
      jerkIntegral = 0,
      braking = 0,
      peakBrake = 0,
      peakLateral = 0,
      peakVertical = 0,
      peakAt = 0;
  int brakes = 0, bumps = 0, gaps = 0;
  bool loose = false, attempted = false;
  double? rms(int observedMs) =>
      loose ||
          seconds < 10 ||
          observedMs <= 0 ||
          seconds * 1000 < observedMs * .6 ||
          seconds * 1000 > observedMs * 1.1
      ? null
      : math.sqrt(jerkIntegral / seconds);
  double coverage(int observedMs) =>
      observedMs <= 0 ? 0 : (seconds * 1000 / observedMs).clamp(0, 1);
  List<num> encode() => [
    seconds,
    jerkIntegral,
    braking,
    peakBrake,
    peakLateral,
    peakVertical,
    brakes,
    bumps,
    gaps,
    loose ? 1 : 0,
    peakAt,
  ];
  void restore(Object? raw) {
    if (raw is! List ||
        raw.length != 11 ||
        raw.any((v) => v is! num || !v.isFinite || v < 0)) {
      return;
    }
    attempted = true;
    final data = raw.cast<num>();
    seconds = data[0].toDouble();
    jerkIntegral = data[1].toDouble();
    braking = data[2].toDouble();
    peakBrake = data[3].toDouble();
    peakLateral = data[4].toDouble();
    peakVertical = data[5].toDouble();
    brakes = data[6].toInt();
    bumps = data[7].toInt();
    gaps = data[8].toInt();
    loose = data[9] == 1;
    peakAt = data[10].toDouble();
  }
}

/// Calibrate forward from repeated straight speed changes. Compare rotation
/// with lateral acceleration, reject a changing mount or stale speed.
class MotionProcessor {
  final _window = <AccelSample>[];
  Axis3? _up, _forward;
  Axis3 _bias = Axis3.zero, _accum = Axis3.zero;
  double _duration = 0, _spin = 0, _bad = 0, _brake = 0, _bumpUntil = 0;
  double? _time, _speed;
  int _votes = 0;
  bool get calibrated => _votes >= 3;
  double? yawRate;
  void interrupt() {
    _window.clear();
    _up = _forward = null;
    _bias = _accum = Axis3.zero;
    _duration = _spin = _bad = _brake = _bumpUntil = 0;
    _time = _speed = yawRate = null;
    _votes = 0;
  }

  void add(
    Movement sample,
    double? speedMps,
    ComfortTotals totals, {
    double? elapsed,
  }) {
    totals.attempted = true;
    if (speedMps == null ||
        !speedMps.isFinite ||
        speedMps < 0 ||
        speedMps > 100 ||
        totals.loose) {
      interrupt();
      return;
    }
    final t = sample.time, last = _time;
    if (last != null && t <= last) return;
    if (last != null && t - last > .15) {
      totals.gaps++;
      interrupt();
    }
    final dt = _time == null ? 0.0 : t - _time!;
    _time = t;
    final up = _up ??= sample.up;
    final axisRate = sample.rotation.dot(up);
    final tilt = (sample.rotation - up * axisRate).norm;
    if (up.dot(sample.up) < .97 || tilt > 1.3 || axisRate.abs() > 1.6) {
      totals.loose = true;
      interrupt();
      return;
    }
    if (speedMps < .4 && sample.acceleration.norm < .65) {
      _bias = _bias * (1 - dt) + sample.acceleration * dt;
    }
    final a = sample.acceleration - _bias;
    final vertical = a.dot(up);
    final horizontal = a - up * vertical;
    _speed ??= speedMps;
    _duration += dt;
    _accum = _accum + horizontal * dt;
    _spin += axisRate.abs() * dt;
    if (_duration >= 1.0) {
      final dv = speedMps - _speed!;
      if (_spin < .06 &&
          dv.abs() >= .8 &&
          _accum.norm >= .55 &&
          (_accum.norm - dv.abs()).abs() < math.max(1.0, dv.abs() * .5)) {
        final candidate = _accum.unit * dv.sign;
        if (_forward != null && _forward!.dot(candidate) < .85) {
          if (calibrated) {
            totals.loose = true;
            interrupt();
            return;
          }
          _votes = 0;
        }
        _forward =
            (_votes == 0
                    ? candidate
                    : _forward! * _votes.toDouble() + candidate)
                .unit;
        _votes = math.min(8, _votes + 1);
      }
      _speed = speedMps;
      _accum = Axis3.zero;
      _duration = _spin = 0;
    }
    if (!calibrated) return;
    final forward = _forward!, left = up.cross(forward);
    final lateral = a.dot(left), along = a.dot(forward);
    if ((lateral - speedMps * axisRate).abs() > 3.5 && speedMps > 3) {
      _brake = 0;
      _bad += dt;
      yawRate = null;
      _window.clear();
      if (_bad > .4) {
        totals.loose = true;
        interrupt();
      }
      return;
    }
    _bad = 0;
    // The projected gyro is positive anticlockwise, bearings run clockwise.
    yawRate = -axisRate;
    _window.add((at: t, a: Axis3(along, lateral, vertical)));
    if (_window.length < 9) return;
    if (_window.length > 9) _window.removeAt(0);
    final jerk = localJerk(_window);
    if (jerk == null) return;
    final duration = _window[4].at - _window[3].at;
    totals.seconds += duration;
    totals.jerkIntegral += jerk.dot(jerk) * duration;
    if (-along > totals.peakBrake) {
      totals.peakBrake = -along;
      totals.peakAt = elapsed ?? totals.seconds;
    }
    totals.peakLateral = math.max(totals.peakLateral, lateral.abs());
    totals.peakVertical = math.max(totals.peakVertical, vertical.abs());
    if (along < -2.5) {
      if (_brake < .3 && _brake + duration >= .3) totals.brakes++;
      _brake += duration;
      totals.braking += duration;
    } else {
      _brake = 0;
    }
    if (vertical.abs() > 2.7 && t > _bumpUntil) {
      totals.bumps++;
      _bumpUntil = t + .65;
    }
  }
}

/// One foreground subscription per trip, independent of GPS recording.
class MotionFeed {
  MotionFeed(this.now, this.speed, this.elapsed);
  final double? Function() elapsed;
  final DateTime Function() now;
  final double? Function() speed;
  StreamSubscription<Movement>? _stream;
  final _filter = MotionProcessor();
  ComfortTotals? _target;
  DateTime? _last;
  Axis3? _mount;
  double? _gyro;
  bool get moved => _target?.loose == true;
  double? get turnRate {
    final at = _last;
    if (at == null) return null;
    final age = now().difference(at);
    return age.isNegative || age.inMilliseconds > 150 ? null : _gyro;
  }

  void sync(ComfortTotals? target) {
    if (identical(target, _target)) return;
    _target = target;
    _mount = null;
    _gyro = null;
    _last = null;
    _filter.interrupt();
    if (target == null) {
      unawaited(_stream?.cancel());
      _stream = null;
      return;
    }
    target.attempted = true;
    _stream ??= movementSamples().listen(
      (sample) {
        final totals = _target;
        if (totals == null) return;
        // The independent gyro can veto an estimate during a GPS gap.
        // Never feed dead-reckoned speed into the comfort measurement.
        final up = _mount ??= sample.up;
        _gyro = -sample.rotation.dot(up);
        if (up.dot(sample.up) < .97 ||
            (sample.rotation + up * _gyro!).norm > 1.3) {
          totals.loose = true;
        }
        _filter.add(sample, speed(), totals, elapsed: elapsed());
        _last = now();
      },
      onError: (_) {
        _last = null;
        _filter.interrupt();
      },
      onDone: () {
        _last = null;
        _filter.interrupt();
      },
    );
  }
}
