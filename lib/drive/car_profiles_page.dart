import 'package:flutter/material.dart';
import 'car_profiles.dart';
import 'city_controls.dart';
import 'drive.dart';
import 'vehicle_probe.dart';

class CarProfilesPage extends StatefulWidget {
  const CarProfilesPage(this.d, {super.key});
  final Drive d;
  @override
  State<CarProfilesPage> createState() => _CarList();
}

class _CarList extends State<CarProfilesPage> {
  ProfileBook book = ProfileBook([], null);
  CarFacts facts = noFacts;
  String? info;
  bool busy = true;
  bool get canChange {
    final d = widget.d;
    return !busy &&
        !d.demo &&
        d.visible &&
        d.route == null &&
        !d.tripActive &&
        (d.currentSpeedKmh ?? 0) < 1;
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      book = await ProfileBook.load();
    } catch (_) {
      info = 'Lokaler Speicher nicht verfügbar.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> read() async {
    if (!canChange) return;
    setState(() {
      busy = true;
      info = null;
      facts = noFacts;
    });
    try {
      final raw = await VehicleProbe.channel.invokeMethod<Map>('identify');
      facts = carFacts(raw ?? {});
      if (facts == noFacts) {
        info = 'Kein Modell verfügbar. Bitte selbst wählen.';
      }
    } catch (_) {
      info = 'Host nicht erreichbar. Bitte selbst wählen.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> apply(ProfileBook next, {CarProfile? select}) async {
    if (!canChange) return;
    setState(() {
      busy = true;
      info = null;
    });
    try {
      if (!await next.save()) {
        throw const FormatException(
          'Bis 24 Profile, je ein eindeutiger Kurzname.',
        );
      }
      if (!mounted) return;
      book = next;
      final d = widget.d;
      if (select != null &&
          d.route == null &&
          !d.tripActive &&
          d.visible &&
          !d.demo &&
          (d.currentSpeedKmh ?? 0) < 1) {
        d.garage.select(select.body);
      }
    } on FormatException catch (e) {
      info = e.message;
    } catch (_) {
      info = 'Speichern nicht möglich.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> edit([CarProfile? old]) async {
    if (!canChange) return;
    final choice = await Navigator.push<CarProfile>(
      context,
      MaterialPageRoute(builder: (_) => _CarEditor(old, facts)),
    );
    if (!mounted || choice == null || !canChange) return;
    final active = old != null && old.alias == book.active;
    await apply(
      ProfileBook([
        ...book.cars.where((p) => p != old),
        choice,
      ], active ? null : book.active),
    );
  }

  Future<void> decide(CarProfile p, bool remove) async {
    if (!canChange) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(remove ? 'Profil löschen?' : 'Profil verwenden?'),
        content: Text(
          '${p.alias} · ${p.height} m mit Aufbau · ${p.power.label} · ${p.body.label}\n${remove ? 'Die Darstellung bleibt ausgewählt.' : 'Ich stehe und habe Fahrzeug und aktuellen Dachaufbau geprüft.'}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(remove ? 'Löschen' : 'Bestätigen'),
          ),
        ],
      ),
    );
    if (!mounted || ok != true || !canChange) return;
    if (remove) {
      await apply(
        ProfileBook(
          book.cars.where((o) => o != p).toList(),
          book.active == p.alias ? null : book.active,
        ),
      );
    } else {
      await apply(ProfileBook(book.cars, p.alias), select: p);
    }
  }

  @override
  Widget build(BuildContext context) {
    final possible = profileMatches(facts, book.cars);
    return Scaffold(
      appBar: AppBar(title: const Text('Fahrzeugprofile')),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: widget.d,
          builder: (context, _) => ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'Nur im Stand vor Fahrtbeginn. Modellangaben von Android Auto dienen zur Auswahl. Die App verwendet weder Kennzeichen noch Fahrgestellnummer. Höhe und Aufbau immer selbst prüfen.',
              ),
              OutlinedButton(
                onPressed: canChange ? read : null,
                child: const Text('Modell von Android Auto prüfen'),
              ),
              if (facts != noFacts) ...[
                Text('${facts.make} ${facts.model} ${facts.year ?? ''}'),
                Text(
                  possible.length > 1
                      ? 'Mehrere passende Profile. Bitte selbst wählen.'
                      : possible.isEmpty
                      ? 'Keine sichere Übereinstimmung.'
                      : 'Ein Vorschlag. Fahrzeug und Aufbau prüfen.',
                ),
              ],
              if (info != null) Text(info!),
              if (!busy && !canChange)
                const Text('Änderungen erst nach Fahrtende im Stand.'),
              FilledButton(
                onPressed: canChange ? () => edit() : null,
                child: const Text('Neues Profil'),
              ),
              if (book.chosen != null)
                OutlinedButton(
                  onPressed: canChange
                      ? () => apply(ProfileBook(book.cars, null))
                      : null,
                  child: const Text('Ohne Profil fahren'),
                ),
              for (final p in book.cars)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '${p.alias}${book.active == p.alias ? ' · gewählt' : ''}',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        if (possible.contains(p))
                          const Text('Mögliche Übereinstimmung'),
                        if (matchCar(facts, p.facts) < 0)
                          const Text('Modellangaben widersprechen sich.'),
                        Text(
                          '${p.facts.make} ${p.facts.model} ${p.facts.year ?? ''} · ${p.height} m mit Aufbau · ${p.power.label} · ${p.plug}',
                        ),
                        Text(
                          'Reserve ${p.reserve} ${p.unit} · bei 50/120 km/h ${p.slow}/${p.fast} ${p.unit} pro 100 km · Ansicht ${p.body.label}',
                        ),
                        Wrap(
                          children: [
                            TextButton(
                              onPressed: canChange
                                  ? () => decide(p, false)
                                  : null,
                              child: const Text('Auswählen'),
                            ),
                            TextButton(
                              onPressed: canChange ? () => edit(p) : null,
                              child: const Text('Bearbeiten'),
                            ),
                            TextButton(
                              onPressed: canChange
                                  ? () => decide(p, true)
                                  : null,
                              child: const Text('Löschen'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CarEditor extends StatefulWidget {
  const _CarEditor(this.old, this.facts);
  final CarProfile? old;
  final CarFacts facts;
  @override
  State<_CarEditor> createState() => _Edit();
}

class _Edit extends State<_CarEditor> {
  final n = CityNumbers();
  late CarPower power = widget.old?.power ?? CarPower.petrol;
  late Vehicle body = widget.old?.body ?? Vehicle.arrow;
  String? error;
  @override
  void dispose() {
    n.dispose();
    super.dispose();
  }

  static const numeric = [
    'Baujahr (optional)',
    'Gesamthöhe mit Aufbau in m',
    'Reserve',
    'Verbrauch bei 50 km/h',
    'Verbrauch bei 120 km/h',
  ];
  void save() {
    try {
      final year = n.optional(numeric.first, max: DateTime.now().year + 2.0);
      if (year != null && (year < 1886 || year != year.truncate())) {
        throw const FormatException('Baujahr prüfen.');
      }
      final id = carFacts({
        'make': n.input('Hersteller').text,
        'model': n.input('Modell').text,
        'year': year?.toInt(),
      });
      final p = CarProfile(
        alias: n.input('Kurzname').text.trim(),
        facts: id,
        height: n.value(numeric[1], max: 6),
        power: power,
        reserve: n.value(numeric[2]),
        slow: n.value(numeric[3]),
        fast: n.value(numeric[4]),
        plug: n.input('Stecker').text.trim(),
        body: body,
      );
      if (!p.valid) {
        throw const FormatException(
          'Kurzname, Höhe, Reserve und Verbrauch prüfen.',
        );
      }
      Navigator.pop(context, p);
    } on FormatException catch (e) {
      setState(() => error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final old = widget.old, f = widget.old?.facts ?? widget.facts;
    final first = [f.year, old?.height, old?.reserve, old?.slow, old?.fast];
    return Scaffold(
      appBar: AppBar(title: const Text('Profil bearbeiten')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Nur lokal speichern. Verwende einen Kurznamen ohne Kennzeichen. Nach Änderungen muss das Profil neu gewählt werden.',
            ),
            for (final entry in {
              'Kurzname': old?.alias ?? '',
              'Hersteller': f.make,
              'Modell': f.model,
              'Stecker': old?.plug ?? '',
            }.entries)
              TextField(
                controller: n.input(entry.key, entry.value),
                maxLength: entry.key == 'Kurzname' ? 40 : 60,
                decoration: InputDecoration(labelText: entry.key),
              ),
            DropdownButtonFormField<CarPower>(
              initialValue: power,
              decoration: const InputDecoration(labelText: 'Antrieb'),
              items: [
                for (final v in CarPower.values)
                  DropdownMenuItem(value: v, child: Text(v.label)),
              ],
              onChanged: (v) => setState(() => power = v!),
            ),
            Text(
              power == CarPower.electric
                  ? 'Reserve in kWh, Verbrauch in kWh/100 km'
                  : 'Reserve in Litern, Verbrauch in l/100 km',
            ),
            for (final f in numeric.asMap().entries)
              n.field(f.value, () {}, initial: first[f.key]?.toString()),
            DropdownButtonFormField<Vehicle>(
              initialValue: body,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Darstellung auf der Karte',
              ),
              items: [
                for (final v in Vehicle.values)
                  DropdownMenuItem(value: v, child: Text(v.label)),
              ],
              onChanged: (v) => setState(() => body = v!),
            ),
            if (error != null) Text(error!),
            FilledButton(
              onPressed: save,
              child: const Text('Profil speichern'),
            ),
          ],
        ),
      ),
    );
  }
}
