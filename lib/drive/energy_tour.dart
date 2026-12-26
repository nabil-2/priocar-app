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
  if (_distance(start, goal) < 1) return null;
  final result = await service.itinerary(start, [
    Place('Start', goal),
  ], active: current);
  if (!current()) throw const RouteException('Fahrt geändert.');
  if (_distance(start, result.route.points.first) > 5 ||
      _distance(goal, result.route.points.last) > 5) {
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

  List<EnergyStep> steps(List<double?>? heights, {bool poweredStops = false}) {
    if (heights != null && heights.length != points.length) {
      throw const RouteException('Unvollständiges Höhenprofil.');
    }
    final result = <EnergyStep>[];
    for (var i = 1; i < _at.length; i++) {
      final from = route.secondsAt(_at[i - 1]), to = route.secondsAt(_at[i]);
      final meters = _at[i] - _at[i - 1];
      if (from == null ||
          to == null ||
          to <= from ||
          meters / (to - from) > 75 ||
          meters / (to - from) < .25) {
        throw const RouteException('Keine durchgehende plausible Fahrzeit.');
      }
      final a = heights?[i - 1], b = heights?[i];
      final rise =
          a != null &&
              b != null &&
              (b - a).abs() <= meters * .18 &&
              meters >= 50
          ? b - a
          : null;
      result.add(
        EnergyStep(
          meters: meters,
          seconds: to - from,
          bearingDeg: (_distance.bearing(points[i - 1], points[i]) + 360) % 360,
          riseMeters: rise,
          stop: _stops.containsKey(i),
          stopSeconds: poweredStops ? _stops[i] ?? 0 : 0,
        ),
      );
    }
    return result;
  }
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
