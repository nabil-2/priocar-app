import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart' show LatLng;

import 'route.dart';
import 'route_check.dart';
import 'route_passage.dart';
import 'street_data.dart';
import 'traffic_match.dart';

final busLaneUrl = streetUrl('wfs_hh_busfahrstreifen', 'busfahrstreifen');

typedef BusLine = ({
  String street,
  List<LatLng> line,
  bool bikes,
  bool taxis,
  bool shared,
});
typedef BusOverlap = ({double start, double end, BusLine bus});

StreetData<BusLine> readBusLanes(Uint8List bytes, DateTime now) =>
    StreetData.read(bytes, now, 'busfahrstreifen', (row) {
      final street = row.field('wnr_strassenname');
      final line = row.geometry('LineString', 'posList');
      if (line.length < 2 || street.isEmpty) return null;
      return (
        street: street,
        line: line,
        bikes: row.field('radfahrer') == 'Ja',
        taxis: row.field('taxi') == 'Ja',
        shared: row.field('kommunaltrasse') == 'Ja',
      );
    });

String streetKey(String name) => name
    .toLowerCase()
    .replaceAll('ß', 'ss')
    .replaceAll(RegExp(r'str\.(?=\s|$)'), 'strasse')
    .replaceAll(RegExp('[^a-z0-9äöü]'), '');

/// HH-SIB geometry may be displaced and digitization direction is not
/// travel direction. Keep both approaches uncertain, never grant access.
List<BusOverlap> busOverlaps(
  DriveRoute route,
  List<BusLine> rows,
  List<RoadCrossing> levels,
) {
  final steps = route.projectionSteps;
  final byStreet = <String, List<BusLine>>{};
  for (final bus in rows) {
    (byStreet[streetKey(bus.street)] ??= []).add(bus);
  }
  final result = <BusOverlap>[];
  for (final (i, step) in steps.indexed) {
    final from = step.first as double;
    final to = i + 1 < steps.length
        ? steps[i + 1].first as double
        : route.totalMeters;
    if (to - from < 6) continue;
    for (final bus
        in byStreet[streetKey(step[2] as String)] ?? const <BusLine>[]) {
      for (var j = 1; j < bus.line.length; j++) {
        final a = bus.line[j - 1], b = bus.line[j];
        final one = projectRoad(route, a, from, to),
            two = projectRoad(route, b, from, to);
        final start = math.min(one.offset, two.offset),
            end = math.max(one.offset, two.offset);
        if (end - start < .1) continue;
        final p = route.positionAt(start), q = route.positionAt(end);
        if (((bearingOf(p, q) - bearingOf(a, b) + 90) % 180 - 90).abs() > 25) {
          continue;
        }
        if (math.max(one.error, two.error) > 14) {
          // A long feature can extend past the start or end of this step.
          double lateral(LatLng x) {
            final dx =
                (x.longitude - a.longitude) *
                math.cos(x.latitudeInRad) *
                111320;
            final dy = (x.latitude - a.latitude) * 111320;
            final rad = bearingOf(a, b) * math.pi / 180;
            return (dx * math.cos(rad) - dy * math.sin(rad)).abs();
          }

          if (lateral(p) > 14 || lateral(q) > 14) continue;
        }
        if (levels.any(
          (c) => c.kind == 'tunnel' && c.start <= start && c.end >= end,
        )) {
          continue;
        }
        final prev = result.lastOrNull;
        var left = start, right = end;
        if (prev != null &&
            identical(prev.bus, bus) &&
            prev.end + 2 >= start &&
            prev.start <= end + 2) {
          left = math.min(prev.start, start);
          right = math.max(prev.end, end);
          result.removeLast();
        }
        result.add((start: left, end: right, bus: bus));
      }
    }
  }
  return (result..removeWhere((s) => s.end - s.start < 6))
    ..sort((a, b) => a.start.compareTo(b.start));
}

/// Work backwards from each maneuver along the directed approach.
/// Only proven car access and an actual successor can retain a lane.
/// A taxi/bicycle exception says nothing about car access. HH-SIB gives
/// no lane indices or turning links, so any affected group stays unknown.
typedef LaneLink = ({bool? car, Set<int> next});
Set<int> carLanes(List<List<LaneLink>> graph, Set<int> destination) {
  var reachable = destination;
  for (final section in graph.reversed) {
    reachable = {
      for (final (i, lane) in section.indexed)
        if (lane.car == true && lane.next.any(reachable.contains)) i,
    };
  }
  return reachable;
}

bool busUncertain(List<BusOverlap> spans, double junction) {
  // The guidance is normally displayed from 400 m. A driver must not
  // be directed into a restricted lane anywhere along this approach.
  return spans.any((s) => s.start < junction && s.end >= junction - 400);
}

Future<StreetData<BusLine>> _decode(Uint8List bytes, DateTime at) =>
    Isolate.run(() => readBusLanes(bytes, at));
Future<List<BusOverlap>> _match(
  DriveRoute route,
  List<BusLine> lines,
  List<RoadCrossing> levels,
) => Isolate.run(() => busOverlaps(route, lines, levels));

class BusLaneFeed {
  BusLaneFeed(this.now, this.changed);
  final DateTime Function() now;
  final void Function() changed;
  http.Client? _client;
  Future<StreetData<BusLine>>? _pending;
  StreetData<BusLine>? snapshot;
  DateTime? _attempt;
  var _seen = Expando<StreetData<BusLine>>();
  var _spans = Expando<List<BusOverlap>>();
  bool failed = false;
  List<BusOverlap>? spans(DriveRoute route) => _spans[route];

  void reset() {
    _client?.close();
    _client = null;
    _pending = null;
    snapshot = null;
    _attempt = null;
    failed = false;
    _seen = Expando<StreetData<BusLine>>();
    _spans = Expando<List<BusOverlap>>();
  }

  Future<StreetData<BusLine>> _read(http.Client client) async {
    try {
      final bytes = await publicBytes(client, busLaneUrl);
      return await _decode(bytes, now());
    } finally {
      client.close();
    }
  }

  Future<void> refresh(DriveRoute route, List<RoadCrossing> levels) async {
    if (route.offline) return;
    final age = _attempt == null ? null : now().difference(_attempt!);
    if (_pending == null &&
        (age == null ||
            age.isNegative ||
            age >= Duration(minutes: failed ? 5 : 60))) {
      _attempt = now();
      _pending = _read(
        _client = http.Client(),
      ).timeout(const Duration(seconds: 35));
    }
    final future = _pending;
    try {
      if (future != null) {
        final data = await future;
        if (_pending == future) {
          snapshot = data;
          failed = false;
          _pending = null;
          _client = null;
        } else if (!identical(snapshot, data)) {
          return;
        }
      }
      final data = snapshot;
      if (data == null || identical(_seen[route], data)) return;
      _seen[route] = data;
      final matches = await _match(route, data.rows, levels);
      if (!identical(data, snapshot)) return;
      _spans[route] = matches;
      route.restrictLaneGuidance((at) => busUncertain(matches, at));
      changed();
    } catch (_) {
      if (future != null && _pending == future) {
        _client?.close();
        _client = null;
        _pending = null;
        failed = true;
        changed();
      }
    }
  }
}
