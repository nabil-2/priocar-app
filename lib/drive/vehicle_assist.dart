part of 'drive.dart';

class _VehicleAssist {
  _VehicleAssist(this.d);
  final Drive d;
  final _coast = RouteCoast();
  final portal = PortalGuard();
  DriveRoute? _tunnelRoute;
  bool get portalActive =>
      _tunnelRoute != null && identical(_tunnelRoute, d.route);

  void stopEstimate() {
    final drawn = _lastDraw != null;
    _coast.clear();
    _lastDraw = null;
    if (drawn) d._emit();
  }

  bool acceptPortal(Position fix) {
    if (!portalActive || d.reversing || d.demo) return true;
    if (!d._freshFix(d.now) &&
        d.now.difference(fix.timestamp) > const Duration(seconds: 1)) {
      stopEstimate();
      return false;
    }
    final accept = portal.accept(
      at: fix.timestamp,
      point: LatLng(fix.latitude, fix.longitude),
      accuracy: fix.accuracy,
      course:
          fix.hasHeading &&
              fix.hasSpeed &&
              fix.speed >= 3 &&
              fix.heading >= 0 &&
              fix.heading < 360 &&
              fix.headingAccuracy >= 0 &&
              fix.headingAccuracy <= 15
          ? fix.heading
          : null,
    );
    if (!accept) stopEstimate();
    return accept;
  }

  final _expiry = <String, Timer>{};
  double? _range;
  bool? electric;
  DateTime? _rangeAt, _yawAt, _bodyAt, _doorsAt;
  bool _linked = false;
  int _blink = 0, _doors = 0;
  bool _moved = false;
  DateTime? _still, _lastStopSample;
  LatLng? _rest;
  String? _lastPrompt;
  DateTime? _lastDraw;

  bool _recent(DateTime? at, int ms) {
    if (at == null) return false;
    final age = d.now.difference(at);
    return !age.isNegative && age.inMilliseconds < ms;
  }

  double? get range =>
      !d.demo && d._active && _recent(_rangeAt, 60000) ? _range : null;
  int get visibleDoors =>
      d._stationaryFix && _recent(_doorsAt, 600) ? _doors : 0;
  int get indicator =>
      d.route == null &&
          !d.demo &&
          !d.reversing &&
          d._active &&
          d.accuracy > 0 &&
          d.accuracy <= 12 &&
          _recent(_bodyAt, 600)
      ? _blink
      : 0;
  RouteEstimate? get estimate =>
      d._active &&
          !d.demo &&
          !d.reversing &&
          d.route != null &&
          d.located &&
          _recent(d._vehicleReading?.at, 500)
      ? _coast.read(d.now)
      : null;

  String? get prompt {
    final path = d.progress;
    if (path == null ||
        path.offRoute ||
        path.turnMeters < 1 ||
        !path.turnMeters.isFinite ||
        d.reversing ||
        !d._canMatch ||
        !d.visible ||
        d.projecting ||
        d.working ||
        d.demo ||
        d.route == null) {
      return null;
    }
    final cue = path.instruction.split(' · ').first.trim();
    if (cue.isEmpty) return null;
    final meters = path.turnMeters.round();
    if (cue.startsWith('Ziel')) return 'Das Ziel liegt in $meters Metern.';
    return 'In $meters Metern ${cue[0].toLowerCase()}${cue.substring(1)}.';
  }

  // Normalize changing distances so an in-progress announcement can finish.
  void checkPrompt() {
    final value = prompt == null
        ? null
        : '${d._routeId}:${d.progress?.instruction}';
    if (value == _lastPrompt) return;
    if (_lastPrompt != null) unawaited(_cancel());
    _lastPrompt = value;
  }

  Future<void> _cancel() async {
    try {
      await _device.invokeMethod<void>('cancelManeuver');
    } on PlatformException {
      // The activity detached first.
    } on MissingPluginException {
      // The car-only engine may never have had a phone voice.
    }
  }

  void _expire(String key, bool active, int ms) {
    _expiry.remove(key)?.cancel();
    if (active) {
      _expiry[key] = Timer(
        Duration(milliseconds: ms),
        () => receive(key, null),
      );
    }
  }

  void receive(String key, Object? value) {
    if (d._disposed) return;
    final at = d.now;
    switch (key) {
      case 'vehicleLinked':
        final before = _linked;
        _linked = value == true;
        if (before && !_linked && !d.projecting) {
          if (value == false) {
            disconnected();
          } else {
            disconnectMotion();
          }
        }
        if (!_linked) _coast.clear();
        return;
      case 'vehicleRange':
        final old = _range;
        _range =
            value is num && value.isFinite && value >= 0 && value <= 3000000
            ? value.toDouble()
            : null;
        _rangeAt = _range == null ? null : at;
        _expire(key, _range != null, 60000);
        if (old == _range) return;
      case 'vehicleElectric':
        electric = value is bool ? value : null;
      case 'vehicleDoors':
        final old = _doors;
        final valid = value is int && value >= 0 && value <= 31;
        _doors = valid ? value : 0;
        _doorsAt = valid ? at : null;
        _expire(key, _doors != 0, 600);
        if (old == _doors) return;
      case 'vehicleIndicators':
        final old = _blink;
        final valid = value is int && value >= 0 && value <= 3;
        _blink = valid ? value : 0;
        _bodyAt = valid ? at : null;
        _expire(key, _blink != 0, 600);
        if (old != _blink &&
            !d.demo &&
            d._active &&
            d.route == null &&
            d._canMatch) {
          d._match();
        } else if (d.approach?.usesIndicator == true && indicator == 0) {
          d._resetHistory();
          d.approach = null;
          d._emit();
        }
        return;
      case 'vehicleYaw':
        final speed = d._vehicleReading;
        if (value is! num ||
            !value.isFinite ||
            value.abs() > 180 ||
            d.reversing ||
            !d._active ||
            d.demo) {
          _yawAt = null;
          _coast.clear();
        } else {
          _yawAt = at;
          if (speed == null || !_recent(speed.at, 500)) {
            _coast.clear();
            return;
          }
          final phone = d._motionFeed.turnRate;
          if (d._motionFeed.moved ||
              phone != null && (value - phone * 180 / math.pi).abs() > 12) {
            stopEstimate();
          } else {
            _coast.add(at, speed: speed.kmh / 3.6, yaw: value.toDouble());
          }
        }
        if (_lastDraw == null && estimate == null) return;
        if (estimate != null && _recent(_lastDraw, 190)) return;
        _lastDraw = estimate == null ? null : at;
      default:
        return;
    }
    d._emit();
  }

  void interruption() {
    _coast.clear();
    _tunnelRoute = null;
    portal.arm(null);
    _still = _lastStopSample = null;
    _rest = null;
    _lastDraw = null;
  }

  void disconnectMotion() {
    _moved = false;
    interruption();
  }

  void fix(Position p) {
    _coast.clear();
    _lastDraw = null;
    final path = d.progress, speed = d._vehicleReading, direction = d.heading;
    final route = d.route;
    final area =
        route != null && path != null && !path.offRoute && !d.approachingRoad
        ? tunnelApproach(route, path, d.routing.crossings(route))
        : null;
    _tunnelRoute = area != null ? route : null;
    portal.arm(area != null ? p.timestamp : null);
    if (path != null &&
        area?.blocked != true &&
        !d.approachingRoad &&
        speed != null &&
        direction != null &&
        !d.reversing &&
        d.route != null &&
        d._locationSpeedKnown &&
        p.hasHeading &&
        p.headingAccuracy <= 15 &&
        _recent(speed.at, 500) &&
        _recent(_yawAt, 500)) {
      _coast.anchor(
        fix: p.timestamp,
        now: d.now,
        point: d.here!,
        heading: direction,
        accuracy: d.accuracy,
        speed: speed.kmh / 3.6,
        measuredSpeed: p.speed,
        progress: path,
        ahead: area?.fork,
        headingError: p.headingAccuracy,
      );
    }
    if (!d.demo &&
        path != null &&
        !d.approachingRoad &&
        !path.offRoute &&
        path.meters <= 15 &&
        d.accuracy <= 12 &&
        d._canMatch &&
        d.destination != null &&
        !d.reversing) {
      arrived();
    }
    if (!(_linked || d.projecting) ||
        d.demo ||
        !d._active ||
        !d._freshFix(d.now)) {
      _still = null;
      return;
    }
    if (d._stationaryFix) {
      if (_rest == null ||
          CameraIndex.distance(_rest!, d.here!) > 6 ||
          _still == null ||
          _lastStopSample == null ||
          p.timestamp.difference(_lastStopSample!).inMilliseconds > 2200 ||
          p.timestamp.isBefore(_lastStopSample!)) {
        _still = p.timestamp;
        _rest = d.here;
      }
      _lastStopSample = p.timestamp;
    } else {
      _still = null;
      if (d._speedKnown && !d.reversing && d.kmh >= 8 && d.accuracy <= 12) {
        if (!_moved && d.places.lastParking != null) {
          unawaited(d.places.parkAt(null));
        }
        _moved = true;
      }
    }
  }

  void disconnected() {
    // A cable removal alone is not evidence that a vehicle is parked.
    final since = _still, fix = d._fix;
    if (!d._disposed &&
        d._active &&
        _moved &&
        d._stationaryFix &&
        since != null &&
        fix != null &&
        fix.difference(since) >= const Duration(seconds: 3) &&
        _rest != null &&
        CameraIndex.distance(_rest!, d.here!) <= 6) {
      unawaited(d.places.parkAt(d.here));
    }
    disconnectMotion();
  }

  bool hasJourney = false;
  void started(Place goal) {
    if (d.demo) return;
    hasJourney = true;
    unawaited(d.places.unfinished(goal, via: d.viaPoints));
  }

  void arrived() {
    d.routing.arrived();
    if (!hasJourney) return;
    hasJourney = false;
    unawaited(d.places.unfinished(null));
  }

  void dispose() {
    for (final timer in _expiry.values) {
      timer.cancel();
    }
    _expiry.clear();
    _coast.clear();
  }
}
