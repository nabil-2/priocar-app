import 'dart:async';
import 'package:flutter/material.dart';
import 'bike_access.dart';
import 'city_controls.dart';
import 'city_visit.dart';
import 'municipal_data.dart';
import 'parking_choice.dart';
import 'route.dart';

class BikePage extends StatefulWidget {
  const BikePage(this.s, this.o, {super.key});
  final CityVisit s;
  final ParkingChoice o;
  @override
  State<BikePage> createState() => _BikeState();
}

class _BikeState extends State<BikePage> {
  ParkingChoice get o => widget.o;
  CityVisit get s => widget.s;
  final n = CityNumbers();
  Timer? timer;
  List<BikeHub>? all;
  BikeHub? pick, drop;
  BikeChain? chain;
  String? error;
  bool permitted = false, busy = false;
  int wait = 0, fee = 0;
  double chance = 0;
  bool current() =>
      mounted && s.canPark && ModalRoute.isCurrentOf(context) == true;
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    n.dispose();
    super.dispose();
  }

  void clear() {
    error = null;
    chain = null;
  }

  Future<void> search() async {
    if (busy || !current()) return;
    setState(() {
      clear();
      busy = true;
      pick = drop = null;
      all = null;
      permitted = false;
    });
    try {
      if (!await s.online(current)) {
        if (current()) error = 'Offline. Die Stationen wurden nicht abgefragt.';
        return;
      }
      final hubs = await bikeStations(o.exit, current: current);
      if (current()) all = hubs;
    } catch (_) {
      error = 'Dienst ausgefallen. Direkter Fußweg bleibt verfügbar.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  static const inputs = [
    'Wartezeit vor Abbruch in Min.',
    'Erfolg für Ausleihe und Rückgabe in %',
    'Bestätigter Preis in €',
  ];
  Future<void> calculate() async {
    if (busy || !current() || !permitted || pick == null || drop == null) {
      return;
    }
    setState(() {
      busy = true;
      clear();
    });
    try {
      wait = n.whole(inputs[0], max: 240);
      chance = n.value(inputs[1], max: 100) / 100;
      fee =
          n.cents(inputs[2]) ??
          (throw const FormatException(
            'Tarif beim Anbieter prüfen und eintragen.',
          ));
      if (!await s.online(current)) {
        if (current()) error = 'Offline. Die Wege wurden nicht angefragt.';
        return;
      }
      final value = await bikeChain(
        s.drive.services,
        o.exit,
        pick!,
        drop!,
        o.garage.goal,
        current,
      );
      if (current()) chain = value;
    } on FormatException catch (e) {
      error = e.message;
    } on RouteException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Umstieg nicht berechenbar. Fußweg verwenden.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget stations(bool start) {
    final point = start ? o.exit : o.garage.goal;
    final sites = nearHubs(all!, point);
    final chosen = start ? pick : drop;
    final now = DateTime.now();
    return ExpansionTile(
      title: Text(
        chosen?.name ?? (start ? 'Ausleihe wählen' : 'Rückgabe wählen'),
      ),
      subtitle: Text(
        '${sites.length} Stationen bis 1 km · ${start ? 'Start' : 'Ziel'}',
      ),
      children: [
        for (final h in sites)
          ListTile(
            selected: chosen == h,
            title: Text(h.name),
            subtitle: Text(
              '${nearbyDistance(point, h.point).ceil()} m Luftlinie${start ? ' · Räder ${h.free(now) ?? 'unbekannt'} · ${reportStamp(h.at)}\nLastenräder ${h.cargoFree(now) ?? 'unbekannt'} · ${reportStamp(h.cargoAt)}' : ''}',
            ),
            onTap: busy
                ? null
                : () => setState(() {
                    clear();
                    permitted = false;
                    if (start) {
                      pick = h;
                    } else {
                      drop = h;
                    }
                  }),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final c = chain;
    final live = pick?.free(now);
    final active = (live ?? 0) > 0;
    final direct = o.roads.there;
    final forecast = c?.expected(active ? chance : 0, wait);
    return Scaffold(
      appBar: AppBar(title: const Text('Weiter mit StadtRAD')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('Direkt zu Fuß · ${walkLabel(direct)}'),
            Text('Zurück zum Auto zu Fuß · ${walkLabel(o.roads.back)}'),
            const StreetCredit(),
            const Text(
              'Freie und Hansestadt Hamburg · StadtRAD und SensorThings · dl-de/by-2-0. Für die Zahl der Räder erhält Hamburg ein gerundetes Suchgebiet am Ausgang. Meldungen höchstens fünf Minuten alt.',
            ),
            FilledButton(
              onPressed: busy ? null : search,
              child: const Text('Stationen und Räder abrufen'),
            ),
            if (all != null) ...[
              stations(true),
              stations(false),
              const Text(
                'Nur normale Räder für die Einwegfahrt. Lastenpedelecs müssen zur Heimatstation zurück. Prüfe Rückgabe, Betrieb und Wetter beim Anbieter. Keine Reservierung.',
              ),
              if (pick != null) ...[
                Text(
                  'Ausleihe · ${live ?? 'unbekannt'} Räder · ${reportStamp(pick!.at)}',
                ),
                if (!active)
                  const Text(
                    'Keine aktuelle Freimeldung. Plane mit dem Fußweg.',
                  ),
              ],
              for (final id in inputs)
                n.field(id, () => setState(clear), enabled: !busy),
              const Text(
                '0 € nur bei abgedeckter Fahrt. Gesendete Wegepunkte an FOSSGIS umfassen Ausgang, Stationen und Ziel.',
              ),
              CheckboxListTile(
                value: permitted,
                onChanged: busy
                    ? null
                    : (v) => setState(() {
                        clear();
                        permitted = v!;
                      }),
                title: const Text(
                  'Einwegfahrt, Tarif und Rückgabe an dieser Station geprüft',
                ),
              ),
              FilledButton(
                onPressed: !permitted || busy || pick == null || drop == null
                    ? null
                    : calculate,
                child: const Text('Umstieg und Ersatzweg prüfen'),
              ),
            ],
            if (busy) const LinearProgressIndicator(),
            if (error != null) Text(error!),
            if (c != null) ...[
              Text(
                'Zum Rad · ${walkLabel(c.access)}\nRadfahrt · ${walkLabel(c.ride)}\nZur Tür · ${walkLabel(c.last)}',
              ),
              Text('Bei Erfolg ${c.success} Min. · ${euros(fee)}'),
              Text(
                'Bei Ausfall ab Station zu Fuß · ${walkLabel(c.fallback)}\nMit Umweg und $wait Min. Wartezeit insgesamt ${c.failed(wait)} Min.',
              ),
              if (active)
                Text(
                  'Mit deiner Annahme für die Ankunft etwa ${compactNumber(forecast!)} Min. ab Ausgang. Keine Zusage für das letzte Rad.',
                )
              else
                Text(
                  'Direkt gehen · ${direct.minutes} Min. Ohne gesicherte Ausleihe zählt nur der Ersatzweg.',
                ),
              if (c.failed(wait) + o.visitMinutes + o.roads.back.minutes >
                      o.stay ||
                  c.success + o.visitMinutes + o.roads.back.minutes > o.stay)
                const Text('Die Parkdauer kann für den Rückweg zu kurz sein.'),
            ],
          ],
        ),
      ),
    );
  }
}
