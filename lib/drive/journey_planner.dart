import 'package:latlong2/latlong.dart' show LatLng, DistanceHaversine;

import 'route.dart';

/// Identity belongs to a visit. Two errands can share the exact same pin.
class JourneyVisit {
  JourneyVisit(
    this.place, {
    this.minutes = 0,
    this.locked = false,
    this.basePause,
    this.sameWalkBack = false,
  }) : identity = Object();
  JourneyVisit._edit(
    this.place,
    this.minutes,
    this.locked,
    this.basePause,
    this.sameWalkBack,
    this.identity,
  );

  // Access times belong to this particular errand, even when edited.
  final Object identity;
  // Keep the original pause separate from a previously computed round trip on foot.
  final int? basePause;
  // A manually entered parking place uses a single estimate for both walks.
  // Routed parking visits keep their independently measured return leg.
  final bool sameWalkBack;

  JourneyVisit adjustAccess(JourneyExtras before, JourneyExtras after) {
    final pause = basePause;
    if (pause == null || place.chargingStop || place.addressPoint == null) {
      return this;
    }
    final back = sameWalkBack
        ? after.walking
        : minutes - pause - before.parking - before.walking;
    if (back < 0) return this;
    return JourneyVisit._edit(
      place,
      pause + after.parking + after.walking + back,
      locked,
      pause,
      sameWalkBack,
      identity,
    );
  }

  final Place place;
  final int minutes;
  final bool locked;

  JourneyVisit edit({int? minutes, bool? locked}) => JourneyVisit._edit(
    place,
    minutes ?? this.minutes,
    locked ?? this.locked,
    minutes == null ? basePause : null,
    sameWalkBack,
    identity,
  );
}

/// User estimates, in minutes. The reserve is for deciding when to leave.
/// It never changes the reported arrival or a route's own driving time.
typedef JourneyExtras = ({int parking, int walking, int reserve});
const noExtras = (parking: 0, walking: 0, reserve: 0);

class JourneyDraft {
  JourneyDraft(
    List<JourneyVisit> visits, {
    this.extras = noExtras,
    this.deadline,
    this.cautious = false,
  }) : visits = List.unmodifiable(visits);

  final List<JourneyVisit> visits;
  final JourneyExtras extras;
  final DateTime? deadline;
  final bool cautious;
}

class JourneySlot {
  JourneySlot._(this.departure, this.driving, this.arrivals, this.ready);

  final DateTime departure;
  final Duration driving;
  final List<DateTime> arrivals;
  final DateTime ready;

  /// Use elapsed seconds, including across midnight and daylight saving time
  /// changes. Round the accumulated driving time only once at each arrival.
  static JourneySlot? fromLegs(
    JourneyDraft draft,
    DateTime departure,
    List<double> seconds,
  ) {
    if (seconds.isEmpty || seconds.length != draft.visits.length) return null;
    final arrivals = <DateTime>[];
    var micros = 0, spent = 0;
    int driveSeconds() => (micros / Duration.microsecondsPerSecond).ceil();
    for (final (i, leg) in seconds.indexed) {
      if (!leg.isFinite || leg < 0 || leg > 31 * 86400) return null;
      micros += (leg * Duration.microsecondsPerSecond).round();
      arrivals.add(
        departure.add(Duration(seconds: driveSeconds(), minutes: spent)),
      );
      if (i < seconds.length - 1) spent += draft.visits[i].minutes;
    }
    if (micros == 0) return null;
    return JourneySlot._(
      departure,
      Duration(seconds: driveSeconds()),
      List.unmodifiable(arrivals),
      arrivals.last.add(
        Duration(minutes: draft.extras.parking + draft.extras.walking),
      ),
    );
  }
}

class DepartureForecast {
  DepartureForecast(this.draft, List<JourneySlot> choices)
    : slots = List.unmodifiable(
        List.of(choices)..sort((a, b) => a.departure.compareTo(b.departure)),
      );

  final JourneyDraft draft;
  final List<JourneySlot> slots;

  JourneySlot get earliest =>
      slots.reduce((a, b) => b.ready.isBefore(a.ready) ? b : a);
  JourneySlot get shortest =>
      slots.reduce((a, b) => b.driving < a.driving ? b : a);

  bool fits(JourneySlot slot) {
    final deadline = draft.deadline;
    return deadline == null ||
        !slot.ready
            .add(Duration(minutes: draft.extras.reserve))
            .isAfter(deadline);
  }

  /// Only recommend departures for which we actually checked the duration.
  JourneySlot? get latest =>
      draft.deadline == null ? null : slots.where(fits).lastOrNull;
}

/// Three fixed samples and at most two refinements near an appointment.
/// Never submit an arrivalTime for driving, interpolate across congestion,
/// or keep spending requests when the provider stops returning estimates.
Future<DepartureForecast?> sampleDepartures(
  JourneyDraft draft,
  DateTime now,
  Future<List<double>?> Function(DateTime departure) forecast,
) async {
  final slots = <JourneySlot>[];
  Future<bool> sample(DateTime departure) async {
    final times = await forecast(departure);
    if (times == null) return false;
    final slot = JourneySlot.fromLegs(draft, departure, times);
    if (slot == null) return false;
    slots.add(slot);
    return true;
  }

  for (final offset in [0, 15, 30]) {
    if (!await sample(now.add(Duration(minutes: offset)))) return null;
  }
  final deadline = draft.deadline;
  if (deadline != null) {
    final target = deadline.subtract(Duration(minutes: draft.extras.reserve));
    var estimate = slots.reduce(
      (a, b) =>
          a.ready.difference(target).abs() <= b.ready.difference(target).abs()
          ? a
          : b,
    );
    for (var attempt = 0; attempt < 2; attempt++) {
      final correction = target.difference(estimate.ready);
      final predicted = estimate.departure.add(correction);
      final next = predicted.subtract(
        Duration(
          seconds: predicted.second,
          milliseconds: predicted.millisecond,
          microseconds: predicted.microsecond,
        ),
      );
      if (!next.isAfter(now) || slots.any((s) => s.departure == next)) break;
      if (!await sample(next)) return null;
      estimate = slots.last;
    }
  }
  return DepartureForecast(draft, slots);
}

List<double>? journeyLegs(
  DriveRoute route,
  List<double> arrivals, {
  double factor = 1,
}) {
  final times = <double>[];
  var previous = 0.0;
  for (final at in arrivals) {
    final seconds = route.secondsAt(at);
    if (seconds == null || seconds < previous) return null;
    times.add((seconds - previous) * factor);
    previous = seconds;
  }
  return times;
}

/// Each appointment and the destination are fixed boundaries. Only groups
/// with two or more flexible visits need an optimization request.
Iterable<({int first, int end})> flexibleGroups(
  List<JourneyVisit> visits,
) sync* {
  var first = 0;
  for (var end = 0; end < visits.length; end++) {
    if (end == visits.length - 1 || visits[end].locked) {
      if (end - first >= 2) yield (first: first, end: end);
      first = end + 1;
    }
  }
}

Future<List<JourneyVisit>?> proposeVisitOrder(
  LatLng origin,
  List<JourneyVisit> visits,
  Future<List<int>?> Function(List<LatLng> points) optimize,
) async {
  final proposed = List.of(visits);
  for (final group in flexibleGroups(visits)) {
    final start = group.first;
    final count = group.end - start;
    final order = await optimize([
      start == 0 ? origin : visits[start - 1].place.point,
      for (var i = start; i <= group.end; i++) visits[i].place.point,
    ]);
    if (order == null ||
        order.length != count ||
        order.toSet().length != count ||
        order.any((i) => i < 0 || i >= count)) {
      return null;
    }
    for (final (i, index) in order.indexed) {
      proposed[start + i] = visits[start + index];
    }
  }
  return proposed;
}

/// Exact shortest order in the distance matrix of one flexible group.
/// A restored drive to a manual origin can have nine intermediate points.
/// Cache each suffix by its starting index and bit mask (Held–Karp).
/// Only actual driving times may justify offering the proposed order.
List<int>? localVisitOrder(List<LatLng> points) {
  const distance = DistanceHaversine(roundResult: false);
  final count = points.length - 2;
  if (count < 2 || count > 9) return null;
  final costs = [
    for (final p in points) [for (final q in points) distance(p, q)],
  ];
  final limit = 1 << count;
  final cost = List<double>.filled((count + 1) * limit, double.nan);
  final next = List<int>.filled(cost.length, -1);

  double solve(int from, int remaining) {
    if (remaining == 0) {
      final last = costs[from].last;
      return last >= 1 ? last : double.infinity;
    }
    final key = from * limit + remaining;
    if (!cost[key].isNaN) return cost[key];
    var best = double.infinity;
    for (var i = 0; i < count; i++) {
      final bit = 1 << i;
      if (remaining & bit == 0) continue;
      final step = costs[from][i + 1];
      if (step < 1) continue;
      final candidate = step + solve(i + 1, remaining ^ bit);
      if (candidate < best) {
        best = candidate;
        next[key] = i;
      }
    }
    return cost[key] = best;
  }

  var remaining = limit - 1;
  if (!solve(0, remaining).isFinite) return null;
  final order = <int>[];
  var from = 0;
  while (remaining != 0) {
    final i = next[from * limit + remaining];
    order.add(i);
    remaining ^= 1 << i;
    from = i + 1;
  }
  return order;
}

/// One comparison always uses the same provider for the direct trip and all
/// alternatives. Unknown durations stay unknown and sort behind timed stops.
class DetourTimes {
  DetourTimes(this.direct, this.driving);
  final double direct;
  final Map<Place, double> driving;

  double? extra(Place stop, int minutes) {
    final via = driving[stop];
    return via == null ? null : via + minutes * 60 - direct;
  }

  List<Place> ranked(List<Place> candidates, int Function(Place) minutes) {
    final positions = candidates.asMap().entries.toList();
    double cost(Place p) => extra(p, minutes(p)) ?? double.infinity;
    positions.sort((a, b) {
      final rank = cost(a.value).compareTo(cost(b.value));
      return rank == 0 ? a.key.compareTo(b.key) : rank;
    });
    return [for (final row in positions) row.value];
  }
}

Future<DetourTimes?> compareDetours(
  List<Place> candidates,
  Future<double?> Function(Place? stop) duration,
) async {
  final direct = await duration(null);
  if (direct == null || !direct.isFinite || direct <= 0) return null;
  final times = <Place, double>{};
  for (final stop in candidates) {
    final seconds = await duration(stop);
    if (seconds == null || !seconds.isFinite || seconds <= 0) return null;
    times[stop] = seconds;
  }
  return DetourTimes(direct, times);
}
