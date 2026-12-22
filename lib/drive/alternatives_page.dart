import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import 'cameras.dart';
import 'drive.dart';
import 'signals.dart';
import 'lanes.dart';
import 'map.dart';
import 'route.dart';
import 'sheets.dart';
import 'stop_comparison.dart';

/// Selecting an alternative is the only action that starts a journey. A
/// preview cannot mutate the current route or insert a destination visit.
class AlternativesPage extends StatefulWidget {
  const AlternativesPage(this.drive, this.origin, this.goal, {super.key});
  final Drive drive;
  final LatLng origin;
  final Place goal;

  @override
  State<AlternativesPage> createState() => _AlternativesState();
}

class _AlternativesState extends State<AlternativesPage> {
  List<DriveRoute>? _routes;
  List<List<RouteLight>>? _lights;
  Map<int, History> _samples = const {};
  late final _original = d.route;
  late final _demo = d.demo;
  bool get _valid =>
      !_cancelled &&
      d.canCompare &&
      identical(d.route, _original) &&
      d.demo == _demo &&
      CameraIndex.distance(widget.origin, d.here!) <= 35;
  String? _error;
  int _selected = 0;
  bool _checking = false;
  bool _cancelled = false;
  Drive get d => widget.drive;

  @override
  void initState() {
    super.initState();
    if (_valid) {
      unawaited(_load());
    } else {
      _error = 'Standort fehlt oder Navigation geändert.';
    }
  }

  @override
  void dispose() {
    _cancelled = true;

    super.dispose();
  }

  Future<void> _load() async {
    try {
      final choices = await d.services.alternatives(
        widget.origin,
        widget.goal.point,
      );
      if (!mounted) return;
      final catalog = d.catalog;
      setState(() {
        _routes = choices;
        _checking = _valid && catalog != null && d.live && choices.length > 1;
      });
      if (!_checking || catalog == null) return;
      final lights = <List<RouteLight>>[
        for (final r in choices)
          r.totalMeters > 60000 ? const [] : catalog.alongRoute(r.points),
      ];
      final samples = await sampleForComparison(
        lights,
        d.comparisonSignal,
        () => _valid && d.live,
      );
      if (!mounted) return;
      setState(() {
        if (_valid && d.live) {
          _samples = samples;
          _lights = lights;
        }
        _checking = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _checking = false;
        if (_routes == null) {
          _error = e is RouteException
              ? e.message
              : 'Routen derzeit nicht verfügbar.';
        }
      });
    }
  }

  Widget _choice(
    DriveRoute route,
    int i,
    bool comparable,
    StopEstimate? stats,
  ) {
    final active = _selected == i;
    final seconds = route.seconds;

    final via = route.via;
    final distance = meters(route.totalMeters);
    final duration = seconds == null
        ? ''
        : '${math.max(1, (seconds / 60).round())} min · ';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: active ? const Color(0xff183c3b) : surface,
        shape: RoundedRectangleBorder(
          side: BorderSide(
            width: 1.5,
            color: active ? mint : Colors.transparent,
          ),
          borderRadius: BorderRadius.circular(20),
        ),
        clipBehavior: Clip.antiAlias,
        child: Semantics(
          selected: active,
          button: true,
          child: InkWell(
            onTap: () => setState(() => _selected = i),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Icon(
                    active
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    color: active ? mint : muted,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$duration$distance',
                          style: const TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Route ${i + 1}${via.isEmpty ? '' : ' · über $via'}',
                          style: const TextStyle(color: muted),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (stats != null && d.live) ...[
                          const SizedBox(height: 6),
                          if (comparable)
                            Text(
                              'Etwa ${stats.expected.round()} ${stats.expected.round() == 1 ? 'Ampelstopp' : 'Ampelstopps'}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                color: mint,
                              ),
                            ),
                          Text(
                            stats.known == 0
                                ? 'Keine Ampeldaten für diese Strecke'
                                : '${stats.seen} von ${stats.known} bekannten Ampeln auswertbar',
                            style: const TextStyle(fontSize: 13, color: muted),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Routen vergleichen')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: d,
        builder: (context, _) {
          final routes = _routes;
          if (routes == null) {
            return Center(
              child: _error == null
                  ? const CircularProgressIndicator()
                  : Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(_error!),
                    ),
            );
          }
          final lights = _lights;
          final at = d.now;
          final estimates = lights != null && d.live && _valid
              ? [
                  for (int i = 0; i < routes.length; i++)
                    estimateStops(
                      routes[i],
                      lights[i],
                      at,
                      d.reports.stopProbability,
                      _samples,
                    ),
                ]
              : null;
          final comparable =
              estimates != null && StopEstimate.comparable(estimates);
          return Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(18, 6, 18, 18),
                  children: [
                    Text(
                      widget.goal.name,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 19,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      routes.length == 1
                          ? 'OSRM hat nur eine Strecke gefunden.'
                          : 'Standardkarte · OSRM',
                      style: const TextStyle(color: muted),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 152,
                      child: CustomPaint(
                        painter: _RouteSketch(routes, _selected),
                      ),
                    ),
                    const SizedBox(height: 12),
                    for (int i = 0; i < routes.length; i++)
                      _choice(routes[i], i, comparable, estimates?[i]),
                    if (_checking) ...[
                      const LinearProgressIndicator(),
                      const Text('Ampeldaten werden geprüft …'),
                    ] else if (d.live && routes.length > 1)
                      Text(
                        comparable
                            ? 'Schätzung für die erfassten Ampeln bei sofortiger Abfahrt. Grundlage sind aktuelle Schaltungen oder eigene Beobachtungen. Stau und weitere Ampeln können die Fahrt verändern.'
                            : 'Für einen fairen Vergleich der Stopps fehlen aktuelle oder ausreichend ähnliche Daten.',
                        style: const TextStyle(color: muted),
                      ),
                    const SizedBox(height: 10),
                    const Text(
                      'Streckenverlauf · Norden oben · © OpenStreetMap contributors',
                      style: TextStyle(color: muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 8,
                ),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _valid
                        ? () => Navigator.of(context).pop(routes[_selected])
                        : null,
                    icon: const Icon(Icons.navigation),
                    label: Text(
                      _valid
                          ? 'Route ${_selected + 1} starten'
                          : 'Im Stand mit GPS auswählen',
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}

/// Relative path shapes share the same scale for comparing alternatives.
/// Precompute points once, independent of GPS and incoming light updates.
class _RouteSketch extends CustomPainter {
  _RouteSketch(this.routes, this.selected);
  final List<DriveRoute> routes;
  final int selected;

  @override
  void paint(Canvas canvas, Size size) {
    final first = routes.first.points.first;
    final scale = math.cos(first.latitude * math.pi / 180);
    Offset local(LatLng p) => Offset(
      ((p.longitude - first.longitude + 540) % 360 - 180) * scale,
      first.latitude - p.latitude,
    );
    var bounds = Rect.zero;
    for (final r in routes) {
      for (final p in r.points) {
        bounds = bounds.expandToInclude(Rect.fromPoints(local(p), local(p)));
      }
    }
    final k = math.min(
      (size.width - 32) / math.max(.00001, bounds.width),
      (size.height - 32) / math.max(.00001, bounds.height),
    );
    Offset project(LatLng p) =>
        (local(p) - bounds.center) * k + size.center(Offset.zero);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(20)),
      Paint()..color = surface,
    );
    for (final i in [
      ...List.generate(routes.length, (i) => i).where((i) => i != selected),
      selected,
    ]) {
      final path = Path()
        ..addPolygon(routes[i].points.map(project).toList(), false);
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round
          ..strokeWidth = i == selected ? 5 : 3
          ..color = i == selected ? mint : muted,
      );
    }
    for (final p in [first, routes[selected].points.last]) {
      canvas.drawCircle(project(p), 8, Paint()..color = ink);
      canvas.drawCircle(
        project(p),
        5,
        Paint()..color = p == first ? Colors.white : gold,
      );
    }
  }

  @override
  bool shouldRepaint(_RouteSketch oldDelegate) =>
      oldDelegate.routes != routes || oldDelegate.selected != selected;
}
