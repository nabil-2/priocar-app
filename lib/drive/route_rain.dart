import 'dart:math' as math;

import 'odim_radar.dart';
import 'route.dart';
import 'route_passage.dart';
import 'traffic_match.dart';

typedef SamplePoint = ({
  double offset,
  double length,
  double seconds,
  DateTime at,
  bool covered,
  int? cell,
});
typedef RainGrid = ({DateTime run, DateTime end, Map<int, double> rates});

/// Midpoints of short road sections, split at tunnel boundaries. Schedule
/// time uses traffic at both ends so a localized delay stays local.
List<SamplePoint> rainPath(
  DriveRoute route,
  DateTime departure,
  RouteTraffic? traffic,
  List<RoadCrossing> levels,
) {
  final end = math.min(route.totalMeters, 400000.0);
  final tunnels = [
    for (final l in levels)
      if (l.kind == 'tunnel') (l.start, l.end),
    if (traffic != null)
      for (final l in traffic.tunnels) (l.start, l.end),
  ];
  final cuts = <double>{
    0,
    end,
    for (var m = 250.0; m < end; m += 250) m,
    for (final span in tunnels) ...[
      span.$1.clamp(0.0, end),
      span.$2.clamp(0.0, end),
    ],
  }.toList()..sort();
  final result = <SamplePoint>[];
  for (var i = 1; i < cuts.length; i++) {
    final a = cuts[i - 1], b = cuts[i], mid = (a + b) / 2;
    final start = routeArrival(route, a, departure, traffic);
    final stop = routeArrival(route, b, departure, traffic);
    if (start == null || stop == null || stop.isBefore(start)) continue;
    final delta = stop.difference(start);
    result.add((
      offset: mid,
      length: b - a,
      seconds: delta.inMilliseconds / 1000,
      at: start.add(delta ~/ 2),
      covered: tunnels.any((l) => l.$1 <= mid && l.$2 >= mid),
      cell: radarCell(route.positionAt(mid)),
    ));
  }
  return result;
}

typedef RainExposure = ({
  double wetMeters,
  double wetSeconds,
  double knownMeters,
  int possible,
  int complete,
  double? first,
  DateTime? firstAt,
});

/// A scenario is a whole ride. Apply a consistent ETA perturbation to the
/// measured forecast field. Missing cells never enter as dry or as misses.
RainExposure rainExposure(
  List<SamplePoint> path,
  List<RainGrid> grids,
  DateTime start, {
  double threshold = .5,
  Duration pause = Duration.zero,
  double? pauseAt,
}) {
  final frames = {for (final f in grids) f.end.millisecondsSinceEpoch: f};
  var complete = 0, possible = 0;
  var wet = 0.0, seconds = 0.0, known = 0.0;
  double? first;
  DateTime? firstAt;
  // A fixed delay and a proportional shift describe slower/faster trips.
  for (final factor in [.9, 1.0, 1.1]) {
    var hit = false, full = path.isNotEmpty;
    for (final p in path) {
      if (p.covered) {
        known += p.length;
        continue;
      }
      final extra = pauseAt != null && p.offset >= pauseAt
          ? pause
          : Duration.zero;
      final at = start
          .add(
            Duration(
              milliseconds: (p.at.difference(start).inMilliseconds * factor)
                  .round(),
            ),
          )
          .add(extra);
      double? intensity(DateTime t) {
        final key = (t.millisecondsSinceEpoch / 300000).ceil() * 300000;
        return frames[key]?.rates[p.cell];
      }

      final rate = intensity(at);
      if (rate == null) {
        full = false;
      } else {
        known += p.length;
        if (rate >= threshold) {
          wet += p.length;
          seconds += p.seconds * factor;
          hit = true;
          if (factor == 1 && first == null) {
            first = p.offset;
            firstAt = at;
          }
        }
      }
      if (pauseAt != null &&
          pauseAt >= p.offset - p.length / 2 &&
          pauseAt < p.offset + p.length / 2) {
        for (var s = 0; s < pause.inSeconds; s += 60) {
          final dt = math.min(60, pause.inSeconds - s);
          final q = intensity(
            at.subtract(extra).add(Duration(seconds: s + dt ~/ 2)),
          );
          if (q == null) {
            full = false;
          } else if (q >= threshold) {
            seconds += dt;
            hit = true;
          }
        }
      }
    }
    if (full) {
      complete++;
      if (hit) possible++;
    }
  }
  return (
    wetMeters: wet / 3,
    wetSeconds: seconds / 3,
    knownMeters: known / 3,
    possible: possible,
    complete: complete,
    first: first,
    firstAt: firstAt,
  );
}
