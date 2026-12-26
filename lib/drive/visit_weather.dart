/// Adapter for an optional observation already fetched with permission.
/// An outdoor thermometer cannot establish battery temperature.
class VisitWeather {
  const VisitWeather({
    required this.observed,
    required this.allowed,
    this.windSpeedMps,
    this.windFromDeg,
    this.airC,
  });
  final DateTime observed;
  final bool Function() allowed;
  final double? windSpeedMps, windFromDeg, airC;
  bool usable(DateTime now) =>
      allowed() &&
      !observed.isAfter(now) &&
      now.difference(observed) <= const Duration(minutes: 15);
  bool get paired =>
      windSpeedMps != null &&
      windFromDeg != null &&
      windSpeedMps! >= 0 &&
      windSpeedMps! <= 60 &&
      windFromDeg! >= 0 &&
      windFromDeg! <= 360;
  double? ambient(DateTime now) =>
      usable(now) && airC != null && airC! >= -70 && airC! <= 60 ? airC : null;
}
