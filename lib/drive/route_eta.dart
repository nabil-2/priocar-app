import 'dart:math' as math;

import 'route.dart';

/// Expected time on the remaining standard route. Keep adjusted durations
/// separate from OSRM progress so successive fixes cannot compound a delay.
class RouteEta {
  const RouteEta._(this.remaining, this.turn, this.low, this.high);
  final double remaining;
  final double? turn, low, high;

  static RouteEta? traffic(
    RouteProgress? path,
    double seconds, {
    double? untilTurn,
  }) {
    if (path == null ||
        path.offRoute ||
        !seconds.isFinite ||
        seconds < 0 ||
        seconds > 31 * 86400) {
      return null;
    }
    final turn = path.turnSeconds, raw = path.remainingSeconds;
    final adjusted = turn == null || raw == null || raw <= 0
        ? null
        : seconds * (turn / raw).clamp(0, 1);
    return RouteEta._(seconds, untilTurn ?? adjusted, null, null);
  }

  static RouteEta? estimate(
    RouteProgress? path, {
    ({double low, double high})? factors,
    double? normalWait,
    double? expectedWait,
    double? lineMeters,
    ({DriveRoute route, double seconds})? stopped,
  }) {
    final raw = path?.remainingSeconds;
    if (path == null ||
        path.offRoute ||
        raw == null ||
        !raw.isFinite ||
        raw < 0 ||
        raw > 31 * 86400) {
      return null;
    }
    // The sample is useful only on this route and at similar departure
    // times. Taper the spread as the destination approaches.
    final reliable =
        factors != null &&
        factors.low.isFinite &&
        factors.high.isFinite &&
        factors.low >= .5 &&
        factors.low <= factors.high &&
        factors.high <= 2;
    final calibrated =
        reliable &&
        expectedWait != null &&
        expectedWait.isFinite &&
        expectedWait >= 0 &&
        normalWait != null &&
        normalWait.isFinite &&
        normalWait >= 0 &&
        lineMeters != null &&
        lineMeters > 0 &&
        lineMeters < path.meters;
    final change = calibrated
        ? (expectedWait - normalWait)
              .clamp(-math.min(60, raw * .3), 90.0)
              .toDouble()
        : _releaseFloor(path, stopped, lineMeters, reliable ? factors.high : 1);
    double adjusted(double base) => math.max(0, base + change);
    final target = reliable
        ? adjusted(raw * (factors.low + factors.high) / 2)
        : adjusted(raw);
    final turn = path.turnSeconds;
    final next = turn == null || !turn.isFinite || turn < 0
        ? null
        : math.min(
            target,
            lineMeters != null && lineMeters <= path.turnMeters
                ? adjusted(turn)
                : turn,
          );
    return RouteEta._(
      target,
      next,
      reliable ? adjusted(raw * factors.low) : null,
      reliable ? adjusted(raw * factors.high) : null,
    );
  }

  // On a first encounter we do not know how much wait is already in the
  // router's duration. Credit the entire time budget through the intersection
  // (line plus 20 m) before adding any excess. Keep the remaining road profile
  // intact. A light never shortens a cold-start ETA.
  static double _releaseFloor(
    RouteProgress path,
    ({DriveRoute route, double seconds})? stopped,
    double? lineMeters,
    double factor,
  ) {
    if (stopped == null ||
        !stopped.seconds.isFinite ||
        stopped.seconds <= 0 ||
        lineMeters == null ||
        !lineMeters.isFinite ||
        lineMeters < 2 ||
        lineMeters > 80 ||
        lineMeters >= path.meters) {
      return 0;
    }
    final route = stopped.route;
    final here = route.totalMeters - path.meters;
    if (!here.isFinite || here < 0) return 0;
    final start = route.secondsAt(here);
    final end = route.secondsAt(here + lineMeters + 20);
    if (start == null || end == null || end < start) return 0;
    final budget = (end - start) * factor;
    return (stopped.seconds - budget).clamp(0.0, 60.0);
  }

  /// Minute labels follow the phone's time zone, including at midnight.
  String label(DateTime now, {bool compact = false}) {
    String clock(double seconds) {
      final at = now.add(Duration(seconds: seconds.round())).toLocal();
      String two(int v) => v.toString().padLeft(2, '0');
      return '${two(at.hour)}:${two(at.minute)}';
    }

    if (!compact && low != null && high != null && high! - low! >= 60) {
      final start = clock(low!), end = clock(high!);
      if (start != end) return '$start–$end';
    }
    return '≈ ${clock(remaining)}';
  }
}
