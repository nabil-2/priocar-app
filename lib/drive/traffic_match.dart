import 'dart:math' as math;
import 'dart:isolate';

import 'package:latlong2/latlong.dart' show LatLng;

import 'cameras.dart';
import 'route.dart';
import 'routes_api.dart';

/// Metres from the beginning of the independent guidance line.
class RoadSection {
  const RoadSection(this.start, this.end, this.level);
  final double start, end;
  final int level;
}

/// Open feeds report traffic categories. Translate those into a conservative
/// estimate only over measured metres, with floor speeds 25/8 km/h as assumed
/// scenarios. A route already slower than the scenario gets no extra delay.
double cityDelay(DriveRoute route, List<RoadSection> sections, double along) {
  var penalty = 0.0;
  for (final s in sections) {
    if (s.level == 0 || s.end <= along) continue;
    final start = math.max(s.start, along);
    final a = route.secondsAt(start), b = route.secondsAt(s.end);
    final baseline = a != null && b != null
        ? b - a
        : (s.end - start) * route.seconds! / route.totalMeters;
    penalty += math.max(
      0,
      (s.end - start) * 3.6 / (s.level == 1 ? 25 : 8) - baseline,
    );
  }
  return penalty;
}

class RouteTraffic {
  RouteTraffic({
    required this.route,
    required this.at,
    required this.start,
    required this.seconds,
    required this.reference,
    this.sections = const [],
    this.tunnels = const [],
    this.google,
    this.source = 'Google Maps',
    this.observed,
    this.expires,
  });
  final DriveRoute route;
  final DateTime at;
  final DateTime? observed, expires;
  DateTime get updated => observed ?? at;
  RouteTraffic forRoute(DriveRoute original) => RouteTraffic(
    route: original,
    at: at,
    start: start,
    seconds: seconds,
    reference: reference,
    sections: sections,
    tunnels: tunnels,
    google: google,
    source: source,
    observed: observed,
    expires: expires,
  );
  final double start, seconds;
  final double? reference;
  final List<RoadSection> sections, tunnels;
  final GoogleTrip? google;
  final String source;
  double? get delay => reference == null ? null : seconds - reference!;
  late final List<List<double>> wire = [
    for (final s in sections)
      [
        s.start / route.totalMeters,
        s.end / route.totalMeters,
        s.level.toDouble(),
      ],
  ];

  RoadSection? ahead(double along) {
    for (final s in sections) {
      if (s.level > 0 && s.end > along) return s;
    }
    return null;
  }

  List<double> legs(List<double> arrivals) {
    final actual = google?.legSeconds;
    if (actual != null && actual.length == arrivals.length) return actual;
    var before = seconds;
    final times = <double>[];
    for (final offset in arrivals) {
      final rest = remaining(offset);
      times.add(math.max(0, before - rest));
      before = rest;
    }
    return times;
  }

  /// The independent provider's time profile preserves slow approaches and
  /// fast road sections. Never feed an adjusted ETA back into the next fix.
  double remaining(double along) {
    if (along <= start) return seconds;
    if (along >= route.totalMeters) return 0;
    final total = route.seconds, atStart = route.secondsAt(start);
    final now = route.secondsAt(along);
    final fraction =
        total != null && atStart != null && now != null && total > atStart
        ? (total - now) / (total - atStart)
        : (route.totalMeters - along) / (route.totalMeters - start);
    if (google == null && reference != null) {
      return reference! * fraction.clamp(0, 1) +
          cityDelay(route, sections, along);
    }
    return seconds * fraction.clamp(0, 1);
  }
}

double _wrap(double lon) => lon > 180
    ? lon - 360
    : lon < -180
    ? lon + 360
    : lon;

/// A forward-only projection with a bounded search window. Crossing a road
/// twice must not snap the first visit to a later lap.
({double offset, double error}) projectRoad(
  DriveRoute route,
  LatLng p,
  double lower,
  double upper,
) {
  final width = 111320 * math.cos(p.latitudeInRad);
  var low = 0, high = route.points.length - 1;
  while (high - low > 1) {
    final mid = (low + high) ~/ 2;
    if (route.offsetAtVertex(mid) <= lower) {
      low = mid;
    } else {
      high = mid;
    }
  }
  var best = double.infinity, at = lower;
  for (var i = low; i + 1 < route.points.length; i++) {
    final start = route.offsetAtVertex(i), end = route.offsetAtVertex(i + 1);
    if (start > upper) break;
    final a = route.points[i], b = route.points[i + 1];
    final dx = _wrap(b.longitude - a.longitude) * width,
        dy = (b.latitude - a.latitude) * 111320;
    final x = _wrap(p.longitude - a.longitude) * width,
        y = (p.latitude - a.latitude) * 111320;
    final norm = dx * dx + dy * dy;
    if (norm < .001 || end <= start || end < lower) continue;
    final t = ((dx * x + dy * y) / norm).clamp(
      math.max(0.0, (lower - start) / (end - start)),
      math.min(1.0, (upper - start) / (end - start)),
    );
    final ex = x - dx * t, ey = y - dy * t;
    final d = ex * ex + ey * ey;
    if (d < best) {
      best = d;
      at = start + (end - start) * t;
      if (best < .01) break;
    }
  }
  return (offset: at, error: math.sqrt(best));
}

Future<RouteTraffic?> matchOptions(
  DriveRoute route,
  List<GoogleTrip> options,
  DateTime at,
  double start,
) async {
  RouteTraffic? find() {
    for (final option in options) {
      final hit = matchTraffic(route, option, at, start: start);
      if (hit != null) return hit;
    }
    return null;
  }

  if (options.isEmpty) return null;
  if ((route.totalMeters - start) * options.length < 18000 &&
      options.every((o) => o.points.length < 2000)) {
    return find();
  }
  final match = await Isolate.run(find);
  return match?.forRoute(route);
}

/// Validate the complete shape, even between sparse provider vertices. Only
/// colour contiguous sections actually within ten metres of the guidance
/// line. Short differences at roundabouts and snapped endpoints stay blank.
RouteTraffic? matchTraffic(
  DriveRoute route,
  GoogleTrip trip,
  DateTime at, {
  double start = 0,
}) {
  final length = route.totalMeters - start;
  if (length <= 0 ||
      start < 0 ||
      trip.points.length < 2 ||
      (trip.meters - length).abs() > (length * .09).clamp(60, 3000) ||
      CameraIndex.distance(trip.points.first, route.positionAt(start)) > 45 ||
      CameraIndex.distance(trip.points.last, route.points.last) > 45) {
    return null;
  }
  final mapped = <double>[];
  final aligned = <({double from, double to})>[];
  var cursor = start, travelled = 0.0, missed = 0.0, gap = 0.0;
  double? goodStart;
  var samples = 0;
  var shifted = 0.0;
  void close() {
    if (goodStart != null && cursor > goodStart!) {
      aligned.add((from: goodStart!, to: cursor));
    }
    goodStart = null;
  }

  for (final (i, b) in trip.points.indexed) {
    final a = i == 0 ? b : trip.points[i - 1];
    final dist = CameraIndex.distance(a, b);
    final n = math.max(1, (dist / 10).ceil());
    samples += n;
    if (samples > 300000) return null;
    for (var j = 1; j <= n; j++) {
      final p = j == n
          ? b
          : LatLng(
              a.latitude + (b.latitude - a.latitude) * j / n,
              _wrap(a.longitude + _wrap(b.longitude - a.longitude) * j / n),
            );
      final result = projectRoad(route, p, cursor, cursor + 55);
      final advance = result.offset - cursor;
      travelled += dist / n;
      // Two carriageways can stay inside the short snap tolerance over
      // their entire length. Reject a persistent lateral discrepancy.
      shifted = result.error > 5.5 ? shifted + dist / n : 0;
      if (shifted > math.min(100, length * .25)) return null;
      if (result.error > 10 || advance > dist / n + 22) {
        close();
        gap += math.max(dist / n, advance);
        missed += math.max(dist / n, advance);
        if (result.error > 45 || gap > 65) return null;
      } else {
        goodStart ??= result.offset;
        gap = 0;
      }
      cursor = result.offset;
    }
    mapped.add(cursor);
  }
  close();
  if (aligned.isEmpty ||
      cursor < route.totalMeters - 45 ||
      (travelled - length).abs() > (length * .08).clamp(45, 1800) ||
      missed + route.totalMeters - cursor > (length * .035).clamp(10, 350)) {
    return null;
  }

  List<RoadSection> sections(List<GoogleSpan> spans) {
    final result = <RoadSection>[];
    var next = 0;
    for (final span in spans) {
      if (span.start < 0 ||
          span.end >= mapped.length ||
          span.start >= span.end) {
        continue;
      }
      final from = mapped[span.start], to = mapped[span.end];
      while (next < aligned.length && aligned[next].to <= from) {
        next++;
      }
      for (var i = next; i < aligned.length && aligned[i].from < to; i++) {
        final a = math.max(from, aligned[i].from),
            b = math.min(to, aligned[i].to);
        if (b > a) result.add(RoadSection(a, b, span.level));
      }
    }
    return result;
  }

  return RouteTraffic(
    route: route,
    at: at,
    start: start,
    seconds: trip.seconds,
    reference: trip.referenceSeconds,
    sections: sections(trip.traffic),
    tunnels: sections(trip.tunnels),
    google: trip,
  );
}

/// The driver's last useful choice is before paths split, not necessarily
/// the next turn. Reject unrelated origins and very late proposals.
double? sharedApproach(DriveRoute current, double start, DriveRoute option) {
  if (CameraIndex.distance(current.positionAt(start), option.points.first) >
      35) {
    return null;
  }
  var cursor = start;
  final maxDistance = math.min(60000.0, option.totalMeters);
  for (var m = 20.0; m < maxDistance; m += 20) {
    final p = projectRoad(current, option.positionAt(m), cursor, cursor + 65);
    if (p.error > 18) return cursor - start;
    cursor = p.offset;
  }
  return null;
}
