import 'package:latlong2/latlong.dart' show LatLng;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'city_controls.dart';
import 'city_visit.dart';
import 'map.dart' show MapPointPicker;
import 'municipal_data.dart';
import 'parking_choice.dart';
import 'parking_time.dart';
import 'route.dart';
import 'street_meter.dart';

class MeterPage extends StatefulWidget {
  const MeterPage(this.s, this.stay, {super.key, this.load = streetMeters});
  final CityVisit s;
  final int stay;
  final Future<List<StreetMeter>> Function(
    LatLng point, {
    required bool Function() current,
  })
  load;
  @override
  State<MeterPage> createState() => _MeterState();
}

class _MeterState extends State<MeterPage> {
  CityVisit get s => widget.s;
  final n = CityNumbers();
  int get last => s.plan.stops.length - 1;
  bool current() =>
      mounted && s.canPark && ModalRoute.isCurrentOf(context) == true;
  bool busy = false, confirmed = false, free = false, normal = false;
  List<StreetMeter>? rows;
  StreetMeter? selected;
  Place? point;
  String? error;
  String street = '';
  ParkingChoice? result;
  MeterFee? fee;
  @override
  void dispose() {
    n.dispose();
    super.dispose();
  }

  void clear() {
    error = null;
    result = null;
    fee = null;
  }

  void reset() {
    clear();
    point = null;
    confirmed = free = normal = false;
    n.input('Bestätigter Gesamtpreis in € (optional)').clear();
  }

  Future<void> search() async {
    if (busy || !current()) return;
    setState(() {
      busy = true;
      reset();
      selected = null;
      rows = null;
    });
    try {
      if (!await s.online(current)) {
        if (current()) error = 'Offline. Die Stadt wurde nicht abgefragt.';
        return;
      }
      final found = await widget.load(s.door(last), current: current);
      if (current()) rows = found;
    } catch (_) {
      error = 'Automatendaten derzeit nicht verfügbar.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> pick(StreetMeter m) async {
    if (busy || !current()) return;
    final p = await Navigator.push<Place>(
      context,
      parkingRoute(
        s,
        MapPointPicker(
          s.drive,
          Place(m.name, m.center),
          validate: (p) => nearbyDistance(p, m.center) > 150
              ? 'Markiere den Abschnitt am Automaten.'
              : null,
        ),
      ),
    );
    if (p != null && current()) {
      setState(() {
        reset();
        point = p;
      });
    }
  }

  Future<void> route(StreetMeter m) async {
    if (busy || !current() || point == null || !confirmed) return;
    setState(() {
      clear();
      busy = true;
    });
    try {
      final manual = n.cents('Bestätigter Gesamtpreis in € (optional)');
      final entry = point!.point;
      final roads = await s.roads(last, Place(m.name, entry), entry, current);
      if (!current()) return;
      final now = s.drive.now, stay = widget.stay;
      final arrival = garageArrival(now, s, roads.plan.route.seconds!);
      final quote = m.fee(
        arrival,
        stay,
        missingFree: free,
        holidayNormal: normal,
      );
      fee = quote;
      if (quote.exceeds) {
        error = 'Die Höchstparkdauer reicht nicht aus.';
        return;
      }
      if ((m.maximum ?? 0) <= 0 && manual == null) {
        error =
            'Höchstdauer unklar. Dauer und Gesamtpreis vor Ort prüfen und Preis eintragen.';
        return;
      }
      result = ParkingChoice(
        garage: m,
        entry: entry,
        exit: entry,
        checked: now,
        arrival: arrival,
        stay: stay,
        roads: roads,
        visitMinutes: parkingPause(s),
        accessible: false,
        charger: false,
        userPrice: manual,
        calculated: quote.cents,
        missingFree: free,
        holidayNormal: normal,
      );
    } on FormatException catch (e) {
      error = e.message;
    } on RouteException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Keine durchgehende Verbindung.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget edit(StreetMeter m) {
    final offer = result;
    Widget confirm(String title, bool value, ValueChanged<bool> change) =>
        CheckboxListTile(
          value: value,
          title: Text(title),
          onChanged: busy
              ? null
              : (v) => setState(() {
                  clear();
                  change(v!);
                }),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(m.name, style: Theme.of(context).textTheme.titleLarge),
        Text(m.price),
        Text(m.hours),
        Text(m.flags),
        if (rows!.any(m.differs))
          const Text(
            'Abweichende Angaben in derselben Straße. Nummer, Zone und Straßenseite am Schild abgleichen.',
          ),
        const Text(
          'Eine Automatenposition sagt nichts über freie Plätze aus. Stellplatz für beide Fußwege selbst markieren.',
        ),
        OutlinedButton(
          onPressed: busy ? null : () => pick(m),
          child: Text(
            point == null ? 'Stellplatz markieren' : 'Stellplatz ändern',
          ),
        ),
        confirm(
          'Fehlende Tageszeiten laut Schild gebührenfrei',
          free,
          (v) => free = v,
        ),
        confirm(
          'Auch an Feiertagen gilt hier der normale Tarif',
          normal,
          (v) => normal = v,
        ),
        n.field(
          'Bestätigter Gesamtpreis in € (optional)',
          () => setState(clear),
          enabled: !busy,
        ),
        confirm(
          'Straßenseite, Automat, Verbote, Höchstdauer und Bewohnerregeln geprüft',
          confirmed,
          (v) => confirmed = v,
        ),
        const Text(
          'Beim Prüfen erhält der Routendienst Start, Stopps und Stellplatz. FOSSGIS erhält Stellplatz und Ziel für beide Fußwege.',
        ),
        FilledButton(
          onPressed: busy || !confirmed || point == null
              ? null
              : () => route(m),
          child: const Text('Wege und Parkgebühr prüfen'),
        ),
        if (fee?.holiday == true && !normal)
          const Text('Feiertag in Hamburg. Sonderregelung vor Ort prüfen.'),
        if (offer != null) ...[
          VisitSummary(offer.roads),
          Text(
            '${civilTime(offer.arrival)} bis ${civilTime(offer.leave)} · ${fee?.paid == null ? 'Gebührenzeit unklar' : '${fee!.paid} gebührenpflichtige Min.'}',
          ),
          Text(
            '${euros(offer.price)} · ${offer.userPrice != null ? 'eigene Angabe' : 'anteilige Schätzung mit Mindestbetrag, Takt und Sondertarife prüfen'}',
          ),
          if (!offer.fits)
            const Text(
              'Besuch und beide Fußwege dauern länger als die Parkzeit.',
            ),
          ParkingTimer(offer.roads.back.minutes),
          FilledButton(
            onPressed: !offer.fits
                ? null
                : () {
                    if (!current()) return;
                    if (!offer.usable(s.drive.now)) {
                      setState(() {
                        clear();
                        error = 'Bitte Wege erneut prüfen.';
                      });
                      return;
                    }
                    Navigator.pop(context, offer);
                  },
            child: const Text('Straßenplatz aufnehmen'),
          ),
        ],
        OutlinedButton(
          onPressed: busy
              ? null
              : () => setState(() {
                  reset();
                  selected = null;
                }),
          child: const Text('Anderen Automaten wählen'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final found = rows
        ?.where((m) => m.name.toLowerCase().contains(street))
        .toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Parkscheinautomaten')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'Parkdauer ${widget.stay} Min. · Freie und Hansestadt Hamburg · Parkscheinautomaten · dl-de/by-2-0',
            ),
            if (selected == null) ...[
              const Text(
                'Suche bis 750 m. Ein gerundetes Suchgebiet geht an Hamburg. Keine Zahlung.',
              ),
              FilledButton(
                onPressed: busy ? null : search,
                child: const Text('Automaten suchen'),
              ),
              if (found != null) ...[
                TextFormField(
                  initialValue: street,
                  decoration: const InputDecoration(
                    labelText: 'Straße oder Standortnummer',
                  ),
                  onChanged: (v) =>
                      setState(() => street = v.trim().toLowerCase()),
                ),
                Text('${found.length} aktive Automaten gefunden'),
                for (final m in found)
                  ListTile(
                    title: Text(m.name),
                    subtitle: Text(
                      '${m.distance.round()} m Luftlinie · ${m.price}',
                    ),
                    onTap: () => setState(() {
                      reset();
                      selected = m;
                    }),
                  ),
              ],
            ] else
              edit(selected!),
            if (busy) const LinearProgressIndicator(),
            if (error != null) Text(error!),
          ],
        ),
      ),
    );
  }
}

class ParkingTimer extends StatefulWidget {
  const ParkingTimer(this.walk, {super.key});
  final int walk;
  @override
  State<ParkingTimer> createState() => _TimerState();
}

class _TimerState extends State<ParkingTimer> {
  final n = CityNumbers();
  String? feedback;
  bool waiting = false;
  static const channel = MethodChannel('priocar/device');
  @override
  void dispose() {
    n.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    if (waiting) return;
    setState(() => waiting = true);
    try {
      final now = DateTime.now(),
          end = now.add(
            Duration(minutes: n.whole('Restminuten laut Parkschein')),
          );
      final seconds = timerSeconds(
        end,
        now,
        widget.walk,
        n.whole('Zusätzlicher Puffer'),
      );
      if (seconds == null) {
        throw const FormatException(
          'Restzeit prüfen. Rückweg bereits antreten oder Timer manuell stellen.',
        );
      }
      final sent = await channel.invokeMethod<bool>('parkingTimer', seconds);
      feedback = sent == true
          ? 'Timer in der Uhr prüfen und ggf. bestätigen.'
          : 'Uhr nicht verfügbar. Bitte selbst erinnern.';
    } on FormatException catch (e) {
      feedback = e.message;
    } catch (_) {
      feedback = 'Uhr nicht verfügbar. Bitte selbst erinnern.';
    } finally {
      if (mounted) setState(() => waiting = false);
    }
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
    title: const Text('Erinnerung zum Rückweg'),
    children: [
      Text(
        'Nur mit tatsächlicher Restzeit starten, auf ganze Minuten abrunden. ${widget.walk} Gehminuten und Puffer werden abgezogen. Die Uhr erhält nur die Timerdauer und einen allgemeinen Hinweis. Keine Zahlung.',
      ),
      for (final field in [
        'Restminuten laut Parkschein',
        'Zusätzlicher Puffer',
      ])
        n.field(
          field,
          () => setState(() => feedback = null),
          enabled: !waiting,
        ),
      OutlinedButton(
        onPressed: waiting ? null : _start,
        child: const Text('Timer in der Uhr öffnen'),
      ),
      if (feedback != null) Text(feedback!),
    ],
  );
}
