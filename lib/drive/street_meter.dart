import 'dart:math' as math;
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart' show LatLng;
import 'hamburg_wfs.dart';
import 'municipal_data.dart';
import 'parking_facility.dart';
import 'parking_time.dart';

const _days = ['mo', 'di', 'mi', 'do', 'fr', 'sa', 'so'];
typedef MeterFee = ({int? paid, int? cents, bool exceeds, bool holiday});

class StreetMeter extends ParkFacility {
  StreetMeter(super.data, super.goal);
  @override
  String get name =>
      '${data['strasse']} · ${data['ort']} · Nr. ${data['standort_nummer']}';
  String get zone => data['tarifzone'];
  double? get maximum => data.number('hoechstparkdauer_std');
  @override
  String get price =>
      'Zone $zone · ${data['gebuehr_eur_std']} €/Std. · mind. ${data['minimalgebuehr_eur']} € · höchstens ${maximum ?? 'unbekannt'} Std.';
  @override
  String get hours => _days
      .map((d) {
        final a = data['${d}von'], b = data['${d}bis'];
        return '${d[0].toUpperCase()}${d[1]} ${a.isEmpty || b.isEmpty ? 'ungeklärt' : '$a–$b'}';
      })
      .join(' · ');
  String get flags =>
      'Bewohnerzone ${data['bewohnerparkzone'].isEmpty ? 'prüfen' : data['bewohnerparkzone']} · Handyparkzone ${data['handyparkzone']} · ${data['zahlungsart']}';
  bool differs(StreetMeter m) =>
      data['strasse'] == m.data['strasse'] &&
      (price != m.price || hours != m.hours || flags != m.flags) &&
      nearbyDistance(center, m.center) < 250;
  @override
  bool? open(DateTime when) => null;
  @override
  int? priceFor(DateTime when, int minutes) => fee(when, minutes).cents;
  MeterFee fee(
    DateTime from,
    int minutes, {
    bool missingFree = false,
    bool holidayNormal = false,
  }) {
    final a = from.toUtc(), b = a.add(Duration(minutes: minutes));
    final exceeds = maximum != null && maximum! > 0 && minutes > maximum! * 60;
    MeterFee unknown(bool h) =>
        (paid: null, cents: null, exceeds: exceeds, holiday: h);
    if (minutes <= 0 || minutes > 4320) {
      return unknown(false);
    }
    final local = berlinWall(a);
    final last = berlinWall(b.subtract(const Duration(microseconds: 1)));
    final end = DateTime.utc(last.year, last.month, last.day);
    var holiday = false;
    final spans = <(DateTime, DateTime)>[];
    for (
      var d = DateTime.utc(
        local.year,
        local.month,
        local.day,
      ).subtract(const Duration(days: 1));
      !d.isAfter(end);
      d = d.add(const Duration(days: 1))
    ) {
      final key = _days[d.weekday - 1];
      final previous = d.isBefore(
        DateTime.utc(local.year, local.month, local.day),
      );
      if (!previous && hamburgHoliday(d)) {
        holiday = true;
      }
      final start = data['${key}von'], stop = data['${key}bis'];
      if (start.isEmpty && stop.isEmpty && (previous || missingFree)) {
        continue;
      }
      final i = minuteClock(start), j = minuteClock(stop);
      if (i == null || j == null || i >= 1440 || j == i) {
        if (previous) {
          continue;
        }
        return unknown(holiday);
      }
      if (previous && j > i) {
        continue;
      }
      final left = berlinInstant(d.add(Duration(minutes: i)));
      final right = berlinInstant(
        d.add(Duration(minutes: j < i ? 1440 + j : j)),
      );
      if (left == null || right == null) {
        return unknown(holiday);
      }
      if (right.isAfter(a) && left.isBefore(b)) {
        spans.add((left.isBefore(a) ? a : left, right.isAfter(b) ? b : right));
      }
    }
    if (holiday && !holidayNormal) {
      return unknown(true);
    }
    var cursor = a, paid = 0;
    for (final span in spans) {
      final begin = span.$1.isAfter(cursor) ? span.$1 : cursor;
      if (span.$2.isAfter(begin)) {
        paid += span.$2.difference(begin).inMicroseconds;
        cursor = span.$2;
      }
    }
    final duration = (paid / Duration.microsecondsPerMinute).ceil();
    final rate = data.number('gebuehr_eur_std'),
        min = data.number('minimalgebuehr_eur');
    final valid =
        rate != null &&
        rate > 0 &&
        rate <= 100 &&
        min != null &&
        min >= 0 &&
        min <= 100;
    final price = exceeds
        ? null
        : duration == 0
        ? 0
        : valid
        ? math.max(
            (min * 100).round(),
            ((rate * 100).round() * duration / 60).ceil(),
          )
        : null;
    return (paid: duration, cents: price, exceeds: exceeds, holiday: holiday);
  }
}

Future<List<StreetMeter>> streetMeters(
  LatLng point, {
  required bool Function() current,
  http.Client? client,
}) async {
  final rows = await cityFeatures(
    CityLayer.meters,
    current: current,
    near: point,
    client: client,
  );
  final result = [
    for (final f in rows)
      if (f.location != null &&
          f['status'].toLowerCase() == 'aktiv' &&
          f['strasse'].isNotEmpty &&
          nearbyDistance(point, f.location!) <= 750)
        StreetMeter(f, point),
  ];
  result.sort((a, b) => a.distance.compareTo(b.distance));
  return result;
}

int? timerSeconds(DateTime end, DateTime now, int walk, int buffer) {
  if (buffer < 0 || walk < 0) {
    return null;
  }
  final seconds = end.difference(now).inSeconds - 60 * (walk + buffer);
  return seconds > 0 && seconds <= 86400 ? seconds : null;
}
