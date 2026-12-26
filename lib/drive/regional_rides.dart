import 'package:latlong2/latlong.dart' show LatLng;
import 'municipal_data.dart';
import 'parking_time.dart';
import 'rail_connection.dart';

/// The user picks the stop group. Never join equal display names across
/// stations, or reuse the pedestrian route to an unrelated entrance.
typedef RegionalStop = ({String id, String name, LatLng point});

List<RegionalStop> nearbyStops(
  List<RegionalStop> all,
  LatLng point,
  int limit,
) {
  double distance(RegionalStop s) => nearbyDistance(point, s.point);
  final result = all.where((s) => distance(s) <= limit).toList()
    ..sort((a, b) => distance(a).compareTo(distance(b)));
  return result.take(12).toList();
}

class RegionalLeg {
  const RegionalLeg(this.service, this.from, this.to, this.ride);
  final String service, from, to;
  final RailConnection ride;
}

typedef RideSearch = ({
  RegionalStop from,
  RegionalStop to,
  RegionalStop? via,
  int changeMinutes,
  DateTime start,
  DateTime until,
  bool stepFree,
});

/// Direct trips and at most one explicitly checked interchange. Keep the
/// earliest arrival for each first leg. A late feeder can miss its connection.
List<RailConnection> railDirection(
  List<RegionalLeg> legs,
  RideSearch request, {
  bool reverse = false,
}) {
  final a = reverse ? request.to : request.from,
      b = reverse ? request.from : request.to;
  final via = request.via;
  if (a.id == b.id ||
      via?.id == a.id ||
      via?.id == b.id ||
      via != null &&
          (request.changeMinutes < 3 || request.changeMinutes > 60)) {
    throw const FormatException(
      'Verschiedene Halte und 3 bis 60 Minuten zum Umsteigen wählen.',
    );
  }
  final usable = legs.where(
    (l) =>
        l.ride.qualifies(request.stepFree) &&
        !l.ride.depart.isBefore(request.start) &&
        !l.ride.arrive.isAfter(request.until),
  );
  final result = <RailConnection>[];
  final onward = via == null
      ? <RegionalLeg>[]
      : (usable.where((l) => l.from == via.id && l.to == b.id).toList()
          ..sort((x, y) => x.ride.arrive.compareTo(y.ride.arrive)));
  for (final leg in usable.where((l) => l.from == a.id)) {
    final first = leg.ride;
    if (leg.to == b.id) {
      result.add(first);
    } else if (via != null && leg.to == via.id) {
      final ready = first.arrive.add(Duration(minutes: request.changeMinutes));
      for (final next in onward) {
        final second = next.ride;
        if (leg.service == next.service || second.depart.isBefore(ready)) {
          continue;
        }
        result.add(
          RailConnection(
            label:
                '${first.label} → ${via.name} ${civilTime(first.arrive)}, weiter ${civilTime(second.depart)} mit ${second.label}',
            depart: first.depart,
            arrive: second.arrive,
            changes: 1,
            accessible: first.accessible && second.accessible,
            replacement: first.replacement || second.replacement,
          ),
        );
        break;
      }
    }
  }
  result.sort((x, y) => x.depart.compareTo(y.depart));
  if (result.length > 400) {
    throw const FormatException('Zu viele Fahrten. Parkdauer eingrenzen.');
  }
  return result;
}
