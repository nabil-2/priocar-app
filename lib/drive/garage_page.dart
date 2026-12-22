import 'package:flutter/material.dart';

import 'design.dart';
import 'drive.dart';

class GaragePage extends StatelessWidget {
  const GaragePage(this.drive, {super.key});
  final Drive drive;

  @override
  Widget build(BuildContext context) {
    final garage = drive.garage;
    return Scaffold(
      appBar: AppBar(title: const Text('Fahrzeug')),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: drive,
          builder: (context, _) => SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!drive.parked)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 12),
                    child: Text('Bitte erst im Stand ein Fahrzeug auswählen.'),
                  ),
                GroupPanel(
                  children: [
                    if (!garage.car)
                      const ListTile(
                        leading: Icon(Icons.threesixty_rounded),
                        title: Text('3D-Ansicht im Stand'),
                        subtitle: Text('Wähle dafür ein Auto aus.'),
                      )
                    else
                      ExpansionTile(
                        leading: Icon(
                          Icons.threesixty_rounded,
                          color: context.accent,
                        ),
                        title: const Text('3D-Ansicht im Stand'),
                        subtitle: Text(
                          garage.onRed && drive.live
                              ? 'Bei Start, Ziel und Rot'
                              : 'Bei Start und Ziel',
                        ),
                        shape: const Border(),
                        collapsedShape: const Border(),
                        children: [
                          SwitchListTile(
                            title: const Text('Bei Rot einblenden'),
                            subtitle: Text(
                              drive.live
                                  ? 'Bei einem Halt vor einer Live-Ampel'
                                  : 'Erfordert Live-Ampeln',
                            ),
                            value: garage.onRed,
                            onChanged: drive.parked ? garage.setOnRed : null,
                          ),
                          SwitchListTile(
                            title: const Text('Bis zum Anfahren zeigen'),
                            subtitle: const Text(
                              'Auch wenn die Ampel schon grün ist',
                            ),
                            value: garage.hold,
                            onChanged: drive.parked && garage.onRed
                                ? garage.setHold
                                : null,
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                            child: Text(
                              'Im Stand mit GPS öffnet der Rundpfeil auf der Handykarte die Nahansicht für 10 Sekunden. Tippe auf die Karte, um sie zu beenden. Achte immer auf die echte Ampel.',
                              style: TextStyle(color: context.muted),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                LayoutBuilder(
                  builder: (context, bounds) {
                    const gap = 10.0;
                    final scale =
                        MediaQuery.textScalerOf(context).scale(14) / 14;
                    final count =
                        ((bounds.maxWidth + gap) /
                                (142 * scale.clamp(1.0, 1.65)))
                            .floor()
                            .clamp(1, 5);
                    final width = (bounds.maxWidth - gap * (count - 1)) / count;
                    final vehicles = Vehicle.values;
                    return Column(
                      children: [
                        for (
                          var start = 0;
                          start < vehicles.length;
                          start += count
                        )
                          Padding(
                            padding: const EdgeInsets.only(bottom: gap),
                            child: IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                spacing: gap,
                                children: [
                                  for (final vehicle
                                      in vehicles.skip(start).take(count))
                                    SizedBox(
                                      width: width,
                                      child: _Choice(
                                        vehicle,
                                        selected: garage.vehicle == vehicle,
                                        onTap: drive.parked
                                            ? () => garage.select(vehicle)
                                            : null,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice(this.vehicle, {required this.selected, required this.onTap});
  final Vehicle vehicle;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    button: true,
    child: Material(
      color: selected
          ? Theme.of(context).colorScheme.primaryContainer
          : context.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: selected
            ? BorderSide(color: context.accent, width: 2)
            : BorderSide.none,
      ),
      child: InkWell(
        onTap: onTap,
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 12, 8, 14),
              child: Column(
                children: [
                  SizedBox(
                    width: double.infinity,
                    height: 98,
                    child: vehicle == Vehicle.arrow
                        ? Icon(
                            Icons.navigation_rounded,
                            size: 50,
                            color: context.accent,
                          )
                        : Image.asset(
                            'assets/garage/${vehicle.name}.webp',
                            fit: BoxFit.contain,
                            excludeFromSemantics: true,
                            errorBuilder: (_, _, _) =>
                                const Icon(Icons.directions_car, size: 48),
                          ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    vehicle.label,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  if (vehicle.detail case final detail?)
                    Text(
                      detail,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: context.muted, fontSize: 13),
                    ),
                ],
              ),
            ),
            if (selected)
              Positioned(
                top: 8,
                right: 8,
                child: Icon(
                  Icons.check_circle,
                  color: context.accent,
                  size: 20,
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
