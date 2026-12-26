import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import "harbour_zone.dart";
import "street_source.dart";

import 'drive.dart';
import 'route.dart';
import 'route_check.dart';
import 'route_passage.dart';

const waterUrl =
    'https://www.pegelonline.wsv.de/webservices/rest-api/v2/stations/d488c5cc-4de9-4631-8ce1-0db0e700b546/W/measurements.json?start=PT2H';
typedef WaterPoint = ({DateTime instant, double cm});

class HarbourWater {
  const HarbourWater(this.level, this.trend);
  final WaterPoint level;
  final double? trend;

  /// Use all spaced pairs in the recent window. A single spike cannot
  /// determine the trend. Gaps do not imply a constant level.
  static HarbourWater parse(String json, DateTime now) {
    final raw = jsonDecode(json);
    if (raw is! List || raw.length > 500) {
      throw const FormatException('Gauge format');
    }
    final byTime = <DateTime, double>{};
    for (final item in raw) {
      if (item case {'timestamp': String time, 'value': num value}) {
        final at = DateTime.tryParse(time);
        if (at == null ||
            !at.isUtc ||
            !value.isFinite ||
            value.abs() > 3000 ||
            at.isAfter(now) ||
            now.difference(at) > const Duration(hours: 2)) {
          continue;
        }
        if (byTime[at] != null && byTime[at] != value) {
          throw const FormatException('Gauge conflict');
        }
        byTime[at] = value.toDouble();
      }
    }
    final times = byTime.keys.toList()..sort();
    if (times.isEmpty) throw const FormatException('Gauge missing');
    final last = times.last;
    times.removeWhere((t) => last.difference(t) > const Duration(minutes: 45));
    final slopes = <double>[];
    if (times.length >= 4 &&
        last.difference(times.first) >= const Duration(minutes: 20)) {
      for (final a in times) {
        for (final b in times) {
          final dt = b.difference(a).inSeconds;
          if (dt >= 600) slopes.add((byTime[b]! - byTime[a]!) * 3600 / dt);
        }
      }
    }
    slopes.sort();
    final count = slopes.length;
    return HarbourWater((
      instant: last,
      cm: byTime[last]!,
    ), count < 3 ? null : (slopes[count ~/ 2] + slopes[(count - 1) ~/ 2]) / 2);
  }

  String summary(DateTime now) {
    final age = now.difference(level.instant);
    final slope = trend;
    final value =
        'St. Pauli · ${level.cm.round()} cm über Pegelnull · ${hamburgTimeLabel(level.instant)} Uhr';
    if (age.isNegative || age > const Duration(minutes: 20)) {
      return '$value · veraltet, aktuelle Lage unbekannt.';
    }
    final label = slope == null
        ? 'Trend unbekannt.'
        : slope.abs() < 3
        ? 'Zuletzt kaum verändert.'
        : 'Zuletzt ${slope > 0 ? "steigend" : "fallend"} · rund ${slope.abs().round()} cm/h.';
    return '$value\n$label';
  }
}

Future<HarbourWater> loadWater(http.Client client) async {
  final raw = await publicBytes(client, Uri.parse(waterUrl), limit: 128 * 1024);
  return HarbourWater.parse(utf8.decode(raw), DateTime.now().toUtc());
}

typedef HarbourData = ({
  HarbourWater? water,
  List<String>? zones,
  List<FloodAlert>? alerts,
});
Future<T?> _optional<T>(Future<T> load) async {
  try {
    return await load.timeout(const Duration(seconds: 24));
  } catch (_) {
    return null;
  }
}

Future<HarbourData> _load(http.Client client, DriveRoute route) async {
  final water = _optional(loadWater(client));
  final zones = _optional(loadZones(client, route.points.last));
  final alerts = _optional(loadAlerts(client));
  return (water: await water, zones: await zones, alerts: await alerts);
}

class HarbourPreview extends StatefulWidget {
  const HarbourPreview(this.drive, this.route, {super.key});
  final Drive drive;
  final DriveRoute route;
  @override
  State<HarbourPreview> createState() => _HarbourState();
}

class _HarbourState extends State<HarbourPreview> {
  int hours = 0;
  @override
  Widget build(BuildContext context) {
    final drive = widget.drive, route = widget.route;
    return RouteCheck<HarbourData>(
      drive: drive,
      route: route,
      title: 'Wasserstand im Hamburger Hafen',
      icon: Icons.waves,
      disclosure:
          'PEGELONLINE · WSV · ungeprüfte Messwerte. Dazu Evakuierungsgebiete und Bundeswarnungen für Hamburg ohne Standortabfrage. Keine Vorhersage. Pegelhöhe und Trend sagen nichts über die Befahrbarkeit einzelner Straßen aus.',
      controls: DropdownButton<int>(
        value: hours,
        isExpanded: true,
        items: [
          for (final h in [0, 1, 2, 3, 4, 6, 8, 12, 24, 48])
            DropdownMenuItem(
              value: h,
              child: Text(h == 0 ? 'Parkdauer unbekannt' : 'Parkdauer · $h h'),
            ),
        ],
        onChanged: (v) {
          if (v != null) setState(() => hours = v);
        },
      ),
      query: (client) => _load(client, route),
      describe: (data, now) {
        final at = routeArrival(
          route,
          route.totalMeters,
          now,
          drive.routing.info(route),
        );
        final alerts =
            data.alerts?.where((a) => now.isBefore(a.expires)) ??
            const <FloodAlert>[];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(data.water?.summary(now) ?? 'Pegel nicht verfügbar.'),
            if (at != null)
              Text('Zielankunft ohne Pausen etwa ${hamburgTimeLabel(at)} Uhr.'),
            if (at != null && hours > 0)
              Text(
                'Rückkehr etwa ${hamburgTimeLabel(at.add(Duration(hours: hours)))} Uhr.',
              ),
            Text(
              data.zones == null
                  ? 'Gebiete nicht verfügbar.'
                  : data.zones!.isEmpty
                  ? 'Kein Evakuierungsgebiet am Routenziel zugeordnet. Schutzlage unklar.'
                  : 'Routenziel im Evakuierungsgebiet · ${data.zones!.join(", ")}. Das ist keine Evakuierungsanordnung.',
            ),
            if (alerts.isEmpty)
              const Text(
                'Keine bestätigte aktuelle Zuordnung. Warnlage offen.',
              ),
            for (final alert in alerts)
              Text(
                'Bundeswarnportal · Hamburg · ${alert.headline}\nMeldung vom ${hamburgTimeLabel(alert.issued)} Uhr bis ${hamburgTimeLabel(alert.expires)} Uhr. Geltungsbereich prüfen.',
              ),
            if (alerts.isNotEmpty || (data.zones?.isNotEmpty ?? false))
              const Text(
                'Bei betroffener Lage ein anderes Parkziel außerhalb des Warngebiets wählen.',
              ),
            const Text(
              'Bitte die Vorhersage und amtliche Meldungen für den gesamten Aufenthalt bis zur Rückkehr prüfen.',
            ),
            for (final (label, url) in const [
              (
                'BSH · Vorhersage St. Pauli',
                'https://wasserstand.bsh.de/hamburg_st-pauli',
              ),
              (
                'Hamburg · Hochwasservorhersage',
                'https://www.hamburg.de/service/info/11267268/',
              ),
              ('Aktuelle Warnungen', 'https://warnung.bund.de/'),
            ])
              SourceLink(drive, label, url),
            const Text(
              'Gebiete · Freie und Hansestadt Hamburg, Behörde für Inneres und Sport · DL-DE BY 2.0',
            ),
          ],
        );
      },
    );
  }
}
