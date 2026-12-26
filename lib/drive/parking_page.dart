import 'dart:async';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'city_controls.dart';
import 'city_visit.dart';
import 'door_page.dart';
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
  final _clock = ValueNotifier<int>(0);
  @override
  void initState() {
    super.initState();
    s.checkParking();
    s.drive.addListener(s.checkParking);
    _timer = Timer.periodic(const Duration(seconds: 30), (timer) {
      _clock.value = timer.tick;
      setState(() {});
    });
  }

  @override
  void dispose() {
    s.drive.removeListener(s.checkParking);
    _timer.cancel();
    _clock.dispose();
    _numbers.dispose();
    super.dispose();
  }

  bool _current() =>
      mounted && s.canPark && ModalRoute.isCurrentOf(context) == true;
  void _clear() {
    setState(() {
      _all = null;
      _offers.clear();
      _accessible = _plug = false;
      _error = null;
    });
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
      parkingRoute(s, MeterPage(s, _stay)),
    );
    if (offer != null && _current() && offer.usable(s.drive.now)) {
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
      if (!await s.online(_current)) {
        if (_current()) _error = 'Offline. Die Stadt wurde nicht abgefragt.';
        return;
      }
      final list = await widget.load(
        s.door(last),
        current: _current,
        parkRide: parkRide,
      );
      if (!_current()) return;
      for (final g in list) {
        _reports.observe(g, s.drive.now);
      }
      _offers.removeWhere(
        (g, _) => g is! StreetMeter && g.parkRide == parkRide,
      );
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
      parkingRoute(s, ParkingReview(s, g, _stay, _height)),
    );
    if (choice != null && _current() && choice.usable(s.drive.now)) {
      setState(() => _offers[g] = choice);
    }
  }

  bool _matches(ParkFacility g, DateTime now) {
    final choice = _offers[g];
    return !g.tooHigh(_height) &&
        (!_fit || g.height != null) &&
        (!_fresh || (g.free(now) ?? 0) > 0) &&
        (!_plug || choice?.charger == true && choice!.usable(now)) &&
        (!_accessible || choice?.accessible == true && choice!.usable(now));
  }

  bool _valid(ParkingChoice offer) {
    if (!mounted) return false;
    final now = s.drive.now;
    return s.canPark &&
        identical(_offers[offer.garage], offer) &&
        offer.usable(now) &&
        _matches(offer.garage, now);
  }

  Future<void> _use(ParkingChoice offer) async {
    bool valid() => !_busy && _current() && _valid(offer);
    if (!valid()) return;
    final change = await showDialog<VisitChange>(
      context: context,
      builder: (_) => ListenableBuilder(
        listenable: Listenable.merge([s.drive, _clock]),
        child: _ParkingTimes(s, offer),
        builder: (context, child) => _valid(offer)
            ? child!
            : AlertDialog(
                content: const Text(parkingExpired),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Schließen'),
                  ),
                ],
              ),
      ),
    );
    if (change == null || !valid()) return;
    if (!await s.online(valid) || !mounted || !valid()) {
      if (_current()) {
        setState(
          () => _error = 'Angebot oder Fahrt geändert. Bitte neu prüfen.',
        );
      }
      return;
    }
    Navigator.pop(context, change);
  }

  Route<void> _details(Widget child, List<ParkingChoice> offers) =>
      parkingRoute(
        s,
        ListenableBuilder(
          listenable: _clock,
          child: child,
          builder: (_, page) => offers.every(_valid)
              ? page!
              : Scaffold(
                  appBar: AppBar(title: const Text('Parken am Ziel')),
                  body: const SafeArea(
                    child: Center(
                      child: Text(
                        'Angebot abgelaufen. Bitte Wege erneut prüfen.',
                      ),
                    ),
                  ),
                ),
        ),
      );

  Widget _card(ParkFacility g, DateTime now) {
    final selected = _offers[g];
    final offer = selected != null && selected.usable(now) ? selected : null;
    final n = g.free(now);
    return Card(
      key: ObjectKey(selected ?? g),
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
              AirCard(s, offer.roads.there, key: ObjectKey(offer)),
              if (!g.parkRide)
                OutlinedButton(
                  onPressed: () => Navigator.push<void>(
                    context,
                    _details(BikePage(s, offer), [offer]),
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
                    _details(
                      DoorPage(
                        offer,
                        s.plan.stops.last.name,
                        guard: (
                          changes: Listenable.merge([s.drive, _clock]),
                          valid: () => mounted && _valid(offer),
                        ),
                      ),
                      [offer],
                    ),
                  ),
                  child: const Text('Ankunft an der Tür'),
                ),
              if (offer.fits)
                FilledButton(
                  onPressed: _busy ? null : () => _use(offer),
                  child: Text(
                    g is StreetMeter
                        ? 'Straßenplatz als Autoziel übernehmen'
                        : 'Einfahrt als Autoziel übernehmen',
                  ),
                ),
            ],
            if (selected != null && offer == null)
              const Text(
                'Angebot abgelaufen oder nicht mehr passend. Bitte erneut prüfen.',
              ),
            if (selected != null)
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
          if (!s.canPark) {
            return const Center(child: Text(parkingExpired));
          }
          final now = s.drive.now;
          final selected = _offers.keys.where((g) => _matches(g, now)).toList();
          final currentOffers = _offers.values.where(_valid).toList();
          final shown = _all?.where((g) => _matches(g, now)).toList();
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                s.plan.stops.last.name,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const Text(
                'Parkdauer ab Einfahrt einschließlich Besuch und Rückweg. Hamburg liefert Parkhäuser bis 4 km und P+R bis 35 km. Bei diesen Abrufen erhält die Stadt keinen Zielpunkt.',
              ),
              _numbers.field('Parkdauer in Minuten', _clear, enabled: !_busy),
              _numbers.field('Höhe mit Dachbox in m', _clear, enabled: !_busy),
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
              Wrap(
                spacing: 8,
                children: [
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
                ],
              ),
              if (_offers.isNotEmpty) ...[
                FilledButton(
                  onPressed: _busy || currentOffers.length < 2
                      ? null
                      : () => Navigator.push<void>(
                          context,
                          _details(
                            ParkingCompare(currentOffers),
                            currentOffers,
                          ),
                        ),
                  child: Text(
                    'Parkplätze vergleichen (${currentOffers.length})',
                  ),
                ),
                const Text(
                  'Eine neue Suche ersetzt ausgewählte Orte derselben Art. Geänderte Dauer oder Höhe leert die Auswahl.',
                ),
                if (_offers.keys.any(
                  (g) =>
                      g is! StreetMeter && (_all == null || g.parkRide != _pr),
                ))
                  const Text(
                    'Freie und Hansestadt Hamburg · Parkhäuser und P+R · dl-de/by-2-0',
                  ),
                if (selected.length != _offers.length)
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                            _fit = _fresh = _plug = _accessible = false;
                          }),
                    child: Text(
                      '${_offers.length - selected.length} ausgeblendet · Filter zurücksetzen',
                    ),
                  ),
                for (final g in selected) _card(g, now),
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
      mounted && s.canPark && ModalRoute.isCurrentOf(context) == true;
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
      parkingRoute(
        s,
        MapPointPicker(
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
        _accessible = false;
        _confirmed = false;
        _clear();
      });
    }
  }

  Future<void> _check() async {
    if (_busy ||
        !_current() ||
        !_confirmed ||
        _entry == null ||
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
      final now = s.drive.now;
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
        visitMinutes: parkingPause(s),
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
              'Beim Prüfen erhält der Routendienst Start, Stopps und Einfahrt. FOSSGIS erhält Ausgang und Ziel oder Haltestelle für beide Fußwege. Keine Reservierung.',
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
                const Text(
                  'Öffnung oder Parkdauer passt nicht zu Besuch und Wegen.',
                ),
              FilledButton(
                onPressed: !chosen.fits
                    ? null
                    : () {
                        if (!_current()) return;
                        if (!chosen.usable(s.drive.now)) {
                          setState(() {
                            _clear();
                            _error = 'Bitte Wege erneut prüfen.';
                          });
                          return;
                        }
                        Navigator.pop(context, chosen);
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

class _ParkingTimes extends StatefulWidget {
  const _ParkingTimes(this.session, this.offer);
  final CityVisit session;
  final ParkingChoice offer;
  @override
  State<_ParkingTimes> createState() => _ParkingTimesState();
}

class _ParkingTimesState extends State<_ParkingTimes> {
  final fields = CityNumbers();
  static const parking = 'Suche und Ausstieg in Min.';
  static const outbound = 'Hinweg zur Tür in Min.';
  static const back = 'Rückweg zum Auto in Min.';
  String? error;

  @override
  void dispose() {
    fields.dispose();
    super.dispose();
  }

  void _confirm() {
    final s = widget.session;
    if (!s.canPark || ModalRoute.isCurrentOf(context) != true) return;
    try {
      final result = widget.offer.change(
        s,
        parking: fields.whole(parking, max: 4320),
        outbound: fields.whole(outbound, max: 4320),
        back: fields.whole(back, max: 4320),
        now: s.drive.now,
      );
      Navigator.pop(context, result);
    } on FormatException catch (e) {
      setState(() => error = e.message);
    } on RouteException catch (e) {
      setState(() => error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final offer = widget.offer;
    final rail = offer.garage.parkRide;
    final there = offer.roads.there.minutes,
        returnWalk = offer.roads.back.minutes;
    final draft = widget.session.draft;
    final visit = draft.visits.last;
    final pause = parkingPause(widget.session);
    final previous = draft.extras;
    void clear() => setState(() => error = null);
    return AlertDialog(
      scrollable: true,
      title: const Text('Zeiten übernehmen'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${offer.garage.name} · ${offer.stay} Min. Parkdauer. Besuch $pause Min.',
          ),
          Text(
            rail
                ? 'Zur Haltestelle $there Min., zurück $returnWalk Min. Gib die gesamten Wege mit Fahrt, Umstieg und Wartezeit an.'
                : 'Ab Ausgang $there Min. zur Tür, $returnWalk Min. zurück. Ergänze bei Bedarf die Wege im Gebäude.',
          ),
          fields.field(parking, clear, initial: '${previous.parking}'),
          fields.field(
            outbound,
            clear,
            initial: rail
                ? null
                : '${visit.basePause == null && previous.walking > there ? previous.walking : there}',
          ),
          fields.field(back, clear, initial: rail ? null : '$returnWalk'),
          const Text(
            'Für den Termin zählen Suche, Ausstieg und Hinweg. Als Zwischenstopp umfasst der Aufenthalt auch Besuch und Rückweg.',
          ),
          if (error != null) Text(error!),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          onPressed: _confirm,
          child: const Text('In die Planung übernehmen'),
        ),
      ],
    );
  }
}
