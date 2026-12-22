part of 'drive.dart';

/// Visual fallback only. Never feed an inferred lamp back into trip, stop,
/// signal, or vehicle telemetry. A short history accommodates both 1 Hz GPS
/// and vehicle speeds delivered in small steps several times a second.
class _BrakeLights {
  _BrakeLights(this._redraw);
  final VoidCallback _redraw;
  static const _hold = Duration(milliseconds: 1400);
  final _samples = <({DateTime at, double mps, double error})>[];
  bool _vehicle = false;
  DateTime? _lastDrop;
  double _brakingSpeed = 0;
  Timer? _timer;

  bool lit(DateTime now, bool vehicle) {
    final drop = _lastDrop;
    return drop != null &&
        vehicle == _vehicle &&
        !now.isBefore(drop) &&
        now.difference(drop) < _hold;
  }

  void reset() {
    _samples.clear();
    _timer?.cancel();
    _timer = null;
    _lastDrop = null;
  }

  void sample(
    DateTime at,
    double speed,
    double error,
    bool vehicle,
    DateTime now,
  ) {
    if (_vehicle != vehicle) reset();
    _vehicle = vehicle;
    _samples.removeWhere((s) => at.difference(s.at) >= Drive._vehicleLifetime);
    if (_samples.isNotEmpty) {
      final last = _samples.last;
      if (at == last.at) return;
      final tolerance = vehicle ? .12 : .3;
      if (at.isBefore(last.at) ||
          speed > last.mps + tolerance ||
          (_lastDrop != null && speed > _brakingSpeed + tolerance)) {
        reset();
      } else if (at.difference(last.at).inMilliseconds < 60) {
        return;
      }
    } else {
      reset();
    }

    // Reject jitter, very short changes and isolated stationary drift.
    // Only a new decrease can extend the light. Equal-speed samples still
    // update the comparison window, including repeated CAN readings.
    if (_samples.isNotEmpty && speed < _samples.last.mps) {
      for (final s in _samples.reversed) {
        final dt = at.difference(s.at).inMicroseconds / 1e6;
        if (dt < .20 || s.mps < .8) continue;
        final drop = s.mps - speed;
        if (drop < (vehicle ? .25 : .5) ||
            drop < .45 * dt ||
            drop < 1.5 * s.error ||
            drop < 1.5 * error ||
            drop > 12 * dt) {
          continue;
        }
        final age = now.difference(at);
        if (age >= _hold) break;
        _brakingSpeed = speed;
        _lastDrop = age.isNegative ? now : at;
        _timer?.cancel();
        _timer = Timer(_hold - now.difference(_lastDrop!), () {
          _lastDrop = null;
          _timer = null;
          _redraw();
        });
        break;
      }
    }
    _samples.add((at: at, mps: speed, error: error));
  }
}
