import 'package:flutter/material.dart';
import 'city_controls.dart';
import 'drive.dart';
import 'passenger_trip.dart';
import 'route.dart';
import 'route_preview.dart';
import 'sheets.dart';

Future<void> passengerPage(BuildContext context, Drive drive) async {
  if (!passengerReady(drive)) return;
  await Navigator.push<void>(
    context,
    MaterialPageRoute(builder: (_) => PassengerPage(drive)),
  );
}

class PassengerPage extends StatefulWidget {
  const PassengerPage(this.drive, {super.key});
  final Drive drive;
  @override
  State<PassengerPage> createState() => _PassengerState();
}

class _PassengerState extends State<PassengerPage> {
  Drive get d => widget.drive;
  late PassengerTrip session;
  final n = CityNumbers();
  int index = 0;
  bool busy = false;
  String? error;
  PassengerOffer? quote;
  Place? stop;
  @override
  void initState() {
    super.initState();
    session = PassengerTrip(d);
  }

  @override
  void dispose() {
    session.close();
    n.dispose();
    super.dispose();
  }

  bool active() => mounted && ModalRoute.isCurrentOf(context) == true;
  void reset() {
    session.close();
    session = PassengerTrip(d);
    setState(() {
      index = 0;
      quote = null;
      error = null;
    });
  }

  Future<void> choose() async {
    final choice = await Navigator.push<Place>(
      context,
      MaterialPageRoute(builder: (_) => SearchPage(d, seed: stop)),
    );
    if (active() && choice != null) {
      setState(() {
        stop = choice;
        error = null;
      });
    }
  }

  static const lower = 'Aufenthalt ab (Min.)', upper = 'Aufenthalt bis (Min.)';
  Future<void> compare() async {
    if (busy || stop == null || !active()) return;
    setState(() {
      busy = true;
      quote = null;
      error = null;
    });
    try {
      final min = n.whole(lower), max = n.whole(upper);
      if (max < min) {
        throw const FormatException('Zeiten für den Aufenthalt prüfen.');
      }
      final result = await session.compare(stop!, index, min, max, active);
      if (active()) {
        quote = result;
      }
    } on RouteException catch (e) {
      error = e.message;
    } on FormatException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Routenvergleich derzeit nicht möglich.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> accept(PassengerOffer offer) async {
    if (busy || !active()) return;
    if (!session.valid(offer)) {
      if (session.current) {
        await compare();
      } else if (mounted) {
        setState(() {
          quote = null;
        });
      }
      return;
    }
    setState(() => busy = true);
    try {
      final message = await session.accept(offer);
      if (message != null) throw RouteException(message);
      if (mounted && active()) Navigator.pop(context);
    } on RouteException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Vorschlag konnte nicht übernommen werden.';
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          quote = null;
        });
      }
    }
  }

  String time(DateTime at) =>
      '${MaterialLocalizations.of(context).formatShortDate(at.toLocal())} ${TimeOfDay.fromDateTime(at.toLocal()).format(context)}';
  Widget preview(PassengerOffer o) {
    final plan = o.plan;
    final valid = session.valid(o);
    final early = o.start, late = o.latest;
    final range = d.vehicleRangeMeters;
    final reserve = o.reserve(d.now);
    final fits = reserve == null || !reserve.isNegative;
    final detour = o.extraTime.inSeconds;
    final min =
        o.start.ready.difference(o.start.departure).inSeconds -
        o.start.driving.inSeconds;
    final span = o.latest.ready.difference(o.start.ready).inSeconds;
    final low = detour + o.draft.visits[o.index].minutes * 60 - span;
    final text =
        '${o.extraMeters >= 0 ? '+' : ''}${compactNumber(o.extraMeters / 1000)} km · ${compactNumber(low / 60)} bis ${compactNumber((low + span) / 60)} Min. Änderung';
    return RoutePreview(
      drive: d,
      routes: [plan.route, o.direct.route],
      origin: plan.origin,
      stops: plan.stops,
      draft: o.draft,
      from: 'Beifahrer · ${stop!.name}',
      compact: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(
          '$text\n${!valid
              ? 'Vorschau veraltet'
              : !fits
              ? 'Termin mit Reserve nicht erreichbar'
              : 'Voraussichtlich ${time(late.ready)} am Ziel'}',
        ),
      ),
      details: [
        Text(
          'Änderung gegenüber der neu berechneten Fahrt ohne Stopp. Fahrzeit laut Route, Zeitbereich durch den Aufenthalt. Keine Live-Verkehrsprognose.',
        ),
        Text(
          'Mit langen Pausen, Parken und Fußweg zusätzlich ${(min + span) ~/ 60} Min. zur Fahrzeit.',
        ),
        for (final (i, place) in plan.stops.indexed)
          ListTile(
            title: Text('${i + 1}. ${place.name}'),
            subtitle: Text(
              '${time(early.arrivals[i])} bis ${time(late.arrivals[i])}',
            ),
          ),
        if (reserve != null)
          Text(
            'Termin ${time(o.draft.deadline!)} · nach geplantem Puffer ${(reserve.inSeconds / 60).floor()} Min. Reserve',
          ),
        Text(
          range == null
              ? 'Reichweitenreserve unbekannt.'
              : 'Gemeldete Reichweite abzüglich ganzer Vorschlagsroute ${compactNumber((range - plan.route.totalMeters) / 1000)} km. Tank- und Ladebedarf prüfen.',
        ),
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('Vorschlag ablehnen'),
        ),
      ],
      startIcon: Icons.check,
      refresh: !valid,
      startLabel: !valid
          ? session.current
                ? 'Neu berechnen'
                : 'Fahrt prüfen'
          : 'Vorschlag übernehmen',
      onStart: busy || valid && !fits ? null : () => accept(o),
      onEdit: busy ? null : () => setState(() => quote = null),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: d,
    builder: (context, _) {
      if (quote case final o?) return preview(o);
      final current = session.current;
      return Scaffold(
        appBar: AppBar(title: const Text('Stopp vorschlagen')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'Nur für Mitfahrende. Die Zielführung im Auto läuft weiter. Erst „Vorschlag übernehmen“ ändert die Route.',
              ),
              if (current) ...[
                OutlinedButton(
                  onPressed: busy ? null : choose,
                  child: Text(stop?.name ?? 'Suche oder Karte öffnen'),
                ),
                const Text('Stopp einfügen vor'),
                for (final (i, p) in session.stops.indexed)
                  ListTile(
                    leading: Icon(
                      index == i
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                    ),
                    title: Text('${i + 1}. ${p.name}'),
                    selected: i == index,
                    onTap: busy ? null : () => setState(() => index = i),
                  ),
                n.field(lower, () {}, initial: '0', enabled: !busy),
                n.field(upper, () {}, initial: '0', enabled: !busy),
                const Text(
                  'Für den Termin und die weitere Planung zählt der längere Aufenthalt.',
                ),
                FilledButton(
                  onPressed: busy || stop == null ? null : compare,
                  child: const Text('Beide Routen prüfen'),
                ),
              ] else ...[
                const Text(
                  'Fahrt, Standort oder Verbindung geändert. Aktuelle Stopps erneut prüfen.',
                ),
                OutlinedButton(
                  onPressed: !busy && passengerReady(d) ? reset : null,
                  child: const Text('Aktuelle Fahrt laden'),
                ),
              ],
              if (busy) const LinearProgressIndicator(),
              if (error != null) Text(error!),
              TextButton(
                onPressed: busy ? null : () => Navigator.pop(context),
                child: const Text('Vorschlag verwerfen'),
              ),
            ],
          ),
        ),
      );
    },
  );
}
