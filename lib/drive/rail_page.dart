import 'dart:async';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'city_controls.dart';
import 'city_visit.dart';
import 'map.dart' show MapPointPicker;
import 'municipal_data.dart';
import 'parking_choice.dart';
import 'parking_time.dart';
import 'rail_comparison.dart';
import 'rail_connection.dart';
import 'regional_rides.dart';
import 'regional_timetable.dart';
import 'route.dart';

class RailPage extends StatefulWidget {
  const RailPage(this.s, this.o, {this.schedule, super.key});
  final CityVisit s;
  final ParkingChoice o;
  final RailSchedule? schedule;
  @override
  State<RailPage> createState() => _RailState();
}

class _RailState extends State<RailPage> {
  CityVisit get s => widget.s;
  ParkingChoice get o => widget.o;
  final n = CityNumbers();
  final outbound = TextEditingController(),
      inbound = TextEditingController(),
      target = TextEditingController();
  Place? end;
  RegionalTimetable? board;
  RegionalStop? from, to, hub;
  Timer? stale;
  static const transfer = 'Geprüfte Umsteigezeit in Min.';
  StreetPath? there, back;
  bool permitted = false, busy = false, stepFree = false;
  String? error, source;
  RailJourney? trip;
  RailComparison? forComparison;
  int delay = 0;
  double risk = 0;
  bool current() =>
      mounted && s.available && ModalRoute.isCurrentOf(context) == true;
  @override
  void dispose() {
    stale?.cancel();
    n.dispose();
    outbound.dispose();
    inbound.dispose();
    target.dispose();
    super.dispose();
  }

  void clear() {
    stale?.cancel();
    trip = null;
    forComparison = null;
    error = null;
    source = null;
  }

  void reset() => setState(() {
    clear();
    permitted = false;
  });
  void switchMode(RegionalTimetable? value) {
    clear();
    board = value;
    from = to = hub = null;
    end = null;
    there = back = null;
    permitted = false;
    target.clear();
  }

  Future<void> loadStops() async {
    if (busy || !current()) return;
    setState(() {
      busy = true;
      clear();
    });
    try {
      final b = await RegionalTimetable.load(current);
      if (!current()) return;
      if (nearbyStops(b.stops, o.station!, 250).isEmpty ||
          nearbyStops(b.stops, o.garage.goal, 5000).isEmpty) {
        throw const FormatException(
          'Keine passenden Halte im Hamburger Regionalnetz. Markierung prüfen oder Fahrten eintragen.',
        );
      }
      switchMode(b);
    } on FormatException catch (e) {
      error = e.message;
    } catch (_) {
      error =
          'Regionalfahrplan nicht verfügbar. Fahrten lassen sich weiterhin eintragen.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget chooseStop(
    String name,
    List<RegionalStop> choices,
    RegionalStop? selected,
    ValueChanged<RegionalStop?> change, {
    bool optional = false,
  }) {
    return DropdownButton<RegionalStop>(
      isExpanded: true,
      value: selected,
      hint: Text(name),
      items: [
        if (optional)
          const DropdownMenuItem(child: Text('Nur direkte Fahrten')),
        for (final stop in choices)
          DropdownMenuItem(
            value: stop,
            child: Text(stop.name, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: busy
          ? null
          : (v) => setState(() {
              clear();
              permitted = false;
              change(v);
              if (hub == from || hub == to) hub = null;
            }),
    );
  }

  List<Widget> selectBoard(RegionalTimetable b) => [
    const Text(
      'Hamburger Regional- und S-Bahn-Halte · Einstieg höchstens 250 m von der Markierung, Zielhalt bis 5 km zur Tür. Prüfe den Bahnsteig und plane den Weg vom markierten Punkt im Puffer ein.',
    ),
    chooseStop(
      'Einstieg am P+R',
      nearbyStops(b.stops, o.station!, 250),
      from,
      (v) => from = v,
    ),
    if (from != null)
      Text(
        'Markierung bis Halt ca. ${nearbyDistance(o.station!, from!.point).round()} m Luftlinie',
      ),
    chooseStop('Zielhalt', nearbyStops(b.stops, o.garage.goal, 5000), to, (v) {
      to = v;
      end = v == null ? null : Place(v.name, v.point);
      there = back = null;
      target.text = v?.name ?? '';
    }),
    chooseStop(
      'Optionaler Umstieg für beide Wege',
      b.stops.where((s) => s != from && s != to).toList(),
      hub,
      (v) => hub = v,
      optional: true,
    ),
    if (hub != null) ...[
      const Text(
        'Nur einen in beiden Richtungen geprüften Umstieg auswählen. Längere Mindestzeit für alle beteiligten Gleise eintragen.',
      ),
      n.field(transfer, reset, enabled: !busy),
    ],
    OutlinedButton(
      onPressed: busy ? null : () => setState(() => switchMode(null)),
      child: const Text('Fahrten von Hand eintragen'),
    ),
  ];

  Future<void> website() async {
    try {
      final ok = await launchUrl(
        Uri.https('www.hvv.de', '/de/fahrplaene/fahrplanauskunft'),
        mode: LaunchMode.externalApplication,
      );
      if (!ok) {
        throw StateError('link');
      }
    } catch (_) {
      if (mounted) setState(() => error = 'HVV-Auskunft nicht erreichbar.');
    }
  }

  Future<void> pick() async {
    if (busy || !current()) return;
    final p = await Navigator.push<Place>(
      context,
      MaterialPageRoute(
        builder: (_) => MapPointPicker(
          s.drive,
          end ?? Place('Zielhaltestelle', o.garage.goal),
          validate: (loc) => nearbyDistance(loc, o.garage.goal) > 5000
              ? 'Haltestelle bis 5 km vom Ziel wählen.'
              : null,
        ),
      ),
    );
    if (p != null && current()) {
      setState(() {
        clear();
        permitted = false;
        end = p;
        there = back = null;
      });
    }
  }

  static const numbers = [
    'Suche und Ausstieg in Min.',
    'Puffer zum Bahnsteig je Richtung in Min.',
    'Aufenthalt an der Tür in Min.',
    'Verzögerung auf dem Weg zum Zug in Min.',
    'Risiko der Verzögerung in %',
    'Fahrkarte für beide Wege in €',
    'Autokosten in €',
  ];
  Future<void> check() async {
    if (!current() || busy || end == null || !permitted) {
      return;
    }
    setState(() {
      clear();
      busy = true;
    });
    try {
      final now = DateTime.now(), g = o.garage;
      if (!freshReport(o.checked, now, 15) || g.closed || g.free(now) == 0) {
        throw const FormatException('P+R erneut prüfen.');
      }
      final at = now.add(o.arrival.difference(o.checked));
      final until = at.add(Duration(minutes: o.stay));
      if (g.open(at) == false || g.open(until) == false) {
        throw const FormatException('Öffnungszeit reicht nicht aus.');
      }
      final day = berlinWall(o.arrival);
      final park = n.whole(numbers[0]),
          pad = n.whole(numbers[1]),
          visit = n.whole(numbers[2]);
      delay = n.whole(numbers[3]);
      risk = n.value(numbers[4], max: 100) / 100;
      final fare = n.cents(numbers[5]), auto = n.cents(numbers[6]);
      if (fare == null || auto == null || o.price == null) {
        throw const FormatException('Fahrkarte, Park- und Autopreis prüfen.');
      }
      final destination = target.text.trim();
      if (destination.isEmpty) {
        throw const FormatException('Zielhaltestelle angeben.');
      }
      final load = widget.schedule;
      final automatic = board;
      if (automatic != null && (from == null || to == null)) {
        throw const FormatException('Einstieg und Zielhalt wählen.');
      }
      final schedule = automatic != null
          ? await automatic.connections((
              from: from!,
              to: to!,
              via: hub,
              changeMinutes: hub == null ? 0 : n.whole(transfer, max: 60),
              start: at,
              until: until,
              stepFree: stepFree,
            ), current)
          : load == null
          ? (
              outbound: enteredTrains(outbound.text, day),
              inbound: enteredTrains(inbound.text, day),
              reported: null,
              source: 'Eigene HVV-Eingaben',
            )
          : await load((
              start: at,
              until: until,
              station: g.name,
              destination: destination,
              stepFree: stepFree,
            ), current);
      if (!current()) return;
      if (automatic == null &&
          (schedule.outbound.length > 100 || schedule.inbound.length > 100)) {
        throw const FormatException('Fahrplanauswahl eingrenzen.');
      }
      final stamp = schedule.reported;
      source =
          '${schedule.source} · ${freshReport(stamp, DateTime.now(), 5) ? reportStamp(stamp) : 'Fahrplan ohne aktuelle Echtzeitmeldung'}';
      there ??= await s.drive.services.streetPath(
        end!.point,
        g.goal,
        current: current,
      );
      if (!current()) return;
      back ??= await s.drive.services.streetPath(
        g.goal,
        end!.point,
        current: current,
      );
      if (!current()) return;
      if (stamp != null && automatic != null) {
        final remaining = stamp
            .add(const Duration(minutes: 2))
            .difference(DateTime.now());
        if (remaining.isNegative) {
          throw const FormatException('Meldung veraltet. Erneut prüfen.');
        }
        stale = Timer(remaining, () {
          if (mounted) {
            setState(() {
              clear();
              error = 'Echtzeitmeldung veraltet. Anschlüsse erneut prüfen.';
            });
          }
        });
      }
      trip = RailJourney(
        gate: at,
        until: until,
        access: park + o.roads.there.minutes + pad,
        finish: there!.minutes,
        returnWalk: back!.minutes + pad,
        exitWalk: o.roads.back.minutes + park,
        visit: visit,
        price: o.price! + fare + auto,
        stepFree: stepFree,
        closure: false,
        outbound: schedule.outbound,
        inbound: schedule.inbound,
      );
      final parkingExpiry = o.checked.add(const Duration(minutes: 15));
      final liveExpiry = stamp?.add(const Duration(minutes: 2));
      forComparison = RailComparison(
        trip!,
        source: source!,
        ticket: fare,
        car: auto,
        search: park,
        delay: delay,
        risk: risk,
        expires: liveExpiry != null && liveExpiry.isBefore(parkingExpiry)
            ? liveExpiry
            : parkingExpiry,
      );
    } on FormatException catch (e) {
      error = e.message;
    } on RouteException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Verbindung derzeit nicht prüfbar.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget results(RailJourney t) {
    final base = t.options(0), later = t.options(delay);
    final first = base.firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(source!),
        Text(
          'Am Auto ${civilTime(t.gate)} · Ausfahrt bis ${civilTime(t.until)}',
        ),
        Text(
          'Von der Endstation zur Tür ${walkLabel(there!)} · zurück ${walkLabel(back!)}',
        ),
        if (first == null)
          const Text(
            'Keine passende Hin- und Rückfahrt. Letzte Abfahrt und Aufenthalt prüfen.',
          )
        else ...[
          Text(
            'Erster Anschluss ${first.out.label} · nach eigenen Szenarien ${compactNumber(t.catchChance(first.out, delay, risk) * 100)} % erreichbar.',
          ),
          Text(
            later.isEmpty
                ? 'Bei Verzögerung keine passende Verbindung zurück.'
                : 'Bei Verzögerung ${later.first.out.label} um ${civilTime(later.first.out.depart)} · Tür ${civilTime(later.first.door)}',
          ),
          if (forComparison case final saved?)
            OutlinedButton(
              onPressed: () {
                if (current() && DateTime.now().isBefore(saved.expires)) {
                  Navigator.pop(context, saved);
                } else {
                  setState(() {
                    clear();
                    error = 'Anschluss erneut prüfen.';
                  });
                }
              },
              child: const Text('Fahrplan für Parkplatzvergleich merken'),
            ),
          const Text('Auswahl nach Ankunft, Preis, Wegen und Umstiegen'),
          for (final choice in frontier(base).take(6))
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  '${choice.out.label} ${civilTime(choice.out.depart)} → Tür ${civilTime(choice.door)}\nZurück ${choice.back.label} ${civilTime(choice.back.depart)} · Ausfahrt etwa ${civilTime(choice.exit)}\n${euros(choice.price)} gesamt · ${choice.walk} Min. Wege und Puffer · ${choice.changes} Umstiege${choice.out.replacement || choice.back.replacement ? ' · Ersatzverkehr' : ''}',
                ),
              ),
            ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('P+R mit Anschluss')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            widget.o.garage.name,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          Text(
            'Parken ${euros(o.price)} · ${o.stay} Min. · Weg zum Einstieg ${walkLabel(o.roads.there)} · zurück ${walkLabel(o.roads.back)}',
          ),
          const StreetCredit(),
          const Text(
            'Eine gemeinsame Zielhaltestelle für Hin- und Rückfahrt. Die Punkte gehen für beide Fußwege an FOSSGIS.',
          ),
          if (widget.schedule == null) ...[
            const Text(
              'GTFS.de · Schienenregionalverkehr auf Basis DELFI e.V. · CC BY 4.0 · Echtzeit CC BY-SA 4.0 · örtliche Auswahl und Zeitabgleich. Keine Standortübertragung an GTFS.de. Fahrplan und Meldungen jeweils bis 16 MiB.',
            ),
            if (board == null)
              OutlinedButton(
                onPressed: busy || o.station == null ? null : loadStops,
                child: const Text('Regionalfahrplan laden'),
              ),
          ],
          if (board case final b?)
            ...selectBoard(b)
          else ...[
            TextField(
              controller: target,
              enabled: !busy,
              maxLength: 100,
              decoration: const InputDecoration(labelText: 'Zielhaltestelle'),
              onChanged: (_) {
                reset();
                end = null;
                there = back = null;
              },
            ),
            OutlinedButton(
              onPressed: busy ? null : pick,
              child: Text(
                end == null ? 'Zielhaltestelle markieren' : 'Markierung ändern',
              ),
            ),
          ],
          OutlinedButton(
            onPressed: busy ? null : website,
            child: const Text('HVV-Fahrplanauskunft öffnen'),
          ),
          if (widget.schedule == null && board == null) ...[
            Text(
              'Geprüfte Gesamtverbindungen am ${civilTime(o.arrival).split(' ').first} in Hamburger Zeit. Pro Zeile Abfahrt, Ankunft, Umstiege und Linie, z. B. 23:47 24:10 0 S1. Folgetag ab 24:00. Nur passende Bahnsteige und mögliche Umstiege eintragen.',
            ),
            for (final c in [outbound, inbound])
              TextField(
                controller: c,
                enabled: !busy,
                minLines: 2,
                maxLines: 5,
                maxLength: 2000,
                onChanged: (_) => reset(),
                decoration: InputDecoration(
                  labelText: c == outbound ? 'Hinfahrten' : 'Rückfahrten',
                ),
              ),
          ],
          for (final id in numbers) n.field(id, reset, enabled: !busy),
          const Text(
            'Bei vorhandener Fahrkarte 0 € eintragen. Für den Weg aus der Anlage gilt derselbe Zeitpuffer wie für die Parkplatzsuche.',
          ),
          CheckboxListTile(
            value: stepFree,
            onChanged: busy
                ? null
                : (v) => setState(() {
                    clear();
                    permitted = false;
                    stepFree = v!;
                  }),
            title: const Text('Stufenfreier Zugang erforderlich'),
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
              'Halte, Lift, Rückweg und Umstiege geprüft. Ausfälle und Streik ausgeschlossen, Ersatzverkehr berücksichtigt.',
            ),
          ),
          FilledButton(
            onPressed:
                !permitted ||
                    end == null ||
                    busy ||
                    board != null && from == null
                ? null
                : check,
            child: const Text('Anschlüsse prüfen'),
          ),
          if (busy) const LinearProgressIndicator(),
          if (error != null) Text(error!),
          if (trip != null) results(trip!),
        ],
      ),
    ),
  );
}
