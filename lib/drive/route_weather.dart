import "package:latlong2/latlong.dart" show LatLng;
import "solar_position.dart";

/// Shared interface for lib/drive/route_weather.dart. All instants are UTC.
enum Precipitation { dry, rain, sleet, snow, graupel, hail, heavyHail }

enum WeatherStatus { reported, estimated, historical, unknown }

class WeatherValue<T> {
  const WeatherValue({
    required this.value,
    required this.status,
    required this.source,
    required this.observedAt,
    required this.receivedAt,
    required this.validUntil,
  });

  final T? value;
  final WeatherStatus status;
  final String source;
  final DateTime observedAt, receivedAt, validUntil;

  T? at(DateTime instant) =>
      (status == WeatherStatus.reported || status == WeatherStatus.estimated) &&
          !instant.isBefore(observedAt) &&
          !instant.isBefore(receivedAt) &&
          instant.isBefore(validUntil)
      ? value
      : null;
}

class RouteWeather {
  const RouteWeather({
    required this.validAt,
    required this.latitude,
    required this.longitude,
    required this.sunAzimuthDeg,
    required this.sunElevationDeg,
    this.precipitation,
    this.intensityMmPerHour,
    this.cloudFraction,
    this.windSpeedMps,
    this.windFromDeg,
    this.visibilityKm,
  });

  final DateTime validAt;
  final double latitude, longitude;
  final double sunAzimuthDeg,
      sunElevationDeg; // clockwise from north, above horizon
  final WeatherValue<Precipitation>? precipitation; // null means unknown
  final WeatherValue<double>? intensityMmPerHour;
  final WeatherValue<double>? cloudFraction; // 0..1
  final WeatherValue<double>? windSpeedMps; // null means unknown, never calm
  final WeatherValue<double>?
  windFromDeg; // from true north, clockwise [0, 360)
  final WeatherValue<double>? visibilityKm;
}

/// class Drive extends ChangeNotifier with DriveWeather
/// Read drive.weather, update/clear with drive.updateWeather(snapshotOrNull).
typedef WeatherLookup = RouteWeather Function(LatLng, DateTime);
mixin DriveWeather {
  DateTime get now;
  LatLng? get here;
  bool get located;
  bool get demo;
  bool get offlineMode;
  void notifyListeners();

  RouteWeather? _override;
  WeatherLookup? _lookup;
  DateTime? _expires;
  bool get hasWeather => _lookup != null && now.isBefore(_expires!);
  RouteWeather? get weather {
    final manual = _override;
    if (manual != null) return manual;
    final point = here;
    if (!located || point == null) return null;
    final at = now;
    if (!demo && !offlineMode && hasWeather) return _lookup!(point, at);
    final sun = solarPosition(point, at);
    return RouteWeather(
      validAt: at,
      latitude: point.latitude,
      longitude: point.longitude,
      sunAzimuthDeg: sun.azimuth,
      sunElevationDeg: sun.elevation,
    );
  }

  void useWeather(WeatherLookup lookup, DateTime expires) {
    _override = null;
    _lookup = lookup;
    _expires = expires;
    notifyListeners();
  }

  void clearWeather() {
    _override = null;
    _lookup = null;
    _expires = null;
  }

  void updateWeather(RouteWeather? next) {
    if (identical(_override, next) && _lookup == null) return;
    clearWeather();
    _override = next;
    notifyListeners();
  }
}
