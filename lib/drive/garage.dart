part of 'drive.dart';

/// The names are also asset names, native renderer IDs and preference values.
/// The arrow has no model or thumbnail.
enum Vehicle {
  arrow('Navigationspfeil'),
  gt3rs('Porsche 911 GT3 RS'),
  spider('Ferrari 458 Spider', 'Offenes Verdeck'),
  lc70('Toyota Land Cruiser 70', 'Mit Schnorchel'),
  g63('Mercedes-AMG G 63'),
  s63('Mercedes-AMG S 63'),
  bodo('BRABUS BODO'),
  rs3('Audi RS 3'),
  rs6('Audi RS 6'),
  rs7('Audi RS 7'),
  golf6r('VW Golf 6 R', 'Dreitürer');

  const Vehicle(this.label, [this.detail]);
  final String label;
  final String? detail;
  int get doorMask => switch (this) {
    Vehicle.arrow => 0,
    Vehicle.bodo || Vehicle.spider || Vehicle.gt3rs => 3,
    Vehicle.golf6r => 19,
    _ => 31,
  };
}

/// Own the stop once per Drive, independently of platform view recreation.
/// The two displays share automatic events and own their manual controls.
class Garage {
  Garage._(this._drive);
  final Drive _drive;
  Vehicle _vehicle = Vehicle.arrow;
  final _paints = <Vehicle, VehiclePaint>{};
  bool _onRed = true, _hold = true;
  Vehicle get vehicle => _vehicle;
  VehiclePaint get paint => paintFor(_vehicle);
  VehiclePaint paintFor(Vehicle car) =>
      _paints[car] ?? car.paints.firstOrNull ?? VehiclePaint.black;
  String _paintKey(Vehicle car) => 'vehiclePaint.${car.name}';
  bool get car => _vehicle != Vehicle.arrow;
  bool get onRed => _onRed;
  bool get hold => _hold;

  bool _chosen = false, _redChosen = false, _holdChosen = false;

  void _restore(SharedPreferences prefs) {
    if (_chosen) {
      prefs.setString('vehicle', _vehicle.name);
    } else {
      final id = prefs.get('vehicle');
      _vehicle =
          Vehicle.values.where((v) => v.name == id).firstOrNull ??
          Vehicle.arrow;
    }
    for (final car in Vehicle.values) {
      if (car.paints.isEmpty) continue;
      final key = _paintKey(car);
      // Choices made while preferences were loading win for that model only,
      // including an explicit return to its original finish.
      final chosen = _paints[car];
      if (chosen != null) {
        prefs.setString(key, chosen.name);
      } else {
        final id = prefs.get(key);
        final stored = car.paints.where((p) => p.name == id).firstOrNull;
        if (stored != null) _paints[car] = stored;
      }
    }
    if (_redChosen) {
      prefs.setBool('vehicleAtRed', _onRed);
    } else {
      _onRed = prefs.get('vehicleAtRed') != false;
    }
    if (_holdChosen) {
      prefs.setBool('vehicleHold', _hold);
    } else {
      _hold = prefs.get('vehicleHold') != false;
    }
  }

  void select(Vehicle value) {
    _chosen = true;
    _drive._brakeLights.reset();
    _vehicle = value;
    _drive._prefs?.setString('vehicle', value.name);
    _cancel();
    _resetBraking();
    _drive._emit();
  }

  void setPaint(VehiclePaint value) {
    if (!_vehicle.paints.contains(value) || _paints[_vehicle] == value) return;
    _paints[_vehicle] = value;
    _drive._prefs?.setString(_paintKey(_vehicle), value.name);
    _drive._emit();
  }

  void setOnRed(bool value) {
    _redChosen = true;
    _onRed = value;
    _drive._prefs?.setBool('vehicleAtRed', value);
    if (!value && _signal != null) _cancel();
    _drive._emit();
  }

  void setHold(bool value) {
    _holdChosen = true;
    _hold = value;
    _drive._prefs?.setBool('vehicleHold', value);
    _drive._emit();
  }

  // Never infer a stationary car from a missing speed or lost GPS. The
  // explicit Hamburg example is the only simulated exception.
  bool get available =>
      car &&
      !_drive._disposed &&
      _drive.visible &&
      !_drive._googleGuidance &&
      _drive.here != null &&
      (_drive.demo || _drive.stoppedForComparison);

  // A moving preview is always explicit and local to the display.
  // Both screens require a confirmed stop for automatic close-ups.
  bool get canPreview =>
      available || (_drive.visible && _reliable && !_drive._unsafeStop);
  bool _rollingPreview = false;

  bool get projectedAvailable =>
      car &&
      !_drive._disposed &&
      _drive.projecting &&
      !_drive._googleGuidance &&
      _drive._stationaryFix;

  bool _bookend = false;

  bool get canProjectPreview =>
      _drive.projecting && _reliable && !_drive._unsafeStop;

  bool get projectedFocus =>
      projectedAvailable && (_bookend || _signal != null) && _started != null;

  bool get _reliable =>
      car &&
      !_drive._disposed &&
      !_drive._googleGuidance &&
      !_drive.demo &&
      !_drive._reverse &&
      (_drive.visible || _drive.projecting) &&
      _drive.located &&
      _drive._freshFix(_drive.now) &&
      _drive._speedKnown &&
      _drive.accuracy > 0 &&
      _drive.accuracy <= 12 &&
      _drive.kmh >= 0 &&
      _drive.kmh <= 350;

  double get speedMps => _reliable ? _drive.kmh / 3.6 : 0.0;
  DateTime? get speedFix => _reliable ? _drive._fix : null;

  DateTime? _lastFix, _braking;
  double _lastSpeed = 0;
  Object? _target;

  void _resetBraking() {
    _lastFix = _braking = null;
    _target = null;
  }

  // Only measured deceleration near the actual stop line or route endpoint
  // may start the small approach movement. It does not activate the close-up.
  Object? _stopTarget(DateTime now) {
    final d = _drive;
    if (d.progress?.offRoute == true) return null;
    final approach = d.approach;
    if (approach != null &&
        !approach.usesIndicator &&
        approach.meters >= 1 &&
        approach.meters <= 12) {
      final h = d.current;
      if (!_onRed ||
          h == null ||
          h.last.phase != Phase.red ||
          now.difference(h.checked) >= const Duration(seconds: 6) ||
          h.last.when.isAfter(h.checked) ||
          d.approachState.queued) {
        return null;
      }
      return approach.lane;
    }
    final route = d.route;
    final path = d.progress;
    if (route != null &&
        path != null &&
        path.meters >= 0 &&
        path.meters <= 12 &&
        d.here != null &&
        CameraIndex.distance(d.here!, route.points.last) <= 16) {
      return route;
    }
    return null;
  }

  void _trackBraking() {
    final fix = _drive._fix;
    if (fix == null || !_reliable || _drive._unsafeStop) {
      _resetBraking();
      return;
    }
    final speed = _drive.kmh;
    final previous = _lastFix;
    final gap = previous == null ? null : fix.difference(previous);
    final target = speed <= 8 ? _stopTarget(_drive.now) : null;
    if (previous == fix) {
      // A fresh light observation can complete the evidence on this fix.
      // Repainting that fix cannot renew the deceleration window.
      if (_braking == fix && _target == null) _target = target;
      if (_target != target || _started != null || speed > _lastSpeed + .6) {
        _braking = null;
      }
      return;
    }
    if (target == null ||
        _target != target ||
        _started != null ||
        gap == null ||
        gap.isNegative ||
        gap > const Duration(milliseconds: 2200) ||
        speed > _lastSpeed + .6) {
      _braking = null;
    }
    if (speed > 1.5 &&
        speed <= 8 &&
        _started == null &&
        gap != null &&
        gap >= const Duration(milliseconds: 200) &&
        gap <= const Duration(milliseconds: 2200) &&
        _lastSpeed - speed >= 1.2 &&
        _lastSpeed <= 23) {
      _braking = fix;
    }
    _target = target;
    _lastFix = fix;
    _lastSpeed = speed;
  }

  bool get approachingStop {
    final began = _braking;
    if (began == null || _target == null || !_reliable || _started != null) {
      return false;
    }
    final now = _drive.now;
    final age = now.difference(began);
    // Bridge only the short dwell used to confirm a light or an arrival.
    return !age.isNegative &&
        age < Duration(seconds: _target is Lane ? 4 : 8) &&
        _stopTarget(now) == _target;
  }

  static const _duration = Duration(seconds: 10);
  DateTime? _started, _waiting;
  ({Lane lane, DateTime stop, DateTime red})? _signal;
  DateTime? _consumedStop;
  Timer? _timeout;
  bool get focused =>
      _started != null && (available || _rollingPreview && canPreview);

  // A deliberately opened stationary view and the trip bookends have
  // no timer. Automatic traffic-light views keep their own phase rules.
  bool get slowOrbit =>
      _started != null &&
      _signal == null &&
      !_drive.demo &&
      !_rollingPreview &&
      (available || _bookend && projectedAvailable);

  void _cancel() {
    _rollingPreview = false;
    _bookend = false;
    _timeout?.cancel();
    _timeout = null;
    _waiting = null;
    _started = null;
    _signal = null;
  }

  void dismiss() {
    if (_started == null && _waiting == null && _braking == null) return;
    _braking = null;
    if (_started != null && !_drive.demo) {
      _consumedStop = _drive.approachState.stoppedSince ?? _consumedStop;
    }
    _cancel();
    _drive._emit();
  }

  void show() {
    if (!canPreview) return;
    _cancel();
    _rollingPreview = !available;
    _started = _drive.now;
    _drive._emit();
  }

  // Call with the new route/position already committed, before the next emit.
  void _trip({bool firstFix = false}) {
    _cancel();
    if (!available && !projectedAvailable) {
      // The explicit Fahrtanzeige action can itself start GPS. Only its
      // first reading may qualify, never a later stop along the way.
      if (firstFix &&
          car &&
          (_drive.visible || _drive.projecting) &&
          _drive._fix == null) {
        _waiting = _drive.now;
      }
      return;
    }
    _bookend = true;
    _started = _drive.now;
  }

  void _sync() {
    _trackBraking();
    if (_drive._unsafeStop) {
      _cancel();
      return;
    }
    if (!_drive.visible &&
        (_signal == null && !_bookend && _waiting == null ||
            !_drive.projecting)) {
      _cancel();
    }
    if (_waiting case final requested?) {
      final elapsed = _drive.now.difference(requested);
      if (!_drive.tripActive ||
          (!_drive.visible && !_drive.projecting) ||
          _drive._googleGuidance ||
          elapsed.isNegative ||
          elapsed >= const Duration(seconds: 8)) {
        _cancel();
      } else if (_drive._fix == null) {
        return;
      } else {
        _trip();
      }
    }
    if (!available && !projectedAvailable && !(_rollingPreview && canPreview)) {
      _cancel();
      return;
    }
    final now = _drive.now;
    final history = _drive.current;
    if (_onRed && !_drive.demo && !_rollingPreview && !slowOrbit) {
      _checkLight(now, history);
    }
    final start = _started;
    if (start == null) return;
    final elapsed = now.difference(start);
    final holding = slowOrbit || _signal != null && _hold;
    if (elapsed.isNegative || (!holding && elapsed >= _duration)) {
      _cancel();
      return;
    }
    // GPS may stop arriving with the map still visible. Enforce the same
    // freshness deadline as Drive even between its one-second UI updates.
    var remaining = holding ? null : _duration - elapsed;
    void limit(DateTime until) {
      final left = until.difference(now);
      if (remaining == null || left < remaining!) remaining = left;
    }

    if (!_drive.demo && _drive._fix != null) {
      limit(_drive._fix!.add(const Duration(milliseconds: 2201)));
    }
    if (_signal != null && history != null) {
      limit(history.checked.add(const Duration(seconds: 6)));
    }
    _timeout?.cancel();
    if (remaining != null) _timeout = Timer(remaining!, dismiss);
  }

  void _checkLight(DateTime now, History? history) {
    if (_drive.approach?.usesIndicator == true) {
      if (_signal != null) _cancel();
      return;
    }
    final motion = _drive.approachState;
    final lane = motion.lane;
    final stop = motion.stoppedSince;
    final fix = motion.fix;
    final distance = motion.meters;
    final signal = _signal;
    if (motion.queued ||
        lane == null ||
        stop == null ||
        fix == null ||
        fix.isAfter(now) ||
        fix.difference(stop) < const Duration(seconds: 2) ||
        distance == null ||
        !distance.isFinite ||
        distance < 1 ||
        distance > 60 ||
        history == null ||
        now.difference(history.checked) >= const Duration(seconds: 6) ||
        history.last.when.isAfter(history.checked)) {
      if (signal != null) _cancel();
      return;
    }
    if (signal != null) {
      if (signal.lane != lane ||
          signal.stop != stop ||
          !_sameCycle(history.events, signal.red)) {
        _cancel();
      }
      return;
    }
    if (history.last.phase != Phase.red || _consumedStop == stop) return;
    _consumedStop = stop;
    _braking = null;
    _started = now;
    _signal = (lane: lane, stop: stop, red: history.last.when);
  }

  // Hold through the observed red → [red/amber] → green sequence only.
  // Never keep a missing or contradictory phase alive using a forecast.
  bool _sameCycle(List<SignalEvent> events, DateTime red) {
    var i = events.length - 1;
    if (events[i].phase == Phase.green) i--;
    if (i >= 0 && events[i].phase == Phase.prepare) i--;
    return i >= 0 && events[i].phase == Phase.red && events[i].when == red;
  }
}
