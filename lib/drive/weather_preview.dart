import 'package:flutter/material.dart';

import 'drive.dart';
import 'dwd_weather.dart';
import 'map.dart' show meters;
import 'route.dart';
import 'route_check.dart';
import 'route_rain.dart';
import 'route_weather.dart';
import 'street_source.dart';

String weatherLabel(RouteWeather? field, DateTime now) {
  final kind = field?.precipitation, amount = field?.intensityMmPerHour;
  final cloud = field?.cloudFraction, wind = field?.windSpeedMps;
  final label = switch (kind?.at(now)) {
    Precipitation.dry => 'kein Niederschlag erkannt',
    Precipitation.rain => 'Regen oder Sprühregen',
    Precipitation.sleet => 'Schneeregen',
    Precipitation.snow => 'Schnee',
    Precipitation.graupel => 'Graupel',
    Precipitation.hail => 'Hagel',
    Precipitation.heavyHail => 'großer Hagel',
    null => 'Niederschlagsart unbekannt',
  };
  return [
    if (field == null)
      'Aktueller Standort fehlt.'
    else ...[
      'Am Standort · $label',
      if (kind?.at(now) != null)
        'HYMEC NG · ${hamburgTimeLabel(kind!.observedAt)} Uhr',
      if (amount?.at(now) case final v?)
        'RV · ${v.toStringAsFixed(1).replaceAll(".", ",")} mm/h · ${hamburgTimeLabel(amount!.observedAt)} Uhr'
      else
        'Intensität unbekannt.',
      if (cloud?.at(now) != null || wind?.at(now) != null)
        'Hamburg-Fuhlsbüttel · ${hamburgTimeLabel((cloud ?? wind)!.observedAt)} Uhr',
      if (cloud?.at(now) case final v?) 'Bewölkung ${(v * 100).round()} %',
      if (wind?.at(now) case final v?) 'Wind ${(v * 3.6).round()} km/h',
    ],
  ].join('\n');
}

class WeatherPreview extends StatefulWidget {
  const WeatherPreview(this.drive, this.route, {super.key});
  final Drive drive;
  final DriveRoute route;
  @override
  State<WeatherPreview> createState() => _WeatherPreviewState();
}

class _WeatherPreviewState extends State<WeatherPreview> {
  double threshold = .5;
  int epoch = 0;
  List<SamplePoint> path(DateTime at) {
    final routing = widget.drive.routing, route = widget.route;
    return rainPath(route, at, routing.info(route), routing.crossings(route));
  }

  @override
  Widget build(BuildContext context) {
    final drive = widget.drive, route = widget.route;
    return RouteCheck<WeatherBoard>(
      key: ValueKey(epoch),
      drive: drive,
      route: route,
      title: 'Wetter auf der Strecke',
      icon: Icons.cloud_outlined,
      disclosure:
          'Deutscher Wetterdienst · Radar Deutschland und Station Hamburg-Fuhlsbüttel. Ohne Standort oder Ziel, bis 19 MiB. Nach Abruf können die Daten bis zu 90 Minuten lokal für die Fahrt genutzt werden. Das Radar verfällt nach 15 Minuten.',
      controls: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButton<double>(
            value: threshold,
            isExpanded: true,
            items: [
              for (final v in [.1, .5, 2.0, 5.0])
                DropdownMenuItem(
                  value: v,
                  child: Text(
                    'Ab ${v.toStringAsFixed(1).replaceAll(".", ",")} mm/h',
                  ),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => threshold = v);
            },
          ),
          ListenableBuilder(
            listenable: drive,
            builder: (_, _) => drive.hasWeather
                ? TextButton(
                    onPressed: () {
                      drive.updateWeather(null);
                      setState(() => epoch++);
                    },
                    child: const Text('Wetterdaten löschen'),
                  )
                : const SizedBox.shrink(),
          ),
          SourceLink(
            drive,
            'Amtliche Warnungen separat prüfen',
            'https://www.dwd.de/DE/wetter/warnungen_gemeinden/warnWetter_node.html',
          ),
        ],
      ),
      query: (client) {
        final cells = path(
          drive.now,
        ).map((p) => p.cell).whereType<int>().toSet();
        return loadDwd(client, cells);
      },
      onReceived: (board) {
        drive.useWeather(
          board.field.at,
          board.field.received.add(const Duration(minutes: 90)),
        );
      },
      describe: (data, now) {
        final frames = data.grids;
        final pathNow = path(now);
        final any =
            pathNow.isNotEmpty &&
            frames.isNotEmpty &&
            now.difference(frames.first.run) < const Duration(minutes: 15);
        final forecast = any
            ? rainExposure(pathNow, frames, now, threshold: threshold)
            : null;
        final complete =
            forecast != null &&
            forecast.complete == 3 &&
            forecast.knownMeters >= route.totalMeters - .1;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(weatherLabel(drive.weather, now)),
            const Divider(),
            if (!any || forecast == null || forecast.knownMeters < 1)
              const Text('Keine aktuelle Radarprognose für die Strecke.')
            else ...[
              Text(
                'DWD RV · Lauf ${hamburgTimeLabel(frames.first.run)} Uhr · bis ${hamburgTimeLabel(frames.last.end)} Uhr',
              ),
              Text(
                'Im Mittel ${meters(forecast.knownMeters)} von ${meters(route.totalMeters)} auswertbar.',
              ),
              Text(
                'Über der Schwelle im bekannten Teil etwa ${meters(forecast.wetMeters)} · ${(forecast.wetSeconds / 60).round()} Min.',
              ),
              if (forecast.first case final s?)
                Text(
                  'Bei planmäßiger Fahrt zuerst nach ${meters(s)} · ${hamburgTimeLabel(forecast.firstAt!)} Uhr',
                ),
              if (complete)
                Text('Treffer in ${forecast.possible} von 3 Fahrtvarianten.')
              else
                const Text(
                  'Datenlücken oder Prognoseende. Keine Aussage über die gesamte Fahrt.',
                ),
              const Text(
                'Drei Zeitverläufe mit bis zu 10 % Abweichung. Keine statistische Regenwahrscheinlichkeit. Ohne zusätzliche Pausen.',
              ),
            ],
          ],
        );
      },
    );
  }
}
