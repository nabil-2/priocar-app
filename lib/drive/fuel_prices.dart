import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart' show LatLng, DistanceHaversine;

import 'route.dart';

const fuelProvider = 'https://creativecommons.tankerkoenig.de/';
const fuelLicence = 'https://creativecommons.org/licenses/by/4.0/deed.de';

enum FuelGrade {
  e5('E5'),
  e10('E10'),
  diesel('Diesel');

  const FuelGrade(this.label);
  final String label;
}

class FuelStation {
  const FuelStation(this.place, {this.open, this.prices = const {}});
  final Place place;
  final bool? open;
  final Map<FuelGrade, double> prices;

  String label(FuelGrade grade) =>
      prices[grade]?.toStringAsFixed(3).replaceFirst('.', ',') ?? '–';
}

/// list.php supplies no measurement timestamp. Keep the receipt and search
/// centre together, including after a pan. Never infer road distance from dist.
class FuelResults {
  FuelResults(this.stations, this.center, {this.received, this.radius});

  final List<FuelStation> stations;
  final LatLng center;
  // Only for Tankerkönig. Photon's POIs may come from the place cache.
  final DateTime? received;
  final double? radius;

  static const lifetime = Duration(minutes: 5);
  final _elapsed = Stopwatch()..start();
  bool _expired = false;
  void expire() {
    if (received != null) _expired = true;
  }

  bool stale(DateTime now) {
    final at = received;
    if (at == null) return false;
    final age = now.difference(at);
    if (age.isNegative || age >= lifetime || _elapsed.elapsed >= lifetime) {
      expire();
    }
    return _expired;
  }

  double distance(FuelStation station) =>
      const DistanceHaversine(roundResult: false)(center, station.place.point);

  factory FuelResults.decode(
    String body,
    LatLng center,
    double radius,
    DateTime received,
  ) {
    final json = jsonDecode(body);
    if (json is! Map ||
        json['ok'] != true ||
        json['status'] != 'ok' ||
        json['data'] != 'MTS-K' ||
        json.containsKey('demo') ||
        json['stations'] is! List) {
      throw const FormatException();
    }

    String text(Object? part) => part is String && part.length <= 180
        ? part.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ').trim()
        : '';
    final stations = <FuelStation>[];
    for (final row in json['stations'] as List) {
      if (row is! Map) continue;
      final lat = row['lat'], lng = row['lng'];
      if (lat is! num ||
          lng is! num ||
          !(lat.abs() <= 90 && lng.abs() <= 180)) {
        continue;
      }
      final point = LatLng(lat.toDouble(), lng.toDouble());
      final name = text(row['name']), brand = text(row['brand']);
      final zip = row['postCode'];
      final street = "${text(row['street'])} ${text(row['houseNumber'])}"
          .trim();
      final title = name.isNotEmpty ? name : brand;
      final hasStreet =
          street.isNotEmpty &&
          title.toLowerCase().endsWith(street.toLowerCase());
      final address = [
        if (name.isNotEmpty)
          name
        else if (brand.isNotEmpty)
          brand
        else
          'Tankstelle',
        if (!hasStreet) street,
        [
          if (zip is int && zip > 0 && zip <= 99999)
            zip.toString().padLeft(5, '0')
          else if (zip is String && RegExp(r'^\d{5}$').hasMatch(zip))
            zip,
          text(row['place']),
        ].join(' ').trim(),
      ].where((part) => part.isNotEmpty).join(', ');
      final open = row['isOpen'];
      final prices = <FuelGrade, double>{};
      for (final grade in FuelGrade.values) {
        final price = row[grade.name];
        if (price is num && price.isFinite && price >= .001 && price < 100) {
          prices[grade] = price.toDouble();
        }
      }
      stations.add(
        FuelStation(
          Place(address, point),
          open: open is bool ? open : null,
          prices: Map.unmodifiable(prices),
        ),
      );
    }
    if (stations.isEmpty && (json['stations'] as List).isNotEmpty) {
      throw const FormatException();
    }
    return FuelResults(
      List.unmodifiable(stations),
      center,
      radius: radius,
      received: received,
    );
  }
}

/// The only outward value containing a credential is a write to the native
/// keystore bridge. Do not surface platform exception strings or request URLs.
class FuelPrices {
  static const _channel = MethodChannel('priocar/fuel_prices');

  static Future<bool> status() => _key('status');
  static Future<bool> save(String value) => _key('save', value);
  static Future<bool> clear() => _key('clear');

  static Future<bool> _key(String method, [String? value]) async {
    try {
      final saved = await _channel.invokeMethod<bool>(method, value);
      if (saved != null &&
          (method == 'status' || saved == (method == 'save'))) {
        return saved;
      }
    } on PlatformException catch (error) {
      if (error.code == 'invalid') {
        throw const RouteException(
          'Bitte den persönlichen Tankerkönig-Schlüssel eingeben. Demo-Zugänge liefern erfundene Preise.',
        );
      }
    } on MissingPluginException {
      // Photon remains available even without a key store.
    }
    throw const RouteException('Schlüsselspeicher nicht verfügbar.');
  }

  static Future<FuelResults> list(
    LatLng center,
    double radius,
    DateTime Function() now,
  ) async {
    if (!(radius > 0 &&
        radius <= 25 &&
        center.latitude.abs() <= 90 &&
        center.longitude.abs() <= 180)) {
      throw const RouteException('Ungültiger Suchbereich.');
    }
    try {
      final sent = now();
      final body = await _channel.invokeMethod<String>('list', {
        'lat': center.latitude,
        'lng': center.longitude,
        'rad': radius,
      });
      final received = now();
      final delay = received.difference(sent);
      // The native timeout is 12 s. A reply still waiting on the UI thread
      // after a long pause must not acquire a fresh timestamp on resume.
      if (delay.isNegative || delay > const Duration(seconds: 30)) {
        throw const RouteException(
          'Preisantwort veraltet. Bitte erneut suchen.',
        );
      }
      if (body != null) {
        return FuelResults.decode(body, center, radius, received);
      }
    } on RouteException {
      rethrow;
    } on PlatformException catch (error) {
      final wait = error.details;
      throw RouteException(switch (error.code) {
        'invalid' =>
          'Tankerkönig hat den Schlüssel abgelehnt. Zugang prüfen oder den Anbieter kontaktieren.',
        'storage' => 'Schlüsselspeicher nicht verfügbar.',
        'limit' =>
          wait is int && wait > 0
              ? 'Nächste Preisabfrage in $wait s möglich.'
              : 'Abfragelimit erreicht. Bitte später erneut versuchen.',
        'offline' => 'Tankerkönig ist nicht erreichbar.',
        _ => 'Preise derzeit nicht verfügbar.',
      });
    } on Exception {
      // Never forward parsing errors with a fragment of the response.
    }
    throw const RouteException('Keine gültige Preisantwort von Tankerkönig.');
  }
}

/// An explicit estimate, using the driver's own price for the fuel used
/// during the detour. A missing duration cannot be valued at zero by default.
class FuelBudget {
  const FuelBudget({
    required this.litres,
    required this.consumption,
    required this.replacement,
    required this.hourly,
  });

  final double litres, consumption, replacement, hourly;

  double? cost(double? price, double extraMeters, double? extraSeconds) {
    if (price == null ||
        price <= 0 ||
        !price.isFinite ||
        !extraMeters.isFinite ||
        extraMeters < 0 ||
        hourly > 0 && extraSeconds == null) {
      return null;
    }
    return litres * price +
        consumption * extraMeters / 100000 * replacement +
        hourly * (extraSeconds ?? 0) / 3600;
  }
}
