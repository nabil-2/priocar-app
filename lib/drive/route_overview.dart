import 'dart:math' as math;

import 'package:latlong2/latlong.dart' show LatLng;

enum RouteOverview { full, remaining }

const _latitudeLimit = 85.0511287798066;

double _mercatorY(double latitude) {
  final lat = latitude.clamp(-_latitudeLimit, _latitudeLimit);
  return .5 -
      math.log(math.tan(math.pi / 4 + lat * math.pi / 360)) / (2 * math.pi);
}

({double span, double shift}) _axis(double size, double start, double end) {
  final extent = size.isFinite ? math.max(1.0, size) : 1.0;
  final a = start.isFinite ? start.clamp(0.0, extent) : 0.0;
  final b = end.isFinite ? end.clamp(0.0, extent) : 0.0;
  // Shrink overlapping insets proportionally on tiny or resizing screens.
  final scale = a + b > extent - 1 ? (extent - 1) / (a + b) : 1.0;
  final visible = extent - (a + b) * scale;
  final margin = math.min(48.0, visible * .14);
  return (span: visible - 2 * margin, shift: (b - a) * scale / 2);
}

/// North-up camera for an ordered polyline. Dimensions are logical pixels,
/// with a 256-pixel world at zoom zero. Insets reserve space for overlays.
({LatLng point, double zoom}) fitRouteOverview(
  Iterable<LatLng> points, {
  required double width,
  required double height,
  double top = 0,
  double bottom = 0,
  double right = 0,
  double left = 0,
}) {
  var south = 90.0, north = -90.0;
  var west = double.infinity, east = double.negativeInfinity;
  double? previous;
  var wrap = 0.0;
  for (final p in points) {
    final lat = p.latitude, lon = p.longitude;
    if (!lat.isFinite || !lon.isFinite || lat.abs() > 90 || lon.abs() > 180) {
      continue;
    }
    // Keep neighboring vertices on the same continuous copy of the world.
    if (previous != null) {
      if (lon - previous > 180) wrap -= 360;
      if (lon - previous < -180) wrap += 360;
    }
    previous = lon;
    final unwrapped = lon + wrap;
    if (unwrapped < west) west = unwrapped;
    if (unwrapped > east) east = unwrapped;
    if (lat < south) south = lat;
    if (lat > north) north = lat;
  }
  if (previous == null) return (point: const LatLng(0, 0), zoom: 2.0);

  // Mercator is monotone, so even long routes need just two projections.
  final y0 = _mercatorY(north), y1 = _mercatorY(south);
  final x = _axis(width, left, right), y = _axis(height, top, bottom);
  final dx = (east - west) / 360, dy = y1 - y0;
  var world = 256.0 * (1 << 18);
  if (dx > 0) world = math.min(world, x.span / dx);
  if (dy > 0) world = math.min(world, y.span / dy);
  world = math.max(256.0 * (1 << 2), world);

  // Shift at the final scale, including when a very short route hits zoom 18.
  final lon = (west + east) / 2 + x.shift * 360 / world;
  final cy = ((y0 + y1) / 2 + y.shift / world).clamp(0.0, 1.0);
  final lat = math.atan(math.exp(math.pi * (1 - 2 * cy))) * 360 / math.pi - 90;
  return (
    point: LatLng(lat, (lon + 180) % 360 - 180),
    zoom: math.log(world / 256) / math.ln2,
  );
}
