import 'dart:math' as math;
import 'dart:typed_data';

import 'package:latlong2/latlong.dart' show LatLng;

import 'drive.dart';
import 'drive_view.dart';
import 'places.dart';
import 'route.dart';
import 'route_overview.dart';
import 'signals.dart';

typedef _Pin = ({
  String id,
  LatLng point,
  String icon,
  int level,
  double rotation,
});
typedef _View = ({
  LatLng point,
  double zoom,
  double tilt,
  double bearing,
  bool ahead,
});

/// Keep camera following separate from the GPS used for driving decisions.
/// Only send full route geometry once, then trim its start as the car moves.
class RoadScene {
  final _driver = DriveView();
  bool northUp = false, follow = true, _force = true;
  double? _manualZoom, _manualTilt;
  // Pins and route overviews open flat. Exploring them must not replace the
  // driver's preferred pitch when they return to the car.
  double? _previewTilt;
  bool get flat => _previewTilt == null ? northUp : _previewTilt == 0;
  RouteOverview? _overview;
  RouteOverview? get overview => _overview;
  bool _fit = false;
  double? _fitMeters;
  var _viewport = (
    width: 360.0,
    height: 480.0,
    top: 0.0,
    bottom: 0.0,
    left: 10.0,
    right: 0.0,
  );
  bool viewport(
    double width,
    double height,
    double top,
    double bottom,
    double right, {
    double left = 10,
  }) {
    final next = (
      width: width,
      height: height,
      top: top,
      bottom: bottom,
      left: left,
      right: right,
    );
    if (_viewport == next) return false;
    _viewport = next;
    if (!_fit) return false;
    _force = true;
    return true;
  }

  void showOverview(RouteOverview mode) {
    _previewTilt = 0;
    _overview = mode;
    _fit = true;
    follow = false;
    _force = true;
  }

  // The native renderer handles the pinch. Resume following at its chosen
  // scale once its fingers lift, even if the latest GPS fix hasn't moved.
  bool zoom(double delta) {
    if (!delta.isFinite || _view == null) return false;
    if (!follow) {
      if (_overview != null) explore();
      return false;
    }
    if (delta.abs() > .001) {
      _manualZoom = ((_manualZoom ?? _view!.zoom) + delta).clamp(5.0, 24.5);
    }
    _force = true;
    return true;
  }

  // The renderer previews the gesture and reports its final pitch. Only
  // following needs a fresh target. A panned map keeps its native centre.
  bool tilt(double degrees) {
    if (!degrees.isFinite || _view == null || focused) {
      return false;
    }
    final angle = degrees.clamp(0.0, 60.0);
    if (_previewTilt != null) {
      explore();
      _previewTilt = angle;
      return false;
    }
    northUp = angle == 0;
    // Keep the last 3D angle when flattening, just like pressing 2D.
    if (!northUp) _manualTilt = angle;
    _force = follow;
    return follow;
  }

  bool? _demo;
  bool? _performanceMode, _buildings3d, _satellite, _terrain, _traffic, _tomTom;
  Vehicle? _avatar;
  VehiclePaint? _paint;
  bool? _focus;
  bool _slowOrbit = false;
  bool _sentOverview = false;
  double? _speedMps, _streetAccuracy, _streetCourse;
  DateTime? _speedFix;
  int? _vehicleLights, _vehicleDoors;
  bool? _approachingStop;
  (double, double, double, double)? _insets;
  bool get docked => focused || _approachingStop == true;
  bool get focused => _focus == true;
  Place? _pin;
  DriveRoute? _route;
  ({RoadAccess? start, RoadAccess? end})? _access;
  List<List<double>>? _routeTraffic;
  Place? _destination;
  ({int length, LatLng? head})? _progress;
  _View? _view;
  List<_Pin> _pins = const [];

  void reset() {
    _driver.reset();
    _demo = null;
    _performanceMode = null;
    _buildings3d = null;
    _satellite = null;
    _terrain = null;
    _traffic = null;
    _tomTom = null;
    _avatar = null;
    _paint = null;
    _focus = null;
    _slowOrbit = false;
    _sentOverview = false;
    _speedMps = null;
    _streetAccuracy = null;
    _streetCourse = null;
    _speedFix = null;
    _vehicleLights = null;
    _vehicleDoors = null;
    _approachingStop = null;
    _insets = null;
    _route = null;
    _access = null;
    _routeTraffic = null;
    _destination = null;
    _progress = null;
    _view = null;
    _pin = null;
    _pins = const [];
    recenter(resetZoom: true);
  }

  void explore() {
    follow = false;
    _fit = false;
    _force = false;
  }

  // A 2D/3D switch while browsing should change the pitch in place. The
  // native renderer owns the exact centre and bearing after a gesture.
  double get nextExploredPitch => flat ? _manualTilt ?? 50.0 : 0.0;

  double toggleExploredPitch() {
    if (_previewTilt != null) {
      return _previewTilt = nextExploredPitch;
    }
    northUp = !northUp;
    return northUp ? 0 : _manualTilt ?? 50;
  }

  void recenter({bool toggle = false, bool resetZoom = false}) {
    _previewTilt = null;
    if (resetZoom) _manualZoom = null;
    _overview = null;
    _fit = false;
    if (toggle) northUp = !northUp;
    follow = true;
    _force = true;
  }

  Map<String, Object>? suspend() {
    if (!focused &&
        _approachingStop != true &&
        (_speedMps ?? 0) == 0 &&
        (_vehicleDoors ?? 0) == 0 &&
        (_vehicleLights ?? 0) == 0) {
      return null;
    }
    _focus = false;
    final wasSlow = _slowOrbit;
    _slowOrbit = false;
    _speedMps = 0;
    _speedFix = null;
    _vehicleLights = 0;
    _vehicleDoors = 0;
    _approachingStop = false;
    return {
      'focus': false,
      if (wasSlow) 'slowOrbit': false,
      'speedMps': 0.0,
      'approachingStop': false,
      'vehicleLights': 0,
      'vehicleDoors': 0,
    };
  }

  Map<String, Object>? frame(
    Drive d,
    Place? pending, {
    bool phone = false,
    bool picking = false,
    double focusTop = 0,
    double focusBottom = 0,
    double focusLeft = 0,
    double focusRight = 0,
  }) {
    final first = _demo == null;
    final changedMode = first || _demo != d.demo;
    if (changedMode || !d.located) _driver.reset();
    _demo = d.demo;
    final pinChanged = _pin != pending;
    _pin = pending;
    final route = d.route;
    final nextDestination = d.destination;
    final previous = _destination;
    final starting =
        phone &&
        route != null &&
        (_route == null ||
            (route != _route &&
                nextDestination != null &&
                previous != null &&
                !PlaceLibrary.same(nextDestination, previous)));
    _destination = nextDestination;
    if (starting) {
      // The first route update can precede dismissal of its preview pin.
      // Prepare the driving view now and leave the pin in place until then.
      northUp = false;
      _manualTilt = null;
      _manualZoom = null;
    }
    if ((starting && pending == null) ||
        pinChanged ||
        changedMode ||
        (_overview != null && route == null)) {
      recenter();
      follow = pending == null;
      if (!follow) _previewTilt = 0;
    } else if (_overview != null && route != _route) {
      showOverview(_overview!);
    }
    final row = <String, Object>{};
    final imagery = phone ? d.showSatellite : d.satellite && !d.offlineMode;
    if (_satellite != imagery) {
      row['satellite'] = imagery;
      _satellite = imagery;
    }
    final relief = phone ? d.showTerrain : d.terrain && !d.offlineMode;
    if (_terrain != relief) {
      row['terrain'] = relief;
      _terrain = relief;
    }
    final flow = phone ? d.showTraffic : d.traffic && !d.offlineMode;
    if (_traffic != flow) {
      row['traffic'] = flow;
      _traffic = flow;
    }
    if (_tomTom != d.tomTom) {
      row['tomTom'] = d.tomTom;
      _tomTom = d.tomTom;
    }
    if (_buildings3d != d.buildings3d) {
      row['buildings3d'] = d.buildings3d;
      _buildings3d = d.buildings3d;
    }
    if (_performanceMode != d.performanceMode) {
      row['performanceMode'] = d.performanceMode;
      _performanceMode = d.performanceMode;
    }
    final avatar = d.garage.vehicle;
    if (_avatar != avatar) {
      _avatar = avatar;
      _vehicleDoors = null;
      _paint = null;
      row['avatar'] = avatar.name;
    }
    final paint = d.garage.paint;
    if (_paint != paint) {
      _paint = paint;
      // Zero leaves the model's original materials intact on both displays.
      final finishes = avatar.paints;
      row['vehiclePaint'] = finishes.isEmpty || paint == finishes.first
          ? 0
          : paint.rgb;
    }
    final doors =
        pending == null &&
            !d.demo &&
            d.garage.car &&
            (phone ? d.visible : d.projecting)
        ? d.openDoors & avatar.doorMask
        : 0;
    if (_vehicleDoors != doors) {
      _vehicleDoors = doors;
      row['vehicleDoors'] = doors;
    }
    final lights =
        pending == null && d.garage.car && (phone ? d.visible : d.projecting)
        ? d.vehicleLights
        : 0;
    if (_vehicleLights != lights) {
      _vehicleLights = lights;
      row['vehicleLights'] = lights;
    }
    final estimate = pending == null ? d.estimatedPosition : null;
    final fix = estimate?.at ?? d.garage.speedFix;
    final radius =
        d.garage.car &&
            d.located &&
            pending == null &&
            d.route == null &&
            estimate == null &&
            d.accuracy.isFinite &&
            d.accuracy > 0 &&
            d.accuracy <= 30
        ? d.accuracy
        : 0.0;
    // The camera can retain its orientation when the GPS bearing drops out.
    // Explicitly clear both values after a reset, including on projection.
    final bearing = d.heading;
    final course =
        radius > 0 && d.kmh >= 6 && bearing != null && bearing.isFinite
        ? bearing
        : -1.0;
    if (radius != _streetAccuracy || course != _streetCourse) {
      row['streetAccuracy'] = radius;
      row['streetCourse'] = course;
      _streetAccuracy = radius;
      _streetCourse = course;
    }
    final speed = estimate != null && d.garage.car
        ? estimate.kmh / 3.6
        : fix == null
        ? 0.0
        : d.garage.speedMps;
    // A real fix at constant velocity refreshes the renderer's timeout.
    // UI rebuilds and repeated Android Auto polls of an old fix do not.
    if (speed != _speedMps || fix != _speedFix) {
      _speedFix = fix;
      _speedMps = speed;
      row['speedMps'] = speed;
    }
    final centered = pending == null && follow;
    final approaching = centered && d.garage.approachingStop;
    if (approaching != _approachingStop) {
      _approachingStop = approaching;
      row['approachingStop'] = approaching;
    }
    final focus =
        centered && (phone ? d.garage.focused : d.garage.projectedFocus);
    final clearances = (focusTop, focusBottom, focusLeft, focusRight);
    if (phone && (focus || approaching) && _insets != clearances) {
      _insets = clearances;
      row['focusTop'] = focusTop;
      row['focusBottom'] = focusBottom;
      row['focusLeft'] = focusLeft;
      row['focusRight'] = focusRight;
    }
    final slow = focus && d.garage.slowOrbit;
    if (_slowOrbit != slow || first && focus) {
      _slowOrbit = slow;
      row['slowOrbit'] = slow;
    }
    if (_focus != focus) {
      _focus = focus;
      row['focus'] = focus;
    }
    final progress = d.progress;
    final remaining = progress?.offRoute == false ? progress!.remaining : null;
    final pose = d.located && d.here != null
        ? _driver.update(
            point: estimate?.point ?? d.here!,
            heading: estimate?.heading ?? d.heading,
            kmh: estimate?.kmh ?? d.kmh,
            accuracy: estimate?.error ?? d.accuracy,
            now: d.now,
            remaining: estimate == null && !d.approachingRoad
                ? remaining
                : null,
            alignVehicle: d.garage.car && progress?.type != 'approach',
            turnMeters: progress?.turnMeters,
          )
        : null;
    final ahead = !northUp && pose != null && pose.oriented;
    final targetPin = !follow && pending != null;
    _View next = targetPin
        ? (
            point: pending.point,
            zoom: 16.0,
            tilt: 0.0,
            bearing: 0.0,
            ahead: false,
          )
        : (
            point: pose?.point ?? d.here ?? hamburg,
            zoom: _manualZoom ?? pose?.zoom ?? 14.0,
            tilt: northUp ? 0.0 : (_manualTilt ?? pose?.tilt ?? 0.0),
            bearing: ahead ? pose.bearing : 0.0,
            ahead: ahead,
          );
    // Never resend the complete geometry on each fix. The native map
    // already holds it and switches between full and remaining via tail.
    final full = _overview == RouteOverview.full;
    final path = full || remaining == null ? route?.points : remaining;
    final access = pending == null
        ? route?.access(d.approachingRoad ? d.here : null, d.destination?.point)
        : null;
    if ((first || route != _route || access != _access) &&
        (access?.start != null ||
            access?.end != null ||
            _access?.start != null ||
            _access?.end != null)) {
      row['access'] = access?.wire ?? <Float64List>[];
    }
    _access = access;
    // Keep the first road socket in sight, even on a narrow phone. While
    // approaching it, centre the GPS point instead of looking down a road
    // which the user has not reached. A pinch always overrides this scale.
    if (phone &&
        centered &&
        !focus &&
        _manualZoom == null &&
        pose != null &&
        access?.start != null &&
        progress != null &&
        progress.turnMeters > 0) {
      final size = _viewport;
      final radius = math.max(
        28.0,
        math.min(
          size.width / 2 - math.max(size.left, size.right) - 12,
          size.height / 2 - math.max(size.top, size.bottom) - 12,
        ),
      );
      final metres =
          40075016.686 *
          math.cos(pose.point.latitude.clamp(-85, 85) * math.pi / 180);
      // Local Mercator scale, with extra space for perspective near the
      // bottom of a tilted map. Quantise to avoid zooming with GPS noise.
      final fit =
          math.log(.80 * radius * metres / (256.0 * progress.turnMeters)) /
          math.ln2;
      next = (
        point: next.point,
        zoom: math.min(next.zoom, (fit * 4).floor() / 4).clamp(5.0, 24.5),
        tilt: next.tilt,
        bearing: next.bearing,
        ahead: false,
      );
    }
    final meters = remaining == null ? null : progress?.meters;
    if (_fit && path != null && path.isNotEmpty) {
      // Cap frequent refits on long routes. Always fit on resize/reroute.
      final refit =
          !full &&
          meters != _fitMeters &&
          (_fitMeters == null ||
              meters == null ||
              (_fitMeters! - meters).abs() >= (meters * .015).clamp(5, 120));
      if (_force || refit) {
        final size = _viewport;
        final fit = fitRouteOverview(
          access == null
              ? path
              : path.followedBy([?access.start?.point, ?access.end?.point]),
          width: size.width,
          height: size.height,
          top: size.top,
          bottom: size.bottom,
          right: size.right,
          left: size.left,
        );
        next = (
          point: fit.point,
          zoom: fit.zoom,
          tilt: 0.0,
          bearing: 0.0,
          ahead: false,
        );
        _fitMeters = meters;
        _force = true;
      }
    }
    if (_force || (follow && pose != null && next != _view)) {
      row['camera'] = <Object>[
        next.point.latitude,
        next.point.longitude,
        next.zoom,
        next.bearing,
        next.tilt,
        next.ahead,
        // Only a new surface has no visible starting point. The renderer
        // starts from the actual camera, including a previous drag or flight.
        _view != null,
      ];
      _view = next;
      // The unlocated map starts flat. Allow an explicit tilt at its
      // current centre, without changing the later driving preference.
      if (follow && phone) _previewTilt = pose == null ? next.tilt : null;
      _force = false;
    }

    final flowSections = d.routing.active?.wire;
    if (flowSections != _routeTraffic ||
        (first || route != _route) && flowSections != null) {
      row['routeTraffic'] = flowSections ?? const <List<double>>[];
      row['routeSource'] = d.routing.active?.source ?? '';
      _routeTraffic = flowSections;
    }
    if (first || route != _route) {
      final points = route?.points ?? const <LatLng>[];
      final geometry = Float64List(points.length * 2);
      for (var i = 0; i < points.length; ++i) {
        geometry[2 * i] = points[i].latitude;
        geometry[2 * i + 1] = points[i].longitude;
      }
      row['path'] = geometry;
      _route = route;
      _progress = null;
    }
    // A fitted remaining-route view and active guidance use the same path.
    // Send mode changes even when the head has not advanced by one fix.
    final inOverview = phone && _overview != null;
    if (phone && (first || _sentOverview != inOverview)) {
      row['routeOverview'] = inOverview;
      _sentOverview = inOverview;
    }
    final tail = (
      length: full ? -1 : remaining?.length ?? -1,
      head: full ? null : remaining?.firstOrNull,
    );
    if (route != null && tail != _progress) {
      row['tail'] = [tail.length, tail.head?.latitude, tail.head?.longitude];
      _progress = tail;
    }

    final pins = <_Pin>[];
    void pin(
      String id,
      LatLng p,
      String icon,
      int level, [
      double rotation = 0,
    ]) => pins.add((
      id: id,
      point: p,
      icon: icon,
      level: level,
      rotation: rotation,
    ));
    final active = estimate == null && !d.reversing ? d.warning?.camera : null;
    final seen = <LatLng>{};
    // Android Auto fits its full and remaining views on the host. Include
    // corridor pins there as well as on both handset overviews.
    final corridor =
        pending == null &&
        route != null &&
        (!phone || _overview != null || !follow);
    final cameras = corridor
        ? d.routeCameraPins.followedBy(d.nearby)
        : d.nearby;
    for (final camera in cameras) {
      if (estimate != null || d.reversing) break;
      final p = camera.point;
      if (p == active?.point || !seen.add(p)) continue;
      pin(
        'cam${p.latitude},${p.longitude}',
        p,
        camera.mobile ? 'mobile' : 'camera',
        1,
      );
    }
    if (active != null) {
      pin('active', active.point, active.mobile ? 'activeMobile' : 'active', 2);
    }
    if (d.approach case final a? when estimate == null && !d.reversing) {
      pin('light', a.lane.stop, switch (d.current?.last.phase) {
        Phase.green => 'green',
        Phase.red => 'red',
        Phase.prepare => 'prepare',
        Phase.amber || Phase.flashing => 'amber',
        _ => 'unknown',
      }, 3);
    }
    final goal = pending ?? d.destination;
    final occupied = <LatLng>{?goal?.point};
    if (pending == null) {
      for (final (i, stop) in d.viaPoints.indexed) {
        final id = 'via${d.visitedStops + i + 1}';
        if (occupied.add(stop.point)) pin(id, stop.point, id, 4);
      }
    }
    if (!d.demo) {
      for (final tag in [PlaceTag.home, PlaceTag.work]) {
        final point = d.places.tagged(tag)?.defaultTarget.point;
        if (point != null && occupied.add(point)) {
          pin(tag.name, point, tag.name, 1);
        }
      }
    }
    if (goal != null && !picking) pin('goal', goal.point, 'goal', 4);
    if (pose != null) {
      pin(
        'car',
        pose.point,
        pose.oriented || d.garage.car ? 'car' : 'dot',
        5,
        pose.bearing,
      );
    }
    if (first ||
        pins.length != _pins.length ||
        pins.indexed.any((pair) => pair.$2 != _pins[pair.$1])) {
      row['pins'] = [
        for (final p in pins)
          <Object>[
            p.id,
            p.point.latitude,
            p.point.longitude,
            p.icon,
            p.level,
            p.rotation,
          ],
      ];
      _pins = pins;
    }
    return row.isEmpty ? null : row;
  }
}
