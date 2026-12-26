part of 'places.dart';

/// Stored and deleted together with the existing parking point.
class ParkingNote {
  const ParkingNote({
    this.note = '',
    this.label = '',
    this.estimate = '',
    this.accuracy,
    this.entrance = false,
  });
  final String note, label, estimate;
  final double? accuracy;
  final bool entrance;
  static ParkingNote? parse(Object? raw) {
    if (raw is! Map) return null;
    String field(String key, int max) =>
        raw[key] is String ? _clean(raw[key], max) : '';
    final a = raw['accuracy'];
    return ParkingNote(
      note: field('note', 160),
      label: field('label', 40),
      estimate: field('estimate', 180),
      entrance: raw['entrance'] == true,
      accuracy: a is num && a > 0 && a <= 1000 ? a.toDouble() : null,
    );
  }

  Map<String, Object> json() => {
    'note': _clean(note, 160),
    'label': _clean(label, 40),
    'estimate': _clean(estimate, 180),
    'entrance': entrance,
    if (accuracy != null && accuracy! > 0 && accuracy! <= 1000)
      'accuracy': accuracy!,
  };
}

/// An unfinished trip and parking point, subject to the same switch, clear operation
/// and serialized writes as recent destinations. Never store route geometry.
class _JourneyPoint {
  const _JourneyPoint(
    this.goal,
    this.time, [
    this.via = const [],
    this.details,
  ]);
  final ParkingNote? details;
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
        if (rows is! List || rows.length > 9) return null;
        for (final row in rows) {
          if (row is! Map || row.containsKey('via')) return null;
          final p = parse({...row, 'at': stamp}, now);
          if (p == null) return null;
          via.add(p.goal);
        }
      }
      return _JourneyPoint(
        place,
        time,
        List.unmodifiable(via),
        ParkingNote.parse(raw['details']),
      );
    }
    return null;
  }

  Map<String, Object> json() => {
    'name': _clean(goal.originalName ?? goal.name, 512),
    'lat': goal.point.latitude,
    'lon': goal.point.longitude,
    'at': time.toIso8601String(),
    if (details != null) 'details': details!.json(),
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

class DeckLabel {
  const DeckLabel(this.entrance, this.level, this.name);
  final LatLng entrance;
  final int level;
  final String name;
  Map<String, Object> json() => {
    'lat': entrance.latitude,
    'lon': entrance.longitude,
    'level': level,
    'name': _clean(name, 40),
  };
  static DeckLabel? parse(Object? raw) {
    if (raw case {
      'lat': num lat,
      'lon': num lon,
      'level': int level,
      'name': String label,
    }) {
      final p = LatLng(lat.toDouble(), lon.toDouble());
      final name = _clean(label, 40);
      if (name.isNotEmpty &&
          level.abs() <= 20 &&
          level != 0 &&
          p != const LatLng(0, 0) &&
          PlaceLibrary._valid(Place(name, p))) {
        return DeckLabel(p, level, name);
      }
    }
    return null;
  }

  bool matches(LatLng point, int floors) =>
      floors == level &&
      const DistanceHaversine(roundResult: false)(entrance, point) <= 25;
}

class _Journey {
  const _Journey({this.unfinished, this.parking, this.label});
  final DeckLabel? label;
  final _JourneyPoint? unfinished, parking;
  _Journey noRoute() => _Journey(parking: parking, label: label);
}

extension JourneyMemory on PlaceLibrary {
  Place? get unfinishedDestination =>
      historyEnabled ? _journey.unfinished?.goal : null;
  DeckLabel? get deckLabel => historyEnabled ? _journey.label : null;
  ParkingNote? get parkingNote =>
      historyEnabled ? _journey.parking?.details : null;
  DateTime? get parkedAt => historyEnabled ? _journey.parking?.time : null;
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
          label: state.label,
        );
      },
    );
  }

  Future<bool> parkAt(
    LatLng? point, {
    ParkingNote? note,
    DateTime? measured,
    DeckLabel? remember,
    bool departure = false,
  }) {
    final at = _clock().toUtc();
    if (measured != null &&
        (measured.isAfter(at) ||
            at.difference(measured) > const Duration(hours: 1))) {
      return Future.value(false);
    }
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
        label: point == null && !departure
            ? null
            : remember != null && point == remember.entrance
            ? DeckLabel.parse(remember.json())
            : state.label,
        parking: place == null
            ? null
            : _JourneyPoint(
                place,
                measured?.toUtc() ?? at,
                const [],
                note == null ? null : ParkingNote.parse(note.json()),
              ),
      ),
    );
  }
}
