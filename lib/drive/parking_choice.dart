import 'package:latlong2/latlong.dart' show LatLng;
import 'city_visit.dart';
import 'parking_facility.dart';
import 'parking_time.dart';

/// No GPS traces. Each candidate keeps its own entrance, pedestrian exit
/// and destination. The actual parked position is not queried or persisted.
class ParkingChoice {
  const ParkingChoice({
    required this.garage,
    required this.entry,
    required this.exit,
    required this.checked,
    required this.arrival,
    required this.stay,
    required this.roads,
    required this.accessible,
    required this.charger,
    required this.userPrice,
    this.calculated,
    this.station,
    this.missingFree = false,
    this.holidayNormal = false,
  });
  final ParkFacility garage;
  final LatLng entry, exit;
  final LatLng? station;
  final DateTime checked, arrival;
  final int stay;
  final VisitRoads roads;
  final bool accessible, charger, missingFree, holidayNormal;
  final int? userPrice, calculated;
  DateTime get leave => arrival.add(Duration(minutes: stay));
  bool get fits =>
      garage.open(arrival) != false &&
      garage.open(leave) != false &&
      stay * 60 >= roads.there.seconds + roads.back.seconds;
  int? get price => userPrice ?? calculated ?? garage.priceFor(arrival, stay);
}

DateTime garageArrival(DateTime start, CityVisit s, double drivingSeconds) {
  final pauses = s.draft.visits
      .take(s.plan.stops.length - 1)
      .fold(0, (sum, v) => sum + v.minutes);
  return start.add(Duration(minutes: pauses, seconds: drivingSeconds.ceil()));
}

String openLabel(bool? state) => switch (state) {
  true => 'laut Zeitangabe offen',
  false => 'geschlossen',
  null => 'Öffnung prüfen',
};
String parkingTimes(ParkFacility g, DateTime entry, int stay) {
  final end = entry.add(Duration(minutes: stay));
  return 'Einfahrt ${civilTime(entry)} · ${openLabel(g.open(entry))}\nAusfahrt ${civilTime(end)} · ${openLabel(g.open(end))}';
}

/// Within a screen, count distinct measurements rather than refreshes.
/// A change of capacity invalidates samples collected on an older basis.
class ParkingReports {
  final _rows = <String, Map<DateTime, int>>{};
  void observe(ParkFacility g, DateTime now) {
    final n = g.free(now), time = g.observed;
    if (n == null || time == null || g.data.id.isEmpty) return;
    final group = _rows.putIfAbsent('${g.data.id}/${g.capacity}', () => {});
    group[time] = n;
    group.removeWhere((at, _) => now.difference(at) > const Duration(hours: 2));
  }

  String summary(ParkFacility g, DateTime now) {
    final group = _rows['${g.data.id}/${g.capacity}'];
    final reports = group?.entries
        .where((e) => now.difference(e.key) <= const Duration(hours: 2))
        .map((e) => e.value)
        .toList();
    if (reports == null || reports.length < 4 || g.free(now) == null) {
      return 'Belegung bei Ankunft unbekannt.';
    }
    return 'Zuletzt ${reports.where((v) => v > 0).length} von ${reports.length} Meldungen mit freien Plätzen. Keine Prognose.';
  }
}
