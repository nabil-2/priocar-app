part of 'route.dart';

/// Last-mile legs are distinct from car navigation. A short gap to each
/// snapped path is disclosed, never silently billed as a routed footpath.
class StreetPath {
  const StreetPath(
    this.points,
    this.meters,
    this.seconds,
    this.startGap,
    this.endGap,
  );
  final List<LatLng> points;
  final double meters, seconds, startGap, endGap;
  int get minutes => (seconds / 60).ceil();
  bool get needsAccess => startGap > 5 || endGap > 5;
}

extension LocalAccess on RouteService {
  Future<StreetPath> streetPath(
    LatLng from,
    LatLng to, {
    required bool Function() current,
    bool bicycle = false,
  }) async {
    const failed = RouteException(
      'Keine durchgehende Verbindung am gewählten Punkt.',
    );
    if (!current() || !_valid(from) || !_valid(to)) throw failed;
    final gap = _roadDistance(from, to);
    if (gap < 1) return StreetPath([from, to], 0, 0, 0, 0);
    if (gap > 40000) throw failed;
    final mode = bicycle ? 'bike' : 'foot';
    String coord(LatLng p) =>
        '${p.longitude.toStringAsFixed(6)},${p.latitude.toStringAsFixed(6)}';
    final url = Uri.https(
      'routing.openstreetmap.de',
      '/routed-$mode/route/v1/$mode/${coord(from)};${coord(to)}',
      {'overview': 'full', 'geometries': 'geojson', 'steps': 'false'},
    );
    try {
      final result = await _get(
        url,
        RouteService._routing,
        null,
        active: current,
      );
      if (!current()) throw failed;
      if (result case {
        'code': 'Ok',
        'routes': [
          {
            'duration': num seconds,
            'distance': num meters,
            'geometry': {'coordinates': List raw},
          },
          ...,
        ],
      }) {
        if (raw.length < 2 ||
            raw.length > 40000 ||
            !(meters > 0 &&
                meters < 120000 &&
                seconds > 0 &&
                seconds < 172800)) {
          throw failed;
        }
        final points = [for (final p in raw) _point(p) ?? (throw failed)];
        final start = _roadDistance(from, points.first),
            end = _roadDistance(to, points.last);
        if (start > 35 || end > 35 || meters + start + end + 2 < gap * .98) {
          throw failed;
        }
        return StreetPath(
          List.unmodifiable(points),
          meters.toDouble(),
          seconds.toDouble(),
          start,
          end,
        );
      }
    } on Exception {
      throw failed;
    }
    throw failed;
  }
}
