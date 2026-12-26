import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'camera_marker.dart';
import 'design.dart';
import 'drive.dart';

/// The popup lives in the overlay, so even a short landscape map has room
/// for finger-sized controls. A layer change keeps the same map and journey.
class MapLayers extends StatelessWidget {
  const MapLayers(
    this.drive, {
    required this.credits,
    required this.cameras,
    required this.trafficStatus,
    this.cameraStatus,
    super.key,
  });

  final Drive drive;
  final VoidCallback credits;
  final ValueChanged<bool> cameras;
  final ValueListenable<String?>? cameraStatus;
  final ValueListenable<TrafficStatus?> trafficStatus;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    consumeOutsideTap: true,
    style: MenuStyle(
      backgroundColor: WidgetStatePropertyAll(context.surface),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      ),
      padding: const WidgetStatePropertyAll(EdgeInsets.all(4)),
    ),
    menuChildren: [_LayerGrid(this)],
    builder: (context, controller, _) => IconButton(
      tooltip: 'Kartenebenen',
      onPressed: () =>
          controller.isOpen ? controller.close() : controller.open(),
      icon: Icon(Icons.layers_outlined, color: context.primaryText),
    ),
  );
}

class _LayerGrid extends StatefulWidget {
  const _LayerGrid(this.menu);
  final MapLayers menu;
  @override
  State<_LayerGrid> createState() => _LayerGridState();
}

class _LayerGridState extends State<_LayerGrid> {
  bool details = false;

  @override
  Widget build(BuildContext context) {
    final m = widget.menu;
    final drive = m.drive;
    return ListenableBuilder(
      listenable: drive,
      builder: (context, _) {
        final network = !drive.offlineMode;
        Widget toggle(
          String label,
          Widget icon,
          bool active,
          VoidCallback? action,
        ) => SizedBox.square(
          dimension: 48,
          child: Center(
            child: Semantics(
              selected: active,
              child: IconButton(
                tooltip: label,
                style: IconButton.styleFrom(
                  minimumSize: const Size.square(40),
                  tapTargetSize: MaterialTapTargetSize.padded,
                  backgroundColor: active
                      ? context.accent.withValues(alpha: .16)
                      : null,
                  foregroundColor: active
                      ? context.accent
                      : context.primaryText,
                  side: active
                      ? BorderSide(color: context.accent.withValues(alpha: .6))
                      : null,
                  shape: const CircleBorder(),
                ),
                onPressed: action,
                icon: icon,
              ),
            ),
          ),
        );
        return SizedBox(
          width: 192,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                alignment: WrapAlignment.center,
                runSpacing: 4,
                children: [
                  for (final (mode, label, icon) in const [
                    (BaseMap.standard, 'Standard', Icons.map_outlined),
                    (
                      BaseMap.satellite,
                      'Satellit',
                      Icons.satellite_alt_outlined,
                    ),
                    (BaseMap.terrain, 'Gelände', Icons.terrain_rounded),
                  ])
                    toggle(
                      label,
                      Icon(icon),
                      mode == (network ? drive.baseMap : BaseMap.standard),
                      network || mode == BaseMap.standard
                          ? () => drive.setBaseMap(mode)
                          : null,
                    ),
                  toggle(
                    '3D-Gebäude',
                    const Icon(Icons.location_city_rounded),
                    drive.buildings3d,
                    () => drive.setBuildings3d(!drive.buildings3d),
                  ),
                  toggle(
                    'Verkehrslage',
                    const Icon(Icons.traffic_outlined),
                    drive.traffic,
                    () => drive.setTraffic(!drive.traffic),
                  ),
                  toggle(
                    'Blitzer',
                    const SizedBox.square(
                      dimension: 24,
                      child: CustomPaint(painter: CameraMarker(false)),
                    ),
                    drive.warnings,
                    () {
                      MenuController.maybeOf(context)?.close();
                      m.cameras(!drive.warnings);
                    },
                  ),
                  toggle(
                    'Datenstand',
                    const Icon(Icons.schedule_rounded),
                    details,
                    () {
                      setState(() => details = !details);
                    },
                  ),
                  toggle(
                    'Kartendaten und Lizenzen',
                    const Icon(Icons.info_outline_rounded),
                    false,
                    () {
                      MenuController.maybeOf(context)?.close();
                      m.credits();
                    },
                  ),
                ],
              ),
              if (details) ...[
                const Divider(height: 12),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                  child: DefaultTextStyle(
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall!.copyWith(color: context.primaryText),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Verkehrslage',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        if (drive.traffic || drive.offlineMode || drive.tomTom)
                          ValueListenableBuilder<TrafficStatus?>(
                            valueListenable: m.trafficStatus,
                            builder: (_, status, _) =>
                                Text(drive.trafficDetailFor(status)),
                          )
                        else
                          const Text('Aus'),
                        const SizedBox(height: 8),
                        const Text(
                          'Blitzer',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        if (drive.warnings && m.cameraStatus != null)
                          ValueListenableBuilder<String?>(
                            valueListenable: m.cameraStatus!,
                            builder: (_, text, _) =>
                                Text(text ?? 'Lokale Standorte'),
                          )
                        else
                          Text(drive.warnings ? 'Lokale Standorte' : 'Aus'),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
