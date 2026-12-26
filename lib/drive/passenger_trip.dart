import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'cameras.dart';
import 'drive.dart';
import 'journey_planner.dart';
import 'route.dart';

/// Session-only planning information. Bind it to the actual selected route,
/// preserving identity for repeat visits to the same address.
final _drafts = Expando<JourneyDraft>();
PlannedTrip withVisitTimes(PlannedTrip plan, JourneyDraft draft) {
  if (listEquals(plan.stops, draft.visits.map((v) => v.place).toList())) {
    _drafts[plan.route] = draft;
  }
  return plan;
}

final _requests = Expando<Object>();
const _changed = RouteException('Fahrt geändert. Vorschlag erneut prüfen.');

class PassengerOffer {
  const PassengerOffer._(
    this.plan,
    this.direct,
    this.start,
    this.latest,
    this.draft,
    this.index,
    this.checked,
    this.maximum,
  );
  final PlannedTrip plan, direct;
  final JourneySlot start, latest;
  final JourneyDraft draft;
  final int index, maximum;
  final DateTime checked;
  double get extraMeters => plan.route.totalMeters - direct.route.totalMeters;
  Duration get extraTime => start.driving - directDuration;
  Duration get directDuration =>
      Duration(seconds: direct.route.seconds!.ceil());
  Duration? reserve(DateTime now) => draft.deadline?.difference(
    latest.ready
        .add(now.difference(checked))
        .add(Duration(minutes: draft.extras.reserve)),
  );
}

bool passengerReady(Drive d) =>
    d.projecting &&
    d.visible &&
    !d.demo &&
    !d.offlineMode &&
    d.canCompare &&
    d.located &&
    d.here != null &&
    d.route != null &&
    d.progress?.offRoute == false &&
    d.destination != null &&
    d.remainingStops.length < 9;

/// A single phone proposal. Quotes do not mutate the active trip. Another
/// proposal, a different projection or a visited waypoint invalidates it.
class PassengerTrip {
  PassengerTrip(this.drive)
    : stops = List.unmodifiable(drive.remainingStops),
      _route = drive.route,
      _visited = drive.visitedStops,
      _revision = drive.routing.revision,
      _bits = drive.routePreferences.bits {
    _requests[drive] = _token;
    drive.addListener(_observe);
    _observe();
  }
  final Drive drive;
  final DriveRoute? _route;
  final List<Place> stops;
  final int _visited, _revision, _bits;
  final _token = Object();
  bool _closed = false, _lost = false;
  PassengerOffer? _latest;
  int _request = 0;
  void _observe() {
    if (!drive.projecting ||
        !identical(drive.route, _route) ||
        drive.visitedStops != _visited) {
      _lost = true;
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    drive.removeListener(_observe);
    if (_requests[drive] == _token) _requests[drive] = null;
  }

  bool get current =>
      !_closed &&
      !_lost &&
      _requests[drive] == _token &&
      passengerReady(drive) &&
      stops.isNotEmpty &&
      identical(drive.route, _route) &&
      drive.visitedStops == _visited &&
      drive.routing.revision == _revision &&
      drive.routePreferences.bits == _bits &&
      drive.destination == stops.last &&
      listEquals(stops, drive.remainingStops);

  bool valid(PassengerOffer offer) {
    if (!current ||
        !identical(offer, _latest) ||
        !drive.canStartPlan(offer.plan)) {
      return false;
    }
    final age = drive.now.difference(offer.checked);
    if (age.isNegative || age > const Duration(minutes: 2)) return false;
    final here = drive.here!;
    final moved = CameraIndex.distance(offer.plan.origin, here);
    final first = math.min(
      offer.direct.arrivals.first,
      offer.plan.arrivals.first,
    );
    if (moved >= 250 || moved >= first || first < 10) return false;
    return moved <= 35 ||
        offer.direct.route.passes(
              here,
              beforeMeters: offer.direct.arrivals.first,
            ) &&
            offer.plan.route.passes(
              here,
              beforeMeters: offer.plan.arrivals.first,
            );
  }

  Future<PassengerOffer> compare(
    Place stop,
    int at,
    int minutes,
    int maximum,
    bool Function() active,
  ) async {
    if (!current ||
        !active() ||
        at < 0 ||
        at >= stops.length ||
        minutes < 0 ||
        maximum < minutes ||
        maximum > 1440) {
      throw _changed;
    }
    final ticket = ++_request;
    _latest = null;
    final origin = drive.here!, checked = drive.now;
    bool live() => ticket == _request && active() && current;
    Future<PlannedTrip> read(List<Place> visits) async {
      if (!live()) throw _changed;
      if (drive.routing.preferAlternatives) {
        final ranked = await drive.compareRoutes(
          origin,
          visits,
          current: live,
          traffic: false,
        );
        if (!live()) throw _changed;
        if (ranked.isEmpty) throw const RouteException('Keine passende Route.');
        return drive.planForChoice(ranked.first) ?? (throw _changed);
      }
      final r = await drive.services.itinerary(origin, visits, active: live);
      if (!live()) throw _changed;
      return PlannedTrip(
        route: r.route,
        arrivals: List.unmodifiable(r.arrivals),
        stops: List.unmodifiable(visits),
        origin: origin,
        preferences: drive.routePreferences,
      );
    }

    final direct = await read(stops);
    final via = await read(List.of(stops)..insert(at, stop));
    if (!live() ||
        direct.route.offline != via.route.offline ||
        direct.route.seconds == null ||
        direct.arrivals.length != stops.length ||
        via.arrivals.length != stops.length + 1) {
      throw _changed;
    }
    final times = journeyLegs(via.route, via.arrivals);
    if (times == null) throw const RouteException('Fahrzeit je Halt fehlt.');
    final known = _drafts[_route!];
    final saved = known?.visits.skip(_visited).toList();
    final visits =
        saved != null && listEquals(saved.map((v) => v.place).toList(), stops)
        ? saved
        : stops.map(JourneyVisit.new).toList();
    JourneyDraft draft(int m) => JourneyDraft(
      List.of(visits)..insert(at, JourneyVisit(stop, minutes: m)),
      extras: known?.extras ?? noExtras,
      deadline: known?.deadline,
      cautious: known?.cautious ?? false,
    );
    JourneySlot slot(int m) =>
        JourneySlot.fromLegs(draft(m), checked, times) ??
        (throw const RouteException('Keine durchgehende Fahrzeit.'));
    final plan = PlannedTrip(
      route: via.route,
      arrivals: via.arrivals,
      stops: via.stops,
      origin: origin,
      preferences: via.preferences,
      preserveGeometry: true,
    );
    final result = PassengerOffer._(
      plan,
      direct,
      slot(minutes),
      slot(maximum),
      draft(maximum),
      at,
      checked,
      maximum,
    );
    _latest = result;
    if (!valid(result)) throw _changed;
    return result;
  }

  Future<String?> accept(PassengerOffer offer) async {
    if (!valid(offer)) throw _changed;
    if (offer.reserve(drive.now)?.isNegative == true) {
      throw const RouteException('Termin mit Reserve nicht erreichbar.');
    }
    close();
    final error = await drive.startPlan(
      withVisitTimes(offer.plan, offer.draft),
      countStart: false,
    );
    if (error == null && !identical(drive.route, offer.plan.route)) {
      throw _changed;
    }
    return error;
  }
}
