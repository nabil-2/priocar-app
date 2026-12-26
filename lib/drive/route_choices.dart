part of 'route.dart';

extension RouteSelection on DriveRoute {
  /// A vehicle can move between opening the comparison and choosing a line.
  /// Only accept a nearby matching segment on the initial part, never a
  /// later lap or a segment after an outstanding visit. Don't move the cursor.
  bool passes(LatLng here, {double? beforeMeters}) {
    if (!_valid(here)) return false;
    final width = 111320 * math.cos(here.latitudeInRad);
    final firstStop = _steps.where((s) => s.type == 'notification').firstOrNull;
    final until = math.min(
      math.min(2000.0, firstStop?.at ?? totalMeters),
      beforeMeters ?? totalMeters,
    );
    for (var i = 0; i + 1 < points.length && _offsets[i] < until; i++) {
      final a = points[i], b = points[i + 1];
      final x = _wrap(here.longitude - a.longitude) * width;
      final y = (here.latitude - a.latitude) * 111320;
      final dx = _wrap(b.longitude - a.longitude) * width;
      final dy = (b.latitude - a.latitude) * 111320;
      final len = dx * dx + dy * dy;
      if (len <= 0) continue;
      final t = ((x * dx + y * dy) / len).clamp(0.0, 1.0);
      if (_offsets[i] + (_offsets[i + 1] - _offsets[i]) * t > until) {
        return false;
      }
      final ex = x - dx * t, ey = y - dy * t;
      if (ex * ex + ey * ey <= 15 * 15) return true;
    }
    return false;
  }
}

extension TripChoices on RouteService {
  /// Multi-stop providers often return only one line. Ask for alternatives
  /// for each leg, keeping every stop in the given order. Show each distinct
  /// substitution, without generating a combinatorial list of permutations.
  Future<List<({DriveRoute route, List<double> arrivals})>> tripChoices(
    LatLng here,
    List<Place> stops, {
    bool Function()? current,
  }) async {
    if (stops.isEmpty || stops.length > 10) {
      throw const RouteException('Bitte ein bis zehn Ziele wählen.');
    }
    final options = preferences;
    void checkCurrent() {
      _checkOpen();
      if (current?.call() == false) {
        throw const RouteException('Routenvergleich abgebrochen.');
      }
      if (options.bits != preferences.bits) {
        throw const RouteException('Routenoptionen geändert.');
      }
    }

    checkCurrent();
    if (stops.length == 1) {
      final routes = await alternatives(
        here,
        stops.single.point,
        active: current,
      );
      checkCurrent();
      return [
        for (final r in routes)
          (route: r, arrivals: List<double>.unmodifiable([r.totalMeters])),
      ];
    }
    final legs = <List<DriveRoute>>[];
    var from = here;
    for (final (i, place) in stops.indexed) {
      final last = i == stops.length - 1;
      final good = <DriveRoute>[];
      try {
        for (final candidate in await alternatives(
          from,
          place.point,
          active: current,
        )) {
          try {
            _checkEndpoints(
              candidate,
              from,
              place.point,
              first: i == 0,
              last: last,
            );
            if (!last &&
                good.isNotEmpty &&
                _roadDistance(candidate.points.last, good.first.points.last) >
                    .5) {
              continue;
            }
            if (legs.isNotEmpty &&
                candidate.offline != legs.first.first.offline) {
              continue;
            }
            good.add(candidate);
          } on RouteException {
            continue;
          }
        }
      } on RouteException {
        // A provider can still support one complete multi-leg request.
      }
      checkCurrent();
      if (good.isEmpty) {
        final fallback = await itinerary(here, stops, active: current);
        checkCurrent();
        return [fallback];
      }
      legs.add(good);
      from = good.first.points.last;
    }
    final base = [for (final leg in legs) leg.first];
    final choices = [_joinItinerary(base, stops)];
    for (final (index, leg) in legs.indexed) {
      for (final route in leg.skip(1)) {
        final next = _joinItinerary(List.of(base)..[index] = route, stops);
        if (!choices.any((c) => c.route.samePath(next.route))) {
          choices.add(next);
        }
      }
    }
    return choices;
  }
}
