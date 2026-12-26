import 'dart:math' as math;

/// Two complete outcomes. Delays affect the appointment and return budget
/// together. All prices are cents, all durations in minutes.
class ParkingValue {
  const ParkingValue({
    required this.parking,
    required this.car,
    required this.ticket,
    required this.drive,
    required this.search,
    required this.outbound,
    required this.back,
    required this.delay,
    required this.risk,
    required this.deadline,
    required this.stay,
    this.lateBack,
    this.fixedVisit,
  });
  final int? parking;
  final int car, ticket, drive, search, outbound, back, delay, deadline, stay;
  final double risk;
  final int? lateBack, fixedVisit;
  double get expectedBack => back + risk * ((lateBack ?? back) - back);
  int? get money => parking == null ? null : parking! + car + ticket;
  int get normal => drive + search + outbound;
  int get late => normal + delay;
  int get spare => fixedVisit ?? (stay - search - outbound - back);
  bool get possible => spare >= 0;
  double get expected => normal + risk * delay;
  double get onTime =>
      (normal <= deadline ? 1 - risk : 0.0) + (late <= deadline ? risk : 0.0);
  double get overdue =>
      (1 - risk) * math.max(0, normal - deadline) +
      risk * math.max(0, late - deadline);
  int? weighted(double time, double penalty) => money == null
      ? null
      : (money! +
                100 *
                    (time * (expected + expectedBack) + penalty * overdue) /
                    60)
            .round();
}

double? switchValue(ParkingValue a, ParkingValue b) {
  if (a.money == null || b.money == null) return null;
  final minutes = (a.expected + a.expectedBack) - (b.expected + b.expectedBack);
  if (minutes.abs() < .001) return null;
  final value = (b.money! - a.money!) * .6 / minutes;
  return value > 0 ? value : null;
}

List<String> comparisonBadges(
  ParkingValue v,
  List<ParkingValue> all, {
  double? time,
  double? penalty,
}) {
  if (!v.possible) return [];
  final others = all.where((x) => x.possible);
  final cost = v.weighted(time ?? 0, penalty ?? 0);
  final known = others.every((x) => x.money != null);
  return [
    if (v.money != null &&
        others.every((x) => x.money == null || v.money! <= x.money!))
      known ? 'Günstigste Wahl' : 'Günstigster bekannter Preis',
    if (others.every((x) => v.expected <= x.expected)) 'Schnellste Ankunft',
    if (others.every((x) => v.onTime >= x.onTime)) 'Höchste Terminchance',
    if (known &&
        cost != null &&
        (time != null || penalty != null) &&
        others.every((x) => cost <= x.weighted(time ?? 0, penalty ?? 0)!))
      'Niedrigste gewichtete Kosten',
  ];
}
