part of 'places.dart';

/// One local point per purpose, subject to the same switch, clear operation
/// and serialized writes as recent destinations. Never store route geometry.
class _JourneyPoint {
  const _JourneyPoint(this.goal, this.time);
  final Place goal;
  final DateTime time;
  bool current(DateTime now, Duration lifetime) {
    final age = now.difference(time);
    return !age.isNegative && age < lifetime;
  }

  static _JourneyPoint? parse(Object? raw) {
    if (raw case {
      'name': String label,
      'lat': num lat,
      'lon': num lon,
      'at': String stamp,
    }) {
      final time = DateTime.tryParse(stamp);
      if (time == null || !time.isUtc || label.length > 512) return null;
      final place = Place(label, LatLng(lat.toDouble(), lon.toDouble()));
      if (!PlaceLibrary._valid(place)) return null;
      return _JourneyPoint(place, time);
    }
    return null;
  }

  Map<String, Object> json() => {
    'name': goal.originalName ?? goal.name,
    'lat': goal.point.latitude,
    'lon': goal.point.longitude,
    'at': time.toIso8601String(),
  };
}

class _Journey {
  const _Journey({this.unfinished, this.parking});
  final _JourneyPoint? unfinished, parking;
  _Journey live(DateTime now) => _Journey(
    unfinished: unfinished?.current(now, const Duration(hours: 24)) == true
        ? unfinished
        : null,
    parking: parking?.current(now, const Duration(hours: 48)) == true
        ? parking
        : null,
  );
  _Journey noRoute() => _Journey(parking: parking);
  _Journey noParking() => _Journey(unfinished: unfinished);
}

extension JourneyMemory on PlaceLibrary {
  Place? get unfinishedDestination =>
      historyEnabled ? _journey.live(_clock()).unfinished?.goal : null;
  Place? get lastParking =>
      historyEnabled ? _journey.live(_clock()).parking?.goal : null;
  Future<bool> unfinished(Place? goal) {
    final at = _clock().toUtc();
    if (goal != null && !PlaceLibrary._valid(goal)) return Future.value(false);
    return _edit(
      (_) {},
      visit: goal != null,
      journey: (state) => _Journey(
        unfinished: goal == null ? null : _JourneyPoint(goal, at),
        parking: state.parking,
      ),
    );
  }

  Future<bool> parkAt(LatLng? point) {
    final at = _clock().toUtc();
    final place = point == null ? null : Place('Letzter Parkplatz', point);
    if (place != null &&
        (!PlaceLibrary._valid(place) || point == const LatLng(0, 0))) {
      return Future.value(false);
    }
    return _edit(
      (_) {},
      visit: place != null,
      journey: (state) => _Journey(
        unfinished: state.unfinished,
        parking: place == null ? null : _JourneyPoint(place, at),
      ),
    );
  }
}
