import 'dart:async';

import 'package:http/http.dart' as http;

import 'hamburg_roadworks.dart';
import 'roadwork_match.dart';
import 'route.dart';
import 'traffic_match.dart';

typedef RoadworkLoader =
    Future<RoadworkSnapshot> Function(http.Client, DateTime Function());

/// One citywide, in-memory response shared by previews and navigation.
/// Route points never enter the HTTP adapter.
class RoadworkFeed {
  RoadworkFeed(this._now, this._changed, {RoadworkLoader? load})
    : _load = load ?? fetchRoadworks;

  final DateTime Function() _now;
  final void Function() _changed;
  final RoadworkLoader _load;
  final _area = Expando<bool>();
  var _matches = Expando<List<RoadworkMatch>>();
  http.Client? _client;
  RoadworkSnapshot? _snapshot;
  DateTime? _attempt;
  bool _failed = false;
  bool get failed => _failed;
  RoadworkSnapshot? get snapshot => _snapshot;

  bool inArea(DriveRoute route) => _area[route] ??= route.points.any(
    (p) => inHamburg(p.latitude, p.longitude),
  );

  bool covers(DriveRoute route) => !route.offline && inArea(route);

  void reset() {
    _client?.close();
    _client = null;
    _snapshot = null;
    _attempt = null;
    _failed = false;
    _matches = Expando<List<RoadworkMatch>>();
  }

  Future<void> refresh(DriveRoute route) async {
    if (_client != null || !covers(route)) return;
    final now = _now(), previous = _attempt;
    if (previous != null &&
        !now.isBefore(previous) &&
        now.difference(previous) < Duration(minutes: _failed ? 2 : 10)) {
      return;
    }
    _attempt = now;
    final client = _client = http.Client();
    try {
      final result = await _load(
        client,
        _now,
      ).timeout(const Duration(seconds: 20));
      if (_client != client) return;
      if (!result.fresh(_now()) ||
          _snapshot != null && result.stamp.isBefore(_snapshot!.stamp)) {
        throw const FormatException('WFS timestamp');
      }
      _snapshot = result;
      _matches = Expando<List<RoadworkMatch>>();
      _failed = false;
    } catch (_) {
      if (_client != client) return;
      _failed = true;
    } finally {
      client.close();
      if (_client == client) {
        _client = null;
        _changed();
      }
    }
  }

  List<RoadworkNotice> notices(
    DriveRoute route,
    List<RoadCrossing> crossings, {
    double along = 0,
    RouteTraffic? traffic,
  }) {
    final data = _snapshot, now = _now();
    if (data == null || !covers(route) || !data.fresh(now) || failed) {
      return const [];
    }
    final matches = _matches[route] ??= matchRoadworks(
      route,
      data.items,
      crossings,
    );
    return roadworkNotices(
      route,
      matches,
      now: now,
      along: along,
      traffic: traffic,
    );
  }
}
