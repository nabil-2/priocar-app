import 'parking_value.dart';
import 'rail_connection.dart';

typedef RailResult = ({
  ParkingValue value,
  RailOption normal,
  RailOption delayed,
});

/// A short-lived, explicitly accepted schedule, tied to the exact parking
/// offer in memory. Re-run both catch scenarios at comparison time.
class RailComparison {
  const RailComparison(
    this.journey, {
    required this.source,
    required this.ticket,
    required this.car,
    required this.search,
    required this.delay,
    required this.risk,
    required this.expires,
  });
  final RailJourney journey;
  final String source;
  final int ticket, car, search, delay;
  final double risk;
  final DateTime expires;

  RailResult evaluate({
    required DateTime start,
    required DateTime gate,
    required int stay,
    required int deadline,
    required int? price,
  }) {
    if (!start.isBefore(expires) ||
        gate.isBefore(journey.gate) ||
        gate.isBefore(start) ||
        stay != journey.until.difference(journey.gate).inMinutes) {
      throw const FormatException('P+R-Fahrplan erneut prüfen.');
    }
    RailOption earliest(int extra) {
      final options = journey.options(extra, arrival: gate);
      if (options.isEmpty) {
        throw FormatException(
          extra == 0
              ? 'P+R-Anschluss verpasst. Fahrplan erneut prüfen.'
              : 'Bei Verzögerung keine sichere Rückkehr. P+R erneut prüfen.',
        );
      }
      options.sort((a, b) {
        final c = a.door.compareTo(b.door);
        return c == 0 ? a.exit.compareTo(b.exit) : c;
      });
      return options.first;
    }

    final normal = earliest(0), later = risk > 0 ? earliest(delay) : normal;
    int minutes(DateTime a, DateTime b) =>
        (b.difference(a).inMicroseconds / Duration.microsecondsPerMinute)
            .ceil();
    final drive = minutes(start, gate), total = minutes(start, normal.door);
    int back(RailOption o) => minutes(o.door, o.exit) - journey.visit;
    final value = ParkingValue(
      parking: price,
      car: car,
      ticket: ticket,
      drive: drive,
      search: search,
      outbound: total - drive - search,
      back: back(normal),
      lateBack: back(later),
      fixedVisit: journey.visit,
      delay: minutes(start, later.door) - total,
      risk: risk,
      deadline: deadline,
      stay: stay,
    );
    return (value: value, normal: normal, delayed: later);
  }
}
