part of 'places.dart';

/// An unfinished trip and parking point, subject to the same switch, clear operation
/// and serialized writes as recent destinations. Never store route geometry.
class _JourneyPoint {
  const _JourneyPoint(this.goal, this.time, [this.via = const []]);
  final List<Place> via;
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
      if (time == null || !time.isUtc) return null;
      // Older versions wrote full provider labels. Bound them by code point
      // like the place library, without dropping the route for a long title.
      final place = Place(
        _clean(label, 512),
        LatLng(lat.toDouble(), lon.toDouble()),
      );
      if (!PlaceLibrary._valid(place)) return null;
      final via = <Place>[];
      if (raw.containsKey('via')) {
        final rows = raw['via'];
        if (rows is! List || rows.length > 8) return null;
        for (final row in rows) {
          if (row is! Map || row.containsKey('via')) return null;
          final p = parse({...row, 'at': stamp});
          if (p == null) return null;
          via.add(p.goal);
        }
      }
      return _JourneyPoint(place, time, List.unmodifiable(via));
    }
    return null;
  }

  Map<String, Object> json() => {
    'name': _clean(goal.originalName ?? goal.name, 512),
    'lat': goal.point.latitude,
    'lon': goal.point.longitude,
    'at': time.toIso8601String(),
    if (via.isNotEmpty)
      'via': [
        for (final p in via)
          {
            'name': _clean(p.originalName ?? p.name, 512),
            'lat': p.point.latitude,
            'lon': p.point.longitude,
          },
      ],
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
  List<Place> get unfinishedVia => historyEnabled
      ? _journey.live(_clock()).unfinished?.via ?? const []
      : const [];
  Future<bool> unfinished(
    Place? goal, {
    List<Place> via = const [],
    bool onlyIfCurrent = false,
  }) {
    if (via.length > 8 || via.any((p) => !PlaceLibrary._valid(p))) {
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
