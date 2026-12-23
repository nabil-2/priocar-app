import 'package:flutter/material.dart';
import 'design.dart';
import 'drive.dart';
import 'map.dart' show meters;
import 'route_fuel_stop.dart';

String openDoorNames(int mask) => [
  if (mask & 1 != 0) 'Fahrertür',
  if (mask & 2 != 0) 'Beifahrertür',
  if (mask & 4 != 0) 'Hinten links',
  if (mask & 8 != 0) 'Hinten rechts',
  if (mask & 16 != 0) 'Heckklappe',
].join(' · ');

class DoorNotice extends StatelessWidget {
  const DoorNotice(this.mask, {super.key});
  final int mask;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Icon(Icons.directions_car_outlined, color: context.gold, size: 23),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            '${openDoorNames(mask)} offen',
            style: TextStyle(fontWeight: FontWeight.w600, color: context.gold),
          ),
        ),
      ],
    ),
  );
}

class RangeNotice extends StatelessWidget {
  const RangeNotice(this.d, {super.key});
  final Drive d;
  Future<void> _plan(BuildContext context) async {
    final goal = d.destination, route = d.route, origin = d.here;
    if (goal == null || route == null || origin == null || !d.canCompare) {
      return;
    }
    final selected = await showFuelStops(
      context,
      d,
      origin,
      goal,
      route: route,
    );
    if (selected == null ||
        !context.mounted ||
        d.route != route ||
        d.destination != goal) {
      return;
    }
    final problem = await d.takeAlternative(
      goal,
      selected,
      origin,
      countStart: false,
    );
    if (problem != null && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(problem)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final range = d.vehicleRangeMeters;
    if (range == null) return const SizedBox.shrink();
    final canAdd = d.canCompare && d.viaPoints.isEmpty;
    final text =
        '${meters(range)} Reichweite · ${meters(d.progress!.meters)} bis zum Ziel';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        d.vehicleElectric == true
            ? Icons.ev_station_outlined
            : Icons.local_gas_station_outlined,
        color: context.gold,
      ),
      title: Text(
        text,
        style: TextStyle(color: context.gold, fontWeight: FontWeight.w600),
      ),
      subtitle: Text(canAdd ? 'Stopp planen' : 'Reserve knapp'),
      onTap: canAdd ? () => _plan(context) : null,
      trailing: canAdd ? const Icon(Icons.chevron_right_rounded) : null,
    );
  }
}
