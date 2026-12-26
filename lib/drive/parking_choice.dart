import 'package:latlong2/latlong.dart' show LatLng;
import 'city_visit.dart';
import 'municipal_data.dart';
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
    this.visitMinutes = 0,
    this.missingFree = false,
    this.holidayNormal = false,
  });
  final ParkFacility garage;
  final LatLng entry, exit;
  final LatLng? station;
  final DateTime checked, arrival;
  final int stay, visitMinutes;
  final VisitRoads roads;
  final bool accessible, charger, missingFree, holidayNormal;
  final int? userPrice, calculated;
  DateTime get leave => arrival.add(Duration(minutes: stay));
  bool get fits =>
      garage.open(arrival) != false &&
      garage.open(leave) != false &&
      stay >= visitMinutes + roads.there.minutes + roads.back.minutes;
  bool usable(DateTime now) {
    final shifted = now.add(arrival.difference(checked));
    return freshReport(checked, now, 15) &&
        garage.free(now) != 0 &&
        fits &&
        garage.open(shifted) != false &&
        garage.open(shifted.add(Duration(minutes: stay))) != false;
  }

  // Parking duration is the ticket budget. Only the outbound leg belongs
  // to the door ETA. If this later becomes an intermediate stop, its full
  // duration includes the return and the original errand exactly once.
  VisitChange change(
    CityVisit s, {
    required int parking,
    required int outbound,
    required int back,
    required DateTime now,
  }) {
    final ordered = roads.plan.stops;
    final previous = s.plan.stops;
    final last = previous.length - 1;
    if (!s.canPark ||
        !usable(now) ||
        roads.plan.origin != s.plan.origin ||
        roads.plan.customOrigin != s.plan.customOrigin ||
        roads.plan.preferences.bits != s.plan.preferences.bits ||
        ordered.length != previous.length ||
        ordered.last.point != entry ||
        ordered.last.addressPoint != s.door(last) ||
        !previous
            .take(last)
            .indexed
            .every((e) => identical(e.$2, ordered[e.$1]))) {
      throw const FormatException(
        'Fahrt oder Angebot geändert. Bitte neu prüfen.',
      );
    }
    final base = parkingPause(s);
    if (parking < 0 ||
        outbound < roads.there.minutes ||
        back < roads.back.minutes ||
        garage.parkRide &&
            (station == null ||
                outbound == roads.there.minutes ||
                back == roads.back.minutes)) {
      throw const FormatException(
        'Beide Wege bis zur Tür einschließlich aller Anschlüsse eintragen.',
      );
    }
    final total = parking + outbound + base + back;
    if (total > stay) {
      throw FormatException(
        'Mit Besuch und Rückweg mindestens $total Min. Parkdauer einplanen.',
      );
    }
    return (
      plan: s.drive.restChecks.verify(roads.plan),
      index: last,
      minutes: total,
      basePause: base,
      parking: parking,
      walking: outbound,
    );
  }

  int? get price => userPrice ?? calculated ?? garage.priceFor(arrival, stay);
}

int parkingPause(CityVisit session) {
  final visit = session.draft.visits.last;
  return visit.basePause ?? visit.minutes;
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
