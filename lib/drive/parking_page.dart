import 'dart:async';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'city_controls.dart';
import 'car_profiles.dart';
import 'city_visit.dart';
import 'facility_browser.dart';
import 'door_page.dart';
import 'rail_comparison.dart';
import 'rail_page.dart';
import 'air_card.dart';
import 'bike_page.dart';
import 'meter_page.dart';
import 'street_meter.dart';
import 'parking_facility.dart';
import 'map.dart' show MapPointPicker;
import 'municipal_data.dart';
import 'parking_choice.dart';
import 'parking_time.dart';
import 'parking_compare.dart';
import 'route.dart';

class ParkingPage extends StatefulWidget {
  const ParkingPage(this.session, {super.key, this.load = garages});
  final CityVisit session;
  final Future<List<ParkFacility>> Function(
    LatLng goal, {
    required bool Function() current,
    bool parkRide,
  })
  load;
  @override
  State<ParkingPage> createState() => _ParkingPageState();
}

class _ParkingPageState extends State<ParkingPage> {
  CityVisit get s => widget.session;
  int get last => s.plan.stops.length - 1;
  final _numbers = CityNumbers();
  final _reports = ParkingReports();
  final _rail = Expando<RailComparison>();
  final _offers = <ParkFacility, ParkingChoice>{};
  List<ParkFacility>? _all;
  bool _fit = false,
      _fresh = false,
      _plug = false,
      _accessible = false,
      _busy = false;
  int _stay = 0;
  double? _height;
  String? _error;
  late final Timer _timer;
  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    _numbers.dispose();
    super.dispose();
  }

  bool _current() =>
      mounted && s.available && ModalRoute.isCurrentOf(context) == true;
  void _clear() {
    setState(() {
      _all = null;
      _offers.clear();
      _accessible = _plug = false;
      _error = null;
    });
  }

  Future<void> _profileHeight() async {
    try {
      final p = (await ProfileBook.load()).chosen;
      if (!_current() || _busy) return;
      if (p == null) {
        setState(() => _error = 'Bitte unter Fahrzeug ein Profil auswählen.');
        return;
      }
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(p.alias),
          content: Text(
            'Stimmt die Höhe mit dem heutigen Aufbau von ${p.height} m überein?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Abbrechen'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Höhe übernehmen'),
            ),
          ],
        ),
      );
      if (ok == true && _current()) {
        _numbers.input('Höhe mit Dachbox in m').text = p.height.toString();
        _clear();
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Profil nicht lesbar.');
    }
  }

  Future<void> _meters() async {
    if (_busy || !_current()) return;
    try {
      _stay = _numbers.whole('Parkdauer in Minuten', max: 4320);
      if (_stay <= 0) {
        throw const FormatException('Dauer prüfen.');
      }
    } on FormatException catch (e) {
      setState(() => _error = e.message);
      return;
    }
    setState(() => _error = null);
    final offer = await Navigator.push<ParkingChoice>(
      context,
      MaterialPageRoute(builder: (_) => MeterPage(s, _stay)),
    );
    if (offer != null && _current()) {
      setState(() {
        _offers.removeWhere(
          (g, _) => g is StreetMeter && g.data.id == offer.garage.data.id,
        );
        _offers[offer.garage] = offer;
      });
    }
  }

  bool _pr = false;
  Future<void> _search({bool parkRide = false}) async {
    if (_busy || !_current()) return;
    setState(() {
      _error = null;
      _all = null;
      _pr = parkRide;
      _offers.removeWhere(
        (g, _) => g is! StreetMeter && g.parkRide == parkRide,
      );
      _busy = true;
    });
    try {
      _stay = _numbers.whole('Parkdauer in Minuten', max: 4320);
      _height = _numbers.optional('Höhe mit Dachbox in m', max: 6);
      if (_stay <= 0 || (_height ?? 2) < 1) {
        throw const FormatException('Dauer und Fahrzeughöhe prüfen.');
      }
      if (parkRide && _stay > 1440) {
        throw const FormatException('P+R-Tageskarte höchstens 24 Stunden.');
      }
      final list = await widget.load(
        s.door(last),
        current: _current,
        parkRide: parkRide,
      );
      if (!_current()) return;
      for (final g in list) {
        _reports.observe(g, DateTime.now());
      }
      _all = list;
    } on FormatException catch (e) {
      _error = e.message;
    } catch (_) {
      if (_current()) _error = 'Parkdaten derzeit nicht verfügbar.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _review(ParkFacility g) async {
    if (!_current() || _busy) return;
    final choice = await Navigator.push<ParkingChoice>(
      context,
      MaterialPageRoute(builder: (_) => ParkingReview(s, g, _stay, _height)),
    );
    if (choice != null && _current()) setState(() => _offers[g] = choice);
  }

  Widget _card(ParkFacility g, DateTime now) {
    final offer = _offers[g];
    final n = g.free(now);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(g.name, style: Theme.of(context).textTheme.titleMedium),
            if (g is StreetMeter) ...[
              Text(g.flags),
              const Text(
                'Freie Plätze unbekannt · Freie und Hansestadt Hamburg · Parkscheinautomaten · dl-de/by-2-0',
              ),
            ] else ...[
              Text('${g.data['art']} · ${g.distance.round()} m Luftlinie'),
              Text(
                'Einfahrt ${g.entrance.isEmpty ? 'nicht angegeben' : g.entrance} · Höhe ${g.height == null ? 'unbekannt' : '${g.height!.toStringAsFixed(2)} m'}',
              ),
              Text(
                n == null
                    ? 'Freie Plätze unbekannt'
                    : '$n von ${g.capacity} frei gemeldet',
              ),
              if (g.observed != null) Text(reportStamp(g.observed)),
              Text(_reports.summary(g, now)),
            ],
            Text(g.hours.isEmpty ? 'Öffnungszeiten unbekannt' : g.hours),
            Text(g.price.isEmpty ? 'Tarif unbekannt' : g.price),
            if (offer != null) ...[
              if (g.parkRide)
                const Text(
                  'Fußwege ab Ausgang bis zur markierten Haltestelle und zurück. HVV-Anschluss selbst prüfen.',
                ),
              VisitSummary(offer.roads),
              if (g.parkRide)
                OutlinedButton(
                  onPressed: () async {
                    final selected = await Navigator.push<RailComparison>(
                      context,
                      MaterialPageRoute(builder: (_) => RailPage(s, offer)),
                    );
                    if (_current() && selected != null && _offers[g] == offer) {
                      setState(() => _rail[offer] = selected);
                    }
                  },
                  child: const Text("P+R mit Anschluss"),
                ),
              if (_rail[offer] case final saved?)
                Text(
                  now.isBefore(saved.expires)
                      ? 'Fahrplan für Vergleich gemerkt'
                      : 'Fahrplan für Vergleich veraltet',
                ),
              AirCard(s, offer.roads.there, key: ObjectKey(offer)),
              if (!g.parkRide)
                OutlinedButton(
                  onPressed: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(builder: (_) => BikePage(s, offer)),
                  ),
                  child: const Text("Weiter mit StadtRAD"),
                ),
              if (g is StreetMeter) ...[
                Text(
                  'Parken ${civilTime(offer.arrival)} bis ${civilTime(offer.leave)}',
                ),
                ParkingTimer(offer.roads.back.minutes),
              ] else
                Text(parkingTimes(g, offer.arrival, _stay)),
              Text(
                '${euros(offer.price)} · ${offer.userPrice != null ? 'eigene Angabe' : 'einfache Tarifschätzung'}',
              ),
              if (!g.parkRide)
                OutlinedButton(
                  onPressed: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => DoorPage(
                        offer,
                        s.plan.stops.last.name,
                        places: s.drive.places,
                      ),
                    ),
                  ),
                  child: const Text('Ankunft an der Tür'),
                ),
              if (offer.fits)
                FilledButton(
                  onPressed:
                      !freshReport(offer.checked, DateTime.now(), 15) ||
                          n == 0 ||
                          _busy
                      ? null
                      : () {
                          if (!_current() ||
                              !freshReport(offer.checked, DateTime.now(), 15)) {
                            return;
                          }
                          Navigator.pop<VisitChange>(context, (
                            plan: offer.roads.plan,
                            index: last,
                            minutes: s.draft.visits.last.minutes,
                          ));
                        },
                  child: Text(
                    g is StreetMeter
                        ? 'Straßenplatz als Autoziel übernehmen'
                        : 'Einfahrt als Autoziel übernehmen',
                  ),
                ),
            ],
            if (offer != null)
              TextButton(
                onPressed: () => setState(() => _offers.remove(g)),
                child: const Text('Aus Auswahl entfernen'),
              ),
            if (g.closed)
              const Text('Anlage geschlossen')
            else if (n == 0)
              const Text('Voll gemeldet')
            else if (g is! StreetMeter)
              OutlinedButton(
                onPressed: _busy ? null : () => _review(g),
                child: const Text('Zugänge und Kosten prüfen'),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Parken am Ziel')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: s.drive,
        builder: (context, _) {
          if (!s.available) {
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text(
                  'Offline oder Fahrt geändert. Bitte Planung neu öffnen.',
                ),
                FacilityLink(
                  s,
                  _pr ? FacilityKind.parkRide : FacilityKind.garage,
                ),
              ],
            );
          }
          final now = DateTime.now();
          final shown = _all
              ?.where(
                (g) =>
                    !g.tooHigh(_height) &&
                    (!_fit || g.height != null) &&
                    (!_fresh || (g.free(now) ?? 0) > 0) &&
                    (!_plug || _offers[g]?.charger == true) &&
                    (!_accessible || _offers[g]?.accessible == true),
              )
              .toList();
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                s.plan.stops.last.name,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const Text(
                'Dauer ab Einfahrt inklusive Fußwegen. Hamburger Anlagen im Umkreis von 4 km. Der städtische Abruf enthält keinen Zielpunkt.',
              ),
              _numbers.field('Parkdauer in Minuten', _clear, enabled: !_busy),
              _numbers.field('Höhe mit Dachbox in m', _clear, enabled: !_busy),
              TextButton(
                onPressed: _busy ? null : _profileHeight,
                child: const Text('Höhe aus Profil prüfen'),
              ),
              Wrap(
                spacing: 6,
                children: [
                  FilterChip(
                    label: const Text('Nur bekannte Höhe'),
                    selected: _fit,
                    onSelected: (v) => setState(() => _fit = v),
                  ),
                  FilterChip(
                    label: const Text('Frei gemeldet'),
                    selected: _fresh,
                    onSelected: (v) => setState(() => _fresh = v),
                  ),
                  FilterChip(
                    label: const Text('Ladepunkt bestätigt'),
                    selected: _plug,
                    onSelected: (v) => setState(() => _plug = v),
                  ),
                  FilterChip(
                    label: const Text('Barrierefreier Weg bestätigt'),
                    selected: _accessible,
                    onSelected: (v) => setState(() => _accessible = v),
                  ),
                ],
              ),
              const Text(
                'Ausstattungsfilter zählen nur selbst bestätigte Angaben. Eine Höhenangabe und freie Plätze ersetzen keine Prüfung vor Ort.',
              ),
              FilledButton(
                onPressed: _busy ? null : _search,
                child: const Text('Parkhäuser suchen'),
              ),
              OutlinedButton(
                onPressed: _busy ? null : _meters,
                child: const Text('Parkscheinautomaten'),
              ),
              OutlinedButton(
                onPressed: _busy ? null : () => _search(parkRide: true),
                child: const Text('P+R suchen'),
              ),
              if (!_busy)
                FacilityLink(
                  s,
                  _pr ? FacilityKind.parkRide : FacilityKind.garage,
                ),
              if (_offers.isNotEmpty) ...[
                FilledButton(
                  onPressed: _busy || _offers.length < 2
                      ? null
                      : () => Navigator.push<void>(
                          context,
                          MaterialPageRoute(
                            builder: (_) => ParkingCompare(
                              _offers.values.toList(),
                              railPlans: {
                                for (final o in _offers.values) o: ?_rail[o],
                              },
                            ),
                          ),
                        ),
                  child: Text('Parkplätze vergleichen (${_offers.length})'),
                ),
                const Text(
                  'Eine neue Suche ersetzt ausgewählte Orte derselben Art. Geänderte Dauer oder Höhe leert die Auswahl.',
                ),
                for (final g in _offers.keys) _card(g, now),
              ],
              if (_busy) const LinearProgressIndicator(),
              if (_error != null) Text(_error!),
              if (shown != null) ...[
                Text(
                  'Freie und Hansestadt Hamburg · ${_pr ? 'P+R' : 'Parkhäuser'} · dl-de/by-2-0. Belegung höchstens 15 Minuten alt. Uhrzeiten in Hamburg, Messzeiten in UTC.',
                ),
                if (shown.isEmpty)
                  const Text('Keine passenden Anlagen. Filter prüfen.'),
                for (final g in shown)
                  if (!_offers.containsKey(g)) _card(g, now),
              ],
            ],
          );
        },
      ),
    ),
  );
}

class ParkingReview extends StatefulWidget {
  const ParkingReview(
    this.session,
    this.garage,
    this.stay,
    this.height, {
    super.key,
  });
  final CityVisit session;
  final ParkFacility garage;
  final int stay;
  final double? height;
  @override
  State<ParkingReview> createState() => _ParkingReviewState();
}

class _ParkingReviewState extends State<ParkingReview> {
  CityVisit get s => widget.session;
  ParkFacility get g => widget.garage;
  bool _busy = false, _confirmed = false, _charger = false, _accessible = false;
  Place? _entry, _exit, _station;
  final _numbers = CityNumbers();
  String? _error;
  ParkingChoice? _choice;
  bool _current() =>
      mounted && s.available && ModalRoute.isCurrentOf(context) == true;
  @override
  void dispose() {
    _numbers.dispose();
    super.dispose();
  }

  void _clear() {
    _choice = null;
    _error = null;
  }

  Future<void> _select(bool car, {bool station = false}) async {
    if (_busy || !_current()) return;
    final picked = await Navigator.push<Place>(
      context,
      MaterialPageRoute(
        builder: (_) => MapPointPicker(
          s.drive,
          (station
                  ? _station
                  : car
                  ? _entry
                  : _exit) ??
              Place(g.name, g.center),
          validate: (p) => nearbyDistance(g.center, p) > (station ? 1500 : 500)
              ? 'Bitte einen Zugang der gewählten Anlage markieren.'
              : null,
        ),
      ),
    );
    if (picked != null && _current()) {
      setState(() {
        if (station) {
          _station = picked;
        } else if (car) {
          _entry = picked;
        } else {
          _exit = picked;
        }
        _confirmed = false;
        _clear();
      });
    }
  }

  Future<void> _check() async {
    if (_busy ||
        !_current() ||
        !_confirmed ||
        g.parkRide && _station == null ||
        g.closed ||
        g.tooHigh(widget.height)) {
      return;
    }
    setState(() {
      _busy = true;
      _clear();
    });
    try {
      final manual = _numbers.cents('Bestätigter Besuchspreis in € (optional)');
      final entry = _entry?.point ?? g.center, exit = _exit?.point ?? entry;
      final roads = await s.roads(
        s.plan.stops.length - 1,
        Place(g.name, entry),
        exit,
        _current,
        pedestrianTarget: _station?.point,
      );
      if (!_current()) return;
      final now = DateTime.now();
      final arrival = garageArrival(now, s, roads.plan.route.seconds!);
      _choice = ParkingChoice(
        garage: g,
        station: _station?.point,
        entry: entry,
        exit: exit,
        checked: now,
        arrival: arrival,
        stay: widget.stay,
        roads: roads,
        accessible: _accessible,
        charger: _charger,
        userPrice: manual,
      );
    } on FormatException catch (e) {
      _error = e.message;
    } on RouteException catch (e) {
      if (_current()) _error = e.message;
    } catch (_) {
      if (_current()) _error = 'Anfahrt oder Fußweg nicht verfügbar.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _coordinates(LatLng p) =>
      '${p.latitude.toStringAsFixed(5)}, ${p.longitude.toStringAsFixed(5)}';
  @override
  Widget build(BuildContext context) {
    final chosen = _choice;
    final entry = _entry?.point ?? g.center, exit = _exit?.point ?? entry;
    return Scaffold(
      appBar: AppBar(title: Text(g.name)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (g.parkRide) ...[
              Text('P+R · ${g.data['adresse']} · ${g.data['linie']}'),
              const Text(
                'Tageskarte nur bei anschließender HVV-Fahrt und bis 24 Stunden. Zugänge, Bedingungen, Fahrkarte und Rückfahrt selbst prüfen. Markiere den Einstieg für die Fußwege.',
              ),
              OutlinedButton(
                onPressed: _busy ? null : () => _select(false, station: true),
                child: Text(
                  _station == null
                      ? 'Haltestelle markieren'
                      : 'Haltestelle · ${_coordinates(_station!.point)}',
                ),
              ),
            ] else
              Text('Standort · ${g.data['strasse']} ${g.data['hausnr']}'),
            Text(
              'Einfahrt laut Quelle · ${g.entrance.isEmpty ? 'unbekannt' : g.entrance}',
            ),
            Text(g.hours.isEmpty ? 'Öffnungszeiten unbekannt' : g.hours),
            Text(g.price.isEmpty ? 'Tarif unbekannt' : g.price),
            const Text(
              'Der Anlagenpunkt kann abseits der Zufahrt liegen. Markiere Einfahrt und Ausgang auf der Karte. Bei gleichem Zugang genügt die Einfahrt.',
            ),
            OutlinedButton(
              onPressed: _busy ? null : () => _select(true),
              child: Text('Einfahrt · ${_coordinates(entry)}'),
            ),
            OutlinedButton(
              onPressed: _busy ? null : () => _select(false),
              child: Text('Fußgängerausgang · ${_coordinates(exit)}'),
            ),
            CheckboxListTile(
              value: _accessible,
              onChanged: _busy
                  ? null
                  : (v) => setState(() {
                      _clear();
                      _accessible = v!;
                    }),
              title: const Text('Barrierefreien Weg selbst geprüft'),
            ),
            CheckboxListTile(
              value: _charger,
              onChanged: _busy
                  ? null
                  : (v) => setState(() {
                      _clear();
                      _charger = v!;
                    }),
              title: const Text('Ladepunkt selbst bestätigt'),
            ),
            _numbers.field(
              'Bestätigter Besuchspreis in € (optional)',
              () => setState(_clear),
              enabled: !_busy,
            ),
            CheckboxListTile(
              value: _confirmed,
              onChanged: _busy
                  ? null
                  : (v) => setState(() {
                      _clear();
                      _confirmed = v!;
                    }),
              title: Text(
                g.parkRide
                    ? 'HVV-Fahrt, Rückfahrt, Zugänge, Höhe und Öffnung geprüft'
                    : 'Zugänge, Höhe sowie Ein- und Ausfahrtzeiten geprüft',
              ),
            ),
            const Text(
              'Die Fahrtpunkte gehen zum Routendienst, Ausgang und Fußwegziel für beide Richtungen an FOSSGIS. Keine Reservierung.',
            ),
            FilledButton(
              onPressed:
                  _busy ||
                      !_confirmed ||
                      _entry == null ||
                      g.parkRide && _station == null
                  ? null
                  : _check,
              child: const Text('Straßen und Wege prüfen'),
            ),
            if (_busy) const LinearProgressIndicator(),
            if (_error != null) Text(_error!),
            if (chosen != null) ...[
              if (g.parkRide)
                const Text('Jeweils zwischen Ausgang und markierter Station.'),
              VisitSummary(chosen.roads),
              Text(parkingTimes(g, chosen.arrival, widget.stay)),
              Text(
                '${euros(chosen.price)} · ${chosen.userPrice == null ? 'einfache Schätzung je begonnenem Block, Sonderregeln prüfen' : 'selbst bestätigt'}',
              ),
              if (!chosen.fits)
                const Text('Öffnung oder Parkdauer passt nicht zu den Wegen.'),
              FilledButton(
                onPressed: !chosen.fits
                    ? null
                    : () {
                        if (_current()) Navigator.pop(context, chosen);
                      },
                child: const Text('In die Auswahl aufnehmen'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
