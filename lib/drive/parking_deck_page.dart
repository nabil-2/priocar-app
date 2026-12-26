import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'drive.dart';
import 'map.dart' show MapPointPicker;
import 'parking_deck.dart';
import 'places.dart';
import 'route.dart';

class ParkingDeckPage extends StatefulWidget {
  const ParkingDeckPage(this.drive, {super.key, this.sensors});
  final Drive drive;
  final ParkingSensors? sensors;
  @override
  State<ParkingDeckPage> createState() => _ParkingDeckState();
}

class _ParkingDeckState extends State<ParkingDeckPage>
    with WidgetsBindingObserver {
  Drive get d => widget.drive;
  PlaceLibrary get places => d.places;
  late final sensors = widget.sensors ?? ParkingSensors();
  final heights = TextEditingController(),
      note = TextEditingController(),
      label = TextEditingController();
  final scroll = ScrollController();
  Timer? timer;
  int epoch = 0;
  bool pending = false, running = false, entrance = false, remember = false;
  String? message;
  LatLng? point;
  double? accuracy;
  DateTime? stamp;
  DeckSurvey? survey;
  bool get available =>
      mounted && !d.demo && d.visible && d.parked && !running && !pending;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && running) {
      end(
        'Messung unterbrochen. Nur den Punkt und die Notiz verwenden.',
        discard: true,
      );
    }
  }

  @override
  void dispose() {
    scroll.dispose();
    WidgetsBinding.instance.removeObserver(this);
    epoch++;
    timer?.cancel();
    if (running) unawaited(sensors.stop());
    heights.dispose();
    note.dispose();
    label.dispose();
    super.dispose();
  }

  void end(String text, {bool discard = false}) {
    epoch++;
    timer?.cancel();
    unawaited(sensors.stop());
    setState(() {
      running = false;
      if (discard) survey = null;
      message = text;
    });
  }

  void choose(LatLng p, {double? quality, bool gate = false}) {
    setState(() {
      point = p;
      accuracy = quality;
      stamp = d.now;
      entrance = gate;
      survey = null;
      remember = false;
      message = null;
    });
  }

  Future<void> pick() async {
    final p = await Navigator.push<Place>(
      context,
      MaterialPageRoute(builder: (_) => MapPointPicker(d, places.lastParking)),
    );
    if (mounted && p != null && available) choose(p.point);
  }

  Future<void> start() async {
    if (!available || !d.located || d.here == null) return;
    try {
      final values = deckHeights(heights.text);
      if (values.isEmpty) {
        throw const FormatException(
          'Bekannte Ebenenhöhe eintragen oder Punkt ohne Sensoren merken.',
        );
      }
      choose(d.here!, quality: d.accuracy, gate: true);
      survey = DeckSurvey(values);
    } on FormatException catch (e) {
      setState(() => message = e.message);
      return;
    }
    final ticket = ++epoch;
    setState(() => running = true);
    final success = await sensors.start();
    if (!mounted || epoch != ticket) return;
    if (!success) {
      end(
        'Sensoren nicht verfügbar. Punkt und Notiz bleiben möglich.',
        discard: true,
      );
      return;
    }
    bool reading = false;
    timer = Timer.periodic(const Duration(seconds: 1), (timer) async {
      if (!mounted || ticket != epoch || reading) return;
      reading = true;
      final sample = await sensors.read();
      reading = false;
      if (!mounted || ticket != epoch) return;
      if (!d.visible ||
          d.demo ||
          sample == null ||
          timer.tick > 180 ||
          ModalRoute.isCurrentOf(context) != true) {
        end(
          'Messung beendet. Nur den Punkt und die Notiz verwenden.',
          discard: true,
        );
        return;
      }
      final data = survey!;
      data.sample(sample, d.reversing ? null : d.currentSpeedKmh);
      if (data.finished) {
        end(data.result);
        return;
      }
      setState(() {});
    });
  }

  Future<void> save() async {
    final p = point;
    if (!available || p == null || !places.historyEnabled) return;
    final level = survey?.possible.singleOrNull;
    final name = label.text.trim();
    final details = ParkingNote(
      note: note.text,
      label: name,
      estimate: survey?.result ?? '',
      entrance: entrance,
      accuracy: accuracy,
    );
    setState(() => pending = true);
    final ok = await places.parkAt(
      p,
      note: details,
      measured: stamp,
      remember: remember && level != null && name.isNotEmpty
          ? DeckLabel(p, level, name)
          : null,
    );
    if (!mounted) return;
    setState(() {
      pending = false;
      if (ok && places.lastParking?.point == p && places.historyEnabled) {
        if (scroll.hasClients) scroll.jumpTo(0);
        message = 'Punkt und Notiz lokal gespeichert.';
        point = null;
        survey = null;
        note.clear();
        label.clear();
        remember = false;
      } else {
        message = 'Speichern nicht möglich. Verlauf und Zeitpunkt prüfen.';
      }
    });
  }

  Future<void> clear() async {
    if (!available) return;
    setState(() => pending = true);
    final ok = await places.parkAt(null);
    if (mounted) {
      setState(() {
        pending = false;
        message = ok
            ? 'Parkplatz und Ebenenbezeichnung gelöscht.'
            : 'Löschen nicht möglich.';
      });
    }
  }

  List<Widget> saved(Place park) {
    final data = places.parkingNote;
    final at = places.parkedAt?.toLocal();
    final fixed = d.located && d.here != null;
    final direction = fixed ? parkingDirection(d.here!, park.point) : null;
    final uncertainty = (data?.accuracy ?? 0) + d.accuracy;
    return [
      Text(
        data?.entrance == true ? 'Zurück zur Einfahrt' : 'Zurück zum Parkplatz',
        style: Theme.of(context).textTheme.titleLarge,
      ),
      if (at != null)
        Text(
          '${MaterialLocalizations.of(context).formatShortDate(at)} · ${TimeOfDay.fromDateTime(at).format(context)}',
        ),
      if (data != null) ...[
        if (data.label.isNotEmpty) Text('Beschilderung · ${data.label}'),
        if (data.note.isNotEmpty) Text(data.note),
        if (data.estimate.isNotEmpty) Text(data.estimate),
        Text(
          data.accuracy == null
              ? 'Punkt ohne Genauigkeitsangabe'
              : 'Beim Merken ±${data.accuracy!.ceil()} m',
        ),
      ],
      if (direction == null)
        const Text('Aktueller Standort fehlt. Im Freien erneut prüfen.')
      else if (direction.meters <= math.max(5, uncertainty))
        Text(
          'Im Bereich des Punkts · etwa ${direction.meters} m. Beschilderung prüfen.',
        )
      else
        ListTile(
          leading: Transform.rotate(
            angle: direction.degrees * math.pi / 180,
            child: const Icon(Icons.navigation, size: 40),
          ),
          title: Text(
            '${direction.meters} m Luftlinie · ${direction.degrees}° ab Norden',
          ),
          subtitle: Text('Norden oben · aktuell ±${d.accuracy.ceil()} m'),
        ),
      const Text(
        'Richte die Oberkante nach Norden. Richtung und Entfernung werden lokal aktualisiert. Beachte Mauern, Ebenen und ausgeschilderte Fußwege.',
      ),
    ];
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([d, places]),
    builder: (context, _) {
      final level = survey?.possible.singleOrNull,
          calibration = places.deckLabel;
      return Scaffold(
        appBar: AppBar(title: const Text('Parkdeck und Rückweg')),
        body: SafeArea(
          child: ListView(
            controller: scroll,
            padding: const EdgeInsets.all(16),
            children: [
              if (places.lastParking case final park?) ...saved(park),
              if (places.lastParking != null || calibration != null)
                TextButton(
                  onPressed: available ? clear : null,
                  child: const Text('Parkplatz und Ebenenbezeichnung löschen'),
                ),
              if (!places.historyEnabled)
                const Text(
                  'Verlauf ist pausiert. Das Speichern ist ausgeschaltet.',
                ),
              if (!running) ...[
                const Text(
                  'Im Stand einen Punkt vormerken. Eine neue Speicherung ersetzt den bisherigen Parkplatz.',
                ),
                OutlinedButton(
                  onPressed: available && d.located
                      ? () => choose(d.here!, quality: d.accuracy)
                      : null,
                  child: const Text('Aktuellen Punkt vormerken'),
                ),
                OutlinedButton(
                  onPressed: available ? pick : null,
                  child: const Text('Punkt auf Karte wählen'),
                ),
                const Divider(),
                const Text(
                  'Optional vor der Einfahrt auf ebener Fläche im Stand starten. Telefon flach und fest montieren, Oberkante in Fahrtrichtung. Fünf Sekunden stehen bleiben. Danach bis zu drei Minuten im Vordergrund automatisch messen. Während der Fahrt das Telefon liegen lassen.',
                ),
                TextField(
                  controller: heights,
                  enabled: available,
                  maxLength: 100,
                  decoration: const InputDecoration(
                    labelText: 'Höhe je Ebene in Metern',
                    helperText:
                        'Gleiche Höhe einmal oder ab Einfahrt in Fahrtreihenfolge mit Leerzeichen, z. B. 1,5 3 3.',
                    helperMaxLines: 4,
                  ),
                ),
                OutlinedButton(
                  onPressed: available && d.located ? start : null,
                  child: const Text('An der Einfahrt messen'),
                ),
              ] else ...[
                const LinearProgressIndicator(),
                Text(
                  survey?.baseline == true
                      ? 'Messung läuft · automatischer Stopp nach Stillstand oder drei Minuten.'
                      : 'Referenz im Stand wird erfasst.',
                ),
                OutlinedButton(
                  onPressed: () => end('Messung abgebrochen.', discard: true),
                  child: const Text('Messung abbrechen'),
                ),
              ],
              if (message != null) Text(message!),
              if (point != null && !running) ...[
                Text(entrance ? 'Einfahrt vorgemerkt' : 'Parkpunkt vorgemerkt'),
                if (survey case final s?) ...[
                  Text(
                    'Geschätzte Strecke ${s.meters.round()} m · Drehung ${s.turn.round()}° · Druckhöhe ${s.height?.toStringAsFixed(1) ?? '–'} m',
                  ),
                  const Text(
                    'Fenster, Aufzug und Brücken können die Messung stören. Maßgeblich ist die Beschilderung.',
                  ),
                  if (level != null &&
                      calibration != null &&
                      calibration.matches(point!, level))
                    Text(
                      'Bei derselben Einfahrt und relativen Ebene zuletzt bestätigt · ${calibration.name}',
                    ),
                ],
                TextField(
                  controller: label,
                  enabled: available,
                  maxLength: 40,
                  decoration: const InputDecoration(
                    labelText: 'Bestätigte Beschilderung',
                  ),
                ),
                TextField(
                  controller: note,
                  enabled: available,
                  maxLength: 160,
                  decoration: const InputDecoration(
                    labelText: 'Notiz, z. B. Farbe oder Säule',
                  ),
                ),
                if (level != null)
                  CheckboxListTile(
                    value: remember,
                    onChanged: available
                        ? (v) => setState(() => remember = v!)
                        : null,
                    title: const Text(
                      'Bestätigte Bezeichnung und Einfahrt für weitere Besuche merken',
                    ),
                    subtitle: const Text(
                      'Nur die letzte Zuordnung bleibt auch nach Abfahrt lokal erhalten. Löschen über Parkplatz oder Verlauf.',
                    ),
                  ),
                FilledButton(
                  onPressed: available && places.historyEnabled ? save : null,
                  child: const Text('Punkt und Notiz speichern'),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}
