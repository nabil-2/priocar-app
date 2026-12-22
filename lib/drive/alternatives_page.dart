import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import 'cameras.dart';
import 'design.dart';
import 'drive.dart';
import 'signals.dart';
import 'lanes.dart';
import 'map.dart';
import 'route.dart';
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
      if (choices.isEmpty) {
        setState(() => _error = 'Keine Route zu diesem Ziel gefunden.');
        return;
      }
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
        ? null
        : '${math.max(1, (seconds / 60).round())} min';
    return Semantics(
      selected: active,
      button: true,
      child: Ink(
        color: active ? context.raisedSurface : context.surface,
        child: InkWell(
          onTap: () => setState(() => _selected = i),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Icon(
                  active ? Icons.radio_button_checked : Icons.radio_button_off,
                  color: active ? context.accent : context.muted,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 12,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            duration ?? distance,
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w600,
                              color: active
                                  ? context.accent
                                  : context.primaryText,
                            ),
                          ),
                          if (duration != null)
                            Text(
                              distance,
                              style: const TextStyle(fontSize: 16),
                            ),
                        ],
                      ),
                      Text(
                        'Route ${i + 1}${via.isEmpty ? '' : ' · über $via'}',
                        style: TextStyle(color: context.muted),
                      ),
                      if (stats != null && d.live && stats.known > 0) ...[
                        const SizedBox(height: 4),
                        if (comparable)
                          Text(
                            'Etwa ${stats.expected.round()} ${stats.expected.round() == 1 ? 'Ampelstopp' : 'Ampelstopps'}',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: context.accent,
                            ),
                          ),
                        Text(
                          '${stats.seen} von ${stats.known} Ampeln auswertbar',
                          style: TextStyle(fontSize: 13, color: context.muted),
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
                  : SingleChildScrollView(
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
          final size = MediaQuery.sizeOf(context);
          final wide = size.width >= 680 && size.width > size.height;
          final sketch = <Widget>[
            Text(
              widget.goal.name,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 10),
            Semantics(
              image: true,
              label: 'Streckenverlauf von Route ${_selected + 1} hervorgehoben',
              child: SizedBox(
                height: (size.height * (wide ? .34 : .19)).clamp(112.0, 200.0),
                child: CustomPaint(
                  painter: _RouteSketch(routes, _selected, (
                    background: context.surface,
                    active: context.accent,
                    other: context.muted,
                    outline: context.ink,
                    start: context.primaryText,
                    end: context.gold,
                  )),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              routes.first.offline
                  ? 'Norden oben · BRouter · © OpenStreetMap contributors'
                  : 'Norden oben · OSRM · © OpenStreetMap contributors',
              style: TextStyle(color: context.muted, fontSize: 12),
            ),
            const SizedBox(height: 12),
          ];
          final choices = <Widget>[
            GroupPanel(
              children: [
                for (int i = 0; i < routes.length; i++) ...[
                  if (i > 0) const Divider(),
                  _choice(routes[i], i, comparable, estimates?[i]),
                ],
              ],
            ),
            const SizedBox(height: 12),
            if (routes.length == 1)
              Text(
                routes.first.offline
                    ? 'Offline ist eine Route verfügbar.'
                    : 'OSRM hat nur eine Strecke gefunden.',
                style: TextStyle(color: context.muted),
              )
            else if (_checking) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 8),
              const Text('Ampeldaten werden geprüft …'),
            ] else if (d.live && _valid)
              if (comparable)
                ExpansionTile(
                  title: const Text('Geschätzte Ampelstopps'),
                  subtitle: const Text(
                    'Bei sofortiger Abfahrt an den erfassten Ampeln',
                  ),
                  childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  children: [
                    Text(
                      'PrioCar nutzt aktuelle Schaltungen oder eigene Beobachtungen. Stau und weitere Ampeln können die Fahrt verändern.',
                      style: TextStyle(color: context.muted),
                    ),
                  ],
                )
              else
                Text(
                  'Für den Vergleich der Stopps fehlen passende Ampeldaten.',
                  style: TextStyle(color: context.muted),
                ),
          ];
          const padding = EdgeInsets.fromLTRB(16, 8, 16, 16);
          return Column(
            children: [
              Expanded(
                child: wide
                    ? Row(
                        children: [
                          Expanded(
                            child: ListView(
                              primary: false,
                              padding: padding,
                              children: sketch,
                            ),
                          ),
                          Expanded(
                            child: ListView(
                              primary: false,
                              padding: padding,
                              children: choices,
                            ),
                          ),
                        ],
                      )
                    : ListView(
                        padding: padding,
                        children: [...sketch, ...choices],
                      ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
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
                      textAlign: TextAlign.center,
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
class _RouteSketch extends CustomPainter {
  _RouteSketch(this.routes, this.selected, this.colors);
  final List<DriveRoute> routes;
  final int selected;
  final ({
    Color background,
    Color active,
    Color other,
    Color outline,
    Color start,
    Color end,
  })
  colors;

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
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(18)),
      Paint()..color = colors.background,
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
          ..color = i == selected ? colors.active : colors.other,
      );
    }
    for (final p in [first, routes[selected].points.last]) {
      canvas.drawCircle(project(p), 8, Paint()..color = colors.outline);
      canvas.drawCircle(
        project(p),
        5,
        Paint()..color = p == first ? colors.start : colors.end,
      );
    }
  }

  @override
  bool shouldRepaint(_RouteSketch oldDelegate) =>
      oldDelegate.routes != routes ||
      oldDelegate.selected != selected ||
      oldDelegate.colors != colors;
}
