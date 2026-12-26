part of 'places.dart';

/// An unfinished trip and parking point, subject to the same switch, clear operation
/// and serialized writes as recent destinations. Never store route geometry.
class _JourneyPoint {
  const _JourneyPoint(this.goal, this.time, [this.via = const []]);
  final List<Place> via;
  final Place goal;
  final DateTime time;
  static _JourneyPoint? parse(Object? raw, DateTime now) {
    if (raw case {
      'name': String label,
      'lat': num lat,
      'lon': num lon,
      'at': String stamp,
    }) {
      final time = DateTime.tryParse(stamp);
      if (time == null || !time.isUtc || time.isAfter(now)) return null;
      for (final tag in [
        'restStop',
        'fuelStop',
        'chargingStop',
        'parkingStop',
      ]) {
        if (raw.containsKey(tag) && raw[tag] is! bool) return null;
      }
      // Older versions wrote full provider labels. Bound them by code point
      // like the place library, without dropping the route for a long title.
      LatLng? door;
      final charging = raw['chargingStop'] == true;
      final parking = raw['parkingStop'] == true;
      if (charging && parking ||
          raw.containsKey('chargingDoor') && !charging ||
          raw.containsKey('parkingDoor') && !parking) {
        return null;
      }
      if (raw.containsKey('chargingDoor') || raw.containsKey('parkingDoor')) {
        final pair = raw[parking ? 'parkingDoor' : 'chargingDoor'];
        if (pair case [num y, num x]) {
          if (!(y.abs() <= 90 && x.abs() <= 180)) return null;
          door = LatLng(y.toDouble(), x.toDouble());
        } else {
          return null;
        }
      }
      final place = Place(
        _clean(label, 512),
        LatLng(lat.toDouble(), lon.toDouble()),
        restStop: raw['restStop'] == true,
        fuelStop: raw['fuelStop'] == true,
        chargingStop: charging,
        parkingStop: parking,
        addressPoint: door,
      );
      if (!PlaceLibrary._valid(place)) return null;
      final via = <Place>[];
      if (raw.containsKey('via')) {
        final rows = raw['via'];
        if (rows is! List || rows.length > 9) return null;
        for (final row in rows) {
          if (row is! Map || row.containsKey('via')) return null;
          final p = parse({...row, 'at': stamp}, now);
          if (p == null) return null;
          via.add(p.goal);
        }
      }
      return _JourneyPoint(place, time, List.unmodifiable(via));
    }
    return null;
  }

  // Store the door only for a parking or charging visit that needs to be rechecked.
  // Never store its nickname, quote, weather, payment or battery settings.
  static Map<String, Object> _point(Place p) => {
    'name': _clean(p.originalName ?? p.name, 512),
    'lat': p.point.latitude,
    'lon': p.point.longitude,
    if (p.restStop) 'restStop': true,
    if (p.fuelStop) 'fuelStop': true,
    if (p.chargingStop) 'chargingStop': true,
    if (p.parkingStop) 'parkingStop': true,
    if (p.parkingStop && p.addressPoint != null)
      'parkingDoor': [p.addressPoint!.latitude, p.addressPoint!.longitude],
    if (p.chargingStop && p.addressPoint != null)
      'chargingDoor': [p.addressPoint!.latitude, p.addressPoint!.longitude],
  };

  Map<String, Object> json() => {
    ..._point(goal),
    'at': time.toIso8601String(),
    if (via.isNotEmpty) 'via': [for (final p in via) _point(p)],
  };
}

class _Journey {
  const _Journey({this.unfinished, this.parking});
  final _JourneyPoint? unfinished, parking;
  _Journey noRoute() => _Journey(parking: parking);
}

extension JourneyMemory on PlaceLibrary {
  Place? get unfinishedDestination =>
      historyEnabled ? _journey.unfinished?.goal : null;
  Place? get lastParking => historyEnabled ? _journey.parking?.goal : null;
  List<Place> get unfinishedVia =>
      historyEnabled ? _journey.unfinished?.via ?? const [] : const [];
  Future<bool> unfinished(
    Place? goal, {
    List<Place> via = const [],
    bool onlyIfCurrent = false,
  }) {
    if (via.length > 9 || via.any((p) => !PlaceLibrary._valid(p))) {
      return Future.value(false);
    }
    final stops = List<Place>.unmodifiable(via);
    final at = _clock().toUtc();
    if (goal != null && !PlaceLibrary._valid(goal)) return Future.value(false);
    return _edit(
      (_) {},
      visit: goal != null,
      journey: (state) {
        // Check at commit time, after any pending deletion or first save.
        if (onlyIfCurrent && state.unfinished?.goal.point != goal?.point) {
          return state;
        }
        return _Journey(
          unfinished: goal == null ? null : _JourneyPoint(goal, at, stops),
          parking: state.parking,
        );
      },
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
