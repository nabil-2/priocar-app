import 'dart:math' as math;

import 'hamburg_roadworks.dart';
import 'route.dart';
import 'traffic_match.dart';

enum WorkDirection { both, aligned, unspecified, ambiguous, opposite }

String _normalize(String text) => text
    .toLowerCase()
    .replaceAll('ß', 'ss')
    .replaceAll(RegExp(r'str\.(?=\s|$)'), 'strasse')
    .replaceAllMapped(RegExp(r'\b([ab])\s*(\d+)\b'), (m) => m[1]! + m[2]!)
    .replaceAll(RegExp('[^a-z0-9äöü]+'), ' ')
    .trim();

final _direction = RegExp(
  r'\b(?:fahrtrichtung|richtung|rifa|ri|fr)\s*(nord(?:en)?|süd(?:en)?|ost(?:en)?|west(?:en)?)\b',
);
final _otherDirection = RegExp(
  r'\b(?:(?:fahrt)?richtung(?:en)?|rifa|ri|fr|stadteinwärts|stadtauswärts|einwärts|auswärts|gegenrichtung|einbahnstrasse)\b',
);
final _both = RegExp(r'\b(?:beide[nr]? (?:fahrt)?richtungen|beidseitig)\b');
final _revoked = RegExp(
  r'^(?:(?:die )?(?:(?:voll)?sperrung|baumassnahme|baustelle|einschränkung) )?(?:wurde |ist )?(?:aufgehoben|abgesagt|beendet)$',
);
final _qualifier = RegExp(
  r'\b(?:frei|freigegeben|freigabe|befahrbar|aufgehoben|nicht|kein(?:e|er|en)?|ohne|umleitung|ausser|nur für|entfällt|statt)\b',
);
final _multipleAxes = RegExp(
  r'\b(?:nord(?:en)?|süd(?:en)?|ost(?:en)?|west(?:en)?)\b',
);
final _highway = RegExp(r'^[ab]\d+$');
// Only a standalone closure with a simple direction can be promoted.
// A closure of e.g. a sidewalk or slip road is not a main-road closure.
final _closure = RegExp(r'^(?:vollsperrung|vollgesperrt|voll gesperrt)$');
final _inDirection = RegExp(r'\bin\s+(?=(?:fahrt)?richtung|beide)');

class _Description {
  _Description(this.work);

  final Roadwork work;
  late final title = '${_normalize(work.title)} ';
  late final scope = _normalize(work.scope);
  late final text = title + scope;
  late final matches = _direction.allMatches(text).toList();
  late final both = _both.hasMatch(text);
  late final residual = text.replaceAll(_both, '').replaceAll(_direction, '');
  late final qualified = _qualifier.hasMatch(text);
  late final other =
      _otherDirection.hasMatch(residual) ||
      matches.isNotEmpty && _multipleAxes.hasMatch(residual) ||
      qualified && (matches.isNotEmpty || both);
  late final mentionsClosure =
      !qualified &&
      _closure.hasMatch(
        scope
            .replaceAll(_inDirection, '')
            .replaceAll(_both, '')
            .replaceAll(_direction, '')
            .trim(),
      );

  WorkDirection direction(double dx, double dy) {
    // Named destinations, urban inbound/outbound references and several
    // phases in one notice have no reliable azimuth.
    if (other || matches.length > 1 || both && matches.isNotEmpty) {
      return WorkDirection.ambiguous;
    }
    if (both) return WorkDirection.both;
    if (matches.isEmpty) return WorkDirection.unspecified;
    final axis = matches.single[1]!;
    final dot = axis.startsWith('nord')
        ? dy
        : axis.startsWith('süd')
        ? -dy
        : axis.startsWith('west')
        ? -dx
        : dx;
    if (dot.abs() < .75 * math.sqrt(dx * dx + dy * dy)) {
      return WorkDirection.ambiguous;
    }
    return dot < 0 ? WorkDirection.opposite : WorkDirection.aligned;
  }
}

/// Estimated passage through a point's immediate vicinity, not a measured
/// construction length. A WFS point alone never establishes a closed edge.
class RoadworkMatch {
  const RoadworkMatch._(
    this.work,
    this.start,
    this.end,
    this.offset,
    this.distance,
    this.street,
    this.direction,
    this.mentionsClosure,
  );
  final Roadwork work;
  final double start, end, offset, distance;
  final String street;
  final WorkDirection direction;
  final bool mentionsClosure;
}

/// Compare directed edges with the street at that edge, never the next
/// instruction or the route's dominant street. Preserve separate laps.
List<RoadworkMatch> matchRoadworks(
  DriveRoute route,
  List<Roadwork> items,
  List<RoadCrossing> crossings,
) {
  final steps = route.projectionSteps;
  if (items.isEmpty || steps.isEmpty) return const [];
  final descriptions = {for (final item in items) item: _Description(item)};
  final byStreet = <String, List<Roadwork>>{};
  final visits = <Roadwork, List<RoadworkMatch>>{};
  var step = -1;
  for (var i = 1; i < route.points.length; i++) {
    final a = route.points[i - 1], b = route.points[i];
    if (!inHamburg(a.latitude, a.longitude) &&
        !inHamburg(b.latitude, b.longitude)) {
      continue;
    }
    final base = route.offsetAtVertex(i - 1),
        span = route.offsetAtVertex(i) - base;
    while (step + 1 < steps.length && (steps[step + 1][0] as double) <= base) {
      step++;
    }
    if (step < 0) continue;
    final street = steps[step][2] as String;
    if (street.isEmpty) continue;
    final candidates = byStreet.putIfAbsent(street, () {
      final name = _normalize(street);
      if (name.length < 3 && !_highway.hasMatch(name)) return const [];
      return [
        for (final entry in descriptions.entries)
          if (entry.value.title.startsWith('$name ') &&
              !_revoked.hasMatch(entry.value.scope))
            entry.key,
      ];
    });
    if (candidates.isEmpty) continue;
    final width = 111320 * math.cos(a.latitudeInRad);
    final dx = (b.longitude - a.longitude) * width;
    final dy = (b.latitude - a.latitude) * 111320;
    final norm = dx * dx + dy * dy;
    if (norm < .01) continue;
    for (final work in candidates) {
      final x = (work.point.longitude - a.longitude) * width;
      final y = (work.point.latitude - a.latitude) * 111320;
      final t = ((x * dx + y * dy) / norm).clamp(0.0, 1.0);
      final u = x - t * dx, v = y - t * dy;
      final distance = math.sqrt(u * u + v * v);
      if (distance > 18) continue;
      final offset = base + t * span;
      final description = descriptions[work]!;
      final direction = description.direction(dx, dy);
      if (direction == WorkDirection.opposite) continue;
      final begin = math.max(steps[step][0] as double, offset - 12);
      final end = math.min(
        step + 1 < steps.length
            ? steps[step + 1][0] as double
            : route.totalMeters,
        offset + 12,
      );
      if (end <= begin ||
          crossings.any(
            (c) => c.kind != 'toll' && c.start < end && c.end > begin,
          )) {
        continue;
      }
      final hit = RoadworkMatch._(
        work,
        begin,
        end,
        offset,
        distance,
        street,
        direction,
        description.mentionsClosure,
      );
      final list = visits.putIfAbsent(work, () => []);
      if (list.isNotEmpty && list.last.end >= begin) {
        if (distance < list.last.distance) list.last = hit;
      } else {
        list.add(hit);
      }
    }
  }
  return visits.values.expand((x) => x).toList()
    ..sort((a, b) => a.offset.compareTo(b.offset));
}

class RoadworkNotice {
  const RoadworkNotice._(
    this.match,
    this.ahead,
    this.enter,
    this.leave,
    this.overlap,
    this.historical,
    this.flow,
    this.conflict,
  );
  final RoadworkMatch match;
  final double ahead;
  final DateTime enter, leave;
  final double overlap;
  final bool historical;
  final int? flow;

  String get label {
    final distance = ahead < 1000
        ? '${(ahead / 10).ceil() * 10} m'
        : '${(ahead / 1000).toStringAsFixed(1).replaceFirst('.', ',')} km';
    final where = ahead <= 10 ? 'hier' : 'in $distance';
    if (conflict) {
      return 'Baustelle $where möglich · Hamburg · Angaben widersprüchlich';
    }
    return '$kind $where möglich · Hamburg';
  }

  final bool conflict;

  String get kind =>
      match.mentionsClosure &&
          !historical &&
          !conflict &&
          !match.work.schedule.uncertain &&
          (match.direction == WorkDirection.aligned ||
              match.direction == WorkDirection.both)
      ? 'Vollsperrung'
      : 'Baustelle';

  bool get showOnDrive =>
      !historical &&
      match.distance <= 8 &&
      match.direction != WorkDirection.ambiguous &&
      ahead <= 1500;
}

List<RoadworkNotice> roadworkNotices(
  DriveRoute route,
  List<RoadworkMatch> matches, {
  required DateTime now,
  required double along,
  RouteTraffic? traffic,
  Duration uncertainty = const Duration(minutes: 2),
}) {
  if (!along.isFinite ||
      along < 0 ||
      along >= route.totalMeters ||
      route.seconds == null) {
    return const [];
  }
  final live =
      traffic != null &&
          identical(traffic.route, route) &&
          traffic.start <= along &&
          !traffic.at.isAfter(now) &&
          now.difference(traffic.at) <= const Duration(minutes: 2) &&
          (traffic.expires == null || traffic.expires!.isAfter(now))
      ? traffic
      : null;
  final elapsed = route.secondsAt(along)!;
  final remaining = live?.remaining(along);
  DateTime eta(double position) {
    final seconds = live == null
        ? route.secondsAt(position)! - elapsed
        : remaining! - live.remaining(position);
    return now.add(Duration(milliseconds: (seconds * 1000).round()));
  }

  final result = <RoadworkNotice>[];
  for (final hit in matches) {
    if (hit.end <= along ||
        live != null &&
            live.tunnels.any((t) => t.start < hit.end && t.end > hit.start)) {
      continue;
    }
    final start = math.max(along, hit.start);
    final enter = eta(start), leave = eta(hit.end);
    final overlap = hit.work.schedule.overlap(
      enter,
      leave,
      uncertainty: uncertainty,
    );
    if (overlap <= 0) continue;
    final levels = {
      for (final s in live?.sections ?? const <RoadSection>[])
        if (s.start <= hit.offset && s.end > hit.offset) s.level,
    };
    final historical = hit.work.historical(now);
    final flow = levels.singleOrNull;
    final conflict =
        flow == 0 &&
        hit.mentionsClosure &&
        !historical &&
        hit.direction != WorkDirection.ambiguous &&
        hit.direction != WorkDirection.unspecified &&
        !hit.work.schedule.uncertain &&
        hit.work.schedule.overlap(
              live!.updated,
              live.updated.add(const Duration(seconds: 1)),
            ) >
            0;
    result.add(
      RoadworkNotice._(
        hit,
        math.max(0, hit.offset - along),
        enter,
        leave,
        overlap,
        historical,
        flow,
        conflict,
      ),
    );
  }
  return result;
}
