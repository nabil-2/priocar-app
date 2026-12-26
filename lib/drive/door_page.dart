import 'package:flutter/material.dart';
import 'city_controls.dart';
import 'door_arrival.dart';
import 'municipal_data.dart';
import 'places.dart';
import 'parking_choice.dart';
import 'parking_time.dart';

/// Only suggest a nearby *entrance* reference. The start of a measurement
/// is not necessarily the actual entry, and never an observed door arrival.
DateTime? suggestedEntry(
  PlaceLibrary? library,
  ParkingChoice offer,
  DateTime now,
) {
  final note = library?.parkingNote,
      place = library?.lastParking,
      stamp = library?.parkedAt;
  if (note == null ||
      !note.entrance ||
      place == null ||
      stamp == null ||
      offer.garage.parkRide ||
      stamp.isAfter(now) ||
      now.difference(stamp) > const Duration(days: 7) ||
      (note.accuracy ?? double.infinity) > 35 ||
      nearbyDistance(place.point, offer.entry) > 75) {
    return null;
  }
  return stamp;
}

class DoorPage extends StatefulWidget {
  const DoorPage(this.offer, this.target, {this.places, super.key});
  final ParkingChoice offer;
  final String target;
  final PlaceLibrary? places;
  @override
  State<DoorPage> createState() => _DoorState();
}

class _DoorState extends State<DoorPage> {
  ParkingChoice get o => widget.offer;
  final n = CityNumbers();
  int get band => (o.roads.there.meters / 250).floor().clamp(0, 100);
  String get facility => o.garage.data.id;
  List<DoorSample> history = [];
  DoorWindow? window;
  String? info;
  bool busy = true;
  DateTime? day;
  TimeOfDay? time;
  @override
  void initState() {
    super.initState();
    _history();
  }

  @override
  void dispose() {
    n.dispose();
    super.dispose();
  }

  Future<void> _history({DoorSample? add, bool clear = false}) async {
    setState(() {
      busy = true;
      info = null;
      window = null;
    });
    try {
      if (add != null && !await DoorJournal.append(add)) {
        throw StateError('append');
      }
      if (clear && !await DoorJournal.clear()) {
        throw StateError('clear');
      }
      history = await DoorJournal.load();
      if (add != null) {
        day = null;
        time = null;
        info = 'Besuch gespeichert.';
      }
      if (clear) {
        info = 'Alle bestätigten Besuche gelöscht.';
      }
    } catch (_) {
      info = 'Lokaler Speicher nicht verfügbar.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _reset() => setState(() {
    window = null;
    info = null;
  });
  int _v(String label) => n.whole(label, max: 240);
  static const fields = [
    'Suche',
    'Ausstieg und Weg zum Ausgang',
    'Zusätzliche Suche',
    'Zusätzlich bis zum Ausgang',
    'Zusätzlich zu Fuß',
  ];
  void _estimate() {
    _reset();
    try {
      final v = fields.map(_v).toList();
      window = doorWindow(
        samples: history,
        facility: facility,
        arrival: o.arrival,
        walkBand: band,
        walkMinutes: o.roads.there.minutes,
        searchMinutes: v[0],
        exitMinutes: v[1],
        extraSearch: v[2],
        extraExit: v[3],
        extraWalk: v[4],
      );
    } on FormatException catch (e) {
      info = e.message;
    }
  }

  Future<void> _save() async {
    try {
      final d = day!, t = time!;
      final wall = DateTime.utc(d.year, d.month, d.day, t.hour, t.minute);
      final visit = DoorSample(
        facility,
        wall.weekday,
        wall.hour ~/ 6,
        band,
        _v('Tatsächliche Suche'),
        _v('Tatsächlich bis zum Ausgang'),
        _v('Tatsächlich zu Fuß'),
      );
      final start = berlinInstant(wall);
      if (start == null ||
          start.add(Duration(minutes: visit.total)).isAfter(DateTime.now()) ||
          visit.walk == 0 && o.roads.there.minutes > 0) {
        throw const FormatException(
          'Nur abgeschlossene Besuche mit gültigen Zeiten bestätigen.',
        );
      }
      await _history(add: visit);
    } on FormatException catch (e) {
      setState(() => info = e.message);
    }
  }

  Future<void> _when({DateTime? suggestion}) async {
    final now = berlinWall(DateTime.now());
    final initial = suggestion == null ? now : berlinWall(suggestion);
    final date = await showDatePicker(
      context: context,
      firstDate: DateTime(now.year - 4),
      lastDate: now,
      initialDate: initial,
    );
    if (date == null || !mounted) return;
    final clock = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (clock != null && mounted) {
      setState(() {
        day = date;
        time = clock;
      });
    }
  }

  String at(int minutes) =>
      civilTime(o.arrival.add(Duration(minutes: minutes)));
  @override
  Widget build(BuildContext context) {
    final w = window;
    final drive = o.roads.plan.route.seconds!.ceil();
    final stops = (o.arrival.difference(o.checked).inSeconds - drive) ~/ 60;
    return Scaffold(
      appBar: AppBar(title: const Text('Ankunft an der Tür')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(widget.target, style: Theme.of(context).textTheme.titleLarge),
            Text(
              'Abfahrt ${civilTime(o.checked)} · Fahrt ${(drive / 60).ceil()} Min. · vorherige Pausen $stops Min.',
            ),
            Text('Einfahrt ${o.garage.name} · ${at(0)}'),
            Text('Vom Ausgang zur Tür · ${walkLabel(o.roads.there)}'),
            const StreetCredit(),
            const Text(
              'Alle Angaben in Minuten. Rechne Wege im Gebäude und Lücken bis zum Wegenetz selbst ein.',
            ),
            for (final f in fields.take(2)) n.field(f, _reset),
            const SizedBox(height: 12),
            const Text('Verzögerungen bei voller Anlage im selben Szenario'),
            for (final f in fields.skip(2)) n.field(f, _reset),
            FilledButton(
              onPressed: busy ? null : _estimate,
              child: const Text('Zeitfenster berechnen'),
            ),
            if (w != null) ...[
              Text(
                'An der Tür etwa ${at(w.typical)}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(
                'Spanne ${at(w.low)} bis ${at(w.high)} · ab Einfahrt ${w.low}–${w.high} Min.',
              ),
              Text(
                '${w.related} vergleichbare Besuche, davon ${w.local} hier am gleichen Wochentag und Tagesabschnitt. Eigene Szenarien, keine garantierte Ankunft.',
              ),
              Text(
                'Rückweg zum Ausgang · ${walkLabel(o.roads.back)}. Ausfahrt bis ${civilTime(o.leave)}.',
              ),
              if (w.high + o.roads.back.minutes >= o.stay)
                const Text('Die Parkdauer kann für den Rückweg zu kurz sein.'),
            ],
            const Divider(),
            if (info != null) Text(info!),
            Text('${history.length} bestätigte Besuche lokal gespeichert'),
            if (history.isNotEmpty)
              OutlinedButton(
                onPressed: busy
                    ? null
                    : () async {
                        final yes = await showDialog<bool>(
                          context: context,
                          builder: (c) => AlertDialog(
                            title: const Text('Alle Türzeiten löschen?'),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(c, false),
                                child: const Text('Abbrechen'),
                              ),
                              TextButton(
                                onPressed: () => Navigator.pop(c, true),
                                child: const Text('Löschen'),
                              ),
                            ],
                          ),
                        );
                        if (yes == true && mounted) {
                          await _history(clear: true);
                        }
                      },
                child: const Text('Türzeiten löschen'),
              ),
            if (facility.isNotEmpty)
              ExpansionTile(
                title: const Text('Früheren Besuch bestätigen'),
                children: [
                  const Text(
                    'Nur für diesen Weg. Bis zu 160 Besuche bleiben auf dem Gerät. Gespeichert werden Anlagenkennung, Wochentag, Sechsstundenblock, Weglängenklasse und drei Dauern.',
                  ),
                  if (suggestedEntry(widget.places, o, DateTime.now()) !=
                      null) ...[
                    const Text(
                      'Eine vorgemerkte Einfahrt liegt in der Nähe. Prüfe dieselbe Anlage sowie Datum und tatsächliche Einfahrtszeit.',
                    ),
                    OutlinedButton(
                      onPressed: busy
                          ? null
                          : () {
                              final entry = suggestedEntry(
                                widget.places,
                                o,
                                DateTime.now(),
                              );
                              if (entry != null) _when(suggestion: entry);
                            },
                      child: const Text('Zeit aus Parkdeck prüfen'),
                    ),
                  ],
                  OutlinedButton(
                    onPressed: busy ? null : _when,
                    child: Text(
                      day == null
                          ? 'Einfahrt in Hamburg wählen'
                          : '${day!.day}.${day!.month}.${day!.year} · ${time!.format(context)}',
                    ),
                  ),
                  for (final f in [
                    'Tatsächliche Suche',
                    'Tatsächlich bis zum Ausgang',
                    'Tatsächlich zu Fuß',
                  ])
                    n.field(f, () {}, enabled: !busy),
                  FilledButton(
                    onPressed: busy || day == null ? null : _save,
                    child: const Text('Abgeschlossenen Besuch speichern'),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
