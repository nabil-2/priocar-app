import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart' show LatLng, Distance;

import 'drive.dart';
import 'map.dart' show meters;
import 'road_catalog.dart';
import 'route.dart';
import 'route_check.dart';
import 'route_passage.dart';
import 'street_data.dart';
import 'street_source.dart';
import 'traffic_match.dart';

typedef FlowCamera = ({String label, LatLng point});
typedef CameraSite = ({FlowCamera camera, double along});
const cameraLayers = ['verkehrskameras', 'verkehr_kameras_internet'];

StreetData<FlowCamera> readCameras(
  Uint8List bytes,
  String layer,
  DateTime now,
) => StreetData.read(bytes, now, layer, (row) {
  final label = row.field('lage'), point = row.location;
  if (point == null || label.isEmpty || label.length > 160) return null;
  return (label: label, point: point);
});

List<CameraSite> cameraSites(DriveRoute route, Iterable<FlowCamera> rows) {
  final sites = <CameraSite>[];
  const distance = Distance();
  for (final camera in rows) {
    final hit = projectRoad(route, camera.point, 0, route.totalMeters);
    if (hit.error > 90 ||
        sites.any((s) => distance(s.camera.point, camera.point) < 25)) {
      continue;
    }
    sites.add((camera: camera, along: hit.offset));
  }
  return sites..sort((a, b) => a.along.compareTo(b.along));
}

Future<List<StreetData<FlowCamera>>> loadCameras(http.Client client) async {
  final results = <StreetData<FlowCamera>>[];
  for (final layer in cameraLayers) {
    try {
      final bytes = await publicBytes(
        client,
        streetUrl('wfs_verkehrskameras', layer),
        limit: 256 * 1024,
      );
      results.add(readCameras(bytes, layer, DateTime.now().toUtc()));
    } catch (_) {
      // A single directory remains useful with an explicit coverage label.
    }
  }
  if (results.isEmpty) throw const FormatException('Camera catalog');
  return results;
}

Future<List<CameraSite>> _match(
  DriveRoute route,
  List<StreetData<FlowCamera>> catalog,
) => Isolate.run(() => cameraSites(route, catalog.expand((v) => v.rows)));

Future<List<CameraSite>> _local(DriveRoute route, List<FlowCamera> cameras) =>
    Isolate.run(() => cameraSites(route, cameras));

typedef _CameraResult = ({
  List<CameraSite> sites,
  bool partial,
  DateTime stamp,
  RoadCatalog? catalog,
});

class FlowCameraPreview extends StatelessWidget {
  const FlowCameraPreview(
    this.drive,
    this.route, {
    super.key,
    this.store = const RoadStore(),
  });
  final RoadStore store;
  final Drive drive;
  final DriveRoute route;
  @override
  Widget build(BuildContext context) {
    final online = drive.routing.useCity && !route.offline;
    return RouteCheck<_CameraResult>(
      localOnly: !online,
      selection: online,
      drive: drive,
      route: route,
      title: 'Verkehrskameras in Hamburg',
      icon: Icons.videocam_outlined,
      disclosure:
          'Nur zur Verkehrsbeobachtung im Stand. Getrennt von Geschwindigkeitskontrollen. Zwei stadtweite Verzeichnisse ohne Standortabfrage. Keine geprüften Einzelbilder oder Blickrichtungen. $hamburgCredit',
      query: (client) async {
        if (online) {
          try {
            final data = await loadCameras(client);
            return (
              catalog: null,
              sites: await _match(route, data),
              partial: data.length < 2 || data.any((v) => v.partial),
              stamp: data
                  .map((v) => v.stamp)
                  .reduce((a, b) => a.isBefore(b) ? a : b),
            );
          } catch (_) {
            // The citywide lookup failed. Show only a dated local inventory.
          }
        }
        final data = await RoadCatalog.load(drive.now, store: store);
        if (data == null) throw const FormatException('Kamerabestand');
        return (
          sites: await _local(route, data.cameras),
          partial: false,
          stamp: data.cameraStamp,
          catalog: data,
        );
      },
      describe: (result, now) {
        final info = result.catalog == null ? drive.routing.info(route) : null;
        bool slow(CameraSite site) =>
            info != null &&
            !info.at.isAfter(now) &&
            now.difference(info.at) < const Duration(minutes: 2) &&
            (info.expires == null || info.expires!.isAfter(now)) &&
            info.sections.any(
              (s) =>
                  s.level > 0 &&
                  site.along >= s.start - 100 &&
                  site.along <= s.end + 100,
            );
        final sites = result.sites.toList()
          ..sort(
            (a, b) => slow(a) == slow(b)
                ? a.along.compareTo(b.along)
                : slow(a)
                ? -1
                : 1,
          );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              result.catalog?.label(result.stamp, now) ??
                  'Abruf ${hamburgTimeLabel(result.stamp)} Uhr${result.partial ? " · unvollständig" : ""}',
            ),
            if (sites.isEmpty)
              const Text(
                'Kein Standort im Umkreis von 90 m zur Strecke zugeordnet.',
              ),
            for (final site in sites.take(5))
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.videocam_outlined),
                title: Text(site.camera.label),
                subtitle: Text(
                  [
                    'nach ${meters(site.along)}',
                    if (routeArrival(route, site.along, now, info)
                        case final at?)
                      'etwa ${hamburgTimeLabel(at)} Uhr',
                    if (slow(site))
                      'Verkehrslage meldet Verzögerung in der Nähe',
                  ].join(' · '),
                ),
              ),
            if (result.catalog == null)
              SourceLink(
                drive,
                'Quelle der Verkehrskameras',
                'https://suche.transparenz.hamburg.de/dataset/verkehrskameras-hamburg36',
              ),
          ],
        );
      },
    );
  }
}
