import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:url_launcher/url_launcher.dart';

import 'drive.dart';
import 'map.dart' show meters;
import 'passage_delay.dart';
import 'rail_source.dart';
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
Future<(List<RegionalTrain>, DateTime?)> _decode(
  Uint8List bytes,
  DateTime at,
) => Isolate.run(() async {
  final schedule = RegionalSchedule(bytes);
  return (await schedule.corridor(at), await schedule.edition());
});

Future<TrainRealtime> _update(
  Uint8List bytes,
  List<RegionalTrain> trains,
  DateTime at,
) => Isolate.run(() => TrainRealtime.decode(bytes, trains, at));

typedef RailPassage = ({
  RailPlan<List<RegionalTrain>>? plan,
  TrainRealtime? realtime,
  String? failure,
});

// Only a manually downloaded static index can be shared across online
// comparisons. Never retain a protobuf response or cache a live board.
RailPlan<List<RegionalTrain>>? _previous;
Future<RailPassage> regionalPassage(
  http.Client client,
  DateTime now,
  DateTime arrival, {
  required bool Function() online,
  RailStore store = const RailStore(),
  DateTime Function()? clock,
}) async {
  final old = _previous;
  final day = railDay(arrival);
  final useOld = old != null && old.data.any((t) => t.key.day == day);
  late final RailPlan<List<RegionalTrain>> plan;
  try {
    plan = await loadRailPlan<List<RegionalTrain>>(
      now: now,
      online: online,
      store: store,
      recent: useOld ? old : null,
      decode: (bytes, _) => _decode(bytes, arrival),
      download: () => publicBytes(
        client,
        Uri.parse('https://download.gtfs.de/germany/rv_free/latest.zip'),
        limit: 16 << 20,
      ),
    );
  } on FormatException catch (e) {
    return (plan: null, realtime: null, failure: e.message);
  }
  if (!plan.local) _previous = plan;
  TrainRealtime? realtime;
  if (online()) {
    try {
      final bytes = await publicBytes(
        client,
        Uri.parse('https://realtime.gtfs.de/realtime-free.pb'),
        limit: 16 << 20,
      );
      if (online()) {
        realtime = await _update(
          bytes,
          plan.data,
          clock?.call() ?? DateTime.now().toUtc(),
        );
      }
    } catch (_) {
      // A missing update never cancels a scheduled service.
    }
  }
  return (plan: plan, realtime: online() ? realtime : null, failure: null);
}

String railSummary(
  RailBoard board,
  DateTime now,
  DateTime arrival, {
  bool queued = false,
  String? source,
  bool offline = false,
}) {
  final rt = offline ? null : board.realtime;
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
    'Tornesch–Elmshorn · ${source ?? "Fahrplanabruf ${hamburgTimeLabel(board.received)} Uhr"}',
    live
        ? 'Echtzeitstand ${hamburgTimeLabel(rt.stamp)} Uhr'
        : offline
        ? 'Nur Planzeiten · keine Echtzeit'
        : 'Echtzeit fehlt oder veraltet',
    if (offline)
      '${times.length} mögliche Zugfahrten im Bereich ±10 Min. · Ausfälle und Verspätungen unbekannt'
    else
      '${times.length} mögliche Zugfahrten im Bereich ±10 Min. · $updated zeitlich aktualisiert · $cancelled ausgefallen · $skipped mit Haltausfall',
    if (estimate == null || estimate.p90 < 1)
      'Keine belastbare Wartezeit. Schrankenstellung unbekannt.'
    else ...[
      'Falls diese Züge hier fahren · Wartezeit geschätzt im Mittel ${estimate.mean.ceil()} s, 90. Perzentil ${estimate.p90.ceil()} s.',
      'Ungeprüftes Szenario mit geschätztem Rückstau. Gleiswege fehlen, weitere Züge möglich. Schrankenstellung unbekannt.',
    ],
  ].join('\n');
}

class PassagePreview extends StatelessWidget {
  const PassagePreview(
    this.drive,
    this.route, {
    super.key,
    this.store = const RailStore(),
  });
  final RailStore store;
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
    bool online() =>
        drive.routing.useCity &&
        drive.weatherOnline &&
        !route.offline &&
        drive.parked &&
        drive.visible;
    return ListenableBuilder(
      listenable: drive,
      builder: (context, _) {
        final network = online();
        return RouteCheck<RailPassage>(
          drive: drive,
          route: route,
          title: title,
          icon: Icons.train,
          localOnly: !network,
          selection: (
            network,
            railDay(
              routeArrival(
                    route,
                    site.along,
                    drive.now,
                    drive.routing.info(route),
                  ) ??
                  drive.now,
            ),
          ),
          disclosure:
              '$eta. Schrankenstellung unbekannt. Örtliche Signale beachten. '
              'GTFS.de · DELFI e.V. · CC BY 4.0. Lage © OpenStreetMap-Mitwirkende, ODbL 1.0. '
              '${network ? "Fahrplan und Echtzeit (CC BY-SA 4.0) bis je 16 MiB ohne Standort." : "Nur gespeicherter Fahrplan. Keine Echtzeit."}',
          query: (client) {
            final now = drive.now;
            final target = routeArrival(
              route,
              site.along,
              now,
              drive.routing.info(route),
            );
            if (target == null) {
              return Future.value((
                plan: null,
                realtime: null,
                failure: 'Ankunftszeit unbekannt.',
              ));
            }
            return regionalPassage(
              client,
              now,
              target,
              online: () => network && online(),
              store: store,
              clock: () => drive.now,
            );
          },
          describe: (data, now) {
            final plan = data.plan;
            if (plan == null) {
              return Text('${data.failure} Schrankenstellung unbekannt.');
            }
            final info = drive.routing.info(route);
            final at = routeArrival(route, site.along, now, info);
            if (at == null) return const Text('Ankunftszeit unbekannt.');
            final queued =
                info?.sections.any(
                  (s) =>
                      s.level > 0 &&
                      s.start <= site.along &&
                      s.end >= site.along,
                ) ??
                false;
            return Text(
              railSummary(
                (
                  trains: plan.data,
                  realtime: network && online() ? data.realtime : null,
                  received: plan.checked ?? now,
                ),
                now,
                at,
                queued: queued,
                source: plan.label(now),
                offline: !network || !online(),
              ),
            );
          },
        );
      },
    );
  }
}
