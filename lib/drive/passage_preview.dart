import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:url_launcher/url_launcher.dart';

import 'drive.dart';
import 'map.dart' show meters;
import 'passage_delay.dart';
import 'regional_trains.dart';
import 'route.dart';
import 'route_check.dart';
import 'route_passage.dart';

typedef _Site = ({String name, double along, bool rail});

/// Derived centre points and road axes, © OpenStreetMap contributors,
/// ODbL 1.0, 2026-12-26. Node 291642464 shared by ways 124076576/26014594.
/// Road bridges 129273999, 217798034, 23495356. No rail bridge inference.
final _sites = Expando<List<_Site>>();
List<_Site> _match(DriveRoute route) {
  if (!route.points.any(
    (p) =>
        p.latitude >= 53.4 &&
        p.latitude < 53.8 &&
        p.longitude > 9.6 &&
        p.longitude < 10.1,
  )) {
    return const [];
  }
  final result = <_Site>[];
  for (final (name, point, street, axis, rail) in const [
    (
      'Bahnübergang Koppeldamm',
      LatLng(53.705117, 9.705615),
      'Koppeldamm',
      23.0,
      true,
    ),
    ('Kattwykbrücke', LatLng(53.49433, 9.95174), 'Kattwykdamm', 65.0, false),
    ('Retheklappbrücke', LatLng(53.50408, 9.96625), 'Rethedamm', 169.0, false),
    (
      'Reiherstiegklappbrücke',
      LatLng(53.51239, 9.97129),
      'Neuhöfer Straße',
      107.0,
      false,
    ),
  ]) {
    final along = siteAlong(route, point, street, axis);
    if (along != null) result.add((name: name, along: along, rail: rail));
  }
  return result..sort((a, b) => a.along.compareTo(b.along));
}

typedef RailBoard = ({
  List<RegionalTrain> trains,
  TrainRealtime? realtime,
  DateTime received,
});
Future<List<RegionalTrain>> _decode(Uint8List bytes, DateTime at) =>
    Isolate.run(() => RegionalSchedule(bytes).corridor(at));
Future<TrainRealtime> _update(
  Uint8List bytes,
  List<RegionalTrain> trains,
  DateTime at,
) => Isolate.run(() => TrainRealtime.decode(bytes, trains, at));

/// One user-initiated read. Share the static corridor across comparisons.
RailBoard? _previous;
Future<RailBoard> regionalBoard(http.Client client, DateTime at) async {
  final old = _previous;
  final age = old == null ? null : at.difference(old.received);
  final cached =
      age != null && !age.isNegative && age < const Duration(hours: 4);
  final trains = cached
      ? old!.trains
      : await _decode(
          await publicBytes(
            client,
            Uri.parse('https://download.gtfs.de/germany/rv_free/latest.zip'),
            limit: 16 << 20,
          ),
          at,
        );
  final received = cached ? old!.received : DateTime.now().toUtc();
  TrainRealtime? realtime;
  try {
    final bytes = await publicBytes(
      client,
      Uri.parse('https://realtime.gtfs.de/realtime-free.pb'),
      limit: 16 << 20,
    );
    realtime = await _update(bytes, trains, DateTime.now().toUtc());
  } catch (_) {
    // A missing update never cancels a scheduled service.
  }
  return _previous = (trains: trains, realtime: realtime, received: received);
}

String railSummary(
  RailBoard board,
  DateTime now,
  DateTime arrival, {
  bool queued = false,
}) {
  final rt = board.realtime;
  final live = rt != null && TrainRealtime.fresh(rt.stamp, now);
  final times = <DateTime>[];
  var updated = 0, cancelled = 0, skipped = 0;
  for (final train in board.trains) {
    final update = live ? rt.updates[train.key] : null;
    final planned = train.passage();
    final revised = train.passage(update);
    if (update?.cancelled == true) {
      if (planned != null &&
          planned.difference(arrival).inSeconds.abs() <= 600) {
        cancelled++;
      }
      continue;
    }
    final at = revised ?? planned;
    if (at == null || at.difference(arrival).inSeconds.abs() > 600) continue;
    if (update?.skipped == true) skipped++;
    if (revised != null &&
        update != null &&
        (update.arrival != null || update.departure != null)) {
      updated++;
    }
    times.add(at);
  }
  final estimate = scenarioDelay(times, arrival, queued: queued);
  return [
    'Tornesch–Elmshorn · Fahrplanabruf ${hamburgTimeLabel(board.received)} Uhr',
    live
        ? 'Echtzeitstand ${hamburgTimeLabel(rt.stamp)} Uhr'
        : 'Echtzeit fehlt oder veraltet',
    '${times.length} mögliche Zugfahrten im Bereich ±10 Min. · $updated zeitlich aktualisiert · $cancelled ausgefallen · $skipped mit Haltausfall',
    if (estimate == null || estimate.p90 < 1)
      'Keine belastbare Wartezeit. Schrankenstellung unbekannt.'
    else ...[
      'Falls diese Züge hier fahren · Wartezeit geschätzt im Mittel ${estimate.mean.ceil()} s, 90. Perzentil ${estimate.p90.ceil()} s.',
      'Ungeprüftes Szenario mit geschätztem Rückstau. Gleiswege fehlen, weitere Züge möglich.',
    ],
  ].join('\n');
}

class PassagePreview extends StatelessWidget {
  const PassagePreview(this.drive, this.route, {super.key});
  final Drive drive;
  final DriveRoute route;
  @override
  Widget build(BuildContext context) {
    final info = drive.routing.info(route);
    final sites = _sites[route] ??= _match(route);
    if (sites.isEmpty) return const SizedBox.shrink();
    final crossings = drive.routing.crossings(route);
    return Column(
      children: [
        for (final site in sites)
          if (!crossings.any(
                (c) =>
                    c.start <= site.along &&
                    c.end >= site.along &&
                    (c.kind == 'tunnel' || site.rail && c.kind == 'bridge'),
              ) &&
              !(info?.tunnels.any(
                    (s) => s.start <= site.along && s.end >= site.along,
                  ) ??
                  false))
            _tile(context, site),
      ],
    );
  }

  Widget _tile(BuildContext context, _Site site) {
    final title = '${site.name} · ${meters(site.along)}';
    final arrival = routeArrival(
      route,
      site.along,
      drive.now,
      drive.routing.info(route),
    );
    final eta = arrival == null
        ? 'Ankunft unklar'
        : 'Voraussichtlich ${hamburgTimeLabel(arrival)} Uhr ohne Pausen';
    if (!site.rail) {
      return ExpansionTile(
        title: Text(title),
        subtitle: Text('$eta · Stellung unbekannt'),
        childrenPadding: const EdgeInsets.all(12),
        children: [
          const Text(
            'Eine Öffnung für Schiffe kann den Verkehr anhalten. Keine aktuelle Betriebsmeldung eingebunden. Lage © OpenStreetMap-Mitwirkende, ODbL 1.0.',
          ),
          if (drive.parked && !drive.offlineMode && !drive.demo)
            TextButton(
              onPressed: () async {
                try {
                  if (await launchUrl(
                    Uri.parse(
                      'https://www.marketplace.hamburg/digitale-services/services-und-datennetzwerk-hamburger-hafen/details-service/echtzeitverkehrslage',
                    ),
                  )) {
                    return;
                  }
                } catch (_) {}
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Hafeninformation nicht erreichbar.'),
                    ),
                  );
                }
              },
              child: const Text('HPA · Brückensperrmeldungen'),
            ),
        ],
      );
    }
    return RouteCheck<RailBoard>(
      drive: drive,
      route: route,
      title: title,
      icon: Icons.train,
      disclosure:
          '$eta. Schrankenstellung unbekannt. Örtliche Signale beachten. GTFS.de · DELFI und Echtzeit · CC BY-SA 4.0. Je Abruf bis 32 MiB ohne Standort. Lage © OpenStreetMap-Mitwirkende, ODbL 1.0.',
      query: (client) => regionalBoard(client, drive.now),
      describe: (data, now) {
        final info = drive.routing.info(route);
        final at = routeArrival(route, site.along, now, info);
        if (at == null) return const Text('Ankunftszeit unbekannt.');
        final queued =
            info?.sections.any(
              (s) =>
                  s.level > 0 && s.start <= site.along && s.end >= site.along,
            ) ??
            false;
        return Text(railSummary(data, now, at, queued: queued));
      },
    );
  }
}
