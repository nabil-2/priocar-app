import 'dart:async';
import 'package:flutter/material.dart';
import 'city_visit.dart';
import 'route.dart';
import 'walk_air.dart';

class AirCard extends StatefulWidget {
  const AirCard(this.s, this.walk, {super.key, this.load = walkAir});
  final CityVisit s;
  final StreetPath walk;
  final Future<List<WalkMonitor>> Function(
    StreetPath walk, {
    required bool Function() current,
  })
  load;
  @override
  State<AirCard> createState() => _AirState();
}

class _AirState extends State<AirCard> {
  List<WalkMonitor>? results;
  bool busy = false;
  String? error;
  Timer? timer;
  bool current() =>
      mounted && widget.s.canPark && ModalRoute.isCurrentOf(context) == true;
  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant AirCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.walk != oldWidget.walk) {
      results = null;
      error = null;
      timer?.cancel();
    }
  }

  Future<void> check() async {
    if (busy || !current()) return;
    final walk = widget.walk;
    bool active() => current() && widget.walk == walk;
    setState(() {
      busy = true;
      results = null;
      error = null;
    });
    timer?.cancel();
    try {
      if (!await widget.s.online(active)) {
        if (active()) error = 'Offline. Das Messnetz wurde nicht abgefragt.';
        return;
      }
      final sites = await widget.load(walk, current: active);
      if (!active()) return;
      results = sites;
      timer = Timer.periodic(const Duration(minutes: 1), (_) {
        if (mounted) setState(() {});
      });
    } catch (_) {
      if (active()) error = 'Messnetz derzeit nicht verfügbar.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text(
        'Hamburg liefert die Messwerte ohne Übermittlung deines Wegs.',
      ),
      OutlinedButton(
        onPressed: busy ? null : check,
        child: const Text('Luft am Fußweg prüfen'),
      ),
      if (busy) const LinearProgressIndicator(),
      if (error != null) Text(error!),
      if (results != null) ...[
        const Text(
          'Freie und Hansestadt Hamburg · Luftmessnetz · dl-de/by-2-0. Hamburger Ortszeit.',
        ),
        if (results!.isEmpty) const Text('Keine Station bis 5 km vom Fußweg.'),
        for (final site in results!)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              '${site.name} · ${site.kind}\n${site.meters.round()} m vom Weg · ${site.label(DateTime.now())}',
            ),
          ),
        const Text(
          'Stündliche Indexstufen für das Stationsumfeld. Keine Konzentration oder persönliche Dosis. Seitenstraßen lassen sich damit nicht vergleichen.',
        ),
      ],
    ],
  );
}
