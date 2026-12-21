import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import 'drive.dart';
import 'route.dart';
import 'sheets.dart';
import 'signals.dart';

String meters(double m) => m >= 1000
    ? '${(m / 1000).toStringAsFixed(1).replaceFirst('.', ',')} km'
    : '${m.round()} m';

Color phaseColor(Phase? p) => switch (p) {
  Phase.red => const Color(0xffff7774),
  Phase.green => mint,
  Phase.amber || Phase.prepare || Phase.flashing => gold,
  _ => muted,
};

IconData turnIcon(RouteProgress? path) {
  if (path == null || path.offRoute) return Icons.route_rounded;
  if (path.meters < 20) return Icons.flag_rounded;
  final action = path.instruction.split(' · ').first.toLowerCase();
  if (action.contains('kreisverkehr')) return Icons.roundabout_right;
  if (action == 'wenden') return Icons.u_turn_left;
  if (action.contains('rechts')) {
    return action.contains('halten') || action.startsWith('leicht')
        ? Icons.turn_slight_right_rounded
        : Icons.turn_right;
  }
  if (action.contains('links')) {
    return action.contains('halten') || action.startsWith('leicht')
        ? Icons.turn_slight_left_rounded
        : Icons.turn_left;
  }
  return Icons.straight;
}

class RoadMap extends StatefulWidget {
  final Place? pending;
  final Drive drive;
  final ValueChanged<Place> choose;
  const RoadMap(this.drive, this.choose, {this.pending, super.key});
  @override
  State<RoadMap> createState() => _RoadMapState();
}

class _RoadMapState extends State<RoadMap> {
  Drive get d => widget.drive;
  final controller = MapController();
  late NetworkTileProvider tiles = makeTiles();
  NetworkTileProvider makeTiles() => NetworkTileProvider(
    headers: {
      'User-Agent':
          'PrioCar/2.0 (de.nabil.priocar; https://github.com/nabil-2/priocar-app)',
    },
    cachingProvider: BuiltInMapCachingProvider.getOrCreateInstance(
      overrideFreshAge: const Duration(days: 7),
    ),
  );
  bool ready = false, follow = true, offline = false;
  bool? demo;
  LatLng? previous;
  int reload = 0;
  @override
  void initState() {
    super.initState();
    follow = widget.pending == null;
    d.addListener(followCar);
  }

  @override
  void dispose() {
    d.removeListener(followCar);
    controller.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(RoadMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pending == oldWidget.pending) return;
    if (widget.pending != null) follow = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !ready) return;
      final goal = widget.pending;
      if (goal == null) {
        recenter();
      } else {
        follow = false;
        previous = d.here;
        demo = d.demo;
        controller.move(goal.point, 16);
        _refreshViewport();
      }
    });
  }

  void followCar() {
    if (!ready || !d.located || !mounted) return;
    // Opening a shared pin can precede the first GPS fix on a cold start.
    if (widget.pending != null && !follow) return;
    final reset = previous == null || demo != d.demo;
    if (reset) follow = true;
    if (follow && (reset || previous != d.here)) {
      controller.move(d.here!, reset ? 16.5 : controller.camera.zoom);
      previous = d.here;
    }
    demo = d.demo;
  }

  void recenter() {
    follow = true;
    previous = null;
    followCar();
    if (!d.located) controller.move(d.here ?? hamburg, 15);
    _refreshViewport();
  }

  // The route sheet changes the map's height during a jump. A size event
  // for the previous viewport can otherwise prune the new tiles. Mount the
  // layer at the settled camera position. Normal GPS updates reuse it.
  void _refreshViewport() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        reload++;
        tiles = makeTiles();
        offline = false;
      });
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  Marker marker(
    LatLng p,
    IconData icon,
    Color color, {
    double size = 33,
    double angle = 0,
  }) => Marker(
    point: p,
    width: size,
    height: size,
    child: Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: ink,
        border: Border.all(width: 2, color: Colors.white),
        boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 5)],
      ),
      child: Transform.rotate(
        angle: angle,
        child: Icon(icon, color: color, size: size * .65),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final a = d.approach, w = d.warning, progress = d.progress;
    final line = progress?.offRoute == false
        ? progress!.remaining
        : d.route?.points;
    final active = w?.camera.point;
    return Stack(
      fit: StackFit.expand,
      children: [
        FlutterMap(
          mapController: controller,
          options: MapOptions(
            initialCenter: widget.pending?.point ?? d.here ?? hamburg,
            initialZoom: d.located ? 16.5 : 14,
            minZoom: 3,
            maxZoom: 19,
            backgroundColor: const Color(0xff30434a),
            interactionOptions: const InteractionOptions(
              flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
            ),
            onMapReady: () {
              ready = true;
              followCar();
            },
            onPositionChanged: (_, gesture) {
              if (gesture) follow = false;
            },
            onLongPress: (_, p) => widget.choose(Place('Kartenpunkt', p)),
          ),
          children: [
            TileLayer(
              key: ValueKey(reload),
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              maxNativeZoom: 19,
              userAgentPackageName: 'de.nabil.priocar',
              tileProvider: tiles,
              panBuffer: 0,
              errorTileCallback: (_, _, _) {
                if (!offline && mounted) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && !offline) {
                      setState(() {
                        offline = true;
                      });
                    }
                  });
                }
              },
            ),
            if (line != null && line.length >= 2)
              PolylineLayer(
                polylines: [
                  Polyline(
                    points: line,
                    color: const Color(0xff216cff),
                    strokeWidth: 6,
                    borderColor: Colors.white,
                    borderStrokeWidth: 2,
                  ),
                ],
              ),
            MarkerLayer(
              markers: [
                if (widget.pending != null)
                  marker(
                    widget.pending!.point,
                    Icons.flag_rounded,
                    mint,
                    size: 44,
                  )
                else if (d.destination != null)
                  marker(
                    d.destination!.point,
                    Icons.flag_rounded,
                    Colors.white,
                    size: 40,
                  ),
                for (final camera in d.nearby)
                  if (camera.point != active)
                    marker(
                      camera.point,
                      camera.mobile ? Icons.radar : Icons.camera_alt_rounded,
                      camera.mobile ? const Color(0xffff956c) : gold,
                      size: 29,
                    ),
                if (active != null)
                  marker(
                    active,
                    w!.camera.mobile ? Icons.radar : Icons.camera_alt_rounded,
                    gold,
                    size: 42,
                  ),
                if (a != null)
                  marker(
                    a.lane.stop,
                    Icons.traffic_rounded,
                    phaseColor(d.current?.last.phase),
                    size: 38,
                  ),
                if (d.located)
                  marker(
                    d.here!,
                    d.heading == null
                        ? Icons.my_location
                        : Icons.navigation_rounded,
                    mint,
                    size: 42,
                    angle: (d.heading ?? 0) * math.pi / 180,
                  ),
              ],
            ),
          ],
        ),
        if (offline)
          Positioned(
            top: 8,
            right: 8,
            child: FilledButton.tonalIcon(
              icon: const Icon(Icons.refresh),
              label: const Text('Karte neu laden'),
              onPressed: recenter,
            ),
          ),
        Positioned(
          right: 12,
          bottom: 34,
          child: FloatingActionButton.small(
            tooltip: 'Zentrieren',
            backgroundColor: ink,
            foregroundColor: Colors.white,
            onPressed: recenter,
            child: const Icon(Icons.my_location),
          ),
        ),
        Positioned(
          left: 10,
          bottom: 32,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: ink,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              children: [
                Text(
                  d.located ? d.kmh.round().toString() : '–',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 30,
                    height: 1,
                  ),
                ),
                const Text(
                  'km/h',
                  style: TextStyle(color: muted, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: ColoredBox(
            color: ink.withValues(alpha: .92),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (final entry in {
                  credits: copyrightUrl,
                  'Kartenfehler melden': fixUrl,
                }.entries)
                  Flexible(
                    child: InkWell(
                      onTap: () => openLink(entry.value),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            entry.key,
                            style: const TextStyle(
                              fontSize: 11,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
