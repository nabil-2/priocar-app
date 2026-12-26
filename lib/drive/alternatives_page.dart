import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import 'cameras.dart';
import 'design.dart';
import 'drive.dart';
import 'fuel.dart';
import 'fuel_search.dart';
import 'journey_planner.dart';
import 'route_fuel_stop.dart';
import 'signals.dart';
import 'lanes.dart';
import 'map.dart';
import 'route.dart';
import 'route_preview.dart';
import 'stop_comparison.dart';

/// Selecting an alternative is the only action that starts a journey. A
/// preview cannot mutate the current route or insert a destination visit.
class AlternativesPage extends StatefulWidget {
  const AlternativesPage(
    this.drive,
    this.origin,
    this.goal, {
    super.key,
    this.via = const [],
    this.draft,
  });
  final Drive drive;
  final LatLng origin;
  final Place goal;
  final List<Place> via;
  final JourneyDraft? draft;

  @override
  State<AlternativesPage> createState() => _AlternativesState();
}

class _AlternativesState extends State<AlternativesPage> {
  List<DriveRoute>? _routes;
  List<List<RouteLight>>? _lights;
  Map<int, History> _samples = const {};
  late final _original = d.route;
  late final _demo = d.demo;
  late LatLng _origin = widget.origin;
  bool get _near =>
      d.here != null && CameraIndex.distance(_origin, d.here!) <= 35;
  bool get _canRefresh =>
      !_cancelled &&
      d.canCompare &&
      identical(d.route, _original) &&
      d.demo == _demo &&
      d.here != null;
  bool get _valid =>
      _canRefresh &&
      (_near ||
          _original != null &&
              _routes != null &&
              _routes![_selected].passes(d.here!));
  String? _error;
  int _selected = 0;
  bool _manualChoice = false;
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
    _strip.dispose();
    super.dispose();
  }

  Future<void> _fuel(DriveRoute route) async {
    if (!_valid || !_near || widget.via.isNotEmpty) return;
    final via = await showFuelStops(
      context,
      d,
      _origin,
      widget.goal,
      route: route,
    );
    if (!mounted || !_valid || !_near || via == null) return;
    Navigator.of(context).pop(via);
  }

  Future<void> _tank() async {
    if (!_valid || !_near) return;
    final result = await chooseFuel(
      context,
      d,
      stops: [...widget.via, widget.goal],
      preview: true,
    );
    final trip = result?.trip;
    if (!mounted || !_valid || !_near || trip == null) return;
    if (d.registerChoice(trip.plan)) Navigator.pop(context, trip.plan.route);
  }

  int _revision = 0;
  void _refresh() {
    if (!_canRefresh) return;
    setState(() {
      _origin = d.here!;
      _routes = null;
      _lights = null;
      _samples = const {};
      _selected = 0;
      _manualChoice = false;
      _error = null;
    });
    unawaited(_load());
  }

  Future<void> _load() async {
    final revision = ++_revision;
    bool current() => mounted && revision == _revision;
    try {
      final choices = await d.compareRoutes(_origin, [
        ...widget.via,
        widget.goal,
      ], current: () => current() && _canRefresh);
      if (!current()) return;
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
        () => current() && _valid && d.live,
      );
      if (!current()) return;
      setState(() {
        if (_valid && d.live) {
          _samples = samples;
          _lights = lights;
          if (!_manualChoice &&
              !d.routePreferences.shortest &&
              !d.routing.avoidTunnels) {
            final stops = [
              for (final (i, option) in choices.indexed)
                estimateStops(
                  option,
                  lights[i],
                  d.now,
                  d.reports.stopProbability,
                  samples,
                ),
            ];
            if (StopEstimate.comparable(stops)) {
              // Break close ETA ties with signal evidence. Do not add a
              // second traffic-light penalty to the provider's ETA.
              final best = d.routing.estimate(choices.first);
              for (final (i, option) in choices.indexed) {
                if (d.routing.estimate(option) <= best + 45 &&
                    stops[i].expected + .5 < stops[_selected].expected) {
                  _selected = i;
                }
              }
            }
          }
        }
        _checking = false;
      });
    } catch (e) {
      if (!current()) return;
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
    final info = d.routing.info(route);
    final crossings = d.routing.crossings(route);
    final seconds = info?.seconds ?? route.seconds;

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
          onTap: () => _select(i),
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
                      if (seconds != null)
                        Text(
                          [
                            'Ankunft ${TimeOfDay.fromDateTime(d.now.toLocal().add(Duration(seconds: seconds.round()))).format(context)}',
                            info?.source ?? 'PrioCar',
                            if ((info?.delay ?? 0) > 30)
                              '+${(info!.delay! / 60).round()} Min.',
                            if (info?.google?.eco == true) 'Eco',
                          ].join(' · '),
                        ),
                      if (crossings.any((c) => c.name.isNotEmpty))
                        Text(
                          crossings
                              .map((c) => c.name)
                              .where((n) => n.isNotEmpty)
                              .toSet()
                              .take(2)
                              .join(' · '),
                        ),
                      if (d.routing.avoidTunnels && d.routing.hasTunnel(route))
                        Text(
                          'Enthält Tunnel',
                          style: TextStyle(color: context.gold),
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

  final _strip = ScrollController();
  static const _optionWidth = 104.0;

  void _select(int i) {
    _manualChoice = true;
    if (i == _selected) return;
    setState(() => _selected = i);
    if (_strip.hasClients) {
      final viewport = _strip.position;
      final center = (i + .5) * _optionWidth - viewport.viewportDimension / 2;
      _strip.animateTo(
        center.clamp(0, viewport.maxScrollExtent),
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Widget _compact(DriveRoute route, int i) {
    final active = i == _selected;
    final seconds = d.routing.info(route)?.seconds ?? route.seconds;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Semantics(
        selected: active,
        button: true,
        label: 'Route ${i + 1}',
        child: Material(
          color: active
              ? context.accent.withValues(alpha: .13)
              : context.surface,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _select(i),
            child: SizedBox(
              height: 60,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        seconds == null
                            ? 'Route ${i + 1}'
                            : '${math.max(1, (seconds / 60).round())} min',
                        style: TextStyle(
                          color: active ? context.accent : context.primaryText,
                          fontSize: 19,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        meters(route.totalMeters),
                        style: TextStyle(color: context.muted, fontSize: 14),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _summary(List<DriveRoute> routes) {
    final options = [
      for (final (i, route) in routes.indexed) _compact(route, i),
    ];
    if (options.length <= 3) {
      return Row(
        children: [for (final option in options) Expanded(child: option)],
      );
    }
    // A multi-stop comparison can include choices for each individual leg.
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      controller: _strip,
      child: Row(
        children: [
          for (final option in options)
            SizedBox(width: _optionWidth, child: option),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: d,
    builder: (context, _) {
      final routes = _routes;
      if (routes == null) {
        return Scaffold(
          appBar: AppBar(title: const Text('Routen vergleichen')),
          body: Center(
            child: _error == null
                ? const CircularProgressIndicator()
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        Text(_error!),
                        if (_canRefresh)
                          TextButton.icon(
                            icon: const Icon(Icons.refresh),
                            label: const Text('Erneut versuchen'),
                            onPressed: _refresh,
                          ),
                      ],
                    ),
                  ),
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
      final choices = <Widget>[
        if (_valid &&
            _near &&
            widget.via.isEmpty &&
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
        if (_valid &&
            _near &&
            !d.demo &&
            widget.via.length < 8 &&
            !routes[_selected].offline)
          OutlinedButton.icon(
            onPressed: _tank,
            icon: const Icon(Icons.local_gas_station_outlined),
            label: const Text('Tankstopp hinzufügen'),
          ),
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

      return RoutePreview(
        drive: d,
        routes: routes,
        origin: _origin,
        stops: [...widget.via, widget.goal],
        draft: widget.draft,
        selected: _selected,
        onSelected: _select,
        startLabel: _valid
            ? 'Route ${_selected + 1} starten'
            : 'Routen aktualisieren',
        refresh: !_valid,
        onStart: _valid
            ? () => Navigator.of(context).pop(routes[_selected])
            : _canRefresh
            ? _refresh
            : null,
        compact: _summary(routes),
        details: [
          ...choices,
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              '${routes.first.offline ? 'BRouter' : d.routePreferences.router} · © OpenStreetMap contributors',
              style: TextStyle(color: context.muted, fontSize: 12),
            ),
          ),
        ],
      );
    },
  );
}
