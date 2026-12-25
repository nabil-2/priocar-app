import 'package:flutter/material.dart';

import 'design.dart';
import 'drive.dart';

/// The popup lives in the overlay, so even a short landscape map has room
/// for finger-sized controls. A layer change keeps the same map and journey.
class MapLayers extends StatelessWidget {
  const MapLayers(this.drive, {required this.credits, super.key});

  final Drive drive;
  final VoidCallback credits;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    style: MenuStyle(
      backgroundColor: WidgetStatePropertyAll(context.surface),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      ),
      padding: const WidgetStatePropertyAll(EdgeInsets.all(4)),
    ),
    menuChildren: [
      ListenableBuilder(
        listenable: drive,
        builder: (context, _) {
          final network = drive.googleMap || !drive.offlineMode;
          Widget toggle(
            String label,
            IconData icon,
            bool active,
            VoidCallback? action,
          ) => Semantics(
            selected: active,
            child: IconButton(
              tooltip: label,
              style: IconButton.styleFrom(
                backgroundColor: active
                    ? context.accent.withValues(alpha: .16)
                    : null,
                foregroundColor: active ? context.accent : context.primaryText,
              ),
              onPressed: action,
              icon: Icon(icon),
            ),
          );
          return Wrap(
            children: [
              for (final (mode, label, icon) in const [
                (BaseMap.standard, 'Standard', Icons.map_outlined),
                (BaseMap.satellite, 'Satellit', Icons.satellite_alt_outlined),
                (BaseMap.terrain, 'Gelände', Icons.terrain_rounded),
              ])
                toggle(
                  label,
                  icon,
                  mode == (network ? drive.baseMap : BaseMap.standard),
                  network || mode == BaseMap.standard
                      ? () => drive.setBaseMap(mode)
                      : null,
                ),
              toggle(
                '3D-Gebäude',
                Icons.location_city_rounded,
                drive.buildings3d,
                () => drive.setBuildings3d(!drive.buildings3d),
              ),
              if (!drive.googleMap)
                IconButton(
                  tooltip: 'Kartendaten und Lizenzen',
                  onPressed: () {
                    MenuController.maybeOf(context)?.close();
                    credits();
                  },
                  icon: const Icon(Icons.info_outline_rounded),
                ),
            ],
          );
        },
      ),
    ],
    builder: (context, controller, _) => IconButton(
      tooltip: 'Kartenebenen',
      onPressed: () =>
          controller.isOpen ? controller.close() : controller.open(),
      icon: Icon(Icons.layers_outlined, color: context.primaryText),
    ),
  );
}
