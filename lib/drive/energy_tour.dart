import 'dart:isolate';
import 'dart:math' as math;

import 'package:latlong2/latlong.dart' show LatLng, DistanceHaversine;

import 'drive.dart' show PlannedTrip;
import 'energy_model.dart';
import 'route.dart';

const _distance = DistanceHaversine(roundResult: false);

/// Actual driving directions from the last visit to the selected start.
/// Never mirror the outbound line through one-way streets or assume 2 × km.
Future<DriveRoute?> roadHome(
  PlannedTrip plan,
  RouteService service,
  bool Function() current,
) async {
  if (plan.stops.isEmpty || !current()) {
    throw const RouteException('Fahrt geändert.');
  }
  // Continue at the real end of the driving line. A POI can snap to a
  // different carriageway, or be reached on foot from a remote entrance.
  final start = plan.route.points.last;
  final goal = plan.route.points.first;
  if (_distance(start, goal) <= .5) return null;
  final result = await service.itinerary(start, [
    Place('Start', goal),
  ], active: current);
  if (!current()) throw const RouteException('Fahrt geändert.');
  if (_distance(start, result.route.points.first) > .5 ||
      _distance(goal, result.route.points.last) > .5) {
    throw const RouteException(
      'Die Straßen des Hin- und Rückwegs schließen nicht aneinander an.',
    );
  }
  return result.route;
}

/// Segment endpoints include every planned arrival. Sample equal distances
/// within each leg so a tiny tail does not create a spurious gradient.
class EnergyPath {
  EnergyPath(this.route, List<double> arrivals, List<int> minutes) {
    if (arrivals.isEmpty ||
        arrivals.length != minutes.length ||
        (route.totalMeters - arrivals.last).abs() > 1 ||
        route.totalMeters > 3000000) {
      throw const RouteException('Keine durchgehende Streckenangabe.');
    }
    for (final (i, end) in arrivals.indexed) {
      final start = _at.last;
      if (!end.isFinite ||
          end <= start ||
          end > route.totalMeters + 1 ||
          minutes[i] < 0) {
        throw const RouteException('Ungültiger Streckenabschnitt.');
      }
      final n = math.max(1, ((end - start) / 300).round());
      for (var j = 1; j <= n; j++) {
        _at.add(j == n ? end : start + j * (end - start) / n);
      }
      _stops[_at.length - 1] = minutes[i] * 60.0;
    }
  }

  final DriveRoute route;
  final List<double> _at = [0];
  final _stops = <int, double>{};
  late final points = List<LatLng>.unmodifiable(_at.map(route.positionAt));

  // Keep the actual road bearings within each smoothed terrain interval.
  // A single chord across a loop can have an entirely unrelated direction.
  late final _directions = _courses();
  List<List<({double meters, double bearingDeg})>> _courses() {
    final all = <List<({double meters, double bearingDeg})>>[];
    var segment = 1;
    for (var i = 1; i < _at.length; i++) {
      final parts = <({double meters, double bearingDeg})>[];
      while (segment < route.points.length) {
        final next = route.offsetAtVertex(segment);
        final from = math.max(_at[i - 1], route.offsetAtVertex(segment - 1));
        final len = math.min(_at[i], next) - from;
        if (len > 0) {
          final heading = _distance.bearing(
            route.points[segment - 1],
            route.points[segment],
          );
          parts.add((meters: len, bearingDeg: (heading + 360) % 360));
        }
        if (next >= _at[i]) break;
        segment++;
      }
      all.add(List.unmodifiable(parts));
    }
    return all;
  }

  late final List<double> _durations = _timing();
  void validateTiming() {
    if (_durations.length != _at.length - 1) {
      throw const RouteException('Keine durchgehende Fahrzeit.');
    }
  }

  List<double> _timing() {
    final result = <double>[];
    for (var i = 1; i < _at.length; i++) {
      final from = route.secondsAt(_at[i - 1]), to = route.secondsAt(_at[i]);
      final meters = _at[i] - _at[i - 1];
      if (from == null ||
          to == null ||
          !(to > from) ||
          meters / (to - from) >= 75 ||
          meters / (to - from) < .25) {
        throw const RouteException('Keine durchgehende plausible Fahrzeit.');
      }
      result.add(to - from);
    }
    return result;
  }

  List<EnergyStep> steps(List<double?>? heights, {bool poweredStops = false}) {
    if (heights != null && heights.length != points.length) {
      throw const RouteException('Unvollständiges Höhenprofil.');
    }
    final result = <EnergyStep>[];
    bool supported(int i) {
      if (heights == null || i < 1 || i >= heights.length) return false;
      final a = heights[i - 1], b = heights[i];
      final length = _at[i] - _at[i - 1];
      return a != null &&
          b != null &&
          length >= 50 &&
          (b - a).abs() <= length * .18;
    }

    for (var i = 1; i < _at.length; i++) {
      final meters = _at[i] - _at[i - 1];
      final rise = supported(i) && (supported(i - 1) || supported(i + 1))
          ? heights![i]! - heights[i - 1]!
          : null;
      result.add(
        EnergyStep(
          meters: meters,
          seconds: _durations[i - 1],
          bearingDeg: (_distance.bearing(points[i - 1], points[i]) + 360) % 360,
          courses: _directions[i - 1],
          riseMeters: rise,
          stop: _stops.containsKey(i),
          stopSeconds: poweredStops ? _stops[i] ?? 0 : 0,
        ),
      );
    }
    return result;
  }
}

/// Keep long routes off the UI thread. Only route geometry, sample values
/// and model inputs cross this boundary, never the UI, services or keys.
Future<List<EnergyEstimate>> estimateTour(
  EnergyVehicle car,
  EnergyPath out,
  EnergyPath? home,
  List<double?>? heights, {
  bool poweredStops = false,
  double? windSpeedMps,
  double? windFromDeg,
}) async {
  List<EnergyEstimate> run() => tourScenarios(
    car,
    out.steps(
      heights?.sublist(0, out.points.length),
      poweredStops: poweredStops,
    ),
    home?.steps(heights?.sublist(out.points.length)) ?? [],
    windSpeedMps: windSpeedMps,
    windFromDeg: windFromDeg,
  );
  if (out.route.points.length + (home?.route.points.length ?? 0) > 120 ||
      out._at.length + (home?._at.length ?? 0) > 32) {
    return Isolate.run(run, debugName: 'Reichweite');
  }
  return run();
}

/// One common resistance assumption per round trip. A headwind in one
/// direction can be a tailwind on the return leg.
List<EnergyEstimate> tourScenarios(
  EnergyVehicle vehicle,
  List<EnergyStep> outward,
  List<EnergyStep> home, {
  double? windSpeedMps,
  double? windFromDeg,
}) => [
  for (final factor in [.9, 1.0, 1.1])
    energyTour(
      vehicle,
      outward,
      home,
      windSpeedMps: windSpeedMps,
      windFromDeg: windFromDeg,
      resistanceScale: factor,
    ),
];
