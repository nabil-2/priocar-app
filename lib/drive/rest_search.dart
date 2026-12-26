import 'dart:async';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import 'design.dart';
import 'drive.dart';
import 'fuel_trip.dart';
import 'map.dart' show meters;
import 'rest_access.dart';
import 'rest_data.dart';
import 'route.dart';

Future<FuelTrip?> chooseRest(
  BuildContext context,
  Drive drive,
  List<Place> stops, {
  LatLng? from,
  bool navigating = false,
}) async {
  if (drive.demo || stops.isEmpty || stops.length >= 9) return null;
  final journey = FuelJourney(drive, stops, from: from, navigating: navigating);
  final selected = await Navigator.push<FuelTrip>(
    context,
    MaterialPageRoute(builder: (_) => RestSearch(journey)),
  );
  if (!context.mounted ||
      selected == null ||
      ModalRoute.isCurrentOf(context) != true) {
    return null;
  }
  if (journey.accepts(selected) &&
      journey.origin == selected.plan.origin &&
      !drive.restChecks.unverified(selected.plan.stops[selected.index])) {
    return selected;
  }
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      content: Text('Fahrt geändert. Bitte Rastplatz erneut prüfen.'),
    ),
  );
  return null;
}

Future<void> addRestStop(BuildContext context, Drive drive) async {
  if (!drive.canCompare || drive.route == null || drive.destination == null) {
    return;
  }
  final selection = await chooseRest(
    context,
    drive,
    drive.remainingStops,
    navigating: true,
  );
  if (!context.mounted || selection == null) return;
  final message = await drive.startPlan(selection.plan, countStart: false);
  if (context.mounted && message != null) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}

typedef _Candidate = ({
  RestArea site,
  RestApproach approach,
  int before,
  bool charging,
  double? activeAt,
});

/// The motorway feed supplies infrastructure, never a recommendation to stop.
/// Only the separately routed and inspected detour can become a visit.
class RestSearch extends StatefulWidget {
  const RestSearch(this.journey, {super.key, this.load = loadRestAreas});
  final FuelJourney journey;
  final Future<RestData> Function(
    String road, {
    required bool Function() current,
  })
  load;

  @override
  State<RestSearch> createState() => _RestSearchState();
}

class _RestSearchState extends State<RestSearch> {
  FuelJourney get journey => widget.journey;
  Drive get d => journey.drive;
  final _road = TextEditingController();
  int _minutes = 90, _extra = 2500;
  final _amenities = <String>{};
  bool _charging = false, _busy = false;
  RestData? _data;
  static const _lifetime = Duration(minutes: 10);
  Timer? _timeout;
  final _elapsed = Stopwatch();
  final _passes = <RestArea, RestPass>{};
  DriveRoute? _baseline;
  String? _error;
  List<_Candidate> _nearby = [];
  final _trips = <RestArea, FuelTrip>{};
  final _issues = <RestArea, String>{};
  RestArea? _checking;
  bool get _blocked => _busy || _checking != null;
  bool _current() =>
      mounted && journey.canCheck && ModalRoute.isCurrentOf(context) == true;

  bool _fresh(RestData data) {
    final age = d.now.difference(data.received);
    return !age.isNegative && age < _lifetime && _elapsed.elapsed < _lifetime;
  }

  bool _available(_Candidate c) {
    final data = _data;
    if (data == null || !_fresh(data)) return false;
    final at = c.activeAt;
    if (at == null) return true;
    final progress = d.progress;
    final active = d.route;
    return active != null &&
        progress != null &&
        !progress.offRoute &&
        at >= active.totalMeters - progress.meters + 300;
  }

  void _expire() {
    if (!mounted) return;
    setState(() {
      _clear();
      _error = 'Rastplatzdaten veraltet. Bitte erneut suchen.';
    });
  }

  @override
  void dispose() {
    _timeout?.cancel();
    _road.dispose();
    super.dispose();
  }

  void _clear() {
    _timeout?.cancel();
    _elapsed
      ..stop()
      ..reset();
    _passes.clear();
    _nearby = [];
    _data = null;
    _baseline = null;
    _error = null;
    _trips.clear();
    _issues.clear();
  }

  Future<void> _search() async {
    if (_blocked || !_current()) return;
    FocusScope.of(context).unfocus();
    final road = _road.text.toUpperCase().replaceAll(' ', '');
    if (!RegExp(r'^A[1-9][0-9]{0,2}$').hasMatch(road)) {
      setState(() => _error = 'Autobahn angeben, zum Beispiel A7.');
      return;
    }
    setState(() {
      _clear();
      _busy = true;
    });
    try {
      if (journey.navigating && journey.canRefresh) journey.refreshOrigin();
      final direct = await journey.baseline(_current, refresh: true);
      if (!_current()) return;
      if (direct.route.seconds == null || direct.route.offline) {
        throw const RouteException(
          'Keine durchgehende Online-Route mit Fahrzeit.',
        );
      }
      final data = await widget.load(road, current: _current);
      if (!_current()) return;
      if (!_fresh(data)) {
        _expire();
        return;
      }
      _elapsed.start();
      _timeout = Timer(_lifetime - d.now.difference(data.received), _expire);
      final wanted = _minutes * 60.0;
      final steps = direct.route.roadReferences;
      final active = journey.navigating ? d.route : null;
      final activeSteps = active?.roadReferences;
      final passed = active == null
          ? 0.0
          : active.totalMeters - d.progress!.meters;
      final candidates = <_Candidate>[];
      final slice = Stopwatch()..start();
      for (final site in data.areas) {
        // A road can run the length of Germany. Give the phone and head
        // unit frames while inspecting candidates, and honor cancellation.
        if (slice.elapsedMilliseconds >= 5) {
          await Future<void>.delayed(Duration.zero);
          if (!_current() || !_fresh(data) || !_busy || !_elapsed.isRunning) {
            return;
          }
          slice.reset();
        }
        final approach = restApproach(direct.route, site.place.point, wanted);
        if (approach == null || !restRoadMatches(steps, approach.at, road)) {
          continue;
        }
        // A recalculation from GPS may differ from the alternative selected
        // earlier. Keep only breaks still ahead on the actual navigation.
        double? activeAt;
        if (active != null) {
          final current = restApproach(
            active,
            site.place.point,
            (active.secondsAt(passed) ?? 0) + wanted,
            after: passed,
          );
          if (current == null ||
              !restRoadMatches(activeSteps!, current.at, road)) {
            continue;
          }
          activeAt = current.at;
        }
        final before = direct.arrivals.indexWhere((m) => m > approach.at);
        if (before >= 0) {
          final charging = site.chargers.any(
            (point) => restChargerOnSide(direct.route, approach, point),
          );
          candidates.add((
            site: site,
            approach: approach,
            before: before,
            charging: charging,
            activeAt: activeAt,
          ));
        }
      }
      candidates.sort(
        (a, b) => (a.approach.seconds - wanted).abs().compareTo(
          (b.approach.seconds - wanted).abs(),
        ),
      );
      _nearby = candidates;
      _data = data;
      _baseline = direct.route;
    } catch (e) {
      if (_current()) {
        _error = e is RouteException
            ? e.message
            : 'Rastanlagen derzeit nicht verfügbar.';
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _check(_Candidate c) async {
    if (_blocked || !_current()) return;
    if (!_available(c)) {
      _expire();
      return;
    }
    setState(() {
      _checking = c.site;
      _issues.remove(c.site);
    });
    try {
      final trip = await journey.check(
        c.site.place,
        c.before,
        _current,
        rest: true,
      );
      if (!_current() || !_available(c)) return;
      if (!identical(trip.direct, _baseline)) {
        _clear();
        _error = 'Route geändert. Bitte Rastplätze erneut suchen.';
        return;
      }
      if (!restAccess(
        trip.direct,
        c.approach,
        c.site.place.point,
        trip.plan.route,
        trip.toStop,
        onVerified: (pass) => _passes[c.site] = pass,
      )) {
        _issues[c.site] =
            'Zufahrt oder Rückkehr in Fahrtrichtung nicht eindeutig. Bitte andere Anlage wählen.';
      } else {
        _trips[c.site] = trip;
      }
    } catch (_) {
      if (_current()) {
        _issues[c.site] = 'Straßenverbindung konnte nicht geprüft werden.';
      }
    } finally {
      if (mounted) setState(() => _checking = null);
    }
  }

  Widget _row(_Candidate c) {
    final site = c.site;
    final trip = _trips[site];
    final arrival = trip?.plan.route.secondsAt(trip.toStop);
    final minutes = ((arrival ?? c.approach.seconds) / 60).round();
    final over = trip != null && trip.extraMeters > _extra;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              site.place.name,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(
              'Richtung ${site.direction} · ca. $minutes Min. Fahrt bis zur ${arrival == null ? 'Vorbeifahrt' : 'Anlage'}',
            ),
            Text('${site.carSpaces} Pkw-Stellplätze · Belegung unbekannt'),
            Text(
              [
                ...site.amenities,
                if (c.charging) 'Ladepunkt gemeldet',
              ].join(' · '),
            ),
            if (!_available(c))
              const Text('Zeit oder Position geändert. Bitte erneut suchen.')
            else if (trip != null) ...[
              Text(
                '${meters(trip.extraMeters)} Umweg · vor ${journey.stops[c.before].name}',
              ),
              if (!journey.accepts(trip))
                const Text('Fahrt geändert. Bitte Rastplätze erneut suchen.')
              else if (over)
                Text(
                  'Über dem gewählten Umweg von $_extra m.',
                  style: TextStyle(color: context.gold),
                )
              else
                FilledButton(
                  onPressed: _blocked
                      ? null
                      : () {
                          if (!_available(c)) {
                            _expire();
                            return;
                          }
                          if (!_current() || !journey.accepts(trip)) return;
                          d.restChecks.remember(
                            trip.plan,
                            trip.index,
                            _passes[site]!,
                          );
                          Navigator.pop(context, trip);
                        },
                  child: Text(
                    journey.navigating
                        ? 'Route mit Rast übernehmen'
                        : 'Als Rast einfügen',
                  ),
                ),
            ] else ...[
              if (_issues[site] case final message?)
                Text(message, style: TextStyle(color: context.gold)),
              if (_checking == site) const LinearProgressIndicator(),
              OutlinedButton(
                onPressed: _blocked ? null : () => _check(c),
                child: const Text('Zufahrt und Umweg prüfen'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _choice(
    String label,
    List<int> values,
    int selected,
    ValueChanged<int> update,
  ) => DropdownButton<int>(
    value: selected,
    isExpanded: true,
    items: [
      for (final n in values)
        DropdownMenuItem(
          value: n,
          child: Text(label.replaceFirst('#', n.toString())),
        ),
    ],
    onChanged: _blocked ? null : (v) => setState(() => update(v!)),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Rast an der Autobahn')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: d,
        builder: (context, _) {
          final data = _data;
          final matching = _nearby
              .where(
                (c) =>
                    (!_charging || c.charging) &&
                    {
                      ...c.site.amenities,
                      if (c.site.amenities.contains(
                        'Tankstelle mit Raststätte',
                      )) ...[
                        'Tankstelle',
                        'Raststätte/Restaurant',
                      ],
                      if (c.site.amenities.contains(
                        'Barrierefreie Toilettenkabine',
                      ))
                        'Toilette vorhanden',
                    }.containsAll(_amenities),
              )
              .toList();
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (!journey.current)
                const Text('Fahrt geändert. Bitte Suche neu öffnen.')
              else if (!journey.canCheck) ...[
                Text(
                  d.offlineMode
                      ? 'Rastplatzsuche benötigt Internet.'
                      : 'Start oder Standort prüfen.',
                ),
                if (journey.canRefresh)
                  TextButton(
                    onPressed: _blocked
                        ? null
                        : () => setState(() {
                            journey.refreshOrigin();
                            _clear();
                          }),
                    child: const Text('Standort aktualisieren'),
                  ),
              ] else ...[
                TextField(
                  controller: _road,
                  enabled: !_blocked,
                  autocorrect: false,
                  enableSuggestions: false,
                  textCapitalization: TextCapitalization.characters,
                  onChanged: (_) => setState(_clear),
                  decoration: const InputDecoration(
                    labelText: 'Autobahn, z. B. A7',
                    border: OutlineInputBorder(),
                  ),
                ),
                _choice(
                  'Pause nach etwa # Min. Fahrt',
                  [15, 30, 45, 60, 90, 120, 150, 180, 240],
                  _minutes,
                  (v) {
                    _minutes = v;
                    _clear();
                  },
                ),
                _choice(
                  'Bis # m zusätzlicher Weg',
                  [250, 500, 1000, 1500, 2000, 2500],
                  _extra,
                  (v) => _extra = v,
                ),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final label in [
                      'Toilette vorhanden',
                      'Barrierefreie Toilettenkabine',
                      'Picknickmöglichkeiten',
                      'Spielplatz',
                      'Tankstelle',
                      'Raststätte/Restaurant',
                    ])
                      FilterChip(
                        label: Text(label),
                        selected: _amenities.contains(label),
                        onSelected: (yes) => setState(() {
                          if (yes) {
                            _amenities.add(label);
                          } else {
                            _amenities.remove(label);
                          }
                        }),
                      ),
                    FilterChip(
                      label: const Text('Ladepunkt'),
                      selected: _charging,
                      onSelected: (v) => setState(() => _charging = v),
                    ),
                  ],
                ),
                Text(
                  'Die Autobahn GmbH erhält nur die Autobahnnummer. Start, Stopps und Ziel gehen an ${d.routePreferences.router}. Bei der Zufahrtsprüfung kommt die Anlage hinzu.',
                ),
                if (journey.navigating)
                  const Text(
                    'Ab Standort wird neu gerechnet. Die gewählte Route kann sich ändern.',
                  )
                else if (d.route != null)
                  const Text(
                    'Die Suche bezieht sich auf den neuen Plan. Die laufende Navigation bleibt bis zum Start unverändert.',
                  ),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: _blocked ? null : _search,
                  child: const Text('Rastplätze suchen'),
                ),
                if (_busy) const LinearProgressIndicator(),
                if (_error case final error?)
                  Text(error, style: TextStyle(color: context.gold)),
                if (data != null) ...[
                  Text(
                    'Autobahn GmbH · Abruf ${TimeOfDay.fromDateTime(data.received.toLocal()).format(context)}',
                  ),
                  const Text(
                    'Nur Anlagen mit Pkw-Angabe rechts der Route. Zeiten ohne Aufenthalte. Schilder vor Ort beachten. Ladeverfügbarkeit unbekannt.',
                  ),
                  if (!data.chargingAvailable)
                    Text(
                      'Ladeinformationen fehlen.',
                      style: TextStyle(color: context.gold),
                    ),
                  if (matching.isEmpty)
                    const Text('Keine passende Anlage an der Route gefunden.'),
                  for (final c in matching) Builder(builder: (_) => _row(c)),
                ],
              ],
            ],
          );
        },
      ),
    ),
  );
}
