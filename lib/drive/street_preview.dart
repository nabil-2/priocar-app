import 'dart:isolate';

import 'package:flutter/material.dart';

import 'bus_lanes.dart';
import 'drive.dart';
import 'map.dart' show meters;
import 'road_catalog.dart';
import 'route.dart';
import 'route_check.dart';
import 'route_signs.dart';
import 'flow_cameras.dart';
import 'harbour_water.dart';
import 'lorry_counts.dart';
import 'street_data.dart';

typedef _BusResult = ({RoadCatalog? catalog, List<BusOverlap> matches});

/// Local matches are scoped to one alternative. No route is sent with the
/// citywide inventories. Area-specific queries need a separate explicit tap.
class StreetPreview extends StatelessWidget {
  const StreetPreview(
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
    final routing = drive.routing;
    if (drive.demo || !routing.roadworks.inArea(route)) {
      return const SizedBox.shrink();
    }
    return Column(
      children: [
        ListenableBuilder(listenable: drive, builder: (_, _) => _buses()),
        if (!route.offline) ...[
          HeavyPreview(drive, route),
          HarbourPreview(drive, route, key: ValueKey(route)),
        ],
        ListenableBuilder(
          listenable: drive,
          builder: (_, _) => FlowCameraPreview(drive, route, store: store),
        ),
        ListenableBuilder(
          listenable: drive,
          builder: (_, _) => SignPreview(drive, route, key: ObjectKey(route)),
        ),
      ],
    );
  }

  static Future<List<BusOverlap>> _matches(
    DriveRoute route,
    List<BusLine> rows,
    List<RoadCrossing> levels,
  ) => Isolate.run(() => busOverlaps(route, rows, levels));

  Widget _localBuses() => RouteCheck<_BusResult>(
    drive: drive,
    route: route,
    localOnly: true,
    title: 'Busspuren in Hamburg',
    icon: Icons.directions_bus,
    disclosure:
        'Örtliche Planungshilfe. Lage, Zeiten und Richtung können abweichen. '
        'Keine Pkw-Freigabe ableitbar. Schilder vor Ort beachten. $hamburgCredit',
    query: (_) async {
      final data = await RoadCatalog.load(drive.now, store: store);
      return (
        catalog: data,
        matches: data == null
            ? const <BusOverlap>[]
            : await _matches(route, data.buses, drive.routing.crossings(route)),
      );
    },
    describe: (result, now) {
      final data = result.catalog;
      if (data == null) return const Text('Kein Busspurbestand verfügbar.');
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(data.label(data.stamps['busfahrstreifen']!, now)),
          if (result.matches.isEmpty)
            const Text('Keine Zuordnung · Lage offen'),
          ..._streets(result.matches),
        ],
      );
    },
  );

  List<Widget> _streets(List<BusOverlap> spans) {
    final rows = <String, BusOverlap>{};
    for (final s in spans) {
      rows.putIfAbsent(s.bus.street, () => s);
    }
    return [
      for (final row in rows.values.take(6))
        Text(
          '${row.bus.street} · ab ${meters(row.start)} · ${row.bus.shared ? "Kommunaltrasse" : "Busspur"} möglich'
          '${row.bus.bikes ? " · Radfreigabe erfasst" : ""}${row.bus.taxis ? " · Taxifreigabe erfasst" : ""}',
        ),
      if (rows.length > 6) Text('Weitere Straßen · ${rows.length - 6}'),
    ];
  }

  Widget _buses() {
    final routing = drive.routing, feed = routing.busLanes;
    if (route.offline || !routing.useCity || feed.failed) return _localBuses();
    final spans = feed.spans(route);
    return ExpansionTile(
      title: const Text('Busspuren in Hamburg'),
      subtitle: Text(
        spans == null
            ? 'Zuordnung ausstehend'
            : spans.isEmpty
            ? 'Keine Zuordnung · Lage offen'
            : 'Nur Abbiegerichtung bei unklarer Spur',
      ),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (spans != null) ..._streets(spans),
        const Text(
          'Lage, Richtung und Zeiten können abweichen. Keine Pkw-Freigabe ableitbar. Schilder vor Ort beachten.',
        ),
        if (feed.snapshot case final data?)
          Text(
            'Abruf ${hamburgTimeLabel(data.stamp)} Uhr${data.partial ? " · unvollständig" : ""}',
          ),
        const Text('Busfahrstreifen Hamburg · $hamburgCredit'),
      ],
    );
  }
}
