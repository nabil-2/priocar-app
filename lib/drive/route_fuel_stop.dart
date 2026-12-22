import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import 'cameras.dart';
import 'design.dart';
import 'drive.dart';
import 'fuel.dart';
import 'map.dart' show meters;
import 'route.dart';

/// Returns only a route explicitly accepted by the user. The caller retains
/// ownership of navigation, the destination and the visit count.
Future<DriveRoute?> showFuelStops(
  BuildContext context,
  Drive drive,
  LatLng origin,
  Place goal, {
  DriveRoute? route,
  bool warn = false,
}) => Navigator.of(context).push<DriveRoute>(
  MaterialPageRoute(
    builder: (_) => _FuelPage(drive, origin, goal, route, warn),
  ),
);

class _FuelPage extends StatefulWidget {
  const _FuelPage(this.drive, this.origin, this.goal, this.route, this.warn);
  final Drive drive;
  final LatLng origin;
  final Place goal;
  final DriveRoute? route;
  final bool warn;
  @override
  State<_FuelPage> createState() => _FuelState();
}

class _FuelState extends State<_FuelPage> {
  Drive get d => widget.drive;
  late final _original = d.route;
  late final bool _active =
      _original != null && identical(_original, widget.route);
  DriveRoute? _route;
  double _meters = 0;
  List<LatLng> _points = const [];
  bool _busy = false;
  String? _error;
  bool? _electric;
  List<FuelCandidate>? _stations;
  ({DriveRoute route, double toStop})? _via;
  Place? _stop;

  bool get _valid =>
      mounted &&
      (widget.warn && widget.route != null
          ? d.readyForRoute && d.visible && d.parked && d.speedKnown
          : d.canCompare) &&
      !d.demo &&
      identical(_original, d.route) &&
      d.here != null &&
      CameraIndex.distance(widget.origin, d.here!) <= 35 &&
      (!_active || d.progress?.offRoute == false);
  bool get _offline => d.offlineMode || _route?.offline == true;
  double? get _range => d.vehicleRangeMeters;
  bool get _allowed {
    final range = _range;
    return _valid &&
        !_offline &&
        range != null &&
        range > 0 &&
        needsFuelStop(range, _meters);
  }

  @override
  void initState() {
    super.initState();
    if (!_valid) return;
    if (widget.route case final route?) {
      _use(route);
    } else if (_range != null) {
      _load();
    }
  }

  void _use(DriveRoute route) {
    _route = route;
    _meters = _active ? d.progress!.meters : route.totalMeters;
    _points = _active ? List.of(d.progress!.remaining) : route.points;
  }

  Future<void> _load() async {
    if (!_valid || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await d.services.directions(
        widget.origin,
        widget.goal.point,
      );
      if (_valid) _use(result);
    } catch (e) {
      _error = e is RouteException
          ? e.message
          : 'Route derzeit nicht verfügbar.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _find(bool electric) async {
    final range = _range;
    if (!_allowed || _busy || range == null) return;
    setState(() {
      _busy = true;
      _electric = electric;
      _stations = null;
      _stop = null;
      _via = null;
      _error = null;
    });
    try {
      final plan = FuelPlan(_points, _meters, range);
      final hits = await d.services.stations(plan.center, electric: electric);
      if (!_allowed) return;
      final current = _range;
      if (current != null) {
        _stations =
            (current == range ? plan : FuelPlan(_points, _meters, current))
                .nearby(hits);
      }
    } catch (e) {
      _error = e is RouteException
          ? e.message
          : 'Stationssuche fehlgeschlagen.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _check(Place station) async {
    if (!_allowed || _busy) return;
    setState(() {
      _busy = true;
      _stop = station;
      _error = null;
      _via = null;
    });
    try {
      final result = await d.services.viaStation(
        widget.origin,
        station,
        widget.goal.point,
        electric: _electric!,
      );
      if (_allowed) _via = result;
    } catch (e) {
      _error = e is RouteException
          ? e.message
          : 'Route über diese Station nicht verfügbar.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _search(bool electric) => OutlinedButton.icon(
    onPressed: _busy ? null : () => _find(electric),
    icon: Icon(
      electric ? Icons.ev_station_outlined : Icons.local_gas_station_outlined,
    ),
    label: Text(electric ? 'Ladepunkte suchen' : 'Tankstellen suchen'),
  );

  List<Widget> _details(double range) {
    final muted = TextStyle(color: context.muted);
    final via = _via;
    final stations = _stations;
    final short = needsFuelStop(range, _meters);
    final kind = d.vehicleElectric;
    final compatible = kind == null || kind == _electric;
    return [
      GroupPanel(
        children: [
          ListTile(
            leading: Icon(
              Icons.route_outlined,
              color: short ? context.gold : context.accent,
            ),
            title: Text('${meters(range)} Reichweite'),
            subtitle: Text('${meters(_meters)} bis zum Ziel'),
          ),
        ],
      ),
      const SizedBox(height: 12),
      if (!short)
        Text(
          'Die gemeldete Reichweite lässt mindestens ${meters(fuelReserve(_meters))} Reserve. Sie kann sich ändern.',
        )
      else if (range == 0)
        const Text(
          'Das Fahrzeug meldet 0 km. Vor der Abfahrt tanken oder laden.',
        )
      else ...[
        Text(
          range <= _meters
              ? 'Reichweite bis zum Ziel zu knapp.'
              : 'Weniger als ${meters(fuelReserve(_meters))} Reserve. Einen Stopp einplanen.',
        ),
        const SizedBox(height: 10),
        if (_offline)
          Text(
            'Die Stationssuche benötigt Internet. Die Offline-Route bleibt unverändert.',
            style: muted,
          )
        else ...[
          Text(
            'Die Suche sendet einen grob gerundeten Punkt der Strecke an Photon. Die Auswahl einer Station sendet Start, Stopp und Ziel an ${d.routePreferences.router}.',
            style: muted,
          ),
          const SizedBox(height: 8),
          if (kind != true) _search(false),
          if (kind != false) _search(true),
          if (stations != null && compatible) ...[
            SectionLabel(_electric == true ? 'Ladepunkte' : 'Tankstellen'),
            if (stations.isEmpty)
              const Text(
                'Im Suchbereich wurde keine passende Station nahe der Route gefunden.',
              )
            else ...[
              Text(
                'Abstand zur Route in Luftlinie. Zufahrt, Öffnung und ${_electric == true ? 'Stecker' : 'Kraftstoff'} vorab prüfen.',
                style: muted,
              ),
              const SizedBox(height: 8),
              GroupPanel(
                children: [
                  for (final s in stations) ...[
                    if (s != stations.first) const Divider(),
                    ListTile(
                      selected: _stop == s.place,
                      title: Text(s.place.name),
                      subtitle: Text(
                        'Bei km ${(s.along / 1000).toStringAsFixed(1).replaceFirst('.', ',')} · ${meters(s.offset)} abseits',
                      ),
                      trailing: const Icon(Icons.route_outlined),
                      onTap: _busy ? null : () => _check(s.place),
                    ),
                    if (_stop == s.place && via != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        child: _offer(via, range),
                      ),
                  ],
                ],
              ),
            ],
            const SizedBox(height: 12),
            Text('Photon · © OpenStreetMap contributors', style: muted),
          ],
        ],
      ],
    ];
  }

  Widget _offer(({DriveRoute route, double toStop}) via, double range) {
    if (via.toStop >= range) {
      return const Text('Die berechnete Strecke bis zum Stopp ist zu lang.');
    }
    final extra = via.route.totalMeters - _meters;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (extra >= 1)
          Text(
            '${meters(extra)} Umweg',
            style: TextStyle(
              color: extra >= 5000 ? context.gold : null,
              fontWeight: FontWeight.w600,
            ),
          ),
        Text(
          '${meters(via.toStop)} bis zum Stopp · ${meters(via.route.totalMeters)} insgesamt',
        ),
        if (via.route.seconds case final seconds?)
          Text('Ca. ${(seconds / 60).ceil()} min ohne Aufenthalt'),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: () {
            if (_allowed &&
                via.toStop < (_range ?? 0) &&
                (d.vehicleElectric == null || d.vehicleElectric == _electric)) {
              Navigator.of(context).pop(via.route);
            }
          },
          child: const Text('Route mit Stopp starten'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.warn ? 'Reichweite knapp' : 'Stopp planen'),
    ),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: d,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              widget.goal.name,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            if (!_valid)
              const Text('Im Stand mit aktuellem GPS erneut planen.')
            else if (_range case final range?) ...[
              if (_route != null) ..._details(range),
              if (_busy) const LinearProgressIndicator(),
              if (_error case final error?) ...[
                const SizedBox(height: 8),
                Text(error, style: TextStyle(color: context.gold)),
              ],
              if (_route == null && !_busy)
                OutlinedButton(
                  onPressed: _load,
                  child: const Text('Route prüfen'),
                ),
            ] else
              const Text('Keine aktuelle Reichweite vom Fahrzeug.'),
            if (widget.warn && widget.route != null) ...[
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: _valid && !_busy
                    ? () {
                        if (_valid) Navigator.of(context).pop(widget.route);
                      }
                    : null,
                child: const Text('Direkt starten'),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Abbrechen'),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
