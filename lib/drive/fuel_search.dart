import 'dart:async';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import 'design.dart';
import 'drive.dart';
import 'fuel_budget.dart';
import 'fuel_key.dart';
import 'fuel_map.dart';
import 'fuel_prices.dart';
import 'fuel_trip.dart';
import 'map.dart' show meters;
import 'route.dart';

typedef FuelChoice = ({Place place, int index, FuelTrip? trip});

/// Empty stops select a destination. Editing returns a single new visit.
/// Navigation returns the whole, explicitly confirmed itinerary.
Future<FuelChoice?> chooseFuel(
  BuildContext context,
  Drive drive, {
  List<Place> stops = const [],
  LatLng? from,
  bool navigating = false,
  bool preview = false,
  bool Function()? rangeReviewActive,
}) async {
  if (drive.demo ||
      stops.length >= 9 ||
      (navigating || preview) && stops.isEmpty) {
    return null;
  }
  final journey = FuelJourney(
    drive,
    stops,
    from: from,
    navigating: navigating,
    preview: preview,
  );
  final selected = await Navigator.push<FuelChoice>(
    context,
    MaterialPageRoute(builder: (_) => _FuelSearch(journey, rangeReviewActive)),
  );
  if (!context.mounted ||
      selected == null ||
      ModalRoute.isCurrentOf(context) != true) {
    return null;
  }
  if (rangeReviewActive?.call() == false) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Reichweite oder Fahrt geändert. Bitte erneut prüfen.'),
      ),
    );
    return null;
  }
  if (journey.current &&
      (!journey.needsRoute ||
          selected.trip != null &&
              journey.accepts(selected.trip!) &&
              selected.trip!.reachable(drive.vehicleRangeMeters))) {
    return selected;
  }
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      content: Text('Fahrt geändert. Bitte Tankstelle erneut auswählen.'),
    ),
  );
  return null;
}

Future<void> addFuelStop(BuildContext context, Drive drive) async {
  if (!drive.canCompare || drive.route == null || drive.destination == null) {
    return;
  }
  final choice = await chooseFuel(
    context,
    drive,
    stops: drive.remainingStops,
    navigating: true,
  );
  final trip = choice?.trip;
  if (!context.mounted || trip == null) return;
  final problem = await drive.startPlan(trip.plan, countStart: false);
  if (context.mounted && problem != null) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(problem)));
  }
}

class _FuelSearch extends StatefulWidget {
  const _FuelSearch(this.journey, this.rangeReviewActive);
  final FuelJourney journey;
  final bool Function()? rangeReviewActive;
  @override
  State<_FuelSearch> createState() => _FuelSearchState();
}

class _FuelSearchState extends State<_FuelSearch> {
  FuelJourney get journey => widget.journey;
  Drive get d => journey.drive;
  bool get _stop => journey.stops.isNotEmpty;
  late LatLng _center =
      journey.origin ?? journey.stops.firstOrNull?.point ?? hamburg;
  final _map = GlobalKey<FuelMapState>();
  final _list = ScrollController();
  final _detailKey = GlobalKey();
  late FuelGrade _grade = d.routing.engine == 'DIESEL'
      ? FuelGrade.diesel
      : FuelGrade.e5;
  double _radius = 4;
  bool? _saved;
  bool _busy = false, _loading = true, _checking = false;
  String? _error;
  FuelResults? _results;
  Timer? _expiry;
  int _area = 0, _first = 0, _index = 0;
  int? _selected;
  final _trips = <int, FuelTrip>{};
  FuelBudget? _budget;
  bool _advantage = false;
  bool get _priced => _results?.received != null;
  bool get _old => _results?.stale(d.now) ?? false;
  bool get _blocked => _busy || _checking || _loading;
  bool get _active =>
      mounted &&
      journey.current &&
      widget.rangeReviewActive?.call() != false &&
      d.visible &&
      !d.offlineMode &&
      ModalRoute.isCurrentOf(context) == true;

  @override
  void initState() {
    super.initState();
    unawaited(_status());
  }

  @override
  void dispose() {
    _expiry?.cancel();
    _list.dispose();
    super.dispose();
  }

  Future<void> _status() async {
    try {
      final saved = await FuelPrices.status();
      if (mounted) setState(() => _saved = saved);
    } on RouteException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _reset() {
    _expiry?.cancel();
    _first += (_results?.stations.length ?? 0) + 1;
    _selected = null;
    _trips.clear();
    _advantage = false;
    _results = null;
    _error = null;
  }

  Future<void> _key() async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => FuelKeyPage(d, _saved)),
    );
    if (!mounted || changed == null) return;
    setState(() {
      _reset();
      _saved = changed;
    });
    _top();
  }

  void _top() {
    if (_list.hasClients) _list.jumpTo(0);
  }

  Future<void> _search(bool prices) async {
    if (_blocked || !_active) return;
    final area = _area;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final point = await _map.currentState?.center();
      if (!_active || area != _area) return;
      if (point == null) {
        throw const RouteException('Warte, bis die Karte stillsteht.');
      }
      final results = prices
          ? await FuelPrices.list(point, _radius, () => d.now)
          : FuelResults([
              for (final place in await d.services.stations(
                point,
                electric: false,
              ))
                FuelStation(place),
            ], point);
      if (!_active || area != _area) return;
      setState(() {
        _reset();
        _results = results;
        _center = point;
      });
      if (prices) {
        _expiry = Timer(FuelResults.lifetime, () {
          if (mounted && identical(_results, results)) {
            setState(() {
              results.expire();
              _advantage = false;
            });
          }
        });
      }
      _top();
    } catch (e) {
      if (_active && area == _area) {
        setState(() {
          _error = e is RouteException
              ? e.message
              : 'Stationssuche fehlgeschlagen.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  FuelStation _station(int id) => _results!.stations[id - _first];

  void _select(int id, {bool focus = false}) {
    if (_blocked || !_active) return;
    setState(() {
      _selected = id;
      _error = null;
    });
    if (focus) _map.currentState?.move(_station(id).place.point);
    _top();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final card = _detailKey.currentContext;
      if (mounted && card != null && id == _selected) {
        Scrollable.ensureVisible(card);
      }
    });
  }

  Future<void> _check(int id) async {
    if (_blocked || !journey.canCheck || !_active) return;
    setState(() {
      _checking = true;
      _error = null;
    });
    bool active() => _active && id == _selected;
    try {
      final trip = await journey.check(
        _station(id).place.asFuelStop(),
        _index,
        active,
      );
      if (active()) setState(() => _trips[id] = trip);
    } catch (e) {
      if (active()) {
        setState(
          () => _error = e is RouteException
              ? e.message
              : 'Umweg nicht verfügbar.',
        );
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _compare() async {
    final budget = await showDialog<FuelBudget>(
      context: context,
      builder: (_) => FuelBudgetDialog(d, _budget),
    );
    if (mounted && budget != null) {
      setState(() {
        _budget = budget;
        _advantage = false;
      });
    }
  }

  double? _cost(int id) {
    final trip = _trips[id];
    if (trip == null || _old || !journey.accepts(trip)) return null;
    return _budget?.cost(
      _station(id).prices[_grade],
      trip.extraMeters,
      trip.extraSeconds,
    );
  }

  bool _show(int id) {
    if (!_advantage || _old || !journey.canCheck) return true;
    final cost = _cost(id);
    return cost != null && cost < _budget!.replacement * _budget!.litres;
  }

  void _accept(int id) {
    if (!_active || _blocked || !_show(id)) return;
    final trip = _trips[id];
    if (journey.needsRoute &&
        (trip == null ||
            !journey.accepts(trip) ||
            !trip.reachable(d.vehicleRangeMeters))) {
      return;
    }
    Navigator.pop<FuelChoice>(context, (
      place: _stop ? _station(id).place.asFuelStop() : _station(id).place,
      index: _index,
      trip: trip,
    ));
  }

  String _price(int id) => _old ? '–' : _station(id).label(_grade);
  String _time(DateTime at) =>
      MaterialLocalizations.of(context).formatTimeOfDay(
        TimeOfDay.fromDateTime(at.toLocal()),
        alwaysUse24HourFormat: true,
      );
  String _info(int id) {
    final results = _results!;
    final station = _station(id);
    final open = switch (_old ? null : station.open) {
      true => 'Bei Abruf geöffnet',
      false => 'Bei Abruf geschlossen',
      null => 'Öffnung unbekannt',
    };
    return '$open · ${meters(results.distance(station))} Luftlinie zur Suchmitte';
  }

  Widget _controls() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_saved == true || _priced)
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              SegmentedButton<FuelGrade>(
                showSelectedIcon: false,
                segments: [
                  for (final grade in FuelGrade.values)
                    ButtonSegment(value: grade, label: Text(grade.label)),
                ],
                selected: {_grade},
                onSelectionChanged: (v) => setState(() {
                  _grade = v.single;
                  _advantage = false;
                }),
              ),
              const SizedBox(width: 8),
              const Text('€/l'),
            ],
          ),
        ),
      Wrap(
        spacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          FilledButton.icon(
            onPressed: _blocked || d.offlineMode
                ? null
                : () => _search(_saved == true),
            icon: const Icon(Icons.search),
            label: const Text('Hier suchen'),
          ),
          if (_saved == true)
            DropdownButton<double>(
              value: _radius,
              items: [
                for (final km in [2, 4, 10, 25])
                  DropdownMenuItem(
                    value: km.toDouble(),
                    child: Text('$km km Radius'),
                  ),
              ],
              onChanged: _blocked ? null : (v) => setState(() => _radius = v!),
            )
          else
            TextButton(
              onPressed: _blocked ? null : _key,
              child: const Text('Preise einrichten'),
            ),
        ],
      ),
      if (d.offlineMode)
        const Text('Für die Stationssuche wird Internet benötigt.')
      else if (_saved == true)
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Tankerkönig · max. 1× pro Minute',
              style: TextStyle(color: context.muted),
            ),
            TextButton(
              onPressed: _blocked ? null : () => _search(false),
              child: const Text('Ohne Preise · Photon'),
            ),
          ],
        )
      else
        Text(
          'Ohne Preise · Photon erhält die gerundete Kartenmitte.',
          style: TextStyle(color: context.muted),
        ),
      if (_results == null)
        Text(
          'Karte verschieben und um das Kreuz suchen.\n${_coordinates(_center)}',
        )
      else if (_center != _results!.center)
        Text('Kartenmitte · ${_coordinates(_center)}'),
      if (_blocked) const LinearProgressIndicator(),
      if (_error case final message?)
        Text(message, style: TextStyle(color: context.gold)),
    ],
  );

  String _coordinates(LatLng p) =>
      '${p.latitude.toStringAsFixed(4)}°, ${p.longitude.toStringAsFixed(4)}°';

  Widget _source(FuelResults results) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (results.received case final at?) ...[
        Wrap(
          children: [
            TextButton(
              onPressed: () => fuelLink(context, fuelProvider),
              child: const Text('Tankerkönig · MTS-K'),
            ),
            TextButton(
              onPressed: () => fuelLink(context, fuelLicence),
              child: const Text('CC BY 4.0'),
            ),
          ],
        ),
        Text('Abruf ${_time(at)} · Preisstand unbekannt'),
        if (_old)
          Text(
            'Abruf veraltet. Preise und Öffnung erneut prüfen.',
            style: TextStyle(color: context.gold),
          ),
      ] else
        const Text('Photon · © OpenStreetMap contributors'),
      Text(
        'Letzte Suche · ${_coordinates(results.center)}${_priced ? ' · ${results.radius!.round()} km' : ''}',
      ),
    ],
  );

  List<Widget> _detail(int id) {
    final station = _station(id);
    final cached = _trips[id];
    final trip = cached != null && journey.accepts(cached) ? cached : null;
    final range = journey.custom ? null : d.vehicleRangeMeters;
    final price = _price(id);
    final canStart = trip != null && trip.reachable(range);
    return [
      Card(
        key: _detailKey,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                station.place.name,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              if (_priced)
                Text(
                  '${_grade.label} · ${price == '–' ? 'Preis unbekannt' : '$price €/l'}',
                  style: TextStyle(
                    color: context.accent,
                    fontWeight: FontWeight.w700,
                    fontSize: 18,
                  ),
                ),
              Text(_info(id)),
              if (_priced)
                Text(
                  'Tankerkönig · MTS-K · Abruf ${_time(_results!.received!)}${_old ? ' · veraltet' : ''}',
                  style: TextStyle(color: context.muted),
                ),
              if (_stop) ...[
                if (journey.stops.length > 1)
                  DropdownButton<int>(
                    isExpanded: true,
                    value: _index,
                    items: [
                      for (final (i, stop) in journey.stops.indexed)
                        DropdownMenuItem(
                          value: i,
                          child: Text(
                            'Vor ${i + 1} · ${stop.name}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: _blocked
                        ? null
                        : (v) => setState(() {
                            _index = v!;
                            _advantage = false;
                            _trips.clear();
                            _error = null;
                          }),
                  )
                else
                  Text('Vor ${journey.stops.last.name}'),
                if (!journey.canCheck) ...[
                  Text(
                    journey.preview
                        ? 'Ausgangspunkt geändert. Route erneut aufrufen.'
                        : 'Umweg unbekannt. Start oder Standort prüfen.',
                  ),
                  if (journey.canRefresh)
                    OutlinedButton(
                      onPressed: _blocked
                          ? null
                          : () => setState(() {
                              journey.refreshOrigin();
                              _trips.clear();
                              _error = null;
                              _advantage = false;
                            }),
                      child: const Text('Standort aktualisieren'),
                    ),
                ] else if (trip == null) ...[
                  Text(
                    'Umweg unbekannt. Zur Prüfung gehen Start, Station, alle Stopps und Ziel an ${d.routePreferences.router}.',
                    style: TextStyle(color: context.muted),
                  ),
                  OutlinedButton(
                    onPressed: _blocked ? null : () => _check(id),
                    child: const Text('Umweg prüfen'),
                  ),
                ] else ...[
                  Text(
                    '${meters(trip.toStop)} Fahrstrecke bis zur Station · ${meters(trip.extraMeters)} Umweg'
                    '${trip.extraSeconds == null ? '' : ' · +${(trip.extraSeconds! / 60).ceil()} Min. ohne Aufenthalt'}',
                  ),
                  if (range == null)
                    const Text('Reichweite unbekannt. Vor der Fahrt prüfen.')
                  else if (!canStart)
                    Text(
                      'Gemeldete Reichweite zu knapp.',
                      style: TextStyle(color: context.gold),
                    )
                  else
                    Text('Gemeldete Reichweite · ${meters(range)}'),
                  if (_priced && !_old) ...[
                    if (_cost(id) case final cost?)
                      Text(
                        'Tankfüllung und Umweg ca. ${euro(cost)} · Vergleich ohne Umweg ${euro(_budget!.replacement * _budget!.litres)}',
                      ),
                    TextButton(
                      onPressed: _compare,
                      child: const Text('Tankkosten vergleichen'),
                    ),
                  ],
                ],
              ],
              const SizedBox(height: 8),
              FilledButton(
                onPressed: _blocked || journey.needsRoute && !canStart
                    ? null
                    : () => _accept(id),
                child: Text(
                  !_stop
                      ? 'Als Ziel auswählen'
                      : journey.needsRoute
                      ? 'Route mit Tankstopp übernehmen'
                      : 'Als Zwischenstopp einfügen',
                ),
              ),
            ],
          ),
        ),
      ),
    ];
  }

  Widget _panel(List<int> ids) {
    final results = _results;
    final selected = _selected;
    return ListView.builder(
      controller: _list,
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 16),
      itemCount: 1 + ids.length,
      itemBuilder: (_, i) {
        if (i == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _controls(),
              if (results != null) ...[
                _source(results),
                if (_budget != null && _priced && !_old && journey.canCheck)
                  SwitchListTile(
                    value: _advantage,
                    title: const Text('Nur geprüfte Stopps mit Preisvorteil'),
                    onChanged: _blocked
                        ? null
                        : (v) => setState(() => _advantage = v),
                  ),
                if (selected != null && ids.contains(selected))
                  ..._detail(selected),
                const SizedBox(height: 10),
                Text(
                  ids.isEmpty
                      ? 'Keine passenden Tankstellen gefunden.'
                      : '${ids.length} Tankstellen',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ],
          );
        }
        final id = ids[i - 1];
        return ListTile(
          selected: selected == id,
          selectedTileColor: context.raisedSurface,
          contentPadding: const EdgeInsets.symmetric(horizontal: 6),
          title: Text(_station(id).place.name),
          subtitle: Text(
            [
              _info(id),
              if (_cost(id) case final cost?) 'Mit Umweg ca. ${euro(cost)}',
            ].join('\n'),
          ),
          trailing: _priced
              ? Text(
                  _price(id),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 17,
                  ),
                )
              : null,
          onTap: _blocked ? null : () => _select(id, focus: true),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(_stop ? 'Tankstopp hinzufügen' : 'Tankstellen'),
      actions: [
        IconButton(
          onPressed: _blocked ? null : _key,
          tooltip: 'Tankerkönig-Schlüssel',
          icon: const Icon(Icons.key),
        ),
      ],
    ),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: d,
        builder: (context, _) {
          if (widget.rangeReviewActive?.call() == false) {
            return const Center(
              child: Text(
                'Reichweite oder Fahrt geändert. Bitte erneut prüfen.',
              ),
            );
          }
          if (!journey.current) {
            return const Center(
              child: Text('Fahrt geändert. Suche erneut öffnen.'),
            );
          }
          final ids = [
            for (var i = 0; i < (_results?.stations.length ?? 0); i++)
              if (_show(i + _first)) i + _first,
          ];
          return LayoutBuilder(
            builder: (_, size) {
              final wide =
                  size.maxWidth >= 600 && size.maxWidth > size.maxHeight;
              final map = FuelMap(
                key: _map,
                center: _center,
                pins: {
                  for (final id in ids)
                    id: (point: _station(id).place.point, label: _price(id)),
                },
                selected: _selected,
                onSelect: _select,
                onMoving: () => _area++,
                onCenter: (point) {
                  if (point != _center) setState(() => _center = point);
                },
              );
              return Flex(
                direction: wide ? Axis.horizontal : Axis.vertical,
                children: [
                  Expanded(flex: wide ? 5 : 2, child: map),
                  Expanded(flex: wide ? 5 : 3, child: _panel(ids)),
                ],
              );
            },
          );
        },
      ),
    ),
  );
}
