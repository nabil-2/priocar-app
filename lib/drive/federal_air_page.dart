import 'dart:async';
import 'package:flutter/material.dart';
import 'city_controls.dart';
import 'city_visit.dart';
import 'federal_air.dart';
import 'map.dart' show MapPointPicker;
import 'municipal_data.dart';
import 'route.dart';

class FederalAirPage extends StatefulWidget {
  const FederalAirPage(this.session, {super.key});
  final CityVisit session;
  @override
  State<FederalAirPage> createState() => _FederalAirState();
}

class _FederalAirState extends State<FederalAirPage> {
  CityVisit get s => widget.session;
  Place? start;
  StreetPath? path;
  List<FederalMonitor>? results;
  bool busy = false;
  Timer? timer;
  String? error;
  bool current() =>
      mounted && s.available && ModalRoute.isCurrentOf(context) == true;
  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> pick() async {
    final goal = s.door(s.plan.stops.length - 1);
    final p = await Navigator.push<Place>(
      context,
      MaterialPageRoute(
        builder: (_) => MapPointPicker(
          s.drive,
          start ?? Place('Ausgangspunkt', goal),
          validate: (where) => nearbyDistance(where, goal) > 5000
              ? 'Bis 5 km vom Ziel markieren.'
              : null,
        ),
      ),
    );
    if (p != null && current()) {
      timer?.cancel();
      setState(() {
        start = p;
        error = null;
        path = null;
        results = null;
      });
    }
  }

  Future<void> check() async {
    if (busy || start == null || !current()) return;
    timer?.cancel();
    setState(() {
      busy = true;
      results = null;
      error = null;
    });
    try {
      final walk =
          path ??
          await s.drive.services.streetPath(
            start!.point,
            s.door(s.plan.stops.length - 1),
            current: current,
          );
      if (!current()) return;
      path = walk;
      final monitors = await federalAir(walk, current: current);
      if (!current()) return;
      results = monitors;
      timer = Timer.periodic(const Duration(minutes: 1), (_) {
        if (mounted) {
          setState(() {});
        }
      });
    } catch (_) {
      error = path == null
          ? 'Fußweg nicht verfügbar.'
          : 'Luftmessnetz nicht verfügbar.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Luft am Zielweg')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            s.plan.stops.last.name,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const Text(
            'Markiere einen öffentlichen Ausgangspunkt bis 5 km vom Ziel. Zum Berechnen gehen beide Punkte an FOSSGIS. Das Umweltbundesamt erhält nur den Abfragezeitraum.',
          ),
          const StreetCredit(),
          OutlinedButton(
            onPressed: busy ? null : pick,
            child: Text(
              start == null ? 'Start des Fußwegs markieren' : 'Start ändern',
            ),
          ),
          FilledButton(
            onPressed: busy || start == null ? null : check,
            child: const Text('Fußweg und Luft prüfen'),
          ),
          if (busy) const LinearProgressIndicator(),
          if (error != null) Text(error!),
          if (path case final walk?) Text(walkLabel(walk)),
          if (results case final sites?) ...[
            if (sites.isEmpty) const Text('Keine Messstelle bis 5 km vom Weg.'),
            for (final site in sites)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(site.name),
                subtitle: Text(
                  '${site.kind}\n${site.meters.round()} m vom Weg · ${site.label(DateTime.now())}',
                ),
              ),
            const Text(
              'Umweltbundesamt · Messnetze der Länder und des Bundes · dl-de/by-2-0 · örtliche Auswahl. Ortszeit in Deutschland. Der Index beschreibt das Stationsumfeld. Einzelne Straßen und die persönliche Belastung lassen sich damit nicht beurteilen.',
            ),
          ],
        ],
      ),
    ),
  );
}
