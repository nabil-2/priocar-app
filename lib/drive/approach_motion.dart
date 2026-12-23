import 'forecast.dart';
import 'lanes.dart';
import 'signals.dart';

enum ArrivalStatus { fits, borderline, stop }

/// Seconds to the line at measured speed. The interval includes the position
/// uncertainty and the same three-metre stop-line allowance as the speed band.
class LineArrival {
  const LineArrival(
    this.seconds,
    this.earliest,
    this.latest,
    this.status,
    this.waitSeconds,
  );
  final double seconds, earliest, latest;
  final ArrivalStatus status;
  final int? waitSeconds;

  String get label => switch (status) {
    ArrivalStatus.fits => 'Passt voraussichtlich',
    ArrivalStatus.borderline => 'Wechsel möglich',
    ArrivalStatus.stop =>
      waitSeconds == null ? 'Halt einplanen' : 'ca. $waitSeconds s Wartezeit',
  };
}

class ApproachState {
  const ApproachState({
    this.queued = false,
    this.steady = false,
    this.arrival,
    this.stoppedSince,
    this.fix,
    this.lane,
    this.meters,
  });

  final bool queued, steady;
  final LineArrival? arrival;
  final DateTime? stoppedSince, fix;
  final Lane? lane;
  final double? meters;
}

const _gap = Duration(milliseconds: 2200);

/// Short-lived state for one matched approach. Only GPS fixes advance the
/// detector. Screen refreshes and repeated signal polls must not count as motion.
class ApproachMotion {
  Lane? _lane;
  DateTime? _fix, _still, _roll, _previousStop, _cruise;
  double _meters = 0, _speed = 0, _error = 0, _cruiseSpeed = 0;
  double? _origin;
  bool _queued = false, _steady = false, _moved = false;
  ArrivalStatus? _candidate;
  DateTime? _since, _phaseAt;

  void reset() {
    _lane = null;
    _fix = _still = _roll = _previousStop = _cruise = null;
    _origin = null;
    _queued = _steady = _moved = false;
    _candidate = _since = _phaseAt = null;
  }

  /// Between location fixes, a vehicle speed can disprove a continuous
  /// stop or cruise. It supplies no new distance, direction or dwell time.
  void checkSpeed(double? kmh) {
    if (kmh == null) {
      reset();
      return;
    }
    if (kmh > 1.5) _still = null;
    if (kmh < 4) _roll = null;
    if (kmh < 12 || kmh > maxEstimateKmh || (kmh - _cruiseSpeed).abs() > 2) {
      _cruise = _since = null;
      _candidate = null;
      _steady = false;
    }
  }

  void update({
    required Approach? approach,
    required DateTime fix,
    required DateTime now,
    required double kmh,
    required double accuracy,
    required bool hasSpeed,
    required double speedAccuracy,
    bool vehicleSpeed = false,
    required History? history,
    Duration? correction,
    double? extraWait,
    bool unstable = false,
  }) {
    if (approach == null ||
        !approach.meters.isFinite ||
        approach.meters < .5 ||
        approach.meters > 250 ||
        !hasSpeed ||
        !kmh.isFinite ||
        kmh < 0 ||
        !accuracy.isFinite ||
        accuracy <= 0 ||
        accuracy > 12 ||
        (!vehicleSpeed &&
            (!speedAccuracy.isFinite ||
                speedAccuracy < 0 ||
                speedAccuracy > 2)) ||
        now.difference(fix) > _gap ||
        fix.difference(now).inMilliseconds > 1000) {
      reset();
      return;
    }
    final last = _fix;
    if (_lane != approach.lane ||
        last == null ||
        fix.isBefore(last) ||
        fix.difference(last) > _gap) {
      reset();
    } else if (fix == last) {
      return;
    } else {
      final elapsed = fix.difference(last).inMicroseconds / 1e6;
      final expected = elapsed * (_speed + kmh) / 7.2;
      if ((_meters - approach.meters - expected).abs() >
          accuracy + _error + 4) {
        reset();
      }
    }
    _lane = approach.lane;
    _fix = fix;
    _meters = approach.meters;
    _speed = kmh;
    _error = accuracy + 3;
    _trackStops(fix);
    _trackCruise(fix);

    final phase = history?.events.lastOrNull?.when;
    final next = unstable
        ? null
        : _classify(now, history, correction, extraWait);
    if (_candidate != next?.status || _phaseAt != phase) {
      _candidate = next?.status;
      _phaseAt = phase;
      _since = fix;
    }
  }

  void _trackStops(DateTime fix) {
    if (_speed <= 1.5) {
      _still ??= fix;
      _roll = null;
      if (fix.difference(_still!) < const Duration(seconds: 1)) return;
      // A low-speed start must have lasted for two distinct moving fixes
      // and reduced the measured range before this counts as another stop.
      if (_moved && _origin != null && _origin! - _meters >= 2.5) {
        if (_previousStop != null &&
            fix.difference(_previousStop!) <= const Duration(seconds: 75)) {
          _queued = true;
        }
        _previousStop = fix;
      }
      _origin = _meters;
      _moved = false;
    } else {
      _still = null;
      if (_speed > 28) {
        _origin = _roll = null;
        _moved = false;
      } else if (_origin != null && _speed >= 4) {
        _roll ??= fix;
        if (fix.difference(_roll!) >= const Duration(milliseconds: 700)) {
          _moved = true;
        }
      } else {
        _roll = null;
      }
    }
  }

  void _trackCruise(DateTime fix) {
    if (_speed < 12 ||
        _speed > maxEstimateKmh ||
        (_speed - _cruiseSpeed).abs() > 2) {
      _cruise = null;
    }
    if (_speed >= 12 && _speed <= maxEstimateKmh && _cruise == null) {
      _cruise = fix;
      _cruiseSpeed = _speed;
    }
    final duration = _cruise == null ? Duration.zero : fix.difference(_cruise!);
    if (duration >= const Duration(seconds: 6)) {
      _queued = false;
      _previousStop = _roll = null;
      _moved = false;
      _origin = null;
    }
    _steady = !_queued && duration >= const Duration(seconds: 3);
  }

  ApproachState read({
    required Approach? approach,
    required DateTime now,
    required History? history,
    Duration? correction,
    double? extraWait,
    bool unstable = false,
  }) {
    final fix = _fix;
    if (fix == null ||
        _lane != approach?.lane ||
        now.difference(fix) > _gap ||
        fix.difference(now).inMilliseconds > 1000) {
      return const ApproachState();
    }
    final prediction = !unstable && _phaseAt == history?.events.lastOrNull?.when
        ? _classify(now, history, correction, extraWait)
        : null;
    // Never hold a positive verdict over a boundary or a changed signal.
    // Wait for consistent new fixes before leaving the borderline state.
    final confirmed =
        prediction != null &&
        _candidate == prediction.status &&
        _phaseAt == history?.last.when &&
        _since != null &&
        fix.difference(_since!) >= const Duration(milliseconds: 700);
    final arrival = prediction == null || confirmed
        ? prediction
        : LineArrival(
            prediction.seconds,
            prediction.earliest,
            prediction.latest,
            ArrivalStatus.borderline,
            null,
          );
    return ApproachState(
      queued: _queued,
      steady: _steady,
      arrival: arrival,
      stoppedSince: _still,
      fix: fix,
      lane: _lane,
      meters: _meters,
    );
  }

  LineArrival? _classify(
    DateTime now,
    History? history,
    Duration? correction,
    double? extraWait,
  ) {
    if (!_steady ||
        history == null ||
        history.events.isEmpty ||
        !history.fresh(now) ||
        _meters <= _error ||
        _speed < 12) {
      return null;
    }
    final fit = forecast(history, now, correction: correction);
    final window = fit?.window;
    if (window == null) return null;
    final age = now.difference(_fix!).inMicroseconds / 1e6;
    if (age < 0) return null;
    final seconds = _meters * 3.6 / _speed - age;
    final error = _error * 3.6 / _speed;
    final first = seconds - error;
    final last = seconds + error;
    if (first < 1 || last > 60) return null;
    final start = window.begin.difference(now).inMicroseconds / 1e6;
    final end = window.end.difference(now).inMicroseconds / 1e6;
    if (end <= 0) return null;
    var status = first > start && last < end
        ? ArrivalStatus.fits
        : last < start || first > end
        ? ArrivalStatus.stop
        : ArrivalStatus.borderline;
    final change = fit?.transition;
    int? wait;
    if (history.last.phase == Phase.red && change != null) {
      // The forecast, line-crossing comparison and speed limits still
      // refer to the real stop line. A possible queue can only qualify a
      // fit as uncertain, never turn a predicted stop into a green light.
      final delay = extraWait != null && extraWait.isFinite
          ? extraWait.clamp(0.0, 20.0)
          : 0.0;
      final release = change.difference(now).inMicroseconds / 1e6 + delay;
      if (delay > 0 && status == ArrivalStatus.fits && first <= release) {
        status = ArrivalStatus.borderline;
      }
      if (last < start) wait = (release - seconds).round();
    }
    return LineArrival(
      seconds,
      first,
      last,
      status,
      wait != null && wait >= 2 ? wait : null,
    );
  }
}
