import 'dart:math' as math;
import 'dart:typed_data';

import 'camera_feed.dart';
import 'cameras.dart';

typedef _Point = (double, double);

/// Keep exact sites, including both sides of a street. Only identical coordinates
/// share a marker. A mobile report takes its place until the report expires.
class CameraLayer {
  const CameraLayer(this.total, this.mobile, this.pins, this.dots);
  final int total, mobile;
  final List<List<Object>> pins;
  final String? dots;
}

typedef CameraView = ({CameraLayer fixed, CameraLayer all});
typedef CameraWindow = ({
  Float64List osm,
  CameraMapData? local,
  List<double> region,
});

/// Narrow the sorted world catalogue before crossing an isolate boundary.
Float64List cameraCoordinates(CameraIndex? index, List<double> region) {
  if (index == null) return Float64List(0);
  final [south, west, north, east, _] = region;
  final rows = index.inBounds(south, west, north, east);
  final points = <double>[];
  for (final row in rows) {
    points
      ..add(row.point.latitude)
      ..add(row.point.longitude);
  }
  return Float64List.fromList(points);
}

CameraView cameraSites(CameraWindow input) {
  final [south, west, north, east, zoom] = input.region;
  final width = (east - west).abs() >= 360 ? 360.0 : (east - west) % 360;
  void collect(Set<_Point> points, Float64List? pairs) {
    if (pairs == null) return;
    for (var i = 0; i + 1 < pairs.length; i += 2) {
      final lat = pairs[i], lon = pairs[i + 1];
      if (lat >= south &&
          lat <= north &&
          lat.abs() <= 90 &&
          lon.abs() <= 180 &&
          (lon - west) % 360 <= width) {
        points.add((lat, lon == 180 ? -180.0 : lon));
      }
    }
  }

  final fixed = <_Point>{}, mobile = <_Point>{};
  collect(fixed, input.osm);
  collect(fixed, input.local?.fixed);
  collect(mobile, input.local?.reports);
  final total = fixed.length + mobile.where((p) => !fixed.contains(p)).length;
  final detailed = zoom >= 11 && total <= 120;

  // A pair of GeoJSON MultiPoints avoids a platform channel object, Android
  // icon and animation per camera on city and country overviews. No sampling.
  final stableDots = detailed || fixed.isEmpty ? null : _feature(fixed, false);
  CameraLayer layer(bool reports) {
    if (detailed) {
      return CameraLayer(
        reports ? total : fixed.length,
        reports ? mobile.length : 0,
        _pins(fixed, reports ? mobile : const {}, zoom),
        null,
      );
    }
    final features = [?stableDots, if (reports) _feature(mobile, true)];
    return CameraLayer(
      reports ? total : fixed.length,
      reports ? mobile.length : 0,
      const [],
      features.isEmpty
          ? null
          : '{"type":"FeatureCollection","features":[${features.join(',')}]}',
    );
  }

  final stable = layer(false);
  return (fixed: stable, all: mobile.isEmpty ? stable : layer(true));
}

/// Near-coincident sites can be only a pixel apart. Keep every anchor. The
/// topmost triangle shows how many positions overlap, including itself.
List<List<Object>> _pins(Set<_Point> fixed, Set<_Point> mobile, double zoom) {
  final perDegree = 256 * math.pow(2, zoom) / 360;
  final groups = <_Point, int>{};
  // Start with mobile markers so an expiring report stays on top of its group.
  for (final point in [...mobile, ...fixed.where((p) => !mobile.contains(p))]) {
    final latitudeScale = math.cos(point.$1 * math.pi / 180).clamp(.05, 1.0);
    _Point? leader;
    var closest = 16.0 * 16;
    for (final entry in groups.entries) {
      if (entry.value == 0) continue;
      final other = entry.key;
      final delta = (point.$2 - other.$2).abs();
      final x = math.min(delta, 360 - delta) * perDegree;
      final y = (point.$1 - other.$1) * perDegree / latitudeScale;
      final distance = x * x + y * y;
      if (distance < closest) {
        leader = other;
        closest = distance;
      }
    }
    if (leader != null) groups[leader] = groups[leader]! + 1;
    groups[point] = leader == null ? 1 : 0;
  }
  return [
    for (final point in [...fixed.where((p) => !mobile.contains(p)), ...mobile])
      [
        'cam${point.$1},${point.$2}',
        point.$1,
        point.$2,
        mobile.contains(point) ? 'mobile' : 'camera',
        // The group count also sets the draw order in the browser layer.
        groups[point]!,
        0.0,
      ],
  ];
}

String _feature(Set<_Point> points, bool mobile) {
  final json = StringBuffer(
    '{"type":"Feature","properties":{"mobile":$mobile},'
    '"geometry":{"type":"MultiPoint","coordinates":[',
  );
  var comma = false;
  for (final (lat, lon) in points) {
    if (comma) json.write(',');
    json.write('[$lon,$lat]');
    comma = true;
  }
  return (json..write(']}}')).toString();
}
