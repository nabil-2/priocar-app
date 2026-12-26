import 'package:flutter/material.dart';
import 'city_controls.dart';
import 'municipal_data.dart';
import 'parking_choice.dart';
import 'parking_time.dart';
import 'parking_value.dart';
import 'street_meter.dart';

class ParkingCompare extends StatefulWidget {
  const ParkingCompare(this.list, {super.key});
  final List<ParkingChoice> list;
  @override
  State<ParkingCompare> createState() => _CompareState();
}

class _CompareState extends State<ParkingCompare> {
  final common = CityNumbers();
  final entries = <ParkingChoice, CityNumbers>{};
  final values = <ParkingChoice, ParkingValue>{};
  DateTime? start;
  String? error;
  double? time, penalty;
  static const fields = [
    'Autokosten gesamt in €',
    'Suche und Ausstieg in Min.',
    'Zusatzzeit bei Verzögerung in Min.',
    'Risiko dafür in %',
  ];
  static const rail = [
    'Fahrkarte hin und zurück in €',
    'Hin mit Fußwegen und Warten in Min.',
    'Zurück mit Fußwegen und Warten in Min.',
    'Davon Gehminuten hin und zurück',
  ];
  static const commonFields = [
    'Termin in Minuten ab jetzt',
    'Zeitwert in €/Std. (optional)',
    'Verspätung in €/Std. (optional)',
  ];
  @override
  void dispose() {
    common.dispose();
    for (final item in entries.values) {
      item.dispose();
    }
    super.dispose();
  }

  void clear() => setState(() {
    values.clear();
    error = null;
    start = null;
  });
  void compare() {
    clear();
    try {
      final now = DateTime.now();
      final deadline = common.whole(commonFields.first, max: 4320);
      time = common.optional(commonFields[1]);
      penalty = common.optional(commonFields[2]);
      for (final o in widget.list) {
        final g = o.garage;
        if (!freshReport(o.checked, now, 15) || g.closed || g.free(now) == 0) {
          throw FormatException('${g.name} erneut prüfen.');
        }
        final f = entries.putIfAbsent(o, CityNumbers.new);
        final drive = (o.arrival.difference(o.checked).inSeconds / 60).ceil();
        final arrival = now.add(o.arrival.difference(o.checked));
        final exit = arrival.add(Duration(minutes: o.stay));
        if (g.open(arrival) == false || g.open(exit) == false) {
          throw FormatException('${g.name} ist zur neuen Zeit geschlossen.');
        }
        final out = g.parkRide ? f.whole(rail[1]) : o.roads.there.minutes;
        final back = g.parkRide ? f.whole(rail[2]) : o.roads.back.minutes;
        if (g.parkRide &&
            (out <= 0 ||
                back <= 0 ||
                out <= o.roads.there.minutes ||
                back <= o.roads.back.minutes ||
                f.whole(rail[3]) <
                    o.roads.there.minutes + o.roads.back.minutes ||
                f.whole(rail[3]) > out + back)) {
          throw const FormatException('P+R-Wege prüfen.');
        }
        final price =
            o.userPrice ??
            (g is StreetMeter
                ? g
                      .fee(
                        arrival,
                        o.stay,
                        missingFree: o.missingFree,
                        holidayNormal: o.holidayNormal,
                      )
                      .cents
                : g.priceFor(arrival, o.stay));
        final car = f.cents(fields.first);
        final ticket = g.parkRide ? f.cents(rail.first) : 0;
        if (car == null || ticket == null) {
          throw const FormatException(
            'Fahrtkosten und ggf. Fahrkarte angeben.',
          );
        }
        values[o] = ParkingValue(
          parking: price,
          car: car,
          ticket: ticket,
          drive: drive,
          search: f.whole(fields[1]),
          outbound: out,
          back: back,
          delay: f.whole(fields[2]),
          risk: f.value(fields[3], max: 100) / 100,
          deadline: deadline,
          stay: o.stay,
          visit: o.visitMinutes,
        );
      }
      start = now;
    } on FormatException catch (e) {
      values.clear();
      error = e.message;
    }
  }

  Widget _card(ParkingChoice o) {
    final g = o.garage;
    final n = entries.putIfAbsent(o, CityNumbers.new);
    final v = values[o];
    final labels = v == null
        ? []
        : comparisonBadges(
            v,
            values.values.toList(),
            time: time,
            penalty: penalty,
          );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(g.name, style: Theme.of(context).textTheme.titleMedium),
            Text(
              '${g.parkRide
                  ? 'P+R'
                  : g is StreetMeter
                  ? 'Straßenrand'
                  : 'Parkhaus'} · ${compactNumber(o.roads.plan.route.totalMeters / 1000)} km mit dem Auto · ${o.stay} Min. Parkzeit',
            ),
            if (!g.parkRide)
              Text(
                'Zu Fuß hin ${walkLabel(o.roads.there)} · zurück ${walkLabel(o.roads.back)}',
              )
            else ...[
              Text(
                'Fußweg zur Station ${walkLabel(o.roads.there)} · zurück ${walkLabel(o.roads.back)}',
              ),
              const Text(
                'Nur mit anschließender HVV-Fahrt. Prüfe Abfahrt, Umstiege und Rückfahrt selbst. Bei vorhandener Fahrkarte 0 € eintragen.',
              ),
            ],
            for (final id in [...fields, if (g.parkRide) ...rail])
              n.field(id, clear),
            if (v != null) ...[
              Text(
                'Parken ${euros(v.parking)} · Auto ${euros(v.car)} · Fahrkarte ${euros(v.ticket)}',
              ),
              Text(
                'Gesamt ${euros(v.money)} · Fahrt und Pausen ${v.drive} Min. · ab Ausgang ${v.outbound} Min.',
              ),
              Text(
                'Erwartete Ankunft ${civilTime(start!.add(Duration(seconds: (v.expected * 60).round())))} · normal ${v.normal}, verzögert ${v.late} Min.',
              ),
              Text(
                'Rechtzeitig in ${compactNumber(v.onTime * 100)} % der eigenen Szenarien · mittlere Verspätung ${compactNumber(v.overdue)} Min.',
              ),
              Text(
                'Rückweg ${v.back} Min. · für den Besuch bleiben ${v.spare} Min., verzögert ${v.spare - v.delay} Min.',
              ),
              if (v.visit > 0) Text('Geplanter Besuch ${v.visit} Min.'),
              if (!v.possible)
                const Text('Parkdauer reicht nicht. Keine Empfehlung.')
              else ...[
                if (v.spare - v.delay < v.visit)
                  const Text('Bei Verzögerung kann die Rückkehr zu spät sein.'),
                if (time != null || penalty != null)
                  Text(
                    'Mit Zeitkosten ${euros(v.weighted(time ?? 0, penalty ?? 0))}',
                  ),
                for (final label in labels)
                  Text(label, style: Theme.of(context).textTheme.labelLarge),
              ],
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final valid = values.values.where((v) => v.possible).toList();
    final even = valid.length == 2
        ? switchValue(valid.first, valid.last)
        : null;
    return Scaffold(
      appBar: AppBar(title: const Text('Parkplätze vergleichen')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Gemeinsame Abfahrt bei Berechnung. Prüfe bestätigte Preise und Zugänge auch für diese Zeit. Eigene Risikoszenarien, keine Belegungsprognose.',
            ),
            for (final id in commonFields) common.field(id, clear),
            for (final o in widget.list) _card(o),
            const Text(
              'Zeitwert für Anreise und Rückweg zum Auto. Zusatzkosten nur für erwartete Verspätung.',
            ),
            FilledButton(
              onPressed: compare,
              child: const Text('Auswahl bewerten'),
            ),
            if (error != null) Text(error!),
            if (start != null)
              Text(
                'Abfahrt ${civilTime(start!)} · Ergebnisse bei den einzelnen Orten.',
              ),
            if (even != null)
              Text(
                'Gleichstand ohne Verspätungszuschlag bei ${compactNumber(even)} €/Std.',
              ),
            const StreetCredit(),
          ],
        ),
      ),
    );
  }
}
