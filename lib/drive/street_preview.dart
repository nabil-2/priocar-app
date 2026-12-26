import 'package:flutter/material.dart';

import 'bus_lanes.dart';
import 'drive.dart';
import 'map.dart' show meters;
import 'route.dart';
import 'route_check.dart';
import 'route_signs.dart';
import 'flow_cameras.dart';
import 'harbour_water.dart';
import 'lorry_counts.dart';
import 'street_data.dart';

/// Local matches are scoped to one alternative. No route is sent with the
/// citywide inventories. Area-specific queries need a separate explicit tap.
class StreetPreview extends StatelessWidget {
  const StreetPreview(this.drive, this.route, {super.key});
  final Drive drive;
  final DriveRoute route;
  @override
  Widget build(BuildContext context) {
    final routing = drive.routing;
    if (!routing.roadworks.covers(route)) return const SizedBox.shrink();
    return Column(
      children: [
        ListenableBuilder(listenable: drive, builder: (_, _) => _buses()),
        HeavyPreview(drive, route),
        HarbourPreview(drive, route, key: ValueKey(route)),
        FlowCameraPreview(drive, route),
        SignPreview(drive, route, key: ObjectKey(route)),
      ],
    );
  }

  Widget _buses() {
    final routing = drive.routing, feed = routing.busLanes;
    final spans = feed.spans(route);
    final rows = <String, BusOverlap>{};
    for (final s in spans ?? const <BusOverlap>[]) {
      rows.putIfAbsent(s.bus.street, () => s);
    }
    return ExpansionTile(
      title: const Text('Busspuren in Hamburg'),
      subtitle: Text(
        !routing.useCity
            ? 'Offene Verkehrsdaten aus'
            : feed.failed
            ? 'Bestand nicht aktualisiert'
            : spans == null
            ? 'Zuordnung ausstehend'
            : spans.isEmpty
            ? 'Keine Zuordnung · Lage offen'
            : 'Nur Abbiegerichtung bei unklarer Spur',
      ),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final row in rows.values.take(6))
          Text(
            '${row.bus.street} · ab ${meters(row.start)} · ${row.bus.shared ? "Kommunaltrasse" : "Busspur"} möglich'
            '${row.bus.bikes ? " · Radfreigabe erfasst" : ""}${row.bus.taxis ? " · Taxifreigabe erfasst" : ""}',
          ),
        if (rows.length > 6) Text('Weitere Straßen · ${rows.length - 6}'),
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
