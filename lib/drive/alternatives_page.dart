import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import 'cameras.dart';
import 'design.dart';
import 'drive.dart';
import 'fuel.dart';
import 'route_fuel_stop.dart';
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

  Future<void> _fuel(DriveRoute route) async {
    if (!_valid) return;
    final via = await showFuelStops(
      context,
      d,
      widget.origin,
      widget.goal,
      route: route,
    );
    if (!mounted || !_valid || via == null) return;
    Navigator.of(context).pop(via);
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
                  )),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              routes.first.offline
                  ? 'Norden oben · BRouter · © OpenStreetMap contributors'
                  : 'Norden oben · ${d.routePreferences.router} · © OpenStreetMap contributors',
              style: TextStyle(color: context.muted, fontSize: 12),
            ),
            const SizedBox(height: 12),
          ];
          final choices = <Widget>[
            if (_valid &&
                !d.demo &&
                needsFuelStop(
                  d.vehicleRangeMeters,
                  routes[_selected].totalMeters,
                )) ...[
              GroupPanel(
                children: [
                  ListTile(
                    leading: Icon(Icons.route_outlined, color: context.gold),
                    title: const Text('Reichweite knapp'),
                    subtitle: const Text('Stopp entlang der Route planen'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _fuel(routes[_selected]),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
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
                    : '${d.routePreferences.router} hat nur eine Strecke gefunden.',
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
                          : 'Mit aktuellem Standort erneut auswählen',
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
  final ({Color background, Color active, Color other}) colors;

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
    // Reserve room above every possible endpoint so switching routes never
    // moves the sketch. The finish flag extends 27 dp above its coordinate.
    final area = Rect.fromLTRB(20, 34, size.width - 20, size.height - 14);
    final k = math.min(
      area.width / math.max(.00001, bounds.width),
      area.height / math.max(.00001, bounds.height),
    );
    Offset project(LatLng p) => (local(p) - bounds.center) * k + area.center;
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
    final points = routes[selected].points;
    final start = project(points.first);
    canvas.drawCircle(start, 8.5, Paint()..color = const Color(0x40082340));
    canvas.drawCircle(start, 7.5, Paint()..color = Colors.white);
    canvas.drawCircle(start, 5.3, Paint()..color = const Color(0xff146ef2));
    _finish(canvas, project(points.last));
  }

  void _finish(Canvas canvas, Offset tip) {
    canvas.save();
    canvas.translate(tip.dx, tip.dy);
    final pin = Path()
      ..moveTo(0, 0)
      ..lineTo(-4.2, -5.3)
      ..quadraticBezierTo(-11, -6, -11, -13)
      ..lineTo(-11, -19)
      ..quadraticBezierTo(-11, -27, -3, -27)
      ..lineTo(3, -27)
      ..quadraticBezierTo(11, -27, 11, -19)
      ..lineTo(11, -13)
      ..quadraticBezierTo(11, -6, 4.2, -5.3)
      ..close();
    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 5
      ..color = const Color(0x40082340);
    canvas.drawPath(pin, rim);
    canvas.drawPath(
      pin,
      rim
        ..strokeWidth = 3
        ..color = Colors.white,
    );
    const red = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0xffff4955), Color(0xffce1640)],
    );
    canvas.drawPath(pin, Paint()..shader = red.createShader(pin.getBounds()));
    canvas.drawLine(
      const Offset(-4.5, -21.5),
      const Offset(-4.5, -10.5),
      rim
        ..strokeWidth = 1.7
        ..strokeCap = StrokeCap.round,
    );
    final flag = Path()
      ..moveTo(-4.5, -21.6)
      ..cubicTo(-1, -24, 1.6, -19.8, 5.4, -22)
      ..lineTo(5.4, -15.1)
      ..cubicTo(1.6, -12.9, -1, -17.1, -4.5, -14.7)
      ..close();
    canvas.drawPath(flag, Paint()..color = Colors.white);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RouteSketch oldDelegate) =>
      oldDelegate.routes != routes ||
      oldDelegate.selected != selected ||
      oldDelegate.colors != colors;
}
