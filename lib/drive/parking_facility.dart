import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart' show LatLng;
import 'hamburg_wfs.dart';
import 'municipal_data.dart';
import 'parking_time.dart';
import 'route.dart';

class ParkFacility {
  ParkFacility(this.data, this.goal, {this.parkRide = false});
  final CityFeature data;
  final bool parkRide;
  final LatLng goal;
  LatLng get center => data.location!;
  String get name => data['name'].isNotEmpty ? data['name'] : data['adresse'];
  String get entrance => data['einfahrt'];
  String get price => parkRide
      ? (dayPrice == null
            ? 'Tagespreis prüfen'
            : 'Tageskarte ${(dayPrice! / 100).toStringAsFixed(2)} € · HVV-Fahrt erforderlich')
      : data['preise'];
  int? get dayPrice {
    final v = data.number('ticket_1_tag');
    return v != null && v >= 0 && v <= 100 ? (v * 100).round() : null;
  }

  String get hours => data[parkRide ? 'oeffnungszeiten' : 'oeffnungszeit'];
  double get distance => nearbyDistance(center, goal);
  double? get height {
    final h = data.number('einfahrtshoehe_in_meter');
    return h != null && h >= 1 && h <= 10 ? h : null;
  }

  bool tooHigh(double? carMeters) =>
      carMeters != null && height != null && carMeters > height!;
  int? get capacity =>
      data.count('stellplaetze_gesamt') ?? data.count('gesamt');
  DateTime? get observed {
    if (!parkRide) return garageTime(data['received']);
    final text = data['aktualitaet_belegungsdaten'].replaceAll(
      RegExp(r'\s+'),
      ' ',
    );
    if (!RegExp(r'^\d{4}-\d{2}-\d{2} \d\d:\d\d:\d\d$').hasMatch(text)) {
      return null;
    }
    final wall = DateTime.tryParse('${text}Z');
    if (wall == null ||
        wall.toIso8601String().substring(0, 19) !=
            text.replaceFirst(' ', 'T')) {
      return null;
    }
    return berlinInstant(wall);
  }

  bool get closed => RegExp(
    r'geschlossen|gesperrt',
    caseSensitive: false,
  ).hasMatch('${data['status']} ${data['situation']}');
  int? get reported {
    final total = capacity,
        n = data.count(parkRide ? 'stellplaetze_frei' : 'frei');
    if (n == null ||
        n < 0 ||
        total == null ||
        total <= 0 ||
        n > total ||
        closed) {
      return null;
    }
    if (!parkRide) {
      final label = '${data['status']} ${data['situation']}'.toLowerCase();
      if (label.contains('unbekannt') ||
          label.contains('keine') ||
          (n == 0 && label.contains('frei')) ||
          (n > 0 && RegExp('voll|besetzt').hasMatch(label))) {
        return null;
      }
    }
    return n;
  }

  int? free(DateTime at) => freshReport(observed, at, 15) ? reported : null;
  bool? open(DateTime when) => closed ? false : garageOpen(hours, when);
  int? priceFor(DateTime when, int minutes) => parkRide
      ? (minutes > 0 && minutes <= 1440 ? dayPrice : null)
      : garageCost(price, when, minutes);
}

Future<List<ParkFacility>> garages(
  LatLng goal, {
  required bool Function() current,
  bool parkRide = false,
  http.Client? client,
}) async {
  final features = await cityFeatures(
    parkRide ? CityLayer.parkRide : CityLayer.garages,
    current: current,
    client: client,
  );
  final result = [
    for (final f in features)
      if (f.location != null) ParkFacility(f, goal, parkRide: parkRide),
  ];
  if (!current()) throw const RouteException('Suche beendet.');
  result.removeWhere(
    (g) => g.name.isEmpty || g.distance > (parkRide ? 35000 : 4000),
  );
  result.sort((a, b) => a.distance.compareTo(b.distance));
  return result;
}
