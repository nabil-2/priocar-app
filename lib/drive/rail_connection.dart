import 'parking_time.dart';

/// Converts a service day and a GTFS clock into an instant, including trips
/// past midnight. Ambiguous civil times need an explicit instant from feed.
DateTime? serviceTime(DateTime day, String input) {
  final match = RegExp(
    r'^(\d{1,2}):([0-5]\d)(?::([0-5]\d))?$',
  ).firstMatch(input.trim());
  if (match == null) return null;
  final h = int.parse(match[1]!);
  if (h >= 48) return null;
  return berlinInstant(
    DateTime.utc(
      day.year,
      day.month,
      day.day,
      h,
      int.parse(match[2]!),
      int.parse(match[3] ?? '0'),
    ),
  );
}

/// Whole, provider-validated connection. IDs across service days must
/// not be inferred from display labels, especially for cancellations.
class RailConnection {
  const RailConnection({
    required this.label,
    required this.depart,
    required this.arrive,
    required this.changes,
    this.cancelled = false,
    this.skipped = false,
    this.accessible = true,
    this.transfersValid = true,
    this.replacement = false,
  });
  final String label;
  final DateTime depart, arrive;
  final int changes;
  final bool cancelled, skipped, accessible, transfersValid, replacement;
  bool qualifies(bool stepFree) =>
      !cancelled &&
      !skipped &&
      (!stepFree || accessible) &&
      transfersValid &&
      changes >= 0 &&
      arrive.isAfter(depart);
}

typedef RailRequest = ({
  DateTime start,
  DateTime until,
  String station,
  String destination,
  bool stepFree,
});
typedef RailResponse = ({
  List<RailConnection> outbound,
  List<RailConnection> inbound,
  DateTime? reported,
  String source,
});
typedef RailSchedule =
    Future<RailResponse> Function(RailRequest request, bool Function() current);

class RailOption {
  const RailOption(
    this.out,
    this.back,
    this.door,
    this.exit,
    this.price,
    this.walk,
  );
  final RailConnection out, back;
  final DateTime door, exit;
  final int price, walk;
  int get changes => out.changes + back.changes;
  bool dominates(RailOption b) =>
      !door.isAfter(b.door) &&
      price <= b.price &&
      walk <= b.walk &&
      changes <= b.changes &&
      (door.isBefore(b.door) ||
          price < b.price ||
          walk < b.walk ||
          changes < b.changes);
}

List<RailOption> frontier(Iterable<RailOption> all) {
  final best = <RailOption>[];
  for (final o in all) {
    if (best.any(
      (p) =>
          p.dominates(o) ||
          p.door == o.door &&
              p.price == o.price &&
              p.walk == o.walk &&
              p.changes == o.changes,
    )) {
      continue;
    }
    best.removeWhere(o.dominates);
    best.add(o);
  }
  return best;
}

class RailJourney {
  const RailJourney({
    required this.gate,
    required this.until,
    required this.access,
    required this.finish,
    required this.returnWalk,
    required this.exitWalk,
    required this.visit,
    required this.price,
    required this.stepFree,
    required this.closure,
    required this.outbound,
    required this.inbound,
  });
  final DateTime gate, until;
  final int access, finish, returnWalk, exitWalk, visit, price;
  final bool stepFree, closure;
  final List<RailConnection> outbound, inbound;
  List<RailOption> options(int delay, {DateTime? arrival}) {
    if (closure ||
        delay < 0 ||
        access < 0 ||
        finish < 0 ||
        returnWalk < 0 ||
        exitWalk < 0 ||
        visit < 0 ||
        price < 0) {
      return [];
    }
    final ready = (arrival ?? gate).add(Duration(minutes: access + delay));
    final candidates = <RailOption>[];
    final valid = inbound.where((r) => r.qualifies(stepFree)).toList()
      ..sort((a, b) {
        final time = a.arrive.compareTo(b.arrive);
        if (time != 0) return time;
        final changes = a.changes.compareTo(b.changes);
        return changes == 0 ? a.depart.compareTo(b.depart) : changes;
      });
    for (final train in outbound) {
      if (!train.qualifies(stepFree) || train.depart.isBefore(ready)) {
        continue;
      }
      final door = train.arrive.add(Duration(minutes: finish));
      final returnAt = door.add(Duration(minutes: visit + returnWalk));
      // A later train can overtake a local service. Consider the earliest
      // feasible exit first, then retain alternatives with fewer changes.
      var fewest = 1 << 20;
      for (final back in valid) {
        if (back.depart.isBefore(returnAt)) continue;
        final exit = back.arrive.add(Duration(minutes: exitWalk));
        if (exit.isAfter(until) || back.changes >= fewest) continue;
        fewest = back.changes;
        candidates.add(
          RailOption(
            train,
            back,
            door,
            exit,
            price,
            access + finish + returnWalk + exitWalk,
          ),
        );
      }
    }
    candidates.sort((a, b) {
      final cmp = a.out.depart.compareTo(b.out.depart);
      return cmp == 0 ? a.back.depart.compareTo(b.back.depart) : cmp;
    });
    return candidates;
  }

  double catchChance(RailConnection trip, int delay, double risk) {
    final ready = gate.add(Duration(minutes: access));
    if (!trip.qualifies(stepFree) || closure || ready.isAfter(trip.depart)) {
      return 0;
    }
    return ready.add(Duration(minutes: delay)).isAfter(trip.depart)
        ? 1 - risk
        : 1;
  }
}

List<RailConnection> enteredTrains(String text, DateTime day) {
  final result = <RailConnection>[];
  for (final line in text.trim().split('\n')) {
    if (line.trim().isEmpty) continue;
    final parts = line.trim().split(RegExp(r'\s+'));
    if (parts.length < 4 || result.length >= 20) {
      throw const FormatException(
        'Bis 20 Zeilen mit Abfahrt, Ankunft, Wechseln und Linie eingeben.',
      );
    }
    final a = serviceTime(day, parts[0]),
        b = serviceTime(day, parts[1]),
        changes = int.tryParse(parts[2]);
    if (a == null ||
        b == null ||
        !b.isAfter(a) ||
        changes == null ||
        changes < 0 ||
        changes > 10) {
      throw const FormatException(
        'Uhrzeiten, Tageswechsel und Umstiege prüfen.',
      );
    }
    final lineName = parts.skip(3).join(' ');
    if (lineName.length > 80) {
      throw const FormatException('Linienname kürzen.');
    }
    result.add(
      RailConnection(label: lineName, depart: a, arrive: b, changes: changes),
    );
  }
  if (result.isEmpty) {
    throw const FormatException('Hin- und Rückfahrt eintragen.');
  }
  return result;
}
